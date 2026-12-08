import CryptoKit
import Darwin
import Foundation

enum PackageTransferError: LocalizedError, Equatable {
    case duplicate, older, changed, destinationExists, invalidDestination
    case previousCopyRetained
    case cleanup, invalidPackage, unsupportedMovie, unavailableVersion

    var errorDescription: String? {
        switch self {
        case .duplicate: return "This package ID and revision are already in the library."
        case .older: return "A newer revision of this package is already installed."
        case .changed: return "The wallpaper or its files changed during transfer. Try again."
        case .destinationExists: return "A package with this name already exists. Choose a different folder."
        case .invalidDestination: return "Choose a folder outside Wallpaper Studio storage and other packages."
        case .previousCopyRetained: return "The update was saved. The previous package could not be removed. Review the Packages folder."
        case .cleanup: return "Transfer stopped. A partial copy could not be removed. Check the destination folder."
        case .invalidPackage: return "Choose a valid wallpaper package compatible with this version of Wallpaper Studio."
        case .unsupportedMovie: return "This video cannot be packaged. Use a compatible MP4, M4V or MOV."
        case .unavailableVersion: return "The app version is missing. Package transfer is unavailable."
        }
    }
}

/// The installation token changes on update. Local wallpaper identity does not.
struct PackageReceipt: Codable, Hashable, Sendable {
    let contentID: String
    let revision: Int32
    let installation: UUID
    let movie: String
    let cover: String

    var webFiles: [String]? = nil

    func directory(_ owner: UUID) -> String {
        "\(owner.uuidString)-\(installation.uuidString).wallpaperstudio"
    }

    func path(_ owner: UUID) -> String { "Packages/\(directory(owner))/\(movie)" }

    func root(for item: Wallpaper, in storage: WallpaperStorage) throws -> URL {
        let names = item.type == .image ? ["image.jpg", "image.jpeg", "image.png", "image.heic", "image.heif"]
                                        : ["movie.mp4", "movie.mov", "movie.m4v"]
        if item.type == .web {
            guard movie == "index.html", cover == "preview.png", let webFiles, webFiles.count <= 30,
                  webFiles.allSatisfy({ WebContent.validName($0) && !$0.contains("/") && $0.hasPrefix("asset-") })
            else { throw WallpaperStorageError.invalidManagedPath }
        } else if !names.contains(movie) || webFiles != nil { throw WallpaperStorageError.invalidManagedPath }
        guard ["preview.png", "preview.jpg", "preview.jpeg"].contains(cover),
              item.assetRelativePath == path(item.id) else { throw WallpaperStorageError.invalidManagedPath }
        return storage.packagesURL.appendingPathComponent(directory(item.id), isDirectory: true)
    }

    func fileURL(for item: Wallpaper, in storage: WallpaperStorage, preview: Bool) throws -> URL {
        let url = try root(for: item, in: storage)
        let folder = try LocalDirectory.open(url)
        let name = preview ? cover : movie
        guard let entry = try folder.info(name), entry.isSingleFile, entry.st_size > 0,
              entry.st_dev == (try folder.info()).st_dev else { throw WallpaperStorageError.invalidManagedPath }
        return url.appendingPathComponent(name)
    }

    func remove(for item: Wallpaper, in storage: WallpaperStorage) throws {
        let url = try root(for: item, in: storage)
        let parent = try LocalDirectory.open(storage.packagesURL)
        guard let entry = try parent.info(url.lastPathComponent) else { return }
        try parent.removeCopy(url.lastPathComponent, identity: .init(entry), movie: movie, cover: cover, extras: webFiles ?? [])
    }
}

private extension LocalDirectory {
    /// No recursive removal. Unexpected files, links or mount points require manual review.
    func removeCopy(_ name: String, identity: Identity, movie: String, cover: String, extras: [String] = []) throws {
        let directory = try child(name)
        let attributes = try directory.info()
        guard Identity(attributes) == identity, attributes.st_dev == (try info()).st_dev else {
            throw PackageTransferError.changed
        }
        let allowed = Set([movie, cover, "manifest.json"] + extras)
        let names = try directory.names(limit: allowed.count)
        for leaf in names {
            guard allowed.contains(leaf),
                  let entry = try directory.info(leaf), entry.isSingleFile,
                  entry.st_dev == attributes.st_dev else { throw PackageTransferError.changed }
        }
        for leaf in names { try directory.unlinkFile(leaf) }
        guard let current = try info(name), Identity(current) == identity else { throw PackageTransferError.changed }
        try removeEmptyDirectory(name)
    }
}

