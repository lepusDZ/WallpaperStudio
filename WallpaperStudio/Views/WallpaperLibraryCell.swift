import AppKit
import SwiftUI

struct WallpaperLibraryCell: View {

    let wallpaper: Wallpaper
    let thumbnailURL: URL
    let isApplied: Bool
    let errorMessage: String?
    let canApply: Bool
    let onApply: () -> Void
    let onScalingModeChange: (WallpaperScalingMode) -> Void
    let onRequestRemove: () -> Void

    @State
    private var isHovering = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onApply) {
                card
            }
            .buttonStyle(.plain)
            .disabled(!canApply)

            optionsMenu
                .padding(10)
        }
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovering = hovering
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            thumbnail
            details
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
                isApplied
                    ? WallpaperStudioTheme.brandPrimary
                    : Color(
                        nsColor: .separatorColor
                    ).opacity(isHovering ? 0.85 : 0.45),
                lineWidth: isApplied ? 2.5 : 1
            )
        }
        .shadow(
            color: .black.opacity(isHovering ? 0.11 : 0.04),
            radius: isHovering ? 14 : 5,
            y: isHovering ? 6 : 2
        )
        .scaleEffect(isHovering ? 1.01 : 1)
        .animation(
            .easeOut(duration: 0.14),
            value: isHovering
        )
    }

    private var thumbnail: some View {
        ZStack(alignment: .bottomLeading) {
            WallpaperThumbnailView(
                thumbnailURL: thumbnailURL
            )

            LinearGradient(
                colors: [
                    .clear,
                    .black.opacity(0.32)
                ],
                startPoint: .center,
                endPoint: .bottom
            )

            if isApplied && errorMessage == nil {
                Label(
                    "Applied",
                    systemImage: "checkmark"
                )
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    WallpaperStudioTheme.brandPrimary.opacity(0.92),
                    in: Capsule()
                )
                .padding(10)
            }
        }
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius:
                    WallpaperStudioTheme.cardCornerRadius,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius:
                    WallpaperStudioTheme.cardCornerRadius,
                style: .continuous
            )
        )
    }

    private var details: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(wallpaper.title)
                    .font(.headline.weight(.semibold))
                    .lineLimit(1)

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(
                    wallpaper.originalFileExtension.uppercased()
                    + " Video"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Image(systemName: "play.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(
                    WallpaperStudioTheme.brandPrimary
                )
        }
        .padding(12)
    }

    private var optionsMenu: some View {
        Menu {
            Section("Scaling") {
                ForEach(
                    WallpaperScalingMode.allCases,
                    id: \.self
                ) { mode in
                    Button {
                        onScalingModeChange(mode)
                    } label: {
                        if wallpaper.scalingMode == mode {
                            Label(
                                mode.displayName,
                                systemImage: "checkmark"
                            )
                        } else {
                            Text(mode.displayName)
                        }
                    }
                }
            }

            Divider()

            Button(
                "Remove from Library",
                role: .destructive,
                action: onRequestRemove
            )
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 28, height: 28)
                .background(.ultraThinMaterial, in: Circle())
        }
        .menuStyle(.borderlessButton)
        .help("Wallpaper Options")
    }
}
