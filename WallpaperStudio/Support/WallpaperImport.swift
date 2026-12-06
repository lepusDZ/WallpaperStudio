import Foundation
import OSLog
import UniformTypeIdentifiers

struct ImportReport: Identifiable {
    enum Outcome: Equatable {
        case imported
        case updatedWithWarning(String)
        case skipped(String)
        case failed(String)
        case cancelled

        var message: String {
            switch self {
            case .imported: return "Imported"
            case .cancelled: return "Cancelled"
            case .updatedWithWarning(let reason), .skipped(let reason), .failed(let reason): return reason
            }
        }

        var succeeded: Bool {
            switch self {
            case .imported, .updatedWithWarning: return true
            default: return false
            }
        }
    }

    struct Row: Identifiable {
        let id: Int
        let name: String
        let outcome: Outcome
    }

    let id = UUID()
    let rows: [Row]
    var completed: Int { rows.filter { $0.outcome.succeeded }.count }
    var needsSummary: Bool { rows.count > 1 || rows.first?.outcome != .imported }
}

enum WallpaperImportError: LocalizedError {
    case unsupported, tooMany, unavailable

    var errorDescription: String? {
        switch self {
        case .unsupported: return "Choose a local image, movie or .wallpaperstudio folder. Links and aliases aren't supported."
        case .tooMany: return "Select up to \(WallpaperImport.limit) items at a time."
        case .unavailable: return "This wallpaper is no longer available."
        }
    }
}

/// One file at a time keeps the number of open files and AVFoundation jobs bounded.
enum WallpaperImport {
    static let limit = 32

    enum Kind: Sendable, Equatable { case movie, image, package }

    static func kind(of url: URL) async throws -> Kind {
        guard url.isFileURL, (url.host ?? "").isEmpty, url.query == nil, url.fragment == nil,
              !url.path.contains("\0"), !url.pathComponents.contains(".."),
              !url.lastPathComponent.hasPrefix(".") else { throw WallpaperImportError.unsupported }
        let parent = try LocalDirectory.open(url.deletingLastPathComponent())
        guard let entry = try parent.info(url.lastPathComponent) else { throw WallpaperStorageError.sourceMissing }
        if entry.isFolder && url.pathExtension == "wallpaperstudio" { return .package }
        guard entry.isSingleFile, entry.st_size > 0,
              let type = UTType(filenameExtension: url.pathExtension),
              try url.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile != true
        else { throw WallpaperImportError.unsupported }
        let imageTypes: [UTType] = [.jpeg, .png, .heic, .heif]
        if imageTypes.contains(type) {
            guard entry.st_size <= Int64(StillImageDecoder.byteLimit) else { throw StillImageError.unsupported }
            return .image
        }
        guard type.conforms(to: .movie) else { throw WallpaperImportError.unsupported }
        return .movie
    }

    @MainActor
    static func run(_ urls: [URL], progress: @MainActor (String) -> Void,
                    importOne: @MainActor (URL, Kind) async throws -> Void) async throws -> ImportReport {
        guard urls.count <= limit else { throw WallpaperImportError.tooMany }
        var seen = Set<String>()
        var rows: [ImportReport.Row] = []
        for (index, url) in urls.enumerated() {
            let name = url.isFileURL ? url.lastPathComponent : "Unsupported link"
            func record(_ result: ImportReport.Outcome) {
                rows.append(.init(id: index, name: name, outcome: result))
            }
            guard !Task.isCancelled else { record(.cancelled); continue }
            guard url.isFileURL, (url.host ?? "").isEmpty else {
                record(.failed(WallpaperImportError.unsupported.localizedDescription))
                continue
            }
            guard seen.insert(url.path).inserted else {
                record(.skipped("Already selected"))
                continue
            }
            progress("Importing \(index + 1) of \(urls.count)")
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let kind = try await Self.kind(of: url)
                try Task.checkCancellation()
                try await importOne(url, kind)
                record(.imported)
            } catch is CancellationError {
                record(Task.isCancelled ? .cancelled : .skipped("Update declined"))
            } catch PackageTransferError.previousCopyRetained {
                record(.updatedWithWarning(PackageTransferError.previousCopyRetained.localizedDescription))
            } catch {
                record(.failed(error.localizedDescription))
            }
        }
        return ImportReport(rows: rows)
    }
}

extension WallpaperLibrary {
    @discardableResult
    func importMovie(from url: URL, in storage: WallpaperStorage, duplicating original: Wallpaper? = nil) async throws -> Wallpaper {
        let id = UUID()
        let asset = try await storage.importMedia(from: url, wallpaperID: id)
        let now = Date()
        var item = Wallpaper(
            id: id, title: url.deletingPathExtension().lastPathComponent,
            assetRelativePath: asset.relativePath, originalFilename: original?.originalFilename ?? asset.originalFilename,
            originalFileExtension: asset.originalFileExtension, scalingMode: original?.scalingMode ?? .fill,
            createdAt: now, updatedAt: now
        )
        do {
            try Task.checkCancellation()
            let managed = try storage.assetURL(for: item)
            try await VideoImportValidator().validate(managed)
            try Task.checkCancellation()
            let thumbnail = try storage.writableThumbnailURL(for: id)
            // A missing thumbnail is recoverable. Startup retries generation.
            do { try await VideoThumbnailGenerator().generate(from: managed, to: thumbnail) }
            catch { Logger.storage.warning("Thumbnail generation failed: \(error.localizedDescription)") }
            try Task.checkCancellation()
            if let original {
                guard let current = wallpaper(withID: original.id), current.type == .video, current.package == nil,
                      current.hasSameMedia(as: original) else { throw WallpaperImportError.unavailable }
                item.videoOverride = current.videoOverride
                item.title = duplicateTitle(for: current.title)
                item.scalingMode = current.scalingMode
            }
        } catch {
            let failure = error
            do { try removeFiles(for: item, in: storage) }
            catch { throw PackageTransferError.cleanup }
            try Task.checkCancellation()
            throw failure
        }
        try finishImport(item, in: storage)
        return item
    }

    @discardableResult
    func importImage(from url: URL, in storage: WallpaperStorage) async throws -> Wallpaper {
        let id = UUID()
        let asset = try await storage.importMedia(from: url, wallpaperID: id, byteLimit: Int64(StillImageDecoder.byteLimit))
        let now = Date()
        let item = Wallpaper(id: id, title: url.deletingPathExtension().lastPathComponent,
            assetRelativePath: asset.relativePath, originalFilename: asset.originalFilename,
            originalFileExtension: asset.originalFileExtension, type: .image, createdAt: now, updatedAt: now)
        do {
            let image = try await StillImageDecoder.shared.decode(storage.assetURL(for: item), maxSide: 1280)
            let bytes = try VideoThumbnailGenerator.encodeJPEG(image)
            try Task.checkCancellation()
            try bytes.write(to: storage.writableThumbnailURL(for: id), options: .atomic)
        } catch {
            try removeFiles(for: item, in: storage)
            throw error
        }
        try finishImport(item, in: storage)
        return item
    }

    private func duplicateTitle(for title: String) -> String {
        let taken = Set(wallpapers.map { $0.title.lowercased() })
        var number = 1
        while true {
            let candidate = title + (number == 1 ? " Copy" : " Copy \(number)")
            if !taken.contains(candidate.lowercased()) { return candidate }
            number += 1
        }
    }
}
