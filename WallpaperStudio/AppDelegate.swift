import Cocoa
import OSLog
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let wallpaperStorage: WallpaperStorage
    let wallpaperLibrary: WallpaperLibrary
    let wallpaperEngine: WallpaperEngine

    private let videoThumbnailGenerator = VideoThumbnailGenerator()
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
        wallpaperLibrary = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        wallpaperEngine = WallpaperEngine(wallpaperStorage: storage)
        super.init()
        wallpaperEngine.displayAuroraOverride = { [weak library = wallpaperLibrary] id, display in
            library?.assignments.first {
                $0.wallpaperID == id && $0.displayIdentity.persistentID == display.rawValue
            }?.auroraOverride
        }
    }

    // Session resignation can arrive before didFinishLaunching for an inactive login.
    func applicationWillFinishLaunching(_ notification: Notification) {
        guard !isTestHost else { return }
        wallpaperEngine.startSystemMonitoring()
    }

    private var isTestHost: Bool {
        ProcessInfo.processInfo.environment["WALLPAPER_STUDIO_TEST_HOST"] == "1"
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !isTestHost else { return }
        Logger.app.info("Application finished launching")

        do {
            try wallpaperStorage.prepareDirectories()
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
        if wallpaperLibrary.state.schemaVersion > WallpaperLibraryState.currentSchemaVersion {
            presentError(title: "Newer Library", message: WallpaperLibraryError.newerLibrary.localizedDescription)
            return
        }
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
            if let transfer = try? packageTransfer() {
                await wallpaperLibrary.loadMissingCredits(using: transfer)
            }
            await generateMissingThumbnails()
        }

        wallpaperEngine.startDisplayMonitoring()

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

    func applicationWillTerminate(_ notification: Notification) {
        Logger.app.info("Wallpaper Studio is terminating")

        wallpaperEngine.shutdown()
        #if DEBUG
        fullscreenPolicyMonitor?.stop()
        fullscreenPolicyMonitor = nil
        fullscreenExperiment?.cancel()
        fullscreenExperiment = nil
        #endif
        wallpaperLibrary.transferTask?.cancel()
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

    func applyWallpaper(_ id: UUID, to displayID: DisplayID) {
        do {
            guard let wallpaper = wallpaperLibrary.wallpaper(withID: id) else {
                throw WallpaperLibraryError.wallpaperNotFound
            }
            guard let display = wallpaperEngine.displays.first(where: { $0.id == displayID }) else {
                throw WallpaperLibraryError.displayNotFound
            }
            try wallpaperLibrary.assign(wallpaperID: id, to: display)
            guard wallpaperEngine.assignWallpaper(wallpaper, to: displayID) else { return }
            if wallpaperEngine.state == .stopped { _ = wallpaperEngine.start() }
            guard wallpaperEngine.hasSession(for: displayID, wallpaperID: id) else { return }
            do { try wallpaperLibrary.recordApplication(id) }
            catch { Logger.storage.error("Could not save recent wallpapers: \(error.localizedDescription)") }
        } catch {
            presentError(title: "Could Not Apply Wallpaper", message: error.localizedDescription)
        }
    }

    func removeWallpaper(_ id: UUID) {
        do {
            let removed = try wallpaperLibrary.remove(wallpaperID: id)
            for (display, item) in wallpaperEngine.wallpaperAssignments where item.id == id {
                wallpaperEngine.clearWallpaper(for: display)
            }
            if !wallpaperEngine.hasAnyWallpaperAssignment { wallpaperEngine.stop() }
            do { try wallpaperLibrary.removeFiles(for: removed, in: wallpaperStorage) }
            catch {
                presentError(title: "Managed Files Retained",
                             message: "The wallpaper was removed. Some managed files could not be deleted.")
            }
        } catch {
            presentError(title: "Could Not Remove Wallpaper", message: error.localizedDescription)
        }
    }

    func clearWallpaper(for displayID: DisplayID) {
        do {
            guard let display = wallpaperEngine.displays.first(where: { $0.id == displayID }) else {
                throw WallpaperLibraryError.displayNotFound
            }
            try wallpaperLibrary.clearAssignment(for: display)
            wallpaperEngine.clearWallpaper(for: displayID)
            if !wallpaperEngine.hasAnyWallpaperAssignment { wallpaperEngine.stop() }
        } catch {
            presentError(title: "Could Not Clear Wallpaper", message: error.localizedDescription)
        }
    }

    func setScalingMode(_ mode: WallpaperScalingMode, for id: UUID) {
        do {
            wallpaperEngine.updateWallpaper(try wallpaperLibrary.updateScalingMode(mode, for: id))
        } catch {
            presentError(title: "Could Not Update Wallpaper", message: error.localizedDescription)
        }
    }

    private func restorePersistedAssignments() {
        let matches = DisplayReconnectMatcher.match(
            assignments: wallpaperLibrary.assignments, currentDisplays: wallpaperEngine.displays
        )
        for match in matches {
            let assignment = match.assignment
            guard let wallpaper = wallpaperLibrary.wallpaper(withID: assignment.wallpaperID) else { continue }
            wallpaperEngine.restoreDisplayPreferences(
                from: DisplayID(rawValue: assignment.displayIdentity.persistentID), to: match.display.id
            )
            do { try wallpaperLibrary.refreshDisplayIdentity(for: assignment, using: match.display) }
            catch { Logger.storage.error("Could not refresh display identity: \(error.localizedDescription)") }
            wallpaperEngine.assignWallpaper(wallpaper, to: match.display.id, retryFailure: false)
        }
        if wallpaperEngine.state == .stopped, wallpaperEngine.hasAnyWallpaperAssignment {
            _ = wallpaperEngine.start()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard !isTestHost else { return }
        refreshAssetAvailability()
    }

    private func refreshAssetAvailability() {
        // Each staged file produces directory events. Scan once after the transfer.
        guard wallpaperLibrary.transferTask == nil else { return }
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
        for wallpaper in wallpaperLibrary.wallpapers where wallpaper.type != .aurora && wallpaper.package == nil {
            guard !Task.isCancelled else { return }
            guard let thumbnailURL = try? wallpaperStorage.writableThumbnailURL(for: wallpaper.id) else { continue }

            guard !FileManager.default.fileExists(atPath: thumbnailURL.path) else { continue }

            do {
                let url = try wallpaperStorage.assetURL(for: wallpaper)
                if wallpaper.type == .image {
                    let image = try await StillImageDecoder.shared.decode(url, maxSide: 1280)
                    try Task.checkCancellation()
                    try VideoThumbnailGenerator.encodeJPEG(image).write(to: thumbnailURL, options: .atomic)
                } else {
                    try await videoThumbnailGenerator.generate(from: url, to: thumbnailURL)
                }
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

    private func presentError(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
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

    private func packageTransfer() throws -> WallpaperPackageTransfer {
        guard let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String else {
            throw PackageTransferError.unavailableVersion
        }
        return WallpaperPackageTransfer(storage: wallpaperStorage, appVersion: version)
    }

    func importWallpaper() { chooseImports(packages: false) }
    func importPackage() { chooseImports(packages: true) }

    private func chooseImports(packages: Bool) {
        guard wallpaperLibrary.transferTask == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = !packages
        panel.canChooseDirectories = packages
        panel.treatsFilePackagesAsDirectories = packages
        panel.resolvesAliases = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Import"
        if packages {
            panel.message = "Choose .wallpaperstudio folders."
        } else {
            panel.allowedContentTypes = [.movie, .jpeg, .png, .heic, .heif]
        }
        if panel.runModal() == .OK { importFiles(panel.urls) }
    }

    func importFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard urls.count <= WallpaperImport.limit else {
            presentError(title: "Too Many Items", message: WallpaperImportError.tooMany.localizedDescription)
            return
        }
        performTransfer {
            let report = try await WallpaperImport.run(urls, progress: { self.wallpaperLibrary.importProgress = $0 }) {
                url, kind in
                switch kind {
                case .image:
                    _ = try await self.wallpaperLibrary.importImage(from: url, in: self.wallpaperStorage)
                case .movie:
                    _ = try await self.wallpaperLibrary.importMovie(from: url, in: self.wallpaperStorage)
                case .package:
                    _ = try await self.wallpaperLibrary.importPackage(
                        from: url, using: self.packageTransfer(),
                        approveUpdate: self.confirmUpdate, didCommit: self.wallpaperEngine.updateWallpaper
                    )
                }
            }
            if report.needsSummary {
                self.wallpaperLibrary.importReport = report
            }
        }
    }

    private func confirmUpdate(_ current: Wallpaper, _ incoming: WallpaperPackage) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Update “\(current.title)” to revision \(incoming.revision)?"
        alert.informativeText = "Only continue if you trust this source. The package ID does not verify the author. Your displays and local edits are kept."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Update")
        return alert.runModal() == .alertSecondButtonReturn
    }

    func duplicateWallpaper(_ item: Wallpaper) {
        guard item.type == .video, item.package == nil else { return }
        performTransfer {
            let source = try self.wallpaperStorage.assetURL(for: item)
            _ = try await self.wallpaperLibrary.importMovie(from: source, in: self.wallpaperStorage, duplicating: item)
        }
    }

    func revealWallpaper(_ item: Wallpaper) {
        do {
            let movie = try wallpaperStorage.assetURL(for: item)
            guard FileManager.default.isReadableFile(atPath: movie.path) else { throw WallpaperImportError.unavailable }
            NSWorkspace.shared.activateFileViewerSelecting([item.package == nil ? movie : movie.deletingLastPathComponent()])
        } catch {
            presentError(title: "Could Not Show Wallpaper", message: error.localizedDescription)
        }
    }

    func exportPackage(_ item: Wallpaper) {
        guard wallpaperLibrary.transferTask == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.resolvesAliases = false
        panel.prompt = "Export"
        panel.message = "Choose a folder for the exported package. Existing packages are kept."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        performTransfer {
            let result = try await self.packageTransfer().export(item, to: url)
            NSWorkspace.shared.activateFileViewerSelecting([result])
        }
    }

    private func performTransfer(_ operation: @escaping @MainActor () async throws -> Void) {
        guard wallpaperLibrary.transferTask == nil else { return }
        wallpaperLibrary.transferTask = Task {
            defer {
                wallpaperLibrary.importProgress = nil
                wallpaperLibrary.transferTask = nil
                refreshAssetAvailability()
            }
            do { try await operation() }
            catch is CancellationError { return }
            catch { presentError(title: "Wallpaper Transfer", message: error.localizedDescription) }
        }
    }
}
