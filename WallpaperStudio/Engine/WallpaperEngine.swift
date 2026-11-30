import Combine
import Foundation
import OSLog
import Cocoa

@MainActor
final class WallpaperEngine: ObservableObject {

    private let displayManager: DisplayManager
    private let wallpaperStorage: WallpaperStorage

    private let systemMonitor = SystemStateMonitor()
    private let defaults: UserDefaults
    private static let profilesKey = "performanceProfiles"
    @Published private(set) var profiles: PerformanceProfiles

    private var displaySessions:
        [DisplayID: WallpaperDisplaySession] = [:]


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

    var hasAnyWallpaperAssignment: Bool {
        !wallpaperAssignments.isEmpty
    }

    init(
        displayManager: DisplayManager = DisplayManager(),
        wallpaperStorage: WallpaperStorage = WallpaperStorage(),
        defaults: UserDefaults = .standard
    ) {
        self.displayManager = displayManager
        self.wallpaperStorage = wallpaperStorage

        self.defaults = defaults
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

    func startDisplayMonitoring() {
        systemMonitor.start()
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
        guard displays.contains(
            where: {
                $0.id == displayID
            }
        ) else {
            Logger.engine.error(
                "Cannot assign wallpaper because display \(displayID.rawValue, privacy: .public) is not connected"
            )
            return false
        }


        if wallpaperAssignments[
            displayID
        ] == wallpaper {
            if retryFailure, state != .stopped, playbackErrors[displayID] != nil {
                replaceSession(for: displayID)
            }
            return true
        }

        wallpaperAssignments[
            displayID
        ] = wallpaper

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

    func updateWallpaper(
        _ wallpaper: Wallpaper
    ) {
        let displayIDs =
            wallpaperAssignments
                .compactMap {
                    displayID, assignedWallpaper in

                    assignedWallpaper.id == wallpaper.id
                    ? displayID
                    : nil
                }

        for displayID in displayIDs {
            wallpaperAssignments[
                displayID
            ] = wallpaper

            displaySessions[
                displayID
            ]?.setScalingMode(
                wallpaper.scalingMode
            )
        }
    }

    func clearWallpaper(
        for displayID: DisplayID
    ) {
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

        displaySessions[displayID]?.setPlaying(false)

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

        displaySessions[displayID]?.setPlaying(policy(for: displayID) != .paused)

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
        displaySessions[current]?.setPlaying(policy(for: current) != .paused)
    }

    func policy(for display: DisplayID, enabled: Bool? = nil) -> PerformancePolicy {
        PerformancePolicy.evaluate(system: systemMonitor.state, profile: profiles.profile(for: display),
                                   globalPlaybackEnabled: enabled ?? (state == .running),
                                   displayPaused: pausedDisplayIDs.contains(display))
    }

    private func refreshPlayback() {
        for (display, session) in displaySessions {
            session.setPlaying(policy(for: display) != .paused)
        }
    }

    // MARK: - Topology

    private func handleTopologyChange(
        _ change: DisplayTopologyChange
    ) {
        displays = change.current

        Logger.engine.info(
            "Handling display topology change"
        )

        if state != .stopped {
            reconcileSessions(
                with: change.current
            )
        }

        onDisplayTopologyChange?(
            change.current
        )
    }

    private func reconcileSessions(
        with currentDisplays: [DisplayDescriptor]
    ) {
        let connectedIDs =
            Set(
                currentDisplays.map(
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

        for display in currentDisplays {
            guard let screen =
                displayManager.screen(
                    for: display.id
                )
            else {
                continue
            }

            if let session =
                displaySessions[
                    display.id
                ] {

                session.update(
                    display: display,
                    screen: screen
                )

                continue
            }

            guard playbackErrors[display.id] == nil, effectiveSource(
                for: display.id
            ) != nil else {
                continue
            }

            createSession(
                for: display,
                screen: screen,
                globalPlaybackEnabled:
                    state == .running
            )
        }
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

            guard effectiveSource(
                for: display.id
            ) != nil else {
                continue
            }

            guard let screen =
                displayManager.screen(
                    for: display.id
                )
            else {
                Logger.display.error(
                    "Could not resolve NSScreen for \(display.id.rawValue, privacy: .public)"
                )
                continue
            }

            createSession(
                for: display,
                screen: screen,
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
            ),
            let screen =
                displayManager.screen(
                    for: displayID
                ),
            effectiveSource(
                for: displayID
            ) != nil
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
            screen: screen,
            globalPlaybackEnabled:
                state == .running
        )
    }

    private func createSession(
        for display: DisplayDescriptor,
        screen: NSScreen,
        globalPlaybackEnabled: Bool
    ) {
        guard let source =
            effectiveSource(
                for: display.id
            )
        else {
            return
        }

        do {
            let session =
                try WallpaperDisplaySession(
                    display: display,
                    screen: screen,
                    sourceURL: source.url,
                    scalingMode: source.scalingMode
                )

            displaySessions[
                display.id
            ] = session

            playbackErrors[display.id] = nil
            session.onFailure = { [weak self, weak session] message in
                guard let self, let session, self.displaySessions[display.id] === session else { return }
                self.recordFailure(message, display: display)
            }
            session.show()
            session.setPlaying(policy(for: display.id, enabled: globalPlaybackEnabled) != .paused)

            Logger.engine.info(
                """
                Created wallpaper session for \
                \(display.name, privacy: .public) using \
                \(source.displayName, privacy: .public)
                """
            )
        } catch {
            recordFailure(error.localizedDescription, display: display)
        }
    }

    private func recordFailure(_ message: String, display: DisplayDescriptor) {
        displaySessions.removeValue(forKey: display.id)?.stop()
        playbackErrors[display.id] = "\(display.name): \(message) Reapply to retry or import a new copy."
        Logger.engine.error("Playback failed on \(display.name, privacy: .public): \(message, privacy: .public). Reapply or reimport the asset.")
    }

    func assetsDidDisappear(_ ids: Set<UUID>) {
        for display in displays {
            guard let wallpaper = wallpaperAssignments[display.id], ids.contains(wallpaper.id),
                  displaySessions[display.id] != nil else { continue }
            recordFailure("The managed file for \(wallpaper.displayName) is missing.", display: display)
        }
    }

    private func effectiveSource(
        for displayID: DisplayID
    ) -> WallpaperSource? {
        guard let wallpaper =
            wallpaperAssignments[
                displayID
            ]
        else {
            return nil
        }

        return WallpaperSource(
            url: wallpaperStorage.assetURL(
                for: wallpaper
            ),
            displayName: wallpaper.displayName,
            scalingMode: wallpaper.scalingMode
        )
    }
}

private struct WallpaperSource {
    let url: URL
    let displayName: String
    let scalingMode: WallpaperScalingMode
}
