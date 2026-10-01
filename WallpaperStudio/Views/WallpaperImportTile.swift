import AppKit
import SwiftUI

struct WallpaperImportTile: View {

    let action: () -> Void

    @State
    private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                ZStack {
                    LinearGradient(
                        colors: [
                            WallpaperStudioTheme.brandPrimary.opacity(0.10),
                            WallpaperStudioTheme.brandSecondary.opacity(0.08)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    VStack(spacing: 10) {
                        Image(systemName: "plus")
                            .font(
                                .system(
                                    size: 28,
                                    weight: .semibold
                                )
                            )
                            .foregroundStyle(.white)
                            .frame(width: 50, height: 50)
                            .background(
                                WallpaperStudioTheme.brandGradient,
                                in: Circle()
                            )

                        Text("Add Wallpaper")
                            .font(.headline)

                        Text("Import an MP4 or MOV")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)

                HStack {
                    Label(
                        "Import Video",
                        systemImage: "square.and.arrow.down"
                    )
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(
                        WallpaperStudioTheme.brandPrimary
                    )

                    Spacer()
                }
                .padding(12)
            }
            .background(
                Color(
                    nsColor: .controlBackgroundColor
                )
            )
            .clipShape(
                RoundedRectangle(
                    cornerRadius:
                        WallpaperStudioTheme.cardCornerRadius,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius:
                        WallpaperStudioTheme.cardCornerRadius,
                    style: .continuous
                )
                .stroke(
                    WallpaperStudioTheme.brandPrimary.opacity(
                        isHovering ? 0.70 : 0.38
                    ),
                    style: StrokeStyle(
                        lineWidth: isHovering ? 2 : 1.5,
                        dash: [7, 5]
                    )
                )
            }
            .shadow(
                color: .black.opacity(isHovering ? 0.09 : 0.03),
                radius: isHovering ? 12 : 4,
                y: isHovering ? 5 : 2
            )
            .scaleEffect(isHovering ? 1.01 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovering = hovering
            }
        }
        .accessibilityLabel("Add Wallpaper")
        .accessibilityHint("Import a local video wallpaper")
    }
}
