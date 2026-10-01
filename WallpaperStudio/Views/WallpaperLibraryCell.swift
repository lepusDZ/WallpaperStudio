import AppKit
import SwiftUI

struct WallpaperLibraryCell: View {

    let wallpaper: Wallpaper
    let thumbnailURL: URL
    let assignedDisplayNames: [String]
    let isSelected: Bool
    let onSelect: () -> Void

    @State
    private var isHovering = false

    var body: some View {
        Button(
            action: onSelect
        ) {
            VStack(
                alignment: .leading,
                spacing: 0
            ) {
                thumbnail

                details
            }
            .background(
                Color(
                    nsColor:
                        .controlBackgroundColor
                )
            )
            .clipShape(
                RoundedRectangle(
                    cornerRadius:
                        WallpaperStudioTheme
                            .cardCornerRadius,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius:
                        WallpaperStudioTheme
                            .cardCornerRadius,
                    style: .continuous
                )
                .stroke(
                    isSelected
                    ? Color.accentColor
                    : Color(
                        nsColor:
                            .separatorColor
                    ).opacity(
                        isHovering
                        ? 0.9
                        : 0.55
                    ),
                    lineWidth:
                        isSelected
                        ? 2
                        : 1
                )
            }
            .shadow(
                color: .black.opacity(
                    isHovering ? 0.10 : 0.04
                ),
                radius: isHovering ? 10 : 4,
                y: isHovering ? 5 : 2
            )
        }
        .buttonStyle(.plain)
        .onHover {
            hovering in

            withAnimation(
                .easeOut(duration: 0.12)
            ) {
                isHovering = hovering
            }
        }
        .accessibilityLabel(
            wallpaper.title
        )
        .accessibilityHint(
            "Select wallpaper"
        )
    }

    private var thumbnail: some View {
        ZStack(alignment: .bottomLeading) {
            WallpaperThumbnailView(
                thumbnailURL:
                    thumbnailURL
            )

            LinearGradient(
                colors: [
                    .clear,
                    .black.opacity(0.28)
                ],
                startPoint: .center,
                endPoint: .bottom
            )

            Label(
                "Video",
                systemImage: "play.fill"
            )
            .font(
                .caption2.weight(
                    .semibold
                )
            )
            .foregroundStyle(.white)
            .padding(
                .horizontal,
                8
            )
            .padding(
                .vertical,
                5
            )
            .background(
                .black.opacity(0.30),
                in: Capsule()
            )
            .padding(10)
        }
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius:
                    WallpaperStudioTheme
                        .cardCornerRadius,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius:
                    WallpaperStudioTheme
                        .cardCornerRadius,
                style: .continuous
            )
        )
    }

    private var details: some View {
        VStack(
            alignment: .leading,
            spacing: 7
        ) {
            Text(wallpaper.title)
                .font(
                    .headline.weight(
                        .semibold
                    )
                )
                .lineLimit(1)

            HStack(spacing: 6) {
                Text(
                    wallpaper
                        .originalFileExtension
                        .uppercased()
                )

                if !assignedDisplayNames.isEmpty {
                    Text("•")

                    Label(
                        assignmentText,
                        systemImage: "display"
                    )
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(12)
    }

    private var assignmentText: String {
        if assignedDisplayNames.count == 1 {
            return assignedDisplayNames[0]
        }

        return "\(assignedDisplayNames.count) displays"
    }
}
