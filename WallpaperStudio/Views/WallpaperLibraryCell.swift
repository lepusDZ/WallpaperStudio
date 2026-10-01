import AppKit
import SwiftUI

struct WallpaperLibraryCell: View {

    let wallpaper: Wallpaper
    let assignedDisplayNames: [String]
    let displays: [DisplayDescriptor]

    let onApply: (DisplayID) -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(
            alignment: .leading,
            spacing: 12
        ) {
            thumbnailPlaceholder

            VStack(
                alignment: .leading,
                spacing: 4
            ) {
                Text(wallpaper.title)
                    .font(.headline)
                    .lineLimit(1)

                Text(wallpaper.type.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                assignmentLabel
            }

            HStack {
                Menu {
                    if displays.isEmpty {
                        Text("No displays connected")
                    } else {
                        ForEach(displays) { display in
                            Button(display.name) {
                                onApply(
                                    display.id
                                )
                            }
                        }
                    }
                } label: {
                    Label(
                        "Apply to Display",
                        systemImage: "display"
                    )
                }
                .disabled(displays.isEmpty)

                Spacer()

                Button(
                    role: .destructive,
                    action: onRemove
                ) {
                    Image(
                        systemName: "trash"
                    )
                }
                .help("Remove from Library")
            }
        }
        .padding(12)
        .background {
            RoundedRectangle(
                cornerRadius: 12
            )
            .fill(
                Color(
                    nsColor:
                        .controlBackgroundColor
                )
            )
        }
        .overlay {
            RoundedRectangle(
                cornerRadius: 12
            )
            .stroke(
                Color(
                    nsColor: .separatorColor
                ),
                lineWidth: 1
            )
        }
    }

    private var thumbnailPlaceholder:
        some View {

        ZStack {
            RoundedRectangle(
                cornerRadius: 8
            )
            .fill(.quaternary)

            Image(
                systemName: "film"
            )
            .font(
                .system(size: 34)
            )
            .foregroundStyle(.secondary)
        }
        .aspectRatio(
            16 / 9,
            contentMode: .fit
        )
    }

    @ViewBuilder
    private var assignmentLabel:
        some View {

        if assignedDisplayNames.isEmpty {
            Text("Not assigned")
                .font(.caption)
                .foregroundStyle(.tertiary)
        } else {
            Label(
                assignedDisplayNames.joined(
                    separator: ", "
                ),
                systemImage: "display"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }
}
