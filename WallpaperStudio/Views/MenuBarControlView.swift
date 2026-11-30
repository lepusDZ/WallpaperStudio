import AppKit
import SwiftUI

struct MenuBarControlView: View {

    @ObservedObject
    var engine: WallpaperEngine

    @ObservedObject
    var library: WallpaperLibrary

    let onApply: (UUID, DisplayID) -> Void
    let onClearWallpaper: (DisplayID) -> Void
    let onScalingModeChange: (UUID, WallpaperScalingMode) -> Void
    let thumbnailURL: (UUID) -> URL

    @Environment(\.openWindow)
    private var openWindow

    @State
    private var target: WallpaperDisplayTarget = .allDisplays

    var body: some View {
        VStack(spacing: 0) {
            header

            if engine.displays.isEmpty {
                noDisplays
            } else {
                controls
            }

            Divider()
            HStack {
                Button(engine.state == .paused ? "Resume All" : "Pause All") {
                    if engine.state == .paused { engine.resume() } else { engine.pause() }
                }
                .disabled(engine.state == .stopped)
                if case .display(let id) = target, engine.wallpaperAssignments[id] != nil {
                    Button(engine.pausedDisplayIDs.contains(id) ? "Resume Display" : "Pause Display") {
                        if engine.pausedDisplayIDs.contains(id) {
                            engine.resumeDisplay(id)
                        } else {
                            engine.pauseDisplay(id)
                        }
                    }
                    .disabled(engine.state == .stopped)
                }
                Spacer()
                SettingsLink { Text("Settings…") }
                Button("Quit") { NSApp.terminate(nil) }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            footer
        }
        .frame(width: 420)
        .background(
            Color(nsColor: .windowBackgroundColor)
        )
        .onAppear {
            ensureValidTarget()
        }
        .onChange(of: engine.displays) { _, _ in
            ensureValidTarget()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.title3.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(
                    .white.opacity(0.16),
                    in: RoundedRectangle(
                        cornerRadius: 10,
                        style: .continuous
                    )
                )

            VStack(alignment: .leading, spacing: 2) {
                Text("Wallpaper Studio")
                    .font(.headline)

                Text("Quick Controls")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.78))
            }

            Spacer()

            Button(action: showStudio) {
                Image(systemName: "arrow.up.forward.app")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(
                        .white.opacity(0.14),
                        in: Circle()
                    )
            }
            .buttonStyle(.plain)
            .help("Open Wallpaper Studio")
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(WallpaperStudioTheme.brandGradient)
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(alignment: .leading, spacing: 16) {
            targetSection

            Divider()

            currentWallpaperSection

            Divider()

            quickWallpapersSection
        }
        .padding(14)
    }

