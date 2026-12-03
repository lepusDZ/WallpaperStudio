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


    private var packageChanges: DispatchSourceFileSystemObject?
    private var libraryChanges: DispatchSourceFileSystemObject?
    private var thumbnailChanges: DispatchSourceFileSystemObject?
    private var thumbnailTask: Task<Void, Never>?

    #if DEBUG
    private var fullscreenPolicyMonitor: FullscreenPolicyMonitor?
    private var fullscreenExperiment: Task<Void, Never>?
    #endif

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

    // Session resignation can arrive before didFinishLaunching for an inactive login.
    func applicationWillFinishLaunching(_ notification: Notification) {
        guard !isTestHost else { return }
        wallpaperEngine.startSystemMonitoring()
    }

    private var isTestHost: Bool {
        ProcessInfo.processInfo.environment["WALLPAPER_STUDIO_TEST_HOST"] == "1"
    }

    func applicationDidFinishLaunching(
        _ notification: Notification
    ) {
        guard !isTestHost else { return }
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
            return
        }

        wallpaperLibrary.load()
        packageChanges = observeDirectory(wallpaperStorage.packagesURL) { [weak self] in
            self?.refreshAssetAvailability()
        }
        libraryChanges = observeDirectory(wallpaperStorage.libraryURL) { [weak self] in
            self?.refreshAssetAvailability()
        }
        thumbnailChanges = observeDirectory(wallpaperStorage.thumbnailsURL) { [weak self] in
            self?.wallpaperLibrary.thumbnailsDidRegenerate()
        }
        refreshAssetAvailability()

        thumbnailTask = Task {
            await generateMissingThumbnails()
        }

        wallpaperEngine
            .startDisplayMonitoring()

        wallpaperEngine.onDisplayTopologyChange = {
            [weak self] _ in

            #if DEBUG
            self?.fullscreenPolicyMonitor?.invalidate()
            #endif
            self?.restorePersistedAssignments()
        }

        restorePersistedAssignments()
        checkPackageRecovery()
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if environment["WALLPAPER_STUDIO_FULLSCREEN_POLICY"] == "1" {
            let monitor = FullscreenPolicyMonitor { [weak self] covered in
                guard let engine = self?.wallpaperEngine else { return }
                let matches = engine.displays.filter { covered.contains($0.cgDisplayID) }
                engine.updateFullscreenCoverage(Set(matches.map(\.id)))
            }
            fullscreenPolicyMonitor = monitor
            monitor.start()
        } else if environment["WALLPAPER_STUDIO_FULLSCREEN_PROBE"] == "1" {
            fullscreenExperiment = Task { await FullscreenProbe.run() }
        }
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(
        _ notification: Notification
    ) {
        Logger.app.info(
            "Wallpaper Studio is terminating"
        )

        wallpaperEngine.shutdown()
        #if DEBUG
        fullscreenPolicyMonitor?.stop()
        fullscreenPolicyMonitor = nil
        fullscreenExperiment?.cancel()
        fullscreenExperiment = nil
        #endif
        wallpaperLibrary.packageTask?.cancel()
        packageChanges?.cancel()
        packageChanges = nil
        libraryChanges?.cancel()
        libraryChanges = nil
        thumbnailChanges?.cancel()
        thumbnailChanges = nil
        thumbnailTask?.cancel()
        thumbnailTask = nil
    }

    // MARK: - Wallpaper Assignment

    func importWallpaper() {
        importWallpaper(
            assignTo: nil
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
                try wallpaperLibrary.removeFiles(for: wallpaper, in: wallpaperStorage)
            } catch {
                presentError(title: "Managed Files Retained",
                             message: "The wallpaper was removed from the library. Some managed files could not be deleted.")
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
                    try Task.checkCancellation()
                    try await videoImportValidator.validate(wallpaperStorage.assetURL(for: wallpaper))
                } catch {
                    try wallpaperStorage.removeAsset(for: wallpaper)
                    throw error
                }

                do {
                    try await videoThumbnailGenerator.generate(
                        from: wallpaperStorage.assetURL(
                            for: wallpaper
                        ),
                        to: wallpaperStorage.writableThumbnailURL(
                            for: wallpaper.id
                        )
                    )
                } catch {
                    Logger.storage.warning(
                        "Could not generate thumbnail for \(wallpaper.displayName, privacy: .public): \(error.localizedDescription, privacy: .public)"
                    )
                }

                try wallpaperLibrary.finishImport(wallpaper, in: wallpaperStorage)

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

            wallpaperEngine.restoreDisplayPreferences(
                from: DisplayID(rawValue: match.assignment.displayIdentity.persistentID),
                to: match.display.id
            )

            _ = wallpaperEngine
                .assignWallpaper(
                    wallpaper,
                    to: match.display.id,
                    retryFailure: false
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


    func applicationDidBecomeActive(_ notification: Notification) {
        guard !isTestHost else { return }
        refreshAssetAvailability()
    }

    private func refreshAssetAvailability() {
        wallpaperLibrary.refreshMissingAssets(in: wallpaperStorage)
        wallpaperEngine.assetsDidDisappear(wallpaperLibrary.missingAssetIDs)
    }

    private func observeDirectory(_ url: URL, onWrite: @escaping @MainActor @Sendable () -> Void) -> DispatchSourceFileSystemObject? {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let changes = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: .write, queue: .main
        )
        changes.setEventHandler { MainActor.assumeIsolated { onWrite() } }
        changes.setCancelHandler { close(fd) }
        changes.resume()
        return changes
    }

    // MARK: - Thumbnails

    private func generateMissingThumbnails() async {
        for wallpaper in wallpaperLibrary.wallpapers where wallpaper.package == nil {
            guard !Task.isCancelled else { return }
            guard let thumbnailURL = try? wallpaperStorage.writableThumbnailURL(for: wallpaper.id) else { continue }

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
                if wallpaperLibrary.wallpaper(withID: wallpaper.id) == nil {
                    try? wallpaperStorage.removeThumbnail(for: wallpaper.id)
                }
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

}

extension AppDelegate {
    private func checkPackageRecovery() {
        do {
            guard try wallpaperLibrary.hasInterruptedPackageTransfer(in: wallpaperStorage) else { return }
            let alert = NSAlert()
            alert.messageText = "Check your wallpaper packages"
            alert.informativeText = "Some package files are missing or unlinked. Review the Packages folder and restore missing files from a backup before removing any copies."
            alert.addButton(withTitle: "Show Packages")
            alert.addButton(withTitle: "Later")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(wallpaperStorage.packagesURL)
            }
        } catch {
            presentError(title: "Could Not Check Packages", message: error.localizedDescription)
        }
    }

    func importPackage() { choosePackageFolder(exporting: nil) }
    func exportPackage(_ item: Wallpaper) { choosePackageFolder(exporting: item) }

    private func choosePackageFolder(exporting item: Wallpaper?) {
        guard wallpaperLibrary.packageTask == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = item != nil
        panel.treatsFilePackagesAsDirectories = true
        panel.resolvesAliases = false
        panel.allowsMultipleSelection = false
        panel.prompt = item == nil ? "Import" : "Export"
        panel.message = item == nil ? "Choose a .wallpaperstudio folder." :
            "Choose a folder for the exported package. Existing packages are kept."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            presentError(title: "Package Transfer", message: PackageTransferError.unavailableVersion.localizedDescription)
            return
        }
        let transfer = VideoPackageTransfer(storage: wallpaperStorage, appVersion: version)
        wallpaperLibrary.packageTask = Task { [weak self] in
            guard let self else { return }
            defer { self.wallpaperLibrary.packageTask = nil }
            do {
                if let item {
                    let result = try await transfer.export(item, to: url)
                    NSWorkspace.shared.activateFileViewerSelecting([result])
                } else {
                    _ = try await self.wallpaperLibrary.importPackage(
                        from: url, using: transfer,
                        approveUpdate: { current, incoming in
                            let alert = NSAlert()
                            alert.messageText = "Update “\(current.title)” to revision \(incoming.revision)?"
                            alert.informativeText = "Only continue if you trust this source. The package ID does not verify the author. Your displays and scaling are kept."
                            alert.addButton(withTitle: "Cancel")
                            alert.addButton(withTitle: "Update")
                            return alert.runModal() == .alertSecondButtonReturn
                        },
                        didCommit: { item in
                            let displays = self.wallpaperEngine.wallpaperAssignments.compactMap {
                                $0.value.id == item.id ? $0.key : nil
                            }
                            for display in displays {
                                self.wallpaperEngine.assignWallpaper(item, to: display)
                            }
                            self.refreshAssetAvailability()
                        }
                    )
                }
            } catch is CancellationError {
                return
            } catch {
                self.presentError(title: "Package Transfer", message: error.localizedDescription)
            }
        }
    }
}
