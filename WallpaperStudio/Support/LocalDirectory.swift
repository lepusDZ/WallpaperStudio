import CryptoKit
import Darwin
import Foundation

/// Owns one directory descriptor for a synchronous operation. Never reopen a
/// checked child by an absolute path when reading package data or unlinking.
final class LocalDirectory {
    private let fd: Int32
    private static let flags = O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW

    private init(_ descriptor: Int32) throws {
        guard descriptor >= 0 else { throw WallpaperStorageError.invalidManagedPath }
        fd = descriptor
    }

    deinit { Darwin.close(fd) }

    static func open(_ url: URL) throws -> LocalDirectory {
        guard url.isFileURL, (url.host ?? "").isEmpty, url.path.hasPrefix("/"),
              !url.path.contains("\0") else { throw WallpaperStorageError.invalidManagedPath }
        var parts = url.path.split(separator: "/").map(String.init)
        // Public macOS aliases used by temporaryDirectory. Never follow an
        // arbitrary alias supplied by a package or by persisted metadata.
        if parts.first == "var" || parts.first == "tmp" { parts.insert("private", at: 0) }
        guard !parts.isEmpty, !parts.contains("."), !parts.contains("..") else {
            throw WallpaperStorageError.invalidManagedPath
        }
        let path = "/" + parts.joined(separator: "/")
        let flags = O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY
        return try LocalDirectory(Darwin.open(path, flags))
    }

    private func check(_ name: String) throws {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/"),
              !name.contains("\0") else { throw WallpaperStorageError.invalidManagedPath }
    }

    func child(_ name: String) throws -> LocalDirectory {
        try check(name)
        return try LocalDirectory(openat(fd, name, Self.flags))
    }

    func info() throws -> stat {
        var result = stat()
        guard fstat(fd, &result) == 0 else { throw WallpaperStorageError.invalidManagedPath }
        return result
    }

    func info(_ name: String) throws -> stat? {
        try check(name)
        var result = stat()
        if fstatat(fd, name, &result, AT_SYMLINK_NOFOLLOW) == 0 { return result }
        if errno == ENOENT { return nil }
        throw WallpaperStorageError.invalidManagedPath
    }

    func unlinkFile(_ name: String) throws {
        guard let entry = try info(name) else { return }
        guard entry.isSingleFile, unlinkat(fd, name, 0) == 0 else {
            throw WallpaperStorageError.invalidManagedPath
        }
    }

    func read(_ name: String, limit: Int, prefixOnly: Bool = false) throws -> Data {
        guard let before = try info(name), before.isSingleFile else {
            throw WallpaperStorageError.invalidManagedPath
        }
        let file = openat(fd, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard file >= 0 else { throw WallpaperStorageError.invalidManagedPath }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        defer { try? handle.close() }
        var current = stat()
        guard fstat(file, &current) == 0, current.isSingleFile,
              current.st_dev == before.st_dev, current.st_ino == before.st_ino,
              current.st_size > 0, prefixOnly || current.st_size <= Int64(limit) else {
            throw WallpaperStorageError.invalidManagedPath
        }
        let expected = min(limit, Int(current.st_size))
        var data = Data()
        while data.count < expected {
            try Task.checkCancellation()
            guard let chunk = try handle.read(upToCount: expected - data.count), !chunk.isEmpty else {
                throw WallpaperStorageError.invalidManagedPath
            }
            data.append(chunk)
        }
        var after = stat()
        guard fstat(file, &after) == 0, after.isSingleFile, after.st_size == current.st_size,
              after.st_ctimespec.tv_sec == current.st_ctimespec.tv_sec,
              after.st_ctimespec.tv_nsec == current.st_ctimespec.tv_nsec,
              let named = try info(name), Identity(named) == Identity(after) else {
            throw WallpaperStorageError.invalidManagedPath
        }
        return data
    }

    func names(limit: Int) throws -> [String] {
        let copy = dup(fd)
        guard copy >= 0 else { throw WallpaperStorageError.invalidManagedPath }
        guard let stream = fdopendir(copy) else {
            Darwin.close(copy)
            throw WallpaperStorageError.invalidManagedPath
        }
        defer { closedir(stream) }
        var names = [String]()
        while true {
            errno = 0
            guard let item = readdir(stream) else {
                guard errno == 0 else { throw WallpaperStorageError.invalidManagedPath }
                return names.sorted()
            }
            let length = Int(item.pointee.d_namlen)
            let name = withUnsafeBytes(of: &item.pointee.d_name) {
                String(decoding: $0.prefix(length), as: UTF8.self)
            }
            if name == "." || name == ".." { continue }
            guard names.count < limit else { throw WallpaperStorageError.invalidManagedPath }
            names.append(name)
        }
    }
}

extension stat {
    var isSingleFile: Bool { st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) && st_nlink == 1 }
    var isFolder: Bool { st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR) }
}

