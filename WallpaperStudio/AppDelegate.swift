import Cocoa
import OSLog
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let wallpaperStorage: WallpaperStorage
    let wallpaperLibrary: WallpaperLibrary
    let wallpaperEngine: WallpaperEngine

    lazy var rotation = WallpaperRotationController(engine: wallpaperEngine, library: wallpaperLibrary)

    private let videoThumbnailGenerator = VideoThumbnailGenerator()
    private var packageChanges: DispatchSourceFileSystemObject?
    private var libraryChanges: DispatchSourceFileSystemObject?
    private var thumbnailChanges: DispatchSourceFileSystemObject?
    private var thumbnailTask: Task<Void, Never>?

    #if DEBUG
    private var fullscreenPolicyMonitor: FullscreenPolicyMonitor?
    private var fullscreenExperiment: Task<Void, Never>?
    #endif

    override convenience init() {
        self.init(storage: WallpaperStorage())
    }

    init(storage: WallpaperStorage, engine: WallpaperEngine? = nil) {
        wallpaperStorage = storage
        wallpaperLibrary = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        wallpaperEngine = engine ?? WallpaperEngine(wallpaperStorage: storage)
        super.init()
        wallpaperEngine.displayVideoCrop = { [weak library = wallpaperLibrary] id, display in
            library?.assignments.first {
                $0.wallpaperID == id && $0.displayIdentity.persistentID == display.rawValue
            }?.videoCrop
        }
        wallpaperEngine.displayScalingOverride = { [weak library = wallpaperLibrary] id, display in
            library?.assignments.first {
                $0.wallpaperID == id && $0.displayIdentity.persistentID == display.rawValue
            }?.scalingOverride
        }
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

            StudioAutomation.shared.fail(error)
            presentError(
                title: "Storage Error",
                message: error.localizedDescription
            )
            return
        }

        wallpaperLibrary.load()
        if wallpaperLibrary.state.schemaVersion > WallpaperLibraryState.currentSchemaVersion {
            StudioAutomation.shared.fail(WallpaperLibraryError.newerLibrary)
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
            await indexMedia()
            await generateMissingThumbnails()
        }

        wallpaperEngine.startDisplayMonitoring()

        wallpaperEngine.onDisplayTopologyChange = {
            [weak self] _ in

            #if DEBUG
            self?.fullscreenPolicyMonitor?.invalidate()
            #endif
            self?.restorePersistedAssignments()
            self?.rotation.refresh()
        }

        restorePersistedAssignments()
        rotation.start()
        StudioAutomation.shared.attach(self)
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

        rotation.stop()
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
        do { try setWallpaper(id, on: displayID) }
        catch { presentError(title: "Could Not Apply Wallpaper", message: error.localizedDescription) }
    }

    func setWallpaper(_ id: UUID, on displayID: DisplayID) throws {
        guard let item = wallpaperLibrary.wallpaper(withID: id),
              !wallpaperLibrary.missingAssetIDs.contains(id) else { throw WallpaperLibraryError.wallpaperNotFound }
        guard let display = wallpaperEngine.displays.first(where: { $0.id == displayID }) else {
            throw WallpaperLibraryError.displayNotFound
        }
        var next = wallpaperLibrary.state
        var assignment = WallpaperDisplayAssignment(displayIdentity: .init(display: display), wallpaperID: id)
        if let index = next.assignments.firstIndex(where: { $0.displayIdentity.persistentID == displayID.rawValue }) {
            let previous = next.assignments[index]
            if previous.wallpaperID == id, previous.span == nil {
                assignment = previous
                assignment.rotation = nil
            }
            next.assignments[index] = assignment
        } else {
            next.assignments.append(assignment)
        }
        next.recentlyApplied.removeAll { $0 == id }
        next.recentlyApplied.insert(id, at: 0)
        next.recentlyApplied = Array(next.recentlyApplied.prefix(WallpaperLibraryState.quickLimit))
        if wallpaperEngine.hasSession(for: displayID, wallpaperID: id) {
            try wallpaperLibrary.commit(next)
            wallpaperEngine.assignWallpaper(item, to: displayID)
        } else {
            try wallpaperEngine.install(item, assignment: assignment, on: display) { try wallpaperLibrary.commit(next) }
        }
        refreshViewports()
    }

    func removeWallpaper(_ id: UUID) {
        removeWallpapers([id])
    }

    func removeWallpapers(_ ids: Set<UUID>) {
        do {
            let removed = try wallpaperLibrary.remove(ids)
            for (display, item) in wallpaperEngine.wallpaperAssignments where ids.contains(item.id) {
                wallpaperEngine.clearWallpaper(for: display)
            }
            if !wallpaperEngine.hasAnyWallpaperAssignment { wallpaperEngine.stop() }
            refreshViewports()
            var cleanupFailed = false
            for item in removed {
                do { try wallpaperLibrary.removeFiles(for: item, in: wallpaperStorage) }
                catch { cleanupFailed = true }
            }
            if cleanupFailed {
                presentError(title: "Managed Files Retained", message: "Some managed files could not be deleted.")
            }
        } catch {
            presentError(title: "Could Not Remove Wallpapers", message: error.localizedDescription)
        }
    }

    func clearWallpaper(for displayID: DisplayID) {
        do {
            guard let display = wallpaperEngine.displays.first(where: { $0.id == displayID }) else {
                throw WallpaperLibraryError.displayNotFound
            }
            try wallpaperLibrary.clearAssignment(for: display)
            wallpaperEngine.clearWallpaper(for: displayID)
            refreshViewports()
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
        refreshViewports()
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

    private func indexMedia() async {
        var measured: [(Wallpaper, MediaFacts)] = []
        for item in wallpaperLibrary.wallpapers where item.mediaFacts == nil && (item.type == .image || item.type == .video) {
            guard !Task.isCancelled else { return }
            if let facts = try? await MediaInspector.shared.facts(for: item, storage: wallpaperStorage) {
                measured.append((item, facts))
            }
        }
        var next = wallpaperLibrary.state
        let indices = Dictionary(next.wallpapers.indices.map { (next.wallpapers[$0].id, $0) },
                                 uniquingKeysWith: { first, _ in first })
        for (item, facts) in measured {
            guard let index = indices[item.id], next.wallpapers[index].hasSameMedia(as: item),
                  next.wallpapers[index].package == item.package else { continue }
            next.wallpapers[index].mediaFacts = facts
        }
        if next != wallpaperLibrary.state {
            do { try wallpaperLibrary.commit(next) }
            catch { Logger.storage.error("Could not save measured media dimensions: \(error.localizedDescription)") }
        }
    }

    func repair(_ item: Wallpaper) {
        guard item.package == nil, wallpaperLibrary.missingAssetIDs.contains(item.id) else { return }
        let panel = NSOpenPanel()
        panel.message = "Choose the original media to restore this wallpaper and its display assignments."
        panel.resolvesAliases = false
        guard panel.runModal() == .OK, let original = panel.url else { return }
        performTransfer {
            let target = try self.wallpaperStorage.assetURL(for: item)
            guard target.pathExtension.lowercased() == original.pathExtension.lowercased() else {
                throw WallpaperImportError.unsupported
            }
            let limit = item.type == .image ? Int64(StillImageDecoder.byteLimit) : WallpaperPackage.totalLimit
            let staged = try await self.wallpaperStorage.importMedia(from: original, wallpaperID: UUID(), byteLimit: limit)
            let url = self.wallpaperStorage.rootURL.appendingPathComponent(staged.relativePath)
            let parent = try LocalDirectory.open(self.wallpaperStorage.libraryURL)
            defer { try? parent.unlinkFile(url.lastPathComponent) }
            if item.type == .image { _ = try await StillImageDecoder.shared.decode(url, maxSide: 256) }
            else { try await VideoImportValidator().validate(url) }
            try Task.checkCancellation()
            guard self.wallpaperLibrary.wallpaper(withID: item.id) == item else { throw LibraryActionError.stale }
            try parent.publish(url.lastPathComponent, as: target.lastPathComponent)
            try? self.wallpaperStorage.removeThumbnail(for: item.id)
            self.wallpaperLibrary.refreshMissingAssets(in: self.wallpaperStorage)
            var next = self.wallpaperLibrary.state
            if let index = next.wallpapers.firstIndex(where: { $0.id == item.id }) {
                next.wallpapers[index].mediaFacts = nil
                try self.wallpaperLibrary.commit(next)
            }
            for (display, assigned) in self.wallpaperEngine.wallpaperAssignments where assigned.id == item.id {
                _ = self.wallpaperEngine.assignWallpaper(item, to: display)
            }
            await self.indexMedia()
            await self.generateMissingThumbnails()
        }
    }

    func revealBackupFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([wallpaperStorage.rootURL])
    }

    private func generateMissingThumbnails() async {
        for wallpaper in wallpaperLibrary.wallpapers where wallpaper.type != .aurora && wallpaper.package == nil {
            guard !Task.isCancelled else { return }
            guard let thumbnailURL = try? wallpaperStorage.writableThumbnailURL(for: wallpaper.id) else { continue }

            guard !FileManager.default.fileExists(atPath: thumbnailURL.path) else { continue }

            do {
                let url = try wallpaperStorage.assetURL(for: wallpaper)
                if wallpaper.type == .image {
                    let jpeg = try await StillImageDecoder.shared.thumbnailJPEG(url)
                    try Task.checkCancellation()
                    try jpeg.write(to: thumbnailURL, options: .atomic)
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
            var report = try await WallpaperImport.run(urls, progress: { self.wallpaperLibrary.importProgress = $0 }) {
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
            await self.indexMedia()
            if report.needsSummary {
                report.retryURLs = report.rows.compactMap { row in
                    guard urls.indices.contains(row.id) else { return nil }
                    switch row.outcome {
                    case .failed, .cancelled: return urls[row.id]
                    default: return nil
                    }
                }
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
            await self.indexMedia()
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

    @discardableResult
    func exportPackage(_ item: Wallpaper, videoOptions: VideoPackageOptions?) -> Bool {
        guard wallpaperLibrary.transferTask == nil,
              let current = wallpaperLibrary.wallpaper(withID: item.id), current.hasSameMedia(as: item) else { return false }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.resolvesAliases = false
        panel.prompt = "Export"
        panel.message = "Choose a folder for the exported package. Existing packages are kept."
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        performTransfer {
            let result = try await self.packageTransfer().export(current, to: url, videoOptions: videoOptions)
            NSWorkspace.shared.activateFileViewerSelecting([result])
        }
        return true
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

enum DisplayLayoutCommand {
    case clone(UUID), span(UUID), profile(UUID), restore, clearConnected
    case scale(DisplayID, WallpaperScalingMode?), crop(DisplayID, Double?)
}

extension AppDelegate {
    private func spanFrames(_ matches: [RestoredDisplayAssignment]) -> [DisplayID: CGRect] {
        guard SpanGeometry.enabled else { return [:] }
        let groups = Dictionary(grouping: matches.filter { $0.assignment.span != nil }, by: { $0.assignment.span })
        var frames: [DisplayID: CGRect] = [:]
        for (membership, group) in groups {
            guard let membership, group.count == membership.count,
                  Set(group.map { $0.assignment.wallpaperID }).count == 1,
                  let id = group.first?.assignment.wallpaperID,
                  let item = wallpaperLibrary.wallpaper(withID: id), item.type != .web,
                  let canvas = SpanGeometry.viewports(group.map(\.display)) else { continue }
            frames.merge(canvas) { _, next in next }
        }
        return frames
    }

    private func refreshViewports() {
        wallpaperEngine.setViewports(spanFrames(DisplayReconnectMatcher.match(
            assignments: wallpaperLibrary.assignments, currentDisplays: wallpaperEngine.displays)))
    }

    func cloneOnConnectedDisplays(_ id: UUID) {
        do { try changeLayout(.clone(id)) }
        catch { presentError(title: "Could Not Apply Layout", message: error.localizedDescription) }
    }

    func changeLayout(_ command: DisplayLayoutCommand) throws {
        let displays = wallpaperEngine.displays
        var next = wallpaperLibrary.state
        let previous = next.assignments
        let currentMatches = DisplayReconnectMatcher.match(assignments: previous, currentDisplays: displays)
        let connected = Set(displays.map { $0.id.rawValue } + currentMatches.map { $0.assignment.displayIdentity.persistentID })
        switch command {
        case .clearConnected:
            next.assignments.removeAll { connected.contains($0.displayIdentity.persistentID) }
        case .profile(let id):
            guard let profile = next.displayProfiles.first(where: { $0.id == id }) else { throw LibraryActionError.selection }
            next.assignments = profile.assignments
        case .restore:
            guard let saved = next.previousLayout else { throw LibraryActionError.unavailable }
            next.assignments = saved
        case let .crop(display, crop):
            guard let index = next.assignments.firstIndex(where: { $0.displayIdentity.persistentID == display.rawValue }),
                  next.assignments[index].span == nil, crop.map({ (1...3).contains($0) }) ?? true else {
                throw LibraryActionError.selection
            }
            next.assignments[index].videoCrop = crop
        case let .scale(display, mode):
            guard let index = next.assignments.firstIndex(where: { $0.displayIdentity.persistentID == display.rawValue }) else {
                throw LibraryActionError.selection
            }
            guard next.assignments[index].span == nil else { throw LibraryActionError.layout }
            next.assignments[index].scalingOverride = mode
        case .clone(let id), .span(let id):
            guard let item = wallpaperLibrary.wallpaper(withID: id), !displays.isEmpty else { throw LibraryActionError.unavailable }
            var span: SpanMembership?
            if case .span = command {
                guard SpanGeometry.enabled, item.type != .web, SpanGeometry.viewports(displays) != nil else { throw LibraryActionError.layout }
                span = .init(id: UUID(), count: displays.count)
            }
            next.assignments.removeAll { connected.contains($0.displayIdentity.persistentID) }
            next.recentlyApplied.removeAll { $0 == id }
            next.recentlyApplied.insert(id, at: 0)
            next.recentlyApplied = Array(next.recentlyApplied.prefix(WallpaperLibraryState.quickLimit))
            next.assignments += displays.map { display in
                var assignment = WallpaperDisplayAssignment(displayIdentity: .init(display: display), wallpaperID: id)
                assignment.span = span
                return assignment
            }
        }
        guard next.assignments != previous else { return }
        next.previousLayout = previous
        let matches = DisplayReconnectMatcher.match(assignments: next.assignments, currentDisplays: displays)
        // Normalize only unambiguously matched live displays. Offline identities stay in the snapshot.
        for match in matches {
            if let index = next.assignments.firstIndex(of: match.assignment) {
                next.assignments[index].displayIdentity = DisplayIdentity(display: match.display)
            }
        }
        var items: [DisplayID: Wallpaper] = [:]
        for match in matches {
            guard let item = wallpaperLibrary.wallpaper(withID: match.assignment.wallpaperID),
                  !wallpaperLibrary.missingAssetIDs.contains(item.id) else { throw LibraryActionError.unavailable }
            items[match.display.id] = match.assignment.applyingAppearance(to: item)
        }
        try wallpaperEngine.applyLayout(items, viewports: spanFrames(matches)) { try wallpaperLibrary.commit(next) }
    }
}