    private var targetSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Display")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            DisplayTargetPicker(
                displays: engine.displays,
                selection: $target
            )
        }
    }

    @ViewBuilder
    private var currentWallpaperSection: some View {
        if let wallpaper = currentWallpaper {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    WallpaperThumbnailView(
                        thumbnailURL: thumbnailURL(wallpaper.id)
                    )
                    .frame(width: 112)
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: 10,
                            style: .continuous
                        )
                    )
                    .overlay {
                        RoundedRectangle(
                            cornerRadius: 10,
                            style: .continuous
                        )
                        .stroke(
                            Color(nsColor: .separatorColor).opacity(0.55),
                            lineWidth: 1
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Current Wallpaper")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Text(wallpaper.title)
                            .font(.headline)
                            .lineLimit(1)

                        Text(targetDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Button {
                        clearCurrentTarget()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.borderless)
                    .help("Clear Wallpaper")
                }

                VStack(alignment: .leading, spacing: 7) {
                    Text("Scaling")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Picker(
                        "Scaling",
                        selection: scalingBinding(for: wallpaper)
                    ) {
                        ForEach(
                            WallpaperScalingMode.allCases,
                            id: \.self
                        ) { mode in
                            Text(mode.displayName)
                                .tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
        } else if hasMixedWallpapers {
            HStack(spacing: 12) {
                Image(systemName: "rectangle.3.group")
                    .font(.title3)
                    .foregroundStyle(
                        WallpaperStudioTheme.brandPrimary
                    )
                    .frame(width: 38, height: 38)
                    .background(
                        WallpaperStudioTheme.brandPrimary.opacity(0.10),
                        in: RoundedRectangle(
                            cornerRadius: 10,
                            style: .continuous
                        )
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text("Different Wallpapers")
                        .font(.headline)

                    Text("Choose one below to apply it to every display.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } else {
            HStack(spacing: 12) {
                Image(systemName: "photo.badge.plus")
                    .font(.title3)
                    .foregroundStyle(
                        WallpaperStudioTheme.brandPrimary
                    )
                    .frame(width: 38, height: 38)
                    .background(
                        WallpaperStudioTheme.brandPrimary.opacity(0.10),
                        in: RoundedRectangle(
                            cornerRadius: 10,
                            style: .continuous
                        )
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text("No Wallpaper")
                        .font(.headline)

                    Text("Pick one below to apply it instantly.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var quickWallpapersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Quick Wallpapers")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if library.wallpapers.count > quickWallpapers.count {
                    Button("More", action: showStudio)
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
            }

            if quickWallpapers.isEmpty {
                Button(action: showStudio) {
                    HStack(spacing: 9) {
                        Image(systemName: "plus")
                        Text("Add Wallpapers in Studio")
                        Spacer()
                        Image(systemName: "arrow.right")
                    }
                    .font(.subheadline.weight(.medium))
                    .padding(11)
                    .background(
                        WallpaperStudioTheme.brandPrimary.opacity(0.08),
                        in: RoundedRectangle(
                            cornerRadius: 10,
                            style: .continuous
                        )
                    )
                }
                .buttonStyle(.plain)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(quickWallpapers) { wallpaper in
                            quickWallpaperButton(wallpaper)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    private func quickWallpaperButton(
        _ wallpaper: Wallpaper
    ) -> some View {
        let isCurrent = isApplied(wallpaper, to: target)

        return Button {
            apply(wallpaper.id, to: target)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottomTrailing) {
                    WallpaperThumbnailView(
                        thumbnailURL: thumbnailURL(wallpaper.id)
                    )
                    .frame(width: 104)
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: 9,
                            style: .continuous
                        )
                    )

                    if isCurrent {
                        Image(systemName: "checkmark")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 20, height: 20)
                            .background(
                                WallpaperStudioTheme.brandPrimary,
                                in: Circle()
                            )
                            .padding(6)
                    }
                }
                .overlay {
                    RoundedRectangle(
                        cornerRadius: 9,
                        style: .continuous
                    )
                    .stroke(
                        isCurrent
                            ? WallpaperStudioTheme.brandPrimary
                            : Color(nsColor: .separatorColor).opacity(0.5),
                        lineWidth: isCurrent ? 2 : 1
                    )
                }

                Text(wallpaper.title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .frame(width: 104, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
        .help("Apply \(wallpaper.title) to \(targetDescription)")
    }

    // MARK: - Empty / Footer

    private var noDisplays: some View {
        ContentUnavailableView {
            Label(
                "No Displays Connected",
                systemImage: "display.slash"
            )
        } description: {
            Text("Connect a display to use quick wallpaper controls.")
        }
        .frame(height: 220)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Text(librarySummary)
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            Button("Open Studio", action: showStudio)
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            Color(nsColor: .controlBackgroundColor).opacity(0.55)
        )
    }

    // MARK: - State

    private var quickWallpapers: [Wallpaper] {
        Array(
            library.wallpapers
                .sorted { $0.updatedAt > $1.updatedAt }
                .prefix(6)
        )
    }

    private var currentWallpaper: Wallpaper? {
        switch target {
        case .display(let displayID):
            return engine.wallpaperAssignments[displayID]

        case .allDisplays:
            guard !engine.displays.isEmpty else {
                return nil
            }

            let assignments = engine.displays.compactMap {
                engine.wallpaperAssignments[$0.id]
            }

            guard assignments.count == engine.displays.count,
                  let first = assignments.first,
                  assignments.allSatisfy({ $0.id == first.id })
            else {
                return nil
            }

            return first
        }
    }

    private var hasMixedWallpapers: Bool {
        guard target == .allDisplays,
              engine.displays.count > 1
        else {
            return false
        }

        let wallpaperIDs = Set(
            engine.displays.map {
                engine.wallpaperAssignments[$0.id]?.id
            }
        )

        return wallpaperIDs.count > 1
    }

    private var targetDescription: String {
        switch target {
        case .allDisplays:
            return "All Displays"

        case .display(let displayID):
            return engine.displays.first {
                $0.id == displayID
            }?.name ?? "Display"
        }
    }

    private var librarySummary: String {
        let count = library.wallpapers.count
        return count == 1 ? "1 wallpaper" : "\(count) wallpapers"
    }

    private func isApplied(
        _ wallpaper: Wallpaper,
        to target: WallpaperDisplayTarget
    ) -> Bool {
        switch target {
        case .allDisplays:
            guard !engine.displays.isEmpty else {
                return false
            }

            return engine.displays.allSatisfy {
                engine.wallpaperAssignments[$0.id]?.id == wallpaper.id
            }

        case .display(let displayID):
            return engine.wallpaperAssignments[displayID]?.id == wallpaper.id
        }
    }

    private func apply(
        _ wallpaperID: UUID,
        to target: WallpaperDisplayTarget
    ) {
        switch target {
        case .allDisplays:
            for display in engine.displays {
                onApply(wallpaperID, display.id)
            }

        case .display(let displayID):
            onApply(wallpaperID, displayID)
        }
    }

    private func clearCurrentTarget() {
        switch target {
        case .allDisplays:
            for display in engine.displays {
                onClearWallpaper(display.id)
            }

        case .display(let displayID):
            onClearWallpaper(displayID)
        }
    }

    private func scalingBinding(
        for wallpaper: Wallpaper
    ) -> Binding<WallpaperScalingMode> {
        Binding(
            get: { wallpaper.scalingMode },
            set: { mode in
                onScalingModeChange(wallpaper.id, mode)
            }
        )
    }

    private func ensureValidTarget() {
        guard !engine.displays.isEmpty else {
            target = .allDisplays
            return
        }

        switch target {
        case .allDisplays:
            if engine.displays.count == 1,
               let display = engine.displays.first {
                target = .display(display.id)
            }

        case .display(let displayID):
            let stillConnected = engine.displays.contains {
                $0.id == displayID
            }

            if !stillConnected {
                if engine.displays.count > 1 {
                    target = .allDisplays
                } else if let display = engine.displays.first {
                    target = .display(display.id)
                }
            }
        }
    }

    private func showStudio() {
        openWindow(id: "main-control")
        NSApp.activate(ignoringOtherApps: true)
    }
}
