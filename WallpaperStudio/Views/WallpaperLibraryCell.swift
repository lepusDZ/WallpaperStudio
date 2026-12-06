import SwiftUI

struct WallpaperLibraryCell: View {
    let wallpaper: Wallpaper
    let thumbnailURL: URL?
    let selected: Bool
    let applied: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(alignment: .leading, spacing: 7) {
                WallpaperThumbnailView(thumbnailURL: thumbnailURL, settings: wallpaper.auroraSettings)
                    .clipShape(.rect(cornerRadius: 5))
                HStack {
                    Text(wallpaper.title).lineLimit(1)
                    Spacer(minLength: 2)
                    if wallpaper.isFavorite {
                        Image(systemName: "heart.fill").font(.caption)
                            .foregroundStyle(.secondary).accessibilityLabel("Favorite")
                    }
                    if applied {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.tint)
                            .accessibilityLabel("Applied")
                            .help("Applied to a connected display")
                    }
                }
                .padding(.horizontal, 2)
            }
            .padding(5)
            .background(selected ? Color.accentColor.opacity(0.10) : .clear)
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
