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
