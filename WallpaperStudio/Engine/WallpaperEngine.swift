import Combine
import Foundation
import OSLog
import Cocoa

@MainActor
final class WallpaperEngine: ObservableObject {

    private let displayManager: DisplayManager
    private let wallpaperStorage: WallpaperStorage
    private let showSession: (WallpaperDisplaySession) -> Void

    private let systemMonitor = SystemStateMonitor()
    private let defaults: UserDefaults
    private static let profilesKey = "performanceProfiles"
    @Published private(set) var profiles: PerformanceProfiles

    @Published private(set) var pausedApps: [String: String]
    @Published private(set) var respectReduceMotion: Bool
    @Published private(set) var showClock: Bool

    private var displaySessions:
        [DisplayID: WallpaperDisplaySession] = [:]


    var onPolicyChange: (() -> Void)?
    var onDisplayTopologyChange:
        (@MainActor ([DisplayDescriptor]) -> Void)?

    @Published
    private(set) var displays:
        [DisplayDescriptor] = []

    @Published
    private(set) var wallpaperAssignments:
        [DisplayID: Wallpaper] = [:]

    @Published
    private(set) var pausedDisplayIDs:
        Set<DisplayID> = []

    @Published
    private(set) var state: WallpaperEngineState = .stopped


    @Published private(set) var playbackErrors: [DisplayID: String] = [:]

    @Published private(set) var previewPolicy: PerformancePolicy = .active(.fps30)

    private var fullscreenDisplays: Set<DisplayID> = []

    var hasAnyWallpaperAssignment: Bool {
        !wallpaperAssignments.isEmpty
    }

    init(
        displayManager: DisplayManager = DisplayManager(),
        wallpaperStorage: WallpaperStorage = WallpaperStorage(),
        defaults: UserDefaults = .standard,
        showSession: @escaping (WallpaperDisplaySession) -> Void = { $0.show() }
    ) {
        self.showSession = showSession
        self.displayManager = displayManager
        self.wallpaperStorage = wallpaperStorage

        self.defaults = defaults
        pausedApps = defaults.dictionary(forKey: "pausedApps") as? [String: String] ?? [:]
        respectReduceMotion = defaults.object(forKey: "respectReduceMotion") as? Bool ?? true
        showClock = defaults.bool(forKey: "desktopClock")
        profiles = defaults.data(forKey: Self.profilesKey)
            .flatMap { try? JSONDecoder().decode(PerformanceProfiles.self, from: $0) }
            ?? PerformanceProfiles()
        systemMonitor.onChange = { [weak self] in self?.refreshPlayback() }

        displayManager.onTopologyChange = {
            [weak self] change in

            self?.handleTopologyChange(
                change
            )
        }

        Logger.engine.info(
            "WallpaperEngine initialized"
        )
    }

    // MARK: - Display Discovery

    func startSystemMonitoring() { systemMonitor.start() }

    func startDisplayMonitoring() {
        startSystemMonitoring()
        displayManager.start()

        displays = displayManager.displays
    }

    // MARK: - Wallpaper Assignment

