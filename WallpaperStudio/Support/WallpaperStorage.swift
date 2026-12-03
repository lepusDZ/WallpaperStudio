import Foundation

struct WallpaperStorage: Sendable {

    let rootURL: URL

    var libraryURL: URL {
        rootURL.appendingPathComponent(
            "Library",
            isDirectory: true
        )
    }

    var thumbnailsURL: URL {
        rootURL.appendingPathComponent(
            "Thumbnails",
            isDirectory: true
        )
    }

    var packagesURL: URL {
        rootURL.appendingPathComponent(
            "Packages",
            isDirectory: true
        )
    }

    var metadataURL: URL {
        rootURL.appendingPathComponent(
            "Library.json"
        )
    }

    func thumbnailURL(
        for wallpaperID: UUID
    ) -> URL {
        thumbnailsURL.appendingPathComponent(
            "\(wallpaperID.uuidString).jpg"
        )
    }

    func thumbnailURL(for item: Wallpaper) -> URL {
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

    init(
        rootURL: URL? = nil
    ) {
        if let rootURL {
            self.rootURL = rootURL
            return
        }

        let applicationSupport =
            FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
            )[0]

        self.rootURL =
            applicationSupport
                .appendingPathComponent(
                    "WallpaperStudio",
                    isDirectory: true
                )
    }

    func prepareDirectories() throws {
        let fileManager = FileManager.default

        for directory in [
            rootURL,
            libraryURL,
            thumbnailsURL,
            packagesURL
        ] {
            try Self.rejectLink(directory)
            try fileManager.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        }
    }

    func importVideo(
        from sourceURL: URL,
        wallpaperID: UUID
    ) async throws -> ImportedWallpaperAsset {
        try await Task.detached(
            priority: .userInitiated
        ) {
            try self.importVideoSynchronously(
                from: sourceURL,
                wallpaperID: wallpaperID
            )
        }.value
    }

    func assetURL(
        for wallpaper: Wallpaper
    ) throws -> URL {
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

    func removeThumbnail(
        for wallpaperID: UUID
    ) throws {
        let url = try writableThumbnailURL(
            for: wallpaperID
        )

        try LocalDirectory.open(thumbnailsURL).unlinkFile(url.lastPathComponent)
    }

    func removeAsset(for wallpaper: Wallpaper) throws {
        if let receipt = wallpaper.package {
            try receipt.remove(for: wallpaper, in: self)
            return
        }
        let url = try assetURL(for: wallpaper)
        try LocalDirectory.open(libraryURL).unlinkFile(url.lastPathComponent)
    }

    private func importVideoSynchronously(
        from sourceURL: URL,
        wallpaperID: UUID
    ) throws -> ImportedWallpaperAsset {
        try prepareDirectories()

        let fileManager = FileManager.default

        let isSecurityScoped =
            sourceURL.startAccessingSecurityScopedResource()

        defer {
            if isSecurityScoped {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        guard fileManager.fileExists(
            atPath: sourceURL.path
        ) else {
            throw WallpaperStorageError.sourceMissing
        }

        guard fileManager.isReadableFile(
            atPath: sourceURL.path
        ) else {
            throw WallpaperStorageError.sourceNotReadable
        }

        let source = sourceURL.resolvingSymlinksInPath()
        guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw WallpaperStorageError.sourceNotReadable
        }

        let originalFilename =
            sourceURL.lastPathComponent

        let originalExtension =
            sourceURL.pathExtension

        let storedFilename =
            Self.storedFilename(
                id: wallpaperID,
                fileExtension: originalExtension
            )

        let destinationURL =
            libraryURL.appendingPathComponent(
                storedFilename
            )

        try Self.validateFile(destinationURL)
        guard !fileManager.fileExists(
            atPath: destinationURL.path
        ) else {
            throw WallpaperStorageError.destinationAlreadyExists
        }

        let temporaryURL =
            libraryURL.appendingPathComponent(
                ".import-\(UUID().uuidString)"
            )

        let directory = try LocalDirectory.open(libraryURL)
        defer { try? directory.unlinkFile(temporaryURL.lastPathComponent) }

        do {
            try fileManager.copyItem(
                at: source,
                to: temporaryURL
            )

            try fileManager.moveItem(
                at: temporaryURL,
                to: destinationURL
            )
        } catch {
            throw WallpaperStorageError.copyFailed(
                error.localizedDescription
            )
        }

        return ImportedWallpaperAsset(
            relativePath:
                "Library/\(storedFilename)",
            originalFilename:
                originalFilename,
            originalFileExtension:
                originalExtension
        )
    }

    private static func storedFilename(
        id: UUID,
        fileExtension: String
    ) -> String {
        guard !fileExtension.isEmpty else {
            return id.uuidString
        }

        return "\(id.uuidString).\(fileExtension.lowercased())"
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
    case sourceNotReadable
    case destinationAlreadyExists
    case copyFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidManagedPath:
            return "The library entry does not point to a managed file. Import a new copy."

        case .sourceMissing:
            return "The selected video no longer exists."

        case .sourceNotReadable:
            return "Wallpaper Studio cannot read the selected video."

        case .destinationAlreadyExists:
            return "A managed file already exists for this wallpaper ID."

        case .copyFailed(let message):
            return "The video could not be copied into Wallpaper Studio storage. \(message)"
        }
    }
}
