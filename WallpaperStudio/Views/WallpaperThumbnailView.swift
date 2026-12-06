import ImageIO
import SwiftUI

actor ThumbnailCache {
    static let shared = ThumbnailCache()
    private let images = NSCache<NSURL, Entry>()

    private final class Entry {
        let revision: Int
        let image: CGImage
        init(_ image: CGImage, revision: Int) {
            self.image = image
            self.revision = revision
        }
    }

    init() { images.totalCostLimit = 48 * 1024 * 1024 }

    private func imageSource(_ url: URL) -> CGImageSource? {
        let folder = url.deletingLastPathComponent()
        guard let bytes = try? LocalDirectory.open(folder).read(url.lastPathComponent, limit: 8 * 1024 * 1024)
        else { return nil }
        return CGImageSourceCreateWithData(bytes as CFData, nil)
    }

    func image(at url: URL, revision: Int) -> CGImage? {
        if let entry = images.object(forKey: url as NSURL), entry.revision == revision { return entry.image }
        guard !Task.isCancelled,
              (try? WallpaperStorage.validateFile(url)) != nil,
              let source = imageSource(url),
              CGImageSourceGetCount(source) == 1,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              (1...8192).contains(width), (1...8192).contains(height),
              width * height <= 16_777_216,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: 1280,
                  kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        guard !Task.isCancelled else { return nil }
        images.setObject(Entry(image, revision: revision), forKey: url as NSURL, cost: image.height * image.bytesPerRow)
        return image
    }
}

extension EnvironmentValues {
    @Entry var thumbnailRevision = 0
}

struct WallpaperThumbnailView: View {
    let thumbnailURL: URL?
    var settings = AuroraSettings.defaults

    var body: some View {
        if let thumbnailURL {
            FileThumbnail(thumbnailURL: thumbnailURL)
        } else {
            // Gallery cells never create a GPU render loop.
            LinearGradient(colors: [
                Color(red: 0.03, green: 0.06, blue: 0.16),
                settings.violet.color.opacity(min(1, settings.intensity)),
                settings.teal.color.opacity(min(1, settings.intensity)),
                Color(red: 0.08, green: 0.04, blue: 0.19)
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
            .aspectRatio(16.0 / 9, contentMode: .fit)
            .accessibilityHidden(true)
        }
    }
}

private struct FileThumbnail: View {
    let thumbnailURL: URL
    @Environment(\.thumbnailRevision) private var revision
    @State private var loaded: (request: Request, image: CGImage)?

    var body: some View {
        Color(nsColor: .controlBackgroundColor)
            .aspectRatio(16.0 / 9, contentMode: .fit)
            .overlay {
                if let loaded, loaded.request == Request(url: thumbnailURL, revision: revision) {
                    Image(decorative: loaded.image, scale: 1)
                        .resizable().scaledToFill()
                } else {
                    Image(systemName: "film").foregroundStyle(.secondary)
                }
            }
            .clipped()
            .accessibilityHidden(true)
            .task(id: Request(url: thumbnailURL, revision: revision)) { await load() }
    }

    private struct Request: Equatable {
        let url: URL
        let revision: Int
    }

    private func load() async {
        let url = thumbnailURL
        let revision = self.revision
        let image = await ThumbnailCache.shared.image(at: url, revision: revision)
        guard !Task.isCancelled else { return }
        loaded = image.map { (Request(url: url, revision: revision), $0) }
    }
}
