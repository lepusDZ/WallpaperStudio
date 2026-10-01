import AppKit
import SwiftUI

struct WallpaperInspector: View {

    let wallpaper: Wallpaper
    let thumbnailURL: URL
    let assignedDisplayNames: [String]
    let selectedDisplay: DisplayDescriptor?

    let onApply: (DisplayID) -> Void
    let onRemove: () -> Void
    let onScalingModeChange:
        (WallpaperScalingMode) -> Void

    @State
    private var isShowingRemoveConfirmation = false

    var body: some View {
        ScrollView {
            VStack(
                alignment: .leading,
                spacing: 20
            ) {
                preview

                title

                Divider()

                applyControls

                if !assignedDisplayNames.isEmpty {
                    assignmentStatus
                }

                Divider()

                fileDetails

                Button(
                    "Remove from Library",
                    role: .destructive
                ) {
                    isShowingRemoveConfirmation = true
                }
            }
            .padding(
                WallpaperStudioTheme
                    .inspectorPadding
            )
        }
        .navigationTitle("Wallpaper")
        .alert(
            "Remove \"\(wallpaper.title)\"?",
            isPresented:
                $isShowingRemoveConfirmation
        ) {
            Button(
                "Remove",
                role: .destructive,
                action: onRemove
            )

            Button(
                "Cancel",
                role: .cancel
            ) {}
        } message: {
            Text(
                "The managed video will be deleted from Wallpaper Studio."
            )
        }
    }

    private var preview: some View {
        WallpaperThumbnailView(
            thumbnailURL:
                thumbnailURL
        )
        .clipShape(
            RoundedRectangle(
                cornerRadius:
                    WallpaperStudioTheme
                        .thumbnailCornerRadius,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius:
                    WallpaperStudioTheme
                        .thumbnailCornerRadius,
                style: .continuous
            )
            .stroke(
                Color(
                    nsColor: .separatorColor
                ).opacity(0.65),
                lineWidth: 1
            )
        }
    }

    private var title: some View {
        VStack(
            alignment: .leading,
            spacing: 5
        ) {
            Text(wallpaper.title)
                .font(
                    .title3.weight(
                        .semibold
                    )
                )
                .textSelection(.enabled)

            Text("Video Wallpaper")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var applyControls: some View {
        VStack(
            alignment: .leading,
            spacing: 14
        ) {
            Text("Apply")
                .font(
                    .headline.weight(
                        .semibold
                    )
                )

            if let selectedDisplay {
                LabeledContent("Display") {
                    Label(
                        selectedDisplay.name,
                        systemImage:
                            selectedDisplay.isBuiltIn
                            ? "laptopcomputer"
                            : "display"
                    )
                }
            } else {
                Label(
                    "Select a display in the sidebar",
                    systemImage: "display"
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }

            Picker(
                "Scaling",
                selection:
                    scalingModeBinding
            ) {
                ForEach(
                    WallpaperScalingMode
                        .allCases,
                    id: \.self
                ) {
                    mode in

                    Text(mode.displayName)
                        .tag(mode)
                }
            }
            .pickerStyle(.segmented)

            Button {
                guard let selectedDisplay
                else {
                    return
                }

                onApply(
                    selectedDisplay.id
                )
            } label: {
                Label(
                    "Apply Wallpaper",
                    systemImage: "display"
                )
                .frame(
                    maxWidth: .infinity
                )
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(
                selectedDisplay == nil
            )
        }
    }

    private var assignmentStatus: some View {
        VStack(
            alignment: .leading,
            spacing: 7
        ) {
            Text("Currently Used On")
                .font(
                    .headline.weight(
                        .semibold
                    )
                )

            ForEach(
                assignedDisplayNames,
                id: \.self
            ) {
                name in

                Label(
                    name,
                    systemImage:
                        "checkmark.circle.fill"
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var fileDetails: some View {
        VStack(
            alignment: .leading,
            spacing: 8
        ) {
            Text("File")
                .font(
                    .headline.weight(
                        .semibold
                    )
                )

            LabeledContent(
                "Format",
                value:
                    wallpaper
                        .originalFileExtension
                        .uppercased()
            )

            LabeledContent(
                "Original",
                value:
                    wallpaper
                        .originalFilename
            )
        }
        .font(.subheadline)
    }

    private var scalingModeBinding:
        Binding<WallpaperScalingMode> {

        Binding(
            get: {
                wallpaper.scalingMode
            },
            set: {
                mode in

                onScalingModeChange(
                    mode
                )
            }
        )
    }
}
