#if DEBUG
import AppKit
import CoreGraphics
import OSLog

@MainActor
enum FullscreenProbe {
    private typealias Evidence = FullscreenEvidence
    private static let log = Logger(subsystem: "io.github.lepusDZ.WallpaperStudio", category: "FullscreenProbe")

    private struct Context: Equatable {
        let displays: [Evidence.Display]
        let activePID: Int32?
        let fullscreen: Bool
    }

    private static func context() -> Context? {
        let surfaces = NSApp.windows.filter { $0.contentView is VideoWallpaperView }
        var displays: [Evidence.Display] = []
        for screen in NSScreen.screens {
            guard let id = screen.cgDirectDisplayID else { return nil }
            let matches = surfaces.filter { $0.screen == screen && $0.frame == screen.frame }
            var surface = Evidence.Surface.unavailable
            if matches.count == 1, let window = matches.first, window.isVisible,
               !window.isMiniaturized, window.isOnActiveSpace {
                surface = window.occlusionState.contains(.visible) ? .visible : .occluded
            }
            displays.append(.init(id: id, bounds: CGDisplayBounds(id),
                                  mirrored: CGDisplayIsInMirrorSet(id) != 0, surface: surface))
        }
        guard !displays.isEmpty else { return nil }
        return Context(displays: displays, activePID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                       fullscreen: NSApp.currentSystemPresentationOptions.contains(.fullScreen))
    }

    // Drops the entire sample on incomplete data. Never skip a possible foreground occluder.
    private nonisolated static func windowList() -> [Evidence.Window]? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID),
              CFArrayGetCount(list) <= 512, let rows = list as? [[String: Any]] else { return nil }
        let normalLevel = CGWindowLevelForKey(.normalWindow)
        var windows: [Evidence.Window] = []
        for row in rows {
            guard let id = row[kCGWindowNumber as String] as? NSNumber,
                  let owner = row[kCGWindowOwnerPID as String] as? NSNumber,
                  let layer = row[kCGWindowLayer as String] as? NSNumber,
                  let alpha = row[kCGWindowAlpha as String] as? NSNumber,
                  let dictionary = row[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary) else { return nil }
            windows.append(.init(id: id.uint32Value, owner: owner.int32Value, bounds: bounds,
                                 normalLevel: layer.int32Value == normalLevel, alpha: alpha.doubleValue))
        }
        return windows
    }

    private static func windows(for state: Context?) async -> [Evidence.Window]? {
        guard let state, state.fullscreen, state.activePID != nil,
              state.displays.contains(where: { $0.surface == .occluded && !$0.mirrored })
        else { return nil }
        return await Task.detached(priority: .utility) { windowList() }.value
    }

    static func candidates() async -> [UInt32: FullscreenEvidence.Candidate] {
        guard let before = context() else { return [:] }
        let windows = await windows(for: before)
        guard !Task.isCancelled, context() == before else { return [:] }
        var result: [UInt32: Evidence.Candidate] = [:]
        for display in before.displays {
            let verdict = Evidence.classify(display, among: before.displays, windows: windows,
                                           activePID: before.activePID, fullscreenPresentation: before.fullscreen)
            if case .candidate(let proof) = verdict { result[display.id] = proof }
        }
        return result
    }

    @MainActor private final class SpaceEpoch { var value: UInt64 = 0 }

    static func run() async {
        let epoch = SpaceEpoch()
        let center = NSWorkspace.shared.notificationCenter
        let token = center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                       object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { epoch.value &+= 1 }
        }
        defer { center.removeObserver(token) }

        var previous: [UInt32: Evidence.Candidate] = [:]
        var previousContext: Context?
        var previousEpoch = epoch.value
        let clock = ContinuousClock()
        var previousTime = clock.now
        log.info("Started 90-sample fullscreen experiment")
        for sample in 1...90 {
            guard !Task.isCancelled else { return }
            let before = context()
            let startEpoch = epoch.value
            // One utility worker and one query at a time. Never queue a backlog.
            let windows = await windows(for: before)
            guard !Task.isCancelled else { return }
            let after = context()
            let now = clock.now
            if before != previousContext || startEpoch != previousEpoch ||
                previousTime.duration(to: now) > .seconds(5) { previous.removeAll() }
            var current: [UInt32: Evidence.Candidate] = [:]
            if let after, before == after, startEpoch == epoch.value {
                for display in after.displays {
                    let verdict = Evidence.classify(display, among: after.displays, windows: windows,
                                                    activePID: after.activePID, fullscreenPresentation: after.fullscreen)
                    if case .candidate(let candidate) = verdict { current[display.id] = candidate }
                    let label = verdict.diagnostic(previous: previous[display.id])
                    log.info("sample=\(sample) display=\(display.id) x=\(Double(display.bounds.minX)) y=\(Double(display.bounds.minY)) surface=\(display.surface.rawValue, privacy: .public) fullscreen=\(after.fullscreen) result=\(label, privacy: .public)")
                }
            } else {
                log.info("sample=\(sample) result=unknown/context-changed-or-unavailable")
            }
            previous = current
            previousContext = after
            previousTime = now
            previousEpoch = epoch.value
            if sample < 90 {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
        log.info("Finished fullscreen experiment")
    }
}
#endif