extension LocalDirectory {
    struct Identity: Equatable, Sendable {
        let device: dev_t
        let inode: ino_t

        init(_ value: stat) {
            device = value.st_dev
            inode = value.st_ino
        }
    }

    func makeDirectory(_ name: String) throws {
        try check(name)
        guard mkdirat(fd, name, 0o700) == 0 else { throw POSIXError.current }
    }

    func removeEmptyDirectory(_ name: String) throws {
        try check(name)
        guard unlinkat(fd, name, AT_REMOVEDIR) == 0 else { throw POSIXError.current }
    }

    /// Rename within one open parent. Never fall back to a check-then-replace operation.
    func publish(_ name: String, as destination: String) throws {
        try check(name)
        try check(destination)
        guard renameatx_np(fd, name, fd, destination, UInt32(RENAME_EXCL)) == 0 else {
            if errno == EEXIST || errno == ENOTEMPTY { throw PackageTransferError.destinationExists }
            throw POSIXError.current
        }
    }

    private func createFile(_ name: String) throws -> FileHandle {
        try check(name)
        let file = openat(fd, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw POSIXError.current }
        return FileHandle(fileDescriptor: file, closeOnDealloc: true)
    }

    func write(_ data: Data, to name: String) throws {
        let file = try createFile(name)
        try file.write(contentsOf: data)
        try file.close()
    }

    /// Only validated components are traversed, one descriptor at a time.
    func copyFile(_ path: String, into target: LocalDirectory, as name: String, limit: Int64) throws {
        var directory = self
        var parts = path.components(separatedBy: "/")
        let leaf = parts.removeLast()
        let device = try info().st_dev
        for part in parts {
            directory = try directory.child(part)
            guard try directory.info().st_dev == device else { throw PackageTransferError.changed }
        }
        guard let before = try directory.info(leaf), before.isSingleFile,
              before.st_dev == device, before.st_size > 0, before.st_size <= limit else {
            throw PackageTransferError.changed
        }
        let source = openat(directory.fd, leaf, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard source >= 0 else { throw POSIXError.current }
        let input = FileHandle(fileDescriptor: source, closeOnDealloc: true)
        defer { try? input.close() }
        var opened = stat()
        guard fstat(source, &opened) == 0, opened.isSingleFile,
              Identity(opened) == Identity(before), opened.st_size == before.st_size else {
            throw PackageTransferError.changed
        }
        let output = try target.createFile(name)
        do {
            var remaining = opened.st_size
            while remaining > 0 {
                try Task.checkCancellation()
                guard let bytes = try input.read(upToCount: min(Int(remaining), 1024 * 1024)),
                      !bytes.isEmpty else { throw PackageTransferError.changed }
                try output.write(contentsOf: bytes)
                remaining -= Int64(bytes.count)
            }
            try output.close()
            var after = stat()
            guard fstat(source, &after) == 0, after.st_size == opened.st_size,
                  after.st_mtimespec.tv_sec == opened.st_mtimespec.tv_sec,
                  after.st_mtimespec.tv_nsec == opened.st_mtimespec.tv_nsec else {
                throw PackageTransferError.changed
            }
        } catch {
            try target.unlinkFile(name)
            throw error
        }
    }
}

private extension POSIXError {
    static var current: POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}

extension LocalDirectory {
    func digest(_ name: String) throws -> SHA256.Digest {
        guard let before = try info(name), before.isSingleFile, before.st_size > 0,
              before.st_size <= WallpaperPackage.totalLimit else { throw PackageTransferError.changed }
        let descriptor = openat(fd, name, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw PackageTransferError.changed }
        let input = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? input.close() }
        var opened = stat()
        guard fstat(descriptor, &opened) == 0, opened.isSingleFile, Identity(opened) == Identity(before),
              opened.st_size == before.st_size else { throw PackageTransferError.changed }
        var hasher = SHA256()
        var remaining = opened.st_size
        while remaining > 0 {
            try Task.checkCancellation()
            guard let chunk = try input.read(upToCount: min(Int(remaining), 1024 * 1024)), !chunk.isEmpty else {
                throw PackageTransferError.changed
            }
            hasher.update(data: chunk)
            remaining -= Int64(chunk.count)
        }
        guard let after = try info(name), after.isSingleFile, Identity(after) == Identity(opened),
              after.st_size == opened.st_size, after.st_ctimespec.tv_sec == opened.st_ctimespec.tv_sec,
              after.st_ctimespec.tv_nsec == opened.st_ctimespec.tv_nsec else { throw PackageTransferError.changed }
        return hasher.finalize()
    }
}
