import Cocoa
import OSLog
import UniformTypeIdentifiers

@MainActor
final class AppDelegate:
    NSObject,
    NSApplicationDelegate {

    let wallpaperStorage: WallpaperStorage
    let wallpaperLibrary: WallpaperLibrary
    let wallpaperEngine: WallpaperEngine

    private let videoImportValidator =
        VideoImportValidator()

    private let videoThumbnailGenerator =
        VideoThumbnailGenerator()

    lazy var performanceBenchmark =
        DebugPerformanceBenchmark(
            engine: wallpaperEngine
        )

    override init() {
        let storage = WallpaperStorage()

        wallpaperStorage = storage
        wallpaperLibrary = WallpaperLibrary(
            persistence:
                WallpaperLibraryPersistence(
                    metadataURL:
                        storage.metadataURL
                )
        )
        wallpaperEngine = WallpaperEngine(
            wallpaperStorage: storage
        )

        super.init()
    }

    func applicationDidFinishLaunching(
        _ notification: Notification
    ) {
        Logger.app.info(
            "Application finished launching"
        )

        do {
            try wallpaperStorage
                .prepareDirectories()
        } catch {
            Logger.app.error(
                "Could not prepare managed storage: \(error.localizedDescription, privacy: .public)"
            )

            presentError(
                title: "Storage Error",
                message: error.localizedDescription
            )
        }

        wallpaperLibrary.load()

        Task {
            await generateMissingThumbnails()
            wallpaperLibrary.load()
        }

        wallpaperEngine
            .startDisplayMonitoring()

        wallpaperEngine.onDisplayTopologyChange = {
            [weak self] _ in

            self?.restorePersistedAssignments()
        }

        restorePersistedAssignments()
    }

    func applicationWillTerminate(
        _ notification: Notification
    ) {
        Logger.app.info(
            "Wallpaper Studio is terminating"
        )

        performanceBenchmark.cancel()
        wallpaperEngine.shutdown()
    }

    // MARK: - Wallpaper Assignment

    func importWallpaper() {
        importWallpaper(
            assignTo: nil
        )
    }

    func chooseWallpaper(
        for displayID: DisplayID
    ) {
        importWallpaper(
            assignTo: displayID
        )
    }

    func applyWallpaper(
        _ wallpaperID: UUID,
        to displayID: DisplayID
    ) {
        do {
            guard let wallpaper =
                wallpaperLibrary.wallpaper(
                    withID: wallpaperID
                )
            else {
                throw WallpaperLibraryError.wallpaperNotFound
            }

            guard let display =
                wallpaperEngine.displays.first(
                    where: {
                        $0.id == displayID
                    }
                )
            else {
                throw WallpaperLibraryError.displayNotFound
            }

            try wallpaperLibrary.assign(
                wallpaperID: wallpaperID,
                to: display
            )

            guard wallpaperEngine
                .assignWallpaper(
                    wallpaper,
                    to: displayID
                )
            else {
                return
            }

            if wallpaperEngine.state
                == .stopped {
                _ = wallpaperEngine.start()
            }
        } catch {
            presentError(
                title: "Could Not Apply Wallpaper",
                message: error.localizedDescription
            )
        }
    }

    func removeWallpaper(
        _ wallpaperID: UUID
    ) {
        do {
            let wallpaper =
                try wallpaperLibrary.remove(
                    wallpaperID: wallpaperID
                )

            let assignedDisplayIDs =
                wallpaperEngine
                    .wallpaperAssignments
                    .compactMap {
                        displayID, assignedWallpaper in

                        assignedWallpaper.id == wallpaperID
                        ? displayID
                        : nil
                    }

            for displayID in assignedDisplayIDs {
                wallpaperEngine.clearWallpaper(
                    for: displayID
                )
            }

            do {
                try wallpaperStorage.removeAsset(
                    relativePath:
                        wallpaper.assetRelativePath
                )

                try wallpaperStorage.removeThumbnail(
                    for: wallpaper.id
                )
            } catch {
                Logger.storage.error(
                    "Removed wallpaper metadata but could not delete its managed asset: \(error.localizedDescription, privacy: .public)"
                )
            }

            if !wallpaperEngine
                .hasAnyWallpaperAssignment {
                wallpaperEngine.stop()
            }
        } catch {
            presentError(
                title: "Could Not Remove Wallpaper",
                message: error.localizedDescription
            )
        }
    }

    private func importWallpaper(
        assignTo displayID: DisplayID?
    ) {
        let panel = NSOpenPanel()

        panel.title =
            "Import Video Wallpaper"

        panel.message =
            "Choose a local video. MP4 and MOV are recommended; the file is checked with AVFoundation before it is imported."

        panel.prompt =
            "Import"

        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        panel.allowedContentTypes = [
            .movie
        ]

        guard
            panel.runModal() == .OK,
            let url = panel.url
        else {
            return
        }

        Task {
            do {
                try await videoImportValidator
                    .validate(url)

                let wallpaperID = UUID()

                let importedAsset =
                    try await wallpaperStorage
                        .importVideo(
                            from: url,
                            wallpaperID: wallpaperID
                        )

                let now = Date()

                let wallpaper =
                    Wallpaper(
                        id: wallpaperID,
                        title:
                            url.deletingPathExtension()
                                .lastPathComponent,
                        assetRelativePath:
                            importedAsset.relativePath,
                        originalFilename:
                            importedAsset.originalFilename,
                        originalFileExtension:
                            importedAsset.originalFileExtension,
                        type: .video,
                        scalingMode: .fill,
                        createdAt: now,
                        updatedAt: now
                    )

                do {
                    try await videoThumbnailGenerator.generate(
                        from: wallpaperStorage.assetURL(
                            for: wallpaper
                        ),
                        to: wallpaperStorage.thumbnailURL(
                            for: wallpaper.id
                        )
                    )
                } catch {
                    Logger.storage.warning(
                        "Could not generate thumbnail for \(wallpaper.displayName, privacy: .public): \(error.localizedDescription, privacy: .public)"
                    )
                }

                do {
                    try wallpaperLibrary.add(
                        wallpaper
                    )
                } catch {
                    try? wallpaperStorage
                        .removeAsset(
                            relativePath:
                                wallpaper.assetRelativePath
                        )

                    try? wallpaperStorage
                        .removeThumbnail(
                            for: wallpaper.id
                        )

                    throw error
                }

                if let displayID {
                    applyWallpaper(
                        wallpaper.id,
                        to: displayID
                    )
                }

                Logger.storage.info(
                    "Imported \(url.lastPathComponent, privacy: .public) into managed storage"
                )
            } catch {
                Logger.storage.error(
                    "Video import failed: \(error.localizedDescription, privacy: .public)"
                )

                presentError(
                    title: "Could Not Import Video",
                    message: error.localizedDescription
                )
            }
        }
    }

    func clearWallpaper(
        for displayID: DisplayID
    ) {
        do {
            guard let display =
                wallpaperEngine.displays.first(
                    where: {
                        $0.id == displayID
                    }
                )
            else {
                throw WallpaperLibraryError.displayNotFound
            }

            try wallpaperLibrary
                .clearAssignment(
                    for: display
                )

            wallpaperEngine
                .clearWallpaper(
                    for: displayID
                )

            if !wallpaperEngine
                .hasAnyWallpaperAssignment {
                wallpaperEngine.stop()
            }
        } catch {
            presentError(
                title: "Could Not Clear Wallpaper",
                message: error.localizedDescription
            )
        }
    }

    // MARK: - Global Controls

    func startWallpaper() {
        _ = wallpaperEngine.start()
    }

    func pauseWallpaper() {
        wallpaperEngine.pause()
    }

    func resumeWallpaper() {
        wallpaperEngine.resume()
    }

    func stopWallpaper() {
        wallpaperEngine.stop()
    }

    // MARK: - Per-Display Controls

    func pauseWallpaper(
        on displayID: DisplayID
    ) {
        wallpaperEngine
            .pauseDisplay(
                displayID
            )
    }

    func resumeWallpaper(
        on displayID: DisplayID
    ) {
        wallpaperEngine
            .resumeDisplay(
                displayID
            )
    }

    // MARK: - Configuration

    func setScalingMode(
        _ mode: WallpaperScalingMode,
        for wallpaperID: UUID
    ) {
        do {
            let wallpaper =
                try wallpaperLibrary
                    .updateScalingMode(
                        mode,
                        for: wallpaperID
                    )

            wallpaperEngine
                .updateWallpaper(
                    wallpaper
                )
        } catch {
            presentError(
                title: "Could Not Update Wallpaper",
                message: error.localizedDescription
            )
        }
    }

    // MARK: - Persistence

    private func restorePersistedAssignments() {
        let matches =
            DisplayReconnectMatcher.match(
                assignments:
                    wallpaperLibrary.assignments,
                currentDisplays:
                    wallpaperEngine.displays
            )

        for match in matches {
            guard let wallpaper =
                wallpaperLibrary.wallpaper(
                    withID:
                        match.assignment.wallpaperID
                )
            else {
                continue
            }

            _ = wallpaperEngine
                .assignWallpaper(
                    wallpaper,
                    to: match.display.id
                )

            do {
                try wallpaperLibrary
                    .refreshDisplayIdentity(
                        for: match.assignment,
                        using: match.display
                    )
            } catch {
                Logger.storage.error(
                    "Could not refresh display identity: \(error.localizedDescription, privacy: .public)"
                )
            }
        }

        if wallpaperEngine.state
            == .stopped,
            wallpaperEngine.hasAnyWallpaperAssignment {
            _ = wallpaperEngine.start()
        }
    }


    // MARK: - Thumbnails

    private func generateMissingThumbnails() async {
        for wallpaper in wallpaperLibrary.wallpapers {
            let thumbnailURL =
                wallpaperStorage.thumbnailURL(
                    for: wallpaper.id
                )

            guard !FileManager.default.fileExists(
                atPath: thumbnailURL.path
            ) else {
                continue
            }

            do {
                try await videoThumbnailGenerator.generate(
                    from: wallpaperStorage.assetURL(
                        for: wallpaper
                    ),
                    to: thumbnailURL
                )
            } catch {
                Logger.storage.warning(
                    "Could not generate missing thumbnail for \(wallpaper.displayName, privacy: .public): \(error.localizedDescription, privacy: .public)"
                )
            }
        }
    }

    // MARK: - Errors

    private func presentError(
        title: String,
        message: String
    ) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(
            withTitle: "OK"
        )
        alert.runModal()
    }

    // MARK: - Debug

    func runLifecycleStressTest() {
        Logger.engine.info(
            "Starting 20-cycle lifecycle stress test"
        )

        guard wallpaperEngine
            .hasAnyWallpaperAssignment
        else {
            Logger.engine.warning(
                "Lifecycle test requires at least one wallpaper assignment"
            )
            return
        }

        wallpaperEngine.stop()

        for iteration in 1...20 {
            Logger.engine.debug(
                "Lifecycle test iteration \(iteration)"
            )

            _ = wallpaperEngine.start()
            wallpaperEngine.pause()
            wallpaperEngine.resume()
            wallpaperEngine.stop()
        }

        Logger.engine.info(
            "20-cycle lifecycle stress test completed"
        )
    }
}
