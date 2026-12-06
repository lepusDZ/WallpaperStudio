import AVFoundation
import Foundation
import ImageIO

actor MediaInspector {
    static let shared = MediaInspector()

    func facts(for item: Wallpaper, storage: WallpaperStorage) async throws -> MediaFacts {
        let url = try storage.assetURL(for: item)
        let parent = try LocalDirectory.open(url.deletingLastPathComponent())
        guard let entry = try parent.info(url.lastPathComponent), entry.isSingleFile else {
            throw WallpaperStorageError.sourceMissing
        }
        if item.type == .image {
            let data = try parent.read(url.lastPathComponent, limit: StillImageDecoder.byteLimit)
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  width > 0, height > 0 else { throw StillImageError.unsupported }
            let rotated = (5...8).contains(properties[kCGImagePropertyOrientation] as? Int ?? 1)
            return .init(width: rotated ? height : width, height: rotated ? width : height, bytes: entry.st_size)
        }
        guard item.type == .video,
              let track = try await AVURLAsset.wallpaperMovie(url).loadTracks(withMediaType: .video).first else {
            throw VideoImportError.noVideoTrack
        }
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let rect = CGRect(origin: .zero, size: size).applying(transform)
        guard let width = Int(exactly: rect.width.rounded()), let height = Int(exactly: rect.height.rounded()),
              width > 0, height > 0 else { throw VideoImportError.unsupportedVideo }
        return .init(width: width, height: height, bytes: entry.st_size)
    }
}

extension MediaInspector {
    struct StorageReport: Sendable {
        let bytes: Int64
        let duplicateGroups: [[Wallpaper]]
        let unreadable: Int
    }

    func inspect(_ items: [Wallpaper], storage: WallpaperStorage) throws -> StorageReport {
        let root = try LocalDirectory.open(storage.rootURL)
        let device = try root.info().st_dev
        var budget = 100_000
        func size(_ directory: LocalDirectory, depth: Int) throws -> Int64 {
            guard depth <= 40 else { throw WallpaperStorageError.invalidManagedPath }
            var total: Int64 = 0
            for name in try directory.names(limit: budget) {
                try Task.checkCancellation()
                guard budget > 0 else { throw WallpaperStorageError.invalidManagedPath }
                budget -= 1
                guard let entry = try directory.info(name), entry.st_dev == device else { continue }
                if entry.isFolder { total += try size(directory.child(name), depth: depth + 1) }
                else if entry.isSingleFile { total += entry.st_size }
            }
            return total
        }
        let bytes = try size(root, depth: 0)
        var bySize: [Int64: [(Wallpaper, URL)]] = [:]
        var unreadable = 0
        for item in items where item.type == .image || item.type == .video {
            try Task.checkCancellation()
            do {
                let url = try storage.assetURL(for: item)
                let parent = try LocalDirectory.open(url.deletingLastPathComponent())
                guard let entry = try parent.info(url.lastPathComponent), entry.isSingleFile else {
                    throw WallpaperStorageError.sourceMissing
                }
                bySize[entry.st_size, default: []].append((item, url))
            } catch { unreadable += 1 }
        }
        var groups: [Data: [Wallpaper]] = [:]
        for candidates in bySize.values where candidates.count > 1 {
            for (item, url) in candidates {
                try Task.checkCancellation()
                do {
                    let parent = try LocalDirectory.open(url.deletingLastPathComponent())
                    let hash = try parent.digest(url.lastPathComponent)
                    groups[Data(hash), default: []].append(item)
                } catch is CancellationError { throw CancellationError() }
                catch { unreadable += 1 }
            }
        }
        return StorageReport(bytes: bytes, duplicateGroups: groups.values.filter { $0.count > 1 }
            .sorted { $0[0].id.uuidString < $1[0].id.uuidString }, unreadable: unreadable)
    }
}
