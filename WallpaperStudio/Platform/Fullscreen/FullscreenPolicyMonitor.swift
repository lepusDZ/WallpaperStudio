#if DEBUG
import AppKit
import OSLog

/// Live experiment. A Space or app change invalidates all observations. A wallpaper
/// window changing visibility invalidates that display immediately.
@MainActor
final class FullscreenPolicyMonitor {
    typealias Snapshot = [UInt32: FullscreenEvidence.Candidate]
    private let sample: @MainActor () async -> Snapshot
    private let delay: @MainActor (Duration) async throws -> Void
    private let publish: @MainActor (Set<UInt32>) -> Void
    private let log = Logger(subsystem: "io.github.lepusDZ.WallpaperStudio", category: "FullscreenPolicy")
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var presentation: NSKeyValueObservation?
    private(set) var pending: Task<Void, Never>?
    private var generation: UInt64 = 0
    private var held: Snapshot = [:]
    private var stopped = false

    init(sample: @escaping @MainActor () async -> Snapshot = FullscreenProbe.candidates,
         delay: @escaping @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
         publish: @escaping @MainActor (Set<UInt32>) -> Void) {
        self.sample = sample
        self.delay = delay
        self.publish = publish
    }

    func start() {
        guard !stopped, observers.isEmpty else { return }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.screensDidWakeNotification] {
            let token = workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.invalidate() }
            }
            observers.append((workspace, token))
        }
        let center = NotificationCenter.default
        let token = center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                       object: nil, queue: .main) { [weak self] note in
            guard let window = note.object as? NSWindow else { return }
            MainActor.assumeIsolated {
                guard window.contentView is VideoWallpaperView else { return }
                self?.invalidate(display: window.screen?.cgDirectDisplayID)
            }
        }
        observers.append((center, token))
        presentation = NSApp.observe(\.currentSystemPresentationOptions, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.invalidate() }
        }
        invalidate()
    }

    func invalidate(display: UInt32? = nil) {
        guard !stopped else { return }
        generation &+= 1
        if let display {
            setHeld(held.filter { $0.key != display })
        } else {
            setHeld([:])
        }
        guard pending == nil else { return }
        pending = Task { await evaluateChanges() }
    }

    private func evaluateChanges() async {
        defer { pending = nil }
        while !Task.isCancelled {
            let ticket = generation
            do {
                // Coalesce window rearrangements. Keep a single serial worker even if a
                // synchronous Quartz query is still returning from a utility thread.
                try await delay(.seconds(2))
                guard !Task.isCancelled, ticket == generation else { continue }
                let first = await sample()
                guard !Task.isCancelled, ticket == generation else { continue }
                setHeld(held.filter { first[$0.key] == $0.value })
                guard !first.isEmpty else { return }
                try await delay(.seconds(2))
                guard !Task.isCancelled, ticket == generation else { continue }
                let second = await sample()
                guard !Task.isCancelled, ticket == generation else { continue }
                setHeld(first.filter { second[$0.key] == $0.value })
                return
            } catch { return }
        }
    }

    private func setHeld(_ next: Snapshot) {
        let oldIDs = Set(held.keys)
        let newIDs = Set(next.keys)
        held = next
        guard oldIDs != newIDs else { return }
        for id in oldIDs.symmetricDifference(newIDs) {
            log.info("display=\(id) fullscreenHold=\(newIDs.contains(id))")
        }
        publish(newIDs)
    }

    func stop() {
        stopped = true
        generation &+= 1
        pending?.cancel()
        presentation?.invalidate()
        presentation = nil
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        setHeld([:])
    }
}
#endif
