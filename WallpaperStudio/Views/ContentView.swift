import AppKit
import SwiftUI

struct ContentView: View {

    @ObservedObject
    var engine: WallpaperEngine

    @ObservedObject
    var library: WallpaperLibrary

    let onImport: () -> Void
    let onApply: (UUID, DisplayID) -> Void
    let onRemove: (UUID) -> Void
    let onScalingModeChange: (UUID, WallpaperScalingMode) -> Void
    let thumbnailURL: (UUID) -> URL

    @State
    private var target: WallpaperDisplayTarget = .allDisplays

    @State
    private var wallpaperPendingRemoval: Wallpaper?

    private let columns = [
        GridItem(
            .adaptive(
                minimum: 235,
                maximum: 340
            ),
            spacing: WallpaperStudioTheme.gridSpacing
        )
    ]

    var body: some View {
        VStack(spacing: 0) {
            hero
            libraryContent
        }
        .background(
            Color(nsColor: .windowBackgroundColor)
        )
        .onAppear {
            ensureValidTarget()
        }
        .onChange(of: engine.displays) { _, _ in
            ensureValidTarget()
        }
        .alert(
            removalAlertTitle,
            isPresented: removalAlertPresented
        ) {
            Button("Remove", role: .destructive) {
                guard let wallpaperPendingRemoval else {
                    return
                }

                onRemove(wallpaperPendingRemoval.id)
                self.wallpaperPendingRemoval = nil
            }

            Button("Cancel", role: .cancel) {
                wallpaperPendingRemoval = nil
            }
        } message: {
            Text(
                "The managed video will be deleted from Wallpaper Studio."
            )
        }
    }

    // MARK: - Header

    private var hero: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .center, spacing: 18) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Wallpaper Studio")
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white.opacity(0.82))

                    Text("Choose where it goes, then click a wallpaper.")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.82))
                }

                Spacer()

                Button(action: onImport) {
                    Label(
                        "Add Wallpaper",
                        systemImage: "plus"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(
                        WallpaperStudioTheme.brandPrimary
                    )
                    .padding(.horizontal, 15)
                    .padding(.vertical, 9)
                    .background(.white, in: Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut("i")
                .help("Import Video Wallpaper")
            }

            HStack(spacing: 12) {
                Text("Apply to")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.82))

                DisplayTargetPicker(
                    displays: engine.displays,
                    selection: $target,
                    appearance: .onColor
                )
            }
        }
        .padding(.horizontal, WallpaperStudioTheme.contentPadding)
        .padding(.vertical, 22)
        .background {
            WallpaperStudioTheme.brandGradient
                .ignoresSafeArea(.container, edges: .top)
        }
    }

    // MARK: - Library

    private var libraryContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                libraryHeader

                LazyVGrid(
                    columns: columns,
                    alignment: .leading,
                    spacing: WallpaperStudioTheme.gridSpacing
                ) {
                    WallpaperImportTile(action: onImport)

                    ForEach(sortedWallpapers) { wallpaper in
                        WallpaperLibraryCell(
                            wallpaper: wallpaper,
                            thumbnailURL: thumbnailURL(wallpaper.id),
                            isApplied: isApplied(
                                wallpaper,
                                to: target
                            ),
                            errorMessage: errorMessage(for: wallpaper),
                            canApply: !engine.displays.isEmpty,
                            onApply: {
                                apply(
                                    wallpaper.id,
                                    to: target
                                )
                            },
                            onScalingModeChange: { mode in
                                onScalingModeChange(
                                    wallpaper.id,
                                    mode
                                )
                            },
                            onRequestRemove: {
                                wallpaperPendingRemoval = wallpaper
                            }
                        )
                    }
                }
            }
            .padding(WallpaperStudioTheme.contentPadding)
        }
    }

    private func errorMessage(for wallpaper: Wallpaper) -> String? {
        if library.missingAssetIDs.contains(wallpaper.id) {
            return "Video file missing. Restore the managed file or import a new copy."
        }
        return engine.displays.compactMap { display -> String? in
            guard engine.wallpaperAssignments[display.id]?.id == wallpaper.id else { return nil }
            return engine.playbackErrors[display.id]
        }.first
    }

    private var libraryHeader: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Your Wallpapers")
                    .font(.title2.weight(.bold))

                Text(librarySummary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
    }

    private var sortedWallpapers: [Wallpaper] {
        library.wallpapers.sorted {
            $0.createdAt > $1.createdAt
        }
    }

    private var librarySummary: String {
        if library.wallpapers.isEmpty {
            return "Add your first video wallpaper below."
        }

        let count = library.wallpapers.count
        let noun = count == 1 ? "wallpaper" : "wallpapers"

        if engine.displays.isEmpty {
            return "\(count) \(noun) · connect a display to apply"
        }

        return "\(count) \(noun) · click one to apply instantly"
    }

    // MARK: - Assignment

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

    private func isApplied(
        _ wallpaper: Wallpaper,
        to target: WallpaperDisplayTarget
    ) -> Bool {
        switch target {
        case .allDisplays:
            guard !engine.displays.isEmpty else {
                return false
            }

            return engine.displays.allSatisfy { display in
                engine.wallpaperAssignments[display.id]?.id
                    == wallpaper.id
            }

        case .display(let displayID):
            return engine.wallpaperAssignments[displayID]?.id
                == wallpaper.id
        }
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

    // MARK: - Removal

    private var removalAlertPresented: Binding<Bool> {
        Binding(
            get: { wallpaperPendingRemoval != nil },
            set: { isPresented in
                if !isPresented {
                    wallpaperPendingRemoval = nil
                }
            }
        )
    }

    private var removalAlertTitle: String {
        guard let wallpaperPendingRemoval else {
            return "Remove Wallpaper?"
        }

        return "Remove \"\(wallpaperPendingRemoval.title)\"?"
    }
}
