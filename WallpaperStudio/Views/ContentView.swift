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
    let onClearWallpaper: (DisplayID) -> Void
    let onPauseDisplay: (DisplayID) -> Void
    let onResumeDisplay: (DisplayID) -> Void
    let onScalingModeChange:
        (UUID, WallpaperScalingMode) -> Void
    let thumbnailURL: (UUID) -> URL

    @State
    private var selectedWallpaperID: UUID?

    @State
    private var selectedDisplayID: DisplayID?

    @State
    private var searchText = ""

    private let columns = [
        GridItem(
            .adaptive(
                minimum: 250,
                maximum: 360
            ),
            spacing:
                WallpaperStudioTheme
                    .gridSpacing
        )
    ]

    var body: some View {
        NavigationSplitView {
            displaySidebar
        } detail: {
            libraryView
        }
        .navigationSplitViewStyle(
            .balanced
        )
        .searchable(
            text: $searchText,
            placement: .toolbar,
            prompt: "Search Library"
        )
        .toolbar {
            ToolbarItem(
                placement: .primaryAction
            ) {
                Button(
                    action: onImport
                ) {
                    Label(
                        "Import Video",
                        systemImage: "plus"
                    )
                }
                .help("Import Video")
                .keyboardShortcut("i")
            }
        }
        .inspector(
            isPresented:
                inspectorPresented
        ) {
            if let selectedWallpaper {
                WallpaperInspector(
                    wallpaper:
                        selectedWallpaper,
                    thumbnailURL:
                        thumbnailURL(
                            selectedWallpaper.id
                        ),
                    assignedDisplayNames:
                        assignedDisplayNames(
                            for:
                                selectedWallpaper.id
                        ),
                    selectedDisplay:
                        selectedDisplay,
                    onApply: {
                        displayID in

                        onApply(
                            selectedWallpaper.id,
                            displayID
                        )
                    },
                    onRemove: {
                        onRemove(
                            selectedWallpaper.id
                        )

                        selectedWallpaperID = nil
                    },
                    onScalingModeChange: {
                        mode in

                        onScalingModeChange(
                            selectedWallpaper.id,
                            mode
                        )
                    }
                )
                .inspectorColumnWidth(
                    min: 280,
                    ideal: 320,
                    max: 390
                )
            }
        }
        .onAppear {
            chooseDefaultDisplayIfNeeded()
        }
        .onChange(
            of: engine.displays
        ) {
            _, _ in

            chooseDefaultDisplayIfNeeded()
        }
    }

    // MARK: - Sidebar

    private var displaySidebar:
        some View {

        List(
            selection:
                $selectedDisplayID
        ) {
            Section("Displays") {
                if engine.displays.isEmpty {
                    Label(
                        "No Displays",
                        systemImage:
                            "display.slash"
                    )
                    .foregroundStyle(
                        .secondary
                    )
                } else {
                    ForEach(
                        engine.displays
                    ) {
                        display in

                        displayRow(
                            display
                        )
                        .tag(display.id)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle(
            "Wallpaper Studio"
        )
        .navigationSplitViewColumnWidth(
            min: 210,
            ideal:
                WallpaperStudioTheme
                    .sidebarWidth,
            max: 310
        )
    }

    private func displayRow(
        _ display: DisplayDescriptor
    ) -> some View {
        let wallpaper =
            engine.wallpaperAssignments[
                display.id
            ]

        let isPaused =
            engine.pausedDisplayIDs.contains(
                display.id
            )

        return HStack(spacing: 10) {
            Image(
                systemName:
                    display.isBuiltIn
                    ? "laptopcomputer"
                    : "display"
            )
            .font(.body)
            .foregroundStyle(.secondary)
            .frame(width: 22)

            VStack(
                alignment: .leading,
                spacing: 2
            ) {
                Text(display.name)
                    .fontWeight(.medium)
                    .lineLimit(1)

                Text(
                    wallpaper?.title
                    ?? "No wallpaper"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 4)

            if isPaused {
                Image(
                    systemName:
                        "pause.circle.fill"
                )
                .foregroundStyle(.secondary)
            }
        }
        .padding(
            .vertical,
            3
        )
        .contextMenu {
            if wallpaper != nil {
                if engine.state != .stopped {
                    if isPaused {
                        Button("Resume") {
                            onResumeDisplay(
                                display.id
                            )
                        }
                    } else {
                        Button("Pause") {
                            onPauseDisplay(
                                display.id
                            )
                        }
                    }
                }

                Divider()

                Button(
                    "Clear Wallpaper",
                    role: .destructive
                ) {
                    onClearWallpaper(
                        display.id
                    )
                }
            }
        }
    }

    // MARK: - Library

    private var libraryView:
        some View {

        Group {
            if library.wallpapers.isEmpty {
                emptyLibrary
            } else if filteredWallpapers
                .isEmpty {
                noSearchResults
            } else {
                wallpaperGrid
            }
        }
        .background(
            Color(
                nsColor:
                    .windowBackgroundColor
            )
        )
        .navigationTitle("Library")
    }

    private var wallpaperGrid:
        some View {

        ScrollView {
            VStack(
                alignment: .leading,
                spacing: 14
            ) {
                librarySummary

                LazyVGrid(
                    columns: columns,
                    alignment: .leading,
                    spacing:
                        WallpaperStudioTheme
                            .gridSpacing
                ) {
                    ForEach(
                        filteredWallpapers
                    ) {
                        wallpaper in

                        WallpaperLibraryCell(
                            wallpaper: wallpaper,
                            thumbnailURL:
                                thumbnailURL(
                                    wallpaper.id
                                ),
                            assignedDisplayNames:
                                assignedDisplayNames(
                                    for:
                                        wallpaper.id
                                ),
                            isSelected:
                                selectedWallpaperID
                                == wallpaper.id,
                            onSelect: {
                                selectedWallpaperID =
                                    wallpaper.id
                            }
                        )
                    }
                }
            }
            .padding(
                WallpaperStudioTheme
                    .contentPadding
            )
        }
    }

    private var librarySummary:
        some View {

        HStack(spacing: 12) {
            Text(libraryCountText)
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Spacer()

            if let selectedDisplay {
                HStack(spacing: 6) {
                    Text("Apply to")

                    Label(
                        selectedDisplay.name,
                        systemImage: "display"
                    )
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var emptyLibrary:
        some View {

        ContentUnavailableView {
            Label(
                "No Wallpapers Yet",
                systemImage:
                    "rectangle.stack.badge.plus"
            )
        } description: {
            Text(
                "Use the + button in the toolbar to import an MP4 or MOV video."
            )
        }
        .frame(
            maxWidth: .infinity,
            maxHeight: .infinity
        )
    }

    private var noSearchResults:
        some View {

        ContentUnavailableView.search(
            text: searchText
        )
        .frame(
            maxWidth: .infinity,
            maxHeight: .infinity
        )
    }

    private var filteredWallpapers:
        [Wallpaper] {

        let wallpapers =
            library.wallpapers.sorted {
                $0.createdAt > $1.createdAt
            }

        let query =
            searchText.trimmingCharacters(
                in: .whitespacesAndNewlines
            )

        guard !query.isEmpty else {
            return wallpapers
        }

        return wallpapers.filter {
            wallpaper in

            wallpaper.title.localizedCaseInsensitiveContains(
                query
            )
            || wallpaper.originalFilename
                .localizedCaseInsensitiveContains(
                    query
                )
        }
    }

    private var selectedWallpaper:
        Wallpaper? {

        guard let selectedWallpaperID
        else {
            return nil
        }

        return library.wallpaper(
            withID: selectedWallpaperID
        )
    }

    private var selectedDisplay:
        DisplayDescriptor? {

        guard let selectedDisplayID
        else {
            return nil
        }

        return engine.displays.first {
            $0.id == selectedDisplayID
        }
    }

    private var inspectorPresented:
        Binding<Bool> {

        Binding(
            get: {
                selectedWallpaper != nil
            },
            set: {
                isPresented in

                if !isPresented {
                    selectedWallpaperID = nil
                }
            }
        )
    }

    private var libraryCountText: String {
        let count = filteredWallpapers.count

        return count == 1
        ? "1 wallpaper"
        : "\(count) wallpapers"
    }

    private func assignedDisplayNames(
        for wallpaperID: UUID
    ) -> [String] {
        library.assignments
            .filter {
                $0.wallpaperID
                    == wallpaperID
            }
            .map {
                assignment in

                let name =
                    assignment
                        .displayIdentity
                        .name

                return name.isEmpty
                    ? "Display"
                    : name
            }
            .sorted()
    }

    private func chooseDefaultDisplayIfNeeded() {
        if let selectedDisplayID,
           engine.displays.contains(
                where: {
                    $0.id
                        == selectedDisplayID
                }
           ) {
            return
        }

        selectedDisplayID =
            engine.displays.first(
                where: \.isMain
            )?.id
            ?? engine.displays.first?.id
    }
}
