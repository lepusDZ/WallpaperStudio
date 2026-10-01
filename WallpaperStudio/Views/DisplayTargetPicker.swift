import AppKit
import SwiftUI

enum WallpaperDisplayTarget: Hashable {
    case allDisplays
    case display(DisplayID)
}

enum DisplayTargetPickerAppearance: Equatable {
    case standard
    case onColor
}

struct DisplayTargetPicker: View {

    let displays: [DisplayDescriptor]
    @Binding var selection: WallpaperDisplayTarget
    var appearance: DisplayTargetPickerAppearance = .standard

    var body: some View {
        if displays.isEmpty {
            Label(
                "No Displays Connected",
                systemImage: "display.slash"
            )
            .font(.subheadline.weight(.medium))
            .foregroundStyle(emptyForegroundStyle)
        } else {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    if displays.count > 1 {
                        targetButton(
                            title: "All Displays",
                            systemImage: "rectangle.3.group",
                            target: .allDisplays
                        )
                    }

                    ForEach(displays) { display in
                        targetButton(
                            title: display.name,
                            systemImage:
                                display.isBuiltIn
                                ? "laptopcomputer"
                                : "display",
                            target: .display(display.id)
                        )
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func targetButton(
        title: String,
        systemImage: String,
        target: WallpaperDisplayTarget
    ) -> some View {
        let isSelected = selection == target

        return Button {
            selection = target
        } label: {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .foregroundStyle(
                    foregroundStyle(
                        isSelected: isSelected
                    )
                )
                .background(
                    backgroundStyle(
                        isSelected: isSelected
                    ),
                    in: Capsule()
                )
                .overlay {
                    if appearance == .standard,
                       !isSelected {
                        Capsule()
                            .stroke(
                                Color(
                                    nsColor: .separatorColor
                                ).opacity(0.55),
                                lineWidth: 1
                            )
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(
            isSelected ? .isSelected : []
        )
    }

    private func foregroundStyle(
        isSelected: Bool
    ) -> Color {
        switch appearance {
        case .standard:
            return isSelected
                ? .white
                : .primary

        case .onColor:
            return isSelected
                ? WallpaperStudioTheme.brandPrimary
                : .white
        }
    }

    private func backgroundStyle(
        isSelected: Bool
    ) -> Color {
        switch appearance {
        case .standard:
            return isSelected
                ? WallpaperStudioTheme.brandPrimary
                : Color(
                    nsColor: .controlBackgroundColor
                )

        case .onColor:
            return isSelected
                ? .white
                : .white.opacity(0.15)
        }
    }

    private var emptyForegroundStyle: Color {
        switch appearance {
        case .standard:
            return .secondary
        case .onColor:
            return .white.opacity(0.78)
        }
    }
}
