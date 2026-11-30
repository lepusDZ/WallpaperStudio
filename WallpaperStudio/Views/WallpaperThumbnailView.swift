import ImageIO
import SwiftUI

private actor ThumbnailCache {
    static let shared = ThumbnailCache()
    private let images = NSCache<NSURL, CGImage>()

    init() { images.totalCostLimit = 48 * 1024 * 1024 }

    func image(at url: URL) -> CGImage? {
        if let image = images.object(forKey: url as NSURL) { return image }
        guard !Task.isCancelled,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [
                  kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        images.setObject(image, forKey: url as NSURL, cost: image.height * image.bytesPerRow)
        return image
    }
}

extension EnvironmentValues {
    @Entry var thumbnailRevision = 0
}

struct WallpaperThumbnailView: View {
    let thumbnailURL: URL
    @Environment(\.thumbnailRevision) private var revision
    @State private var loaded: (url: URL, image: CGImage)?

    var body: some View {
        Color(nsColor: .controlBackgroundColor)
            .aspectRatio(16.0 / 9, contentMode: .fit)
            .overlay {
                if let loaded, loaded.url == thumbnailURL {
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
        let image = await ThumbnailCache.shared.image(at: url)
        guard !Task.isCancelled, let image else { return }
        loaded = (url, image)
    }
}
