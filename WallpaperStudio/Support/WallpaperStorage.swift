import Foundation

struct WallpaperStorage: Sendable {

    let rootURL: URL

    var libraryURL: URL { rootURL.appendingPathComponent("Library", isDirectory: true) }
    var thumbnailsURL: URL { rootURL.appendingPathComponent("Thumbnails", isDirectory: true) }
    var packagesURL: URL { rootURL.appendingPathComponent("Packages", isDirectory: true) }
    var metadataURL: URL { rootURL.appendingPathComponent("Library.json") }

    func thumbnailURL(for id: UUID) -> URL {
        thumbnailsURL.appendingPathComponent("\(id.uuidString).jpg")
    }

    func thumbnailURL(for item: Wallpaper) -> URL? {
        guard item.type != .aurora else { return nil }
        if let receipt = item.package, let folder = try? receipt.root(for: item, in: self) {
            return folder.appendingPathComponent(receipt.cover)
        }
        return thumbnailURL(for: item.id)
    }

    func writableThumbnailURL(for id: UUID) throws -> URL {
        let url = thumbnailURL(for: id)
        try Self.validateFile(url)
        return url
    }

    static func rejectLink(_ url: URL) throws {
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) != nil {
            throw WallpaperStorageError.invalidManagedPath
        }
    }

    static func validateFile(_ url: URL) throws {
        try rejectLink(url.deletingLastPathComponent().deletingLastPathComponent())
        try rejectLink(url.deletingLastPathComponent())
        try rejectLink(url)
        if FileManager.default.fileExists(atPath: url.path),
           try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile != true {
            throw WallpaperStorageError.invalidManagedPath
        }
    }

    init(rootURL: URL? = nil) {
        self.rootURL = rootURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("WallpaperStudio", isDirectory: true)
    }

    func prepareDirectories() throws {
        for directory in [rootURL, libraryURL, thumbnailsURL, packagesURL] {
            try Self.rejectLink(directory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    func importMedia(from sourceURL: URL, wallpaperID: UUID, byteLimit: Int64 = WallpaperPackage.totalLimit) async throws -> ImportedWallpaperAsset {
        try Task.checkCancellation()
        guard sourceURL.isFileURL, (sourceURL.host ?? "").isEmpty else { throw WallpaperImportError.unsupported }
        let access = sourceURL.startAccessingSecurityScopedResource()
        defer { if access { sourceURL.stopAccessingSecurityScopedResource() } }

        try prepareDirectories()
        let source = try LocalDirectory.open(sourceURL.deletingLastPathComponent())
        let destination = try LocalDirectory.open(libraryURL)
        let ext = sourceURL.pathExtension
        let name = wallpaperID.uuidString + (ext.isEmpty ? "" : "." + ext.lowercased())
        guard try destination.info(name) == nil else { throw WallpaperStorageError.destinationAlreadyExists }

        let temporary = ".import-\(UUID().uuidString)"
        try source.copyFile(sourceURL.lastPathComponent, into: destination, as: temporary, limit: byteLimit)
        do {
            try Task.checkCancellation()
            try destination.publish(temporary, as: name)
        } catch {
            try destination.unlinkFile(temporary)
            throw error
        }
        return ImportedWallpaperAsset(relativePath: "Library/\(name)", originalFilename: sourceURL.lastPathComponent,
                                      originalFileExtension: ext)
    }

    func assetURL(for wallpaper: Wallpaper) throws -> URL {
        guard wallpaper.type != .aurora else { throw WallpaperStorageError.invalidManagedPath }
        if wallpaper.type == .web && wallpaper.package == nil { throw WallpaperStorageError.invalidManagedPath }
        if let receipt = wallpaper.package {
            return try receipt.fileURL(for: wallpaper, in: self, preview: false)
        }
        let parts = wallpaper.assetRelativePath.components(separatedBy: "/")
        guard parts.count == 2, parts[0] == "Library", !parts[1].isEmpty,
              !parts[1].hasPrefix("."), !parts[1].contains("\0"),
              !parts[1].contains("\\"), !parts[1].contains(":")
        else { throw WallpaperStorageError.invalidManagedPath }
        let url = libraryURL.appendingPathComponent(parts[1])
        // Historical libraries can contain ordinary filenames.
        if let owner = UUID(uuidString: url.deletingPathExtension().lastPathComponent), owner != wallpaper.id {
            throw WallpaperStorageError.invalidManagedPath
        }
        try Self.validateFile(url)
        return url
    }

    func removeThumbnail(for wallpaperID: UUID) throws {
        let url = try writableThumbnailURL(for: wallpaperID)
        try LocalDirectory.open(thumbnailsURL).unlinkFile(url.lastPathComponent)
    }

    func removeAsset(for wallpaper: Wallpaper) throws {
        guard wallpaper.type != .aurora else { return }
        if let receipt = wallpaper.package {
            try receipt.remove(for: wallpaper, in: self)
            return
        }
        let url = try assetURL(for: wallpaper)
        try LocalDirectory.open(libraryURL).unlinkFile(url.lastPathComponent)
    }
}

struct ImportedWallpaperAsset: Sendable {
    let relativePath: String
    let originalFilename: String
    let originalFileExtension: String
}

enum WallpaperStorageError: LocalizedError {
    case invalidManagedPath
    case sourceMissing
    case destinationAlreadyExists

    var errorDescription: String? {
        switch self {
        case .invalidManagedPath:
            return "The library entry does not point to a managed file. Import a new copy."

        case .sourceMissing:
            return "The selected media file no longer exists."

        case .destinationAlreadyExists:
            return "A managed file already exists for this wallpaper ID."
        }
    }
}