/// Detect replacement or modification across the asynchronous media check and
/// the handoff to the main actor. These observations are not an authenticity proof.
fileprivate struct PackageFileStamp: Equatable, Sendable {
    let identity: LocalDirectory.Identity
    let size: Int64
    let seconds: Int
    let nanoseconds: Int

    init(_ value: stat) {
        identity = .init(value)
        size = value.st_size
        seconds = Int(value.st_ctimespec.tv_sec)
        nanoseconds = Int(value.st_ctimespec.tv_nsec)
    }
}

struct StagedWallpaperPackage: Sendable {
    let url: URL
    let identity: LocalDirectory.Identity
    let manifest: WallpaperPackage
    fileprivate var validatedFiles: [PackageFileStamp] = []

    fileprivate func stamps() throws -> [PackageFileStamp] {
        let directory = try LocalDirectory.open(url)
        let names = [manifest.entrypoint, manifest.preview, "manifest.json"] + (manifest.web.map { Array($0.assets.values) } ?? [])
        guard LocalDirectory.Identity(try directory.info()) == identity,
              try directory.names(limit: names.count) == names.sorted()
        else { throw PackageTransferError.changed }
        return try names.sorted().map { name in
            guard let entry = try directory.info(name), entry.isSingleFile,
                  entry.st_dev == identity.device else { throw PackageTransferError.changed }
            return PackageFileStamp(entry)
        }
    }

    func discard() throws {
        do {
            try LocalDirectory.open(url.deletingLastPathComponent()).removeCopy(
                url.lastPathComponent, identity: identity, movie: manifest.entrypoint, cover: manifest.preview, extras: manifest.web.map { Array($0.assets.values) } ?? []
            )
        } catch { throw PackageTransferError.cleanup }
    }

    func publish(as name: String) throws -> Self {
        try Task.checkCancellation()
        guard !validatedFiles.isEmpty, try stamps() == validatedFiles else { throw PackageTransferError.changed }
        let base = url.deletingLastPathComponent()
        let parent = try LocalDirectory.open(base)
        guard let item = try parent.info(url.lastPathComponent), item.isFolder,
              LocalDirectory.Identity(item) == identity else { throw PackageTransferError.changed }
        try Task.checkCancellation()
        try parent.publish(url.lastPathComponent, as: name)
        return Self(url: base.appendingPathComponent(name, isDirectory: true),
                    identity: identity, manifest: manifest)
    }
}

struct WallpaperPackageTransfer: Sendable {
    let storage: WallpaperStorage
    let appVersion: String

    private func load(_ url: URL) throws -> WallpaperPackage {
        do { return try WallpaperPackage.load(at: url, appVersion: appVersion) }
        catch is PackageValidationError { throw PackageTransferError.invalidPackage }
    }

    func inspect(_ url: URL) async throws -> WallpaperPackage {
        try Task.checkCancellation()
        return try load(url)
    }

    func stageImport(_ source: URL, expected: WallpaperPackage) async throws -> StagedWallpaperPackage {
        try Task.checkCancellation()
        guard ["video", "image", "web"].contains(expected.type) else { throw PackageTransferError.invalidPackage }
        guard try load(source) == expected else { throw PackageTransferError.changed }
        return try await stage(source: source, manifest: expected, parent: storage.packagesURL, raw: false)
    }