    @discardableResult
    func assignWallpaper(
        _ wallpaper: Wallpaper,
        to displayID: DisplayID,
        retryFailure: Bool = true
    ) -> Bool {
        guard displays.contains(where: { $0.id == displayID }) else { return false }

        var wallpaper = wallpaper
        if wallpaper.type == .video, let crop = displayVideoCrop?(wallpaper.id, displayID) {
            var appearance = wallpaper.videoAppearance
            appearance.zoom = crop
            wallpaper.videoOverride = appearance
        }
        if let mode = displayScalingOverride?(wallpaper.id, displayID) { wallpaper.scalingMode = mode }
        if wallpaper.type == .aurora, let override = displayAuroraOverride?(wallpaper.id, displayID) {
            wallpaper.auroraOverride = override
        }
        if let current = wallpaperAssignments[displayID], current.hasSameMedia(as: wallpaper),
           current.videoAppearance.loop == wallpaper.videoAppearance.loop {
            if current != wallpaper {
                wallpaperAssignments[displayID] = wallpaper
                if current.scalingMode != wallpaper.scalingMode {
                    displaySessions[displayID]?.setScalingMode(wallpaper.scalingMode)
                }
                if current.webProperties != wallpaper.webProperties {
                    displaySessions[displayID]?.setWebProperties(wallpaper.webProperties)
                }
                if current.videoAppearance != wallpaper.videoAppearance {
                    displaySessions[displayID]?.setVideoAppearance(wallpaper.videoAppearance)
                }
                if current.auroraSettings != wallpaper.auroraSettings {
                    displaySessions[displayID]?.setAuroraSettings(wallpaper.auroraSettings)
                }
            }
            if retryFailure, playbackErrors[displayID] != nil {
                playbackErrors[displayID] = nil
                if state != .stopped { replaceSession(for: displayID) }
            }
            return true
        }

        // Coverage belongs to the display and survives a change of renderer.
        playbackErrors[displayID] = nil
        wallpaperAssignments[displayID] = wallpaper

        Logger.engine.info(
            "Assigned \(wallpaper.displayName, privacy: .public) to display \(displayID.rawValue, privacy: .public)"
        )

        if state != .stopped {
            replaceSession(
                for: displayID
            )
        }

        return true
    }

    func hasSession(for display: DisplayID, wallpaperID: UUID) -> Bool {
        wallpaperAssignments[display]?.id == wallpaperID && displaySessions[display] != nil && playbackErrors[display] == nil
    }

    private var viewports: [DisplayID: CGRect] = [:]
    var displayVideoCrop: ((UUID, DisplayID) -> Double?)?
    var displayScalingOverride: ((UUID, DisplayID) -> WallpaperScalingMode?)?

    func setViewports(_ frames: [DisplayID: CGRect]) {
        viewports = frames
        for (display, session) in displaySessions { session.setViewport(frames[display]) }
    }

    var displayAuroraOverride: ((UUID, DisplayID) -> AuroraSettings?)?

    func updateWallpaper(_ wallpaper: Wallpaper) {
        for (display, item) in wallpaperAssignments where item.id == wallpaper.id {
            assignWallpaper(wallpaper, to: display, retryFailure: false)
        }
    }

    func clearWallpaper(
        for displayID: DisplayID
    ) {
        fullscreenDisplays.remove(displayID)
        playbackErrors[displayID] = nil
        wallpaperAssignments.removeValue(
            forKey: displayID
        )

        pausedDisplayIDs.remove(
            displayID
        )

        if let session =
            displaySessions.removeValue(
                forKey: displayID
            ) {

            session.stop()
        }

        Logger.engine.info(
            "Cleared wallpaper assignment for display \(displayID.rawValue, privacy: .public)"
        )
    }

    // MARK: - Global Lifecycle

    @discardableResult
    func start() -> Bool {
        guard state == .stopped else {
            Logger.engine.debug(
                "Start ignored because engine is already \(self.state.rawValue, privacy: .public)"
            )
            return true
        }

        startDisplayMonitoring()

        guard hasAnyWallpaperAssignment else {
            Logger.engine.warning(
                "Start ignored because no wallpapers have been assigned"
            )
            return false
        }

        Logger.engine.info(
            "Starting wallpaper engine for \(self.displays.count) display(s)"
        )

        createMissingSessions(
            for: displays,
            globalPlaybackEnabled: true
        )

        guard !displaySessions.isEmpty else {
            Logger.engine.error(
                "Wallpaper engine could not create any display sessions"
            )
            return false
        }

        state = .running

        Logger.engine.info(
            "Wallpaper engine started with \(self.displaySessions.count) session(s)"
        )

        return true
    }

    func pause() {
        guard state == .running else {
            return
        }

        state = .paused

        refreshPlayback()

        Logger.engine.info(
            "Wallpaper engine paused"
        )
    }

