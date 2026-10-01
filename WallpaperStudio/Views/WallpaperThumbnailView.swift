import AppKit
import SwiftUI

struct WallpaperThumbnailView: View {

    let thumbnailURL: URL

    var body: some View {
        ZStack {
            if let image = NSImage(
                contentsOf: thumbnailURL
            ) {
                Image(
                    nsImage: image
                )
                .resizable()
                .scaledToFill()
            } else {
                placeholder
            }
        }
        .aspectRatio(
            16 / 9,
            contentMode: .fit
        )
        .clipped()
        .background(
            Color(
                nsColor: .underPageBackgroundColor
            )
        )
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color.secondary.opacity(0.16),
                    Color.secondary.opacity(0.05)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Image(
                systemName: "film.stack"
            )
            .font(
                .system(
                    size: 34,
                    weight: .medium
                )
            )
            .foregroundStyle(.secondary)
        }
    }
}
