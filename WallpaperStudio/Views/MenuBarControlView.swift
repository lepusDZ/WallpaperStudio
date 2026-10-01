import AppKit
import SwiftUI

struct MenuBarControlView: View {

    @ObservedObject
    var engine: WallpaperEngine

    @ObservedObject
    var library: WallpaperLibrary

    let onApply: (UUID, DisplayID) -> Void
    let onClearWallpaper: (DisplayID) -> Void
    let thumbnailURL: (UUID) -> URL

    @Environment(\.openWindow)
    private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            if engine.displays.isEmpty {
                noDisplays
            } else {
                displayList
            }

            Divider()

            footer
        }
        .frame(width: 370)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(width: 30, height: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text("Wallpaper Studio")
                    .font(.headline)

                Text(displaySummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(action: showStudio) {
                Image(systemName: "arrow.up.forward.app")
            }
            .buttonStyle(.borderless)
            .help("Open Wallpaper Studio")
        }
        .padding(14)
    }

    private var displayList: some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(engine.displays) { display in
                    displayCard(display)
                }
            }
            .padding(12)
        }
        .frame(maxHeight: 480)
    }

    private func displayCard(
        _ display: DisplayDescriptor
    ) -> some View {
        let wallpaper =
            engine.wallpaperAssignments[
                display.id
            ]

        return VStack(
            alignment: .leading,
            spacing: 12
        ) {
            HStack(spacing: 10) {
                Image(
                    systemName:
                        display.isBuiltIn
                        ? "laptopcomputer"
                        : "display"
                )
                .font(.title3)
                .foregroundStyle(.secondary)
                .frame(width: 28)

                VStack(
                    alignment: .leading,
                    spacing: 2
                ) {
                    Text(display.name)
                        .fontWeight(.semibold)
                        .lineLimit(1)

                    Text(displayDetails(display))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if let wallpaper {
                    WallpaperThumbnailView(
                        thumbnailURL:
                            thumbnailURL(
                                wallpaper.id
                            )
                    )
                    .frame(width: 78)
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: 7,
                            style: .continuous
                        )
                    )
                }
            }

            wallpaperMenu(
                for: display,
                currentWallpaper: wallpaper
            )
        }
        .padding(12)
        .background(
            Color(
                nsColor:
                    .controlBackgroundColor
            ),
            in: RoundedRectangle(
                cornerRadius: 12,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: 12,
                style: .continuous
            )
            .stroke(
                Color(
                    nsColor: .separatorColor
                ).opacity(0.55),
                lineWidth: 1
            )
        }
    }

    private func wallpaperMenu(
        for display: DisplayDescriptor,
        currentWallpaper: Wallpaper?
    ) -> some View {
        Menu {
            Button {
                onClearWallpaper(
                    display.id
                )
            } label: {
                if currentWallpaper == nil {
                    Label(
                        "No Wallpaper",
                        systemImage: "checkmark"
                    )
                } else {
                    Text("No Wallpaper")
                }
            }

            if !sortedWallpapers.isEmpty {
                Divider()
            }

            ForEach(sortedWallpapers) { wallpaper in
                Button {
                    onApply(
                        wallpaper.id,
                        display.id
                    )
                } label: {
                    if wallpaper.id
                        == currentWallpaper?.id {
                        Label(
                            wallpaper.title,
                            systemImage: "checkmark"
                        )
                    } else {
                        Text(wallpaper.title)
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                VStack(
                    alignment: .leading,
                    spacing: 2
                ) {
                    Text("Wallpaper")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Text(
                        currentWallpaper?.title
                        ?? "No Wallpaper"
                    )
                    .fontWeight(.medium)
                    .lineLimit(1)
                }

                Spacer()

                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
    }

    private var noDisplays: some View {
        ContentUnavailableView {
            Label(
                "No Displays",
                systemImage: "display.slash"
            )
        } description: {
            Text(
                "Wallpaper Studio will show connected displays here."
            )
        }
        .frame(height: 190)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(librarySummary)
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Button(
                "Open Studio",
                action: showStudio
            )
            .keyboardShortcut(
                .defaultAction
            )
        }
        .padding(12)
    }

    private var sortedWallpapers: [Wallpaper] {
        library.wallpapers.sorted {
            $0.createdAt > $1.createdAt
        }
    }

    private var displaySummary: String {
        let count = engine.displays.count

        return count == 1
        ? "1 connected display"
        : "\(count) connected displays"
    }

    private var librarySummary: String {
        let count = library.wallpapers.count

        return count == 1
        ? "1 wallpaper"
        : "\(count) wallpapers"
    }

    private func displayDetails(
        _ display: DisplayDescriptor
    ) -> String {
        "\(display.pixelWidth) × \(display.pixelHeight)"
    }

    private func showStudio() {
        openWindow(
            id: "main-control"
        )

        NSApp.activate(
            ignoringOtherApps: true
        )
    }
}