    func resume() {
        guard state == .paused else {
            return
        }

        state = .running

        refreshPlayback()

        Logger.engine.info(
            "Wallpaper engine resumed"
        )
    }

    func stop() {
        guard state != .stopped else {
            return
        }

        Logger.engine.info(
            "Stopping wallpaper engine"
        )

        for session in displaySessions.values {
            session.stop()
        }

        displaySessions.removeAll()
        fullscreenDisplays.removeAll()
        pausedDisplayIDs.removeAll()

        state = .stopped

        Logger.engine.info(
            "Wallpaper engine stopped"
        )
    }

    func shutdown() {
        stop()

        onDisplayTopologyChange = nil
        displayManager.onTopologyChange = nil
        displayManager.stop()
        systemMonitor.stop()

        Logger.engine.info(
            "Wallpaper engine shut down"
        )
    }

    // MARK: - Per-Display Lifecycle

    func pauseDisplay(
        _ displayID: DisplayID
    ) {
        guard wallpaperAssignments[displayID] != nil else { return }

        guard pausedDisplayIDs.insert(
            displayID
        ).inserted else {
            return
        }

        displaySessions[displayID]?.apply(.paused)
        onPolicyChange?()

        Logger.engine.info(
            "Paused wallpaper on display \(displayID.rawValue, privacy: .public)"
        )
    }

    func resumeDisplay(
        _ displayID: DisplayID
    ) {
        guard pausedDisplayIDs.remove(
            displayID
        ) != nil else {
            return
        }

        displaySessions[displayID]?.apply(policy(for: displayID))
        onPolicyChange?()

        Logger.engine.info(
            "Resumed wallpaper on display \(displayID.rawValue, privacy: .public)"
        )
    }

    func setProfile(_ profile: PerformanceProfile?, for display: DisplayID?) {
        if let display {
            profiles.overrides[display.rawValue] = profile
        } else if let profile {
            profiles.global = profile
        }
        saveProfiles()
    }

    // A deliberate change in global settings also covers dormant display overrides.
    func setLowPowerPreference(_ enabled: Bool) {
        profiles.global.pauseInLowPowerMode = enabled
        for key in Array(profiles.overrides.keys) {
            profiles.overrides[key]?.pauseInLowPowerMode = enabled
        }
        saveProfiles()
    }

    func setPausedApp(_ id: String, name: String?) {
        pausedApps[id] = name
        defaults.set(pausedApps, forKey: "pausedApps")
        refreshPlayback()
    }

    func setRespectReduceMotion(_ value: Bool) {
        respectReduceMotion = value
        defaults.set(value, forKey: "respectReduceMotion")
        refreshPlayback()
    }

    private var clockVisible: Bool {
        let system = systemMonitor.state
        return showClock && !system.systemAsleep && !system.screensAsleep && !system.sessionInactive
    }

    func setShowClock(_ value: Bool) {
        showClock = value
        defaults.set(value, forKey: "desktopClock")
        for session in displaySessions.values { session.setClockVisible(clockVisible) }
    }

