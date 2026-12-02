#if DEBUG
import Foundation

/// One observation, in global Quartz coordinates. No source of playback commands.
enum FullscreenEvidence {
    enum Surface: String, Sendable { case visible, occluded, unavailable }

    struct Display: Equatable, Sendable {
        let id: UInt32
        let bounds: CGRect
        let mirrored: Bool
        let surface: Surface
    }

    struct Window: Sendable {
        let id: UInt32
        let owner: Int32
        let bounds: CGRect
        let normalLevel: Bool
        let alpha: Double
    }

    struct Candidate: Equatable {
        let display: Display
        let owner: Int32
        let window: UInt32
    }

    enum Verdict: Equatable {
        case wallpaperVisible
        case unknown(String)
        case ambiguous(String)
        case candidate(Candidate)

        func diagnostic(previous: Candidate?) -> String {
            switch self {
            case .wallpaperVisible: return "wallpaper-visible"
            case .unknown(let reason): return "unknown/" + reason
            case .ambiguous(let reason): return "ambiguous/" + reason
            case .candidate(let current):
                return previous == current ? "fullscreen-candidate" : "ambiguous/await-repeat"
            }
        }
    }

    static func usable(_ rect: CGRect) -> Bool {
        !rect.isNull && !rect.isInfinite && rect.origin.x.isFinite && rect.origin.y.isFinite &&
            rect.size.width > 0 && rect.size.height > 0 && rect.maxX.isFinite && rect.maxY.isFinite
    }

    private static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        let intersection = a.intersection(b)
        return !intersection.isNull && !intersection.isEmpty
    }

    /// Windows are ordered front to back. A nil list means the snapshot was unusable.
    static func classify(_ display: Display, among displays: [Display], windows: [Window]?,
                         activePID: Int32?, fullscreenPresentation: Bool) -> Verdict {
        guard displays.allSatisfy({ usable($0.bounds) }),
              displays.filter({ $0.id == display.id }) == [display] else { return .unknown("layout") }
        let others = displays.filter { $0.id != display.id }
        guard !display.mirrored, !others.contains(where: { overlaps($0.bounds, display.bounds) })
        else { return .ambiguous("mirrored-or-overlapping") }

        switch display.surface {
        case .visible: return .wallpaperVisible
        case .unavailable: return .unknown("no-observable-wallpaper")
        case .occluded: break
        }
        guard fullscreenPresentation else { return .ambiguous("occlusion-without-fullscreen-signal") }
        guard let activePID, let windows, !windows.isEmpty else { return .unknown("missing-evidence") }
        guard windows.allSatisfy({ usable($0.bounds) && (0...1).contains($0.alpha) }) else {
            return .unknown("invalid-window-metadata")
        }
        guard let front = windows.first(where: { $0.alpha > 0 && overlaps($0.bounds, display.bounds) })
        else { return .unknown("no-intersecting-window") }
        // Require an exact match. Even one uncovered strip can contain visible wallpaper.
        guard front.owner == activePID, front.normalLevel, front.alpha == 1,
              front.bounds == display.bounds else { return .ambiguous("front-window-mismatch") }

        // The presentation bit is process-wide. Avoid attributing a fullscreen Space on B
        // to an edge-to-edge window of the same process on A.
        let activeOnOtherDisplay = windows.contains { window in
            window.owner == activePID && window.alpha > 0 &&
                others.contains { overlaps(window.bounds, $0.bounds) }
        }
        guard !activeOnOtherDisplay else { return .ambiguous("active-app-on-multiple-displays") }
        return .candidate(Candidate(display: display, owner: activePID, window: front.id))
    }
}
#endif