    func export(_ item: Wallpaper, to folder: URL, videoOptions: VideoPackageOptions? = nil) async throws -> URL {
        if videoOptions != nil, item.type != .video || item.package != nil { throw PackageTransferError.invalidPackage }
        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        try Task.checkCancellation()
        _ = try LocalDirectory.open(folder)
        let destination = folder.resolvingSymlinksInPath().standardizedFileURL
        let managed = storage.rootURL.resolvingSymlinksInPath().standardizedFileURL
        guard !destination.pathComponents.map({ $0.lowercased() }).starts(
            with: managed.pathComponents.map { $0.lowercased() }
        ), !destination.pathComponents.contains(where: { $0.lowercased().hasSuffix(".wallpaperstudio") })
        else { throw PackageTransferError.invalidDestination }

        if item.type == .aurora { return try exportScene(item, to: folder) }

        let original: WallpaperPackage
        let source: URL
        if let receipt = item.package {
            source = try receipt.root(for: item, in: storage)
            original = try load(source)
            guard original.id == receipt.contentID, original.revision == receipt.revision,
                  original.entrypoint == receipt.movie, original.preview == receipt.cover else {
                throw PackageTransferError.changed
            }
        } else {
            let file = try storage.assetURL(for: item)
            source = file.deletingLastPathComponent()
            var identity = Data(item.id.uuidString.utf8)
            if let videoOptions {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.sortedKeys]
                identity.append(try encoder.encode(videoOptions))
            }
            let digest = SHA256.hash(data: identity)
            let key = digest.prefix(16).map { String(format: "%02x", $0) }.joined()
            original = WallpaperPackage(
                schemaVersion: item.type == .image ? 2 : 1, id: "local.wallpaperstudio.w\(key)",
                revision: 1, title: videoOptions?.title ?? Self.exportTitle(item.title),
                author: videoOptions?.author ?? "Unknown", type: item.type.rawValue,
                entrypoint: file.lastPathComponent, preview: "preview.jpg",
                tags: videoOptions?.tags, minimumAppVersion: "0.1.0"
            )
        }
        let name = "\(original.id).wallpaperstudio"
        guard try LocalDirectory.open(folder).info(name) == nil else { throw PackageTransferError.destinationExists }
        let copy = try await stage(source: source, manifest: original, parent: folder, raw: item.package == nil,
                                   coverFraction: videoOptions?.coverFraction)
        do { return try copy.publish(as: name).url }
        catch {
            try copy.discard()
            throw error
        }
    }

    private func exportScene(_ item: Wallpaper, to folder: URL) throws -> URL {
        let manifest: WallpaperPackage
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let original = item.scenePackage, item.auroraOverride == nil, item.localEdits.isEmpty {
            manifest = original
        } else {
            // Each distinct local edition has its own identity and never impersonates a publisher update.
            let credit = item.scenePackage?.id == item.authoredSceneID ? item.author ?? "Local creator" : "Local variant"
            var local = WallpaperPackage(schemaVersion: item.auroraSettings.packageSchema, id: "", revision: 1,
                title: Self.exportTitle(item.title), author: credit, type: "aurora",
                entrypoint: "", preview: "", tags: item.tags, minimumAppVersion: appVersion,
                aurora: item.auroraSettings)
            var identity = Data(item.id.uuidString.utf8)
            identity.append(try encoder.encode(local))
            let key = SHA256.hash(data: identity).prefix(16).map { String(format: "%02x", $0) }.joined()
            local.id = "local.wallpaperstudio.s" + key
            manifest = local
        }
        let bytes = try encoder.encode(manifest)
        _ = try WallpaperPackage.validate(bytes, appVersion: appVersion)
        let parent = try LocalDirectory.open(folder)
        let name = ".ws-stage-" + UUID().uuidString + ".wallpaperstudio"
        let destination = manifest.id + ".wallpaperstudio"
        try parent.makeDirectory(name)
        let stage = try parent.child(name)
        let identity = LocalDirectory.Identity(try stage.info())
        do {
            try stage.write(bytes, to: "manifest.json")
            guard try load(folder.appendingPathComponent(name)) == manifest,
                  let entry = try parent.info(name), LocalDirectory.Identity(entry) == identity else {
                throw PackageTransferError.changed
            }
            try Task.checkCancellation()
            try parent.publish(name, as: destination)
        } catch {
            try parent.removeCopy(name, identity: identity, movie: "manifest.json", cover: "manifest.json")
            throw error
        }
        return folder.appendingPathComponent(destination)
    }

    private static func exportTitle(_ text: String) -> String {
        var result = ""
        for character in text.trimmingCharacters(in: .whitespacesAndNewlines) {
            let value = String(character)
            if result.utf8.count + value.utf8.count > 160 { break }
            if value.rangeOfCharacter(from: .controlCharacters) == nil { result += value }
        }
        return result.isEmpty ? "Wallpaper" : result
    }

    /// Copy approved assets only. The private snapshot is the input to both validators.
    private func stage(source: URL, manifest: WallpaperPackage, parent: URL,
                       raw: Bool, coverFraction: Double? = nil) async throws -> StagedWallpaperPackage {
        try Task.checkCancellation()
        let input = try LocalDirectory.open(source)
        let target = try LocalDirectory.open(parent)
        var normalized = manifest
        let ext = (manifest.entrypoint as NSString).pathExtension.lowercased()
        if let web = manifest.web {
            normalized.web = web.flattened()
        } else if manifest.type == "image" {
            guard ["png", "jpg", "jpeg", "heic", "heif"].contains(ext) else { throw PackageTransferError.invalidPackage }
            normalized.entrypoint = "image." + ext
        } else {
            normalized.entrypoint = "movie." + (["mp4", "mov", "m4v"].contains(ext) ? ext : "mp4")
        }
        normalized.preview = "preview." + (manifest.preview as NSString).pathExtension.lowercased()
        let name = ".ws-stage-\(UUID().uuidString).wallpaperstudio"
        let url = parent.appendingPathComponent(name, isDirectory: true)
        try target.makeDirectory(name)
        guard let entry = try target.info(name), entry.isFolder else { throw PackageTransferError.cleanup }
        var copy = StagedWallpaperPackage(url: url, identity: .init(entry), manifest: normalized)
        do {
            let output = try target.child(name)
            guard LocalDirectory.Identity(try output.info()) == copy.identity,
                  entry.st_dev == (try target.info()).st_dev else { throw PackageTransferError.changed }
            try output.write(JSONEncoder().encode(normalized), to: "manifest.json")
            if let web = manifest.web, let flat = normalized.web {
                var remaining = Int64(WebContent.totalBytes)
                for (key, original) in web.assets.sorted(by: { $0.key < $1.key }) {
                    guard let name = flat.assets[key] else { throw PackageTransferError.invalidPackage }
                    try input.copyFile(original, into: output, as: name,
                                       limit: min(remaining, Int64(WebContent.assetBytes)))
                    guard let info = try output.info(name) else { throw PackageTransferError.changed }
                    remaining -= info.st_size
                }
            }
            try input.copyFile(manifest.entrypoint, into: output, as: normalized.entrypoint,
                               limit: manifest.type == "web" ? 512 * 1024 : manifest.type == "image" ? Int64(StillImageDecoder.byteLimit) : WallpaperPackage.totalLimit)
            let asset = url.appendingPathComponent(normalized.entrypoint)
            if raw {
                let jpeg: Data
                if manifest.type == "image" {
                    let image = try await StillImageDecoder.shared.decode(asset, maxSide: 1280)
                    jpeg = try VideoThumbnailGenerator.encodeJPEG(image)
                } else {
                    jpeg = try await VideoThumbnailGenerator().jpeg(from: asset, fraction: coverFraction)
                }
                try output.write(jpeg, to: normalized.preview)
            } else {
                try input.copyFile(manifest.preview, into: output, as: normalized.preview, limit: 8 * 1024 * 1024)
            }
            try Task.checkCancellation()
            let observed = try copy.stamps()
            guard try WallpaperPackage.load(at: url, appVersion: appVersion) == normalized else {
                throw PackageTransferError.changed
            }
            if manifest.type == "video" { try await VideoImportValidator().validate(asset) }
            try Task.checkCancellation()
            guard try copy.stamps() == observed else { throw PackageTransferError.changed }
            copy.validatedFiles = observed
            return copy
        } catch {
            try copy.discard()
            try Task.checkCancellation()
            if raw && manifest.type == "video" && (error is PackageValidationError || error is VideoThumbnailError) {
                throw PackageTransferError.unsupportedMovie
            }
            if error is PackageValidationError {
                throw PackageTransferError.invalidPackage
            }
            throw error
        }
    }
}

extension WallpaperPackageTransfer {
    func metadata(for item: Wallpaper) async throws -> WallpaperPackage {
        guard let receipt = item.package else { throw PackageTransferError.invalidPackage }
        let folder = try LocalDirectory.open(receipt.root(for: item, in: storage))
        let bytes = try folder.read("manifest.json", limit: WallpaperPackage.manifestLimit)
        let manifest = try WallpaperPackage.validate(bytes, appVersion: appVersion)
        guard manifest.id == receipt.contentID, manifest.revision == receipt.revision,
              manifest.entrypoint == receipt.movie, manifest.preview == receipt.cover else {
            throw PackageTransferError.changed
        }
        return manifest
    }
}