    private func saveProfiles() {
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: Self.profilesKey)
        }
        refreshPlayback()
    }

    func restoreDisplayPreferences(from previous: DisplayID, to current: DisplayID) {
        guard previous != current else { return }
        if pausedDisplayIDs.remove(previous) != nil {
            pausedDisplayIDs.insert(current)
        }
        if let former = profiles.overrides[previous.rawValue] {
            let profile = profiles.overrides[current.rawValue] ?? former
            profiles.overrides[previous.rawValue] = nil
            setProfile(profile, for: current)
        }
        displaySessions[current]?.apply(policy(for: current))
    }

    func updateFullscreenCoverage(_ covered: Set<DisplayID>) {
        let connected = covered.intersection(displays.map(\.id)).intersection(wallpaperAssignments.keys)
        let changed = fullscreenDisplays.symmetricDifference(connected)
        fullscreenDisplays = connected
        if !changed.isEmpty { onPolicyChange?() }
        for id in changed {
            displaySessions[id]?.apply(policy(for: id))
        }
    }

    func policy(for display: DisplayID, enabled: Bool? = nil) -> PerformancePolicy {
        PerformancePolicy.evaluate(system: systemMonitor.state, profile: profiles.profile(for: display),
                                   globalPlaybackEnabled: enabled ?? (state == .running),
                                   displayPaused: pausedDisplayIDs.contains(display),
                                   fullscreenCovered: fullscreenDisplays.contains(display),
                                   pauseForApp: systemMonitor.state.frontmostApp.flatMap { pausedApps[$0] } != nil,
                                   respectReduceMotion: respectReduceMotion)
    }

    private func refreshPlayback() {
        let preview = PerformancePolicy.evaluate(
            system: systemMonitor.state, profile: PerformanceProfile(frameRate: .fps30),
            globalPlaybackEnabled: true, displayPaused: false, respectReduceMotion: respectReduceMotion
        )
        onPolicyChange?()
        if previewPolicy != preview { previewPolicy = preview }
        for (display, session) in displaySessions {
            session.setClockVisible(clockVisible)
            session.apply(policy(for: display))
        }
    }

    // MARK: - Topology

    func handleTopologyChange(
        _ change: DisplayTopologyChange
    ) {
        displays = change.current

        Logger.engine.info(
            "Handling display topology change"
        )

        let connectedIDs =
            Set(
                change.current.map(
                    \.id
                )
            )

        let disconnectedIDs =
            wallpaperAssignments.keys
                .filter {
                    !connectedIDs.contains(
                        $0
                    )
                }

        for displayID in disconnectedIDs {
            displaySessions.removeValue(forKey: displayID)?.stop()
            playbackErrors[displayID] = nil

            wallpaperAssignments.removeValue(
                forKey: displayID
            )

            Logger.engine.info(
                "Removed wallpaper session for disconnected display \(displayID.rawValue, privacy: .public)"
            )
        }

        updateFullscreenCoverage([])
        if state != .stopped {
            reconcileSessions(with: change.current)
        }
        onDisplayTopologyChange?(change.current)
    }

    private func reconcileSessions(with currentDisplays: [DisplayDescriptor]) {
        for display in currentDisplays {
            guard let session = displaySessions[display.id],
                  let screen = displayManager.screen(for: display.id) else { continue }
            session.update(display: display, screen: screen)
        }
        createMissingSessions(for: currentDisplays, globalPlaybackEnabled: state == .running)
    }

    // MARK: - Sessions

    private func createMissingSessions(
        for currentDisplays: [DisplayDescriptor],
        globalPlaybackEnabled: Bool
    ) {
        for display in currentDisplays {
            guard displaySessions[
                display.id
            ] == nil else {
                continue
            }

            guard playbackErrors[display.id] == nil else { continue }
            createSession(
                for: display,
                globalPlaybackEnabled:
                    globalPlaybackEnabled
            )
        }
    }

    private func replaceSession(
        for displayID: DisplayID
    ) {
        guard let display =
            displays.first(
                where: {
                    $0.id == displayID
                }
            )
        else {
            return
        }

        if let oldSession =
            displaySessions.removeValue(
                forKey: displayID
            ) {

            oldSession.stop()
        }

        createSession(
            for: display,
            globalPlaybackEnabled:
                state == .running
        )
    }

    private func preparedSession(_ wallpaper: Wallpaper, for display: DisplayDescriptor) throws -> WallpaperDisplaySession {
        guard let screen = displayManager.screen(for: display.id) else { throw LibraryActionError.unavailable }
        let source = try WallpaperSource(wallpaper, assetURL: wallpaperStorage.assetURL(for:))
        let session = try WallpaperDisplaySession(
            display: display, screen: screen, source: source, scalingMode: wallpaper.scalingMode
        )
        session.setClockVisible(clockVisible)
        session.onFailure = { [weak self, weak session] message in
            guard let self, let session, self.displaySessions[display.id] === session else { return }
            self.recordFailure(message, display: display, keepFallback: source == .bundledWebDemo)
        }
        if wallpaper.type == .web { session.setWebProperties(wallpaper.webProperties) }
        if wallpaper.type == .video { session.setVideoAppearance(wallpaper.videoAppearance) }
        if wallpaper.type == .aurora { session.setAuroraSettings(wallpaper.auroraSettings) }
        return session
    }

    func install(_ wallpaper: Wallpaper, assignment: WallpaperDisplayAssignment, on display: DisplayDescriptor,
                 persist: () throws -> Void) throws {
        let item = assignment.applyingAppearance(to: wallpaper)
        let session = try preparedSession(item, for: display)
        do { try persist() } catch { session.stop(); throw error }
        let id = display.id
        wallpaperAssignments[id] = item
        if state == .stopped { state = .running }
        present(session, on: id, viewport: nil, enabled: state == .running)
    }

    private func present(_ session: WallpaperDisplaySession, on id: DisplayID, viewport: CGRect?, enabled: Bool) {
        displaySessions.updateValue(session, forKey: id)?.stop()
        playbackErrors[id] = nil
        session.setViewport(viewport)
        showSession(session)
        session.apply(policy(for: id, enabled: enabled))
    }

    /// Prepare windows offscreen. A constructor or persistence failure leaves the visible layout intact.
    func applyLayout(_ items: [DisplayID: Wallpaper], viewports frames: [DisplayID: CGRect],
                     persist: () throws -> Void) throws {
        var prepared: [DisplayID: WallpaperDisplaySession] = [:]
        do {
            for (id, item) in items where wallpaperAssignments[id] != item || !hasSession(for: id, wallpaperID: item.id) {
                guard let display = displays.first(where: { $0.id == id }) else { throw LibraryActionError.unavailable }
                prepared[id] = try preparedSession(item, for: display)
            }
            try persist()
        } catch {
            for session in prepared.values { session.stop() }
            throw error
        }
        for id in Array(wallpaperAssignments.keys) where items[id] == nil { clearWallpaper(for: id) }
        wallpaperAssignments = items
        if state == .stopped && !items.isEmpty { state = .running }
        for (id, session) in prepared {
            present(session, on: id, viewport: frames[id], enabled: state == .running)
        }
        setViewports(frames)
        if items.isEmpty { stop() }
    }

    private func createSession(
        for display: DisplayDescriptor,
        globalPlaybackEnabled: Bool
    ) {
        guard let wallpaper = wallpaperAssignments[display.id] else { return }

        do {
            let session = try preparedSession(wallpaper, for: display)
            present(session, on: display.id, viewport: viewports[display.id], enabled: globalPlaybackEnabled)

            Logger.engine.info(
                """
                Created wallpaper session for \
                \(display.name, privacy: .public) using \
                \(wallpaper.displayName, privacy: .public)
                """
            )
        } catch {
            recordFailure(error.localizedDescription, display: display)
        }
    }

    private func recordFailure(_ message: String, display: DisplayDescriptor, keepFallback: Bool = false) {
        if !keepFallback { displaySessions.removeValue(forKey: display.id)?.stop() }
        playbackErrors[display.id] = "\(display.name): \(message) Reapply to retry."
        Logger.engine.error("Playback failed on \(display.name, privacy: .public): \(message, privacy: .public). Reapply to retry.")
    }

    func assetsDidDisappear(_ ids: Set<UUID>) {
        for display in displays {
            guard let wallpaper = wallpaperAssignments[display.id], ids.contains(wallpaper.id),
                  playbackErrors[display.id] == nil else { continue }
            recordFailure("The managed file for \(wallpaper.displayName) is missing.", display: display)
        }
    }

}
