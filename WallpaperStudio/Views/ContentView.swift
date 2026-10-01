import AppKit
import SwiftUI

struct ContentView: View {

    @ObservedObject
    var engine: WallpaperEngine

    @ObservedObject
    var library: WallpaperLibrary

    @ObservedObject
    var benchmark: DebugPerformanceBenchmark

    let onImport: () -> Void

    let onApply:
        (UUID, DisplayID) -> Void

    let onRemove:
        (UUID) -> Void

    let onClearWallpaper:
        (DisplayID) -> Void

    let onPauseDisplay:
        (DisplayID) -> Void

    let onResumeDisplay:
        (DisplayID) -> Void

    let onStart: () -> Void
    let onPause: () -> Void
    let onResume: () -> Void
    let onStop: () -> Void

    let onLifecycleStressTest:
        () -> Void

    let onScalingModeChange:
        (WallpaperScalingMode) -> Void

    @State
    private var scalingMode:
        WallpaperScalingMode = .fill

    private let columns = [
        GridItem(
            .adaptive(
                minimum: 230,
                maximum: 320
            ),
            spacing: 16
        )
    ]

    var body: some View {
        NavigationSplitView {
            displaySidebar
        } detail: {
            libraryView
        }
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
                .keyboardShortcut("i")
            }
        }
        .onAppear {
            scalingMode =
                engine.scalingMode
        }
    }

    // MARK: - Sidebar

    private var displaySidebar:
        some View {

        List {
            Section("Displays") {
                if engine.displays.isEmpty {
                    Text("No displays detected")
                        .foregroundStyle(
                            .secondary
                        )
                } else {
                    ForEach(
                        engine.displays
                    ) { display in
                        displayRow(
                            display
                        )
                    }
                }
            }

            Section("Playback") {
                LabeledContent(
                    "Engine",
                    value:
                        engine.state.rawValue
                            .capitalized
                )

                #if DEBUG
                debugPlaybackControls
                #endif
            }
        }
        .navigationTitle(
            "Wallpaper Studio"
        )
        .navigationSplitViewColumnWidth(
            min: 220,
            ideal: 260,
            max: 320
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

        return VStack(
            alignment: .leading,
            spacing: 5
        ) {
            HStack {
                Image(
                    systemName:
                        display.isBuiltIn
                        ? "laptopcomputer"
                        : "display"
                )
                .foregroundStyle(.secondary)

                Text(display.name)
                    .fontWeight(.medium)
                    .lineLimit(1)

                Spacer()

                if isPaused {
                    Image(
                        systemName: "pause.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            Text(
                wallpaper?.title
                ?? "Unassigned"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .contextMenu {
            if wallpaper != nil {
                if engine.state
                    != .stopped {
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

        VStack(spacing: 0) {
            libraryHeader

            Divider()

            if library.wallpapers.isEmpty {
                emptyLibrary
            } else {
                wallpaperGrid
            }

            #if DEBUG
            Divider()
            debugFooter
            #endif
        }
        .navigationTitle("Library")
    }

    private var libraryHeader:
        some View {

        HStack {
            VStack(
                alignment: .leading,
                spacing: 4
            ) {
                Text("Local Wallpapers")
                    .font(.title2)
                    .fontWeight(.semibold)

                Text(
                    library.wallpapers.count == 1
                    ? "1 imported wallpaper"
                    : "\(library.wallpapers.count) imported wallpapers"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            Button(
                action: onImport
            ) {
                Label(
                    "Import",
                    systemImage: "plus"
                )
            }
        }
        .padding(20)
    }

    private var emptyLibrary:
        some View {

        ContentUnavailableView {
            Label(
                "No Wallpapers",
                systemImage: "film.stack"
            )
        } description: {
            Text(
                "Import an MP4 or MOV video to add it to your local library."
            )
        } actions: {
            Button(
                "Import Video",
                action: onImport
            )
        }
        .frame(
            maxWidth: .infinity,
            maxHeight: .infinity
        )
    }

    private var wallpaperGrid:
        some View {

        ScrollView {
            LazyVGrid(
                columns: columns,
                alignment: .leading,
                spacing: 16
            ) {
                ForEach(
                    library.wallpapers
                ) { wallpaper in
                    WallpaperLibraryCell(
                        wallpaper: wallpaper,
                        assignedDisplayNames:
                            assignedDisplayNames(
                                for: wallpaper.id
                            ),
                        displays:
                            engine.displays,
                        onApply: {
                            displayID in

                            onApply(
                                wallpaper.id,
                                displayID
                            )
                        },
                        onRemove: {
                            onRemove(
                                wallpaper.id
                            )
                        }
                    )
                }
            }
            .padding(20)
        }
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
    }

    // MARK: - Debug

    #if DEBUG

    private var debugPlaybackControls:
        some View {

        VStack(
            alignment: .leading,
            spacing: 8
        ) {
            HStack {
                Button(
                    "Start",
                    action: onStart
                )

                Button(
                    "Pause",
                    action: onPause
                )

                Button(
                    "Resume",
                    action: onResume
                )

                Button(
                    "Stop",
                    action: onStop
                )
            }
            .buttonStyle(.borderless)

            Button(
                "Run 20x Lifecycle Test",
                action: onLifecycleStressTest
            )
            .buttonStyle(.borderless)
        }
    }

    private var debugFooter:
        some View {

        HStack(spacing: 16) {
            Picker(
                "Scaling",
                selection: $scalingMode
            ) {
                ForEach(
                    WallpaperScalingMode
                        .allCases,
                    id: \.self
                ) { mode in
                    Text(mode.displayName)
                        .tag(mode)
                }
            }
            .frame(width: 240)
            .onChange(
                of: scalingMode
            ) { _, mode in
                onScalingModeChange(
                    mode
                )
            }

            Spacer()

            if benchmark.isRunning {
                ProgressView(
                    value: benchmark.progress
                )
                .frame(width: 120)

                Text(benchmark.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Button("Cancel") {
                    benchmark.cancel()
                }
            } else {
                Button("Quick Benchmark") {
                    benchmark.runQuickSuite()
                }

                Button("Full Benchmark") {
                    benchmark.runFullSuite()
                }

                Button("10-Min Multi-Display") {
                    benchmark
                        .runMultiDisplayProfile()
                }
            }

            if let reportURL =
                benchmark.lastReportURL {
                Button("Show Report") {
                    NSWorkspace.shared
                        .activateFileViewerSelecting(
                            [reportURL]
                        )
                }
            }
        }
        .padding(12)
        .background(.regularMaterial)
    }

    #endif
}
