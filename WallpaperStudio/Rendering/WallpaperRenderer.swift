import SwiftUI
import AppKit

@MainActor
protocol WallpaperRenderer: AnyObject {
    var view: NSView { get }
    var onFailure: ((String) -> Void)? { get set }
    func apply(_ policy: PerformancePolicy)
    func setScalingMode(_ mode: WallpaperScalingMode)
    func stop()
}

enum WallpaperSource: Hashable, Sendable {
    case bundledWebDemo
    case image(URL)
    case video(URL)
    case aurora

    init(_ item: Wallpaper, assetURL: (Wallpaper) throws -> URL) rethrows {
        switch item.type {
        case .web:
            let entry = try assetURL(item)
            // Even forged library metadata can only select app-owned code. No installed HTML reaches WebKit.
            self = item.bundledWebDemo == true ? .bundledWebDemo :
                .image(entry.deletingLastPathComponent().appendingPathComponent("preview.png"))
        case .image: self = .image(try assetURL(item))
        case .video:
            self = .video(try assetURL(item))
        case .aurora:
            self = .aurora
        }
    }

    @MainActor
    func makeRenderer(for role: WallpaperSurface.Role, frame: CGRect,
                      scaling: WallpaperScalingMode) throws -> any WallpaperRenderer {
        switch self {
        case .bundledWebDemo: return try WebWallpaperRenderer(frame: frame)
        case .image(let url): return StillImageRenderer(url: url, frame: frame, scaling: scaling)
        case .video(let url):
            guard FileManager.default.isReadableFile(atPath: url.path) else { throw VideoImportError.fileNotFound }
            switch role {
            case .desktop: return try VideoWallpaperView(frame: frame, sourceURL: url, scalingMode: scaling)
            case .preview: return VideoPreviewRenderer(url: url, frame: frame)
            }
        case .aurora:
            return try AuroraRenderer(frame: frame)
        }
    }
}

/// A window or inspector owns one surface. A renderer belongs to exactly one surface.
@MainActor
class WallpaperSurface: NSView {
    enum Role { case desktop, preview }

    let role: Role
    var onFailure: ((String) -> Void)?
    private var renderer: (any WallpaperRenderer)?
    private var policy: PerformancePolicy = .paused
    private var stopped = false
    private var clock: NSHostingView<DesktopClock>?

    init(frame: CGRect, role: Role) {
        self.role = role
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { return nil }

    static func ownsDesktop(_ window: NSWindow) -> Bool {
        (window.contentView as? WallpaperSurface)?.role == .desktop
    }

    func install(_ next: any WallpaperRenderer) {
        guard !stopped else { next.stop(); return }
        guard renderer !== next else { return }
        detach()
        renderer = next
        next.onFailure = { [weak self, weak next] message in
            guard let self, let next, self.renderer === next else { return }
            self.onFailure?(message)
        }
        let content = next.view
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        addSubview(content, positioned: .below, relativeTo: clock)
        next.apply(policy)
    }

    func apply(_ next: PerformancePolicy) {
        guard !stopped, next != policy else { return }
        policy = next
        renderer?.apply(next)
    }

    func setClockVisible(_ visible: Bool) {
        guard role == .desktop, !stopped else { return }
        if !visible {
            clock?.removeFromSuperview()
            clock = nil
        } else if clock == nil {
            let overlay = NSHostingView(rootView: DesktopClock())
            overlay.translatesAutoresizingMaskIntoConstraints = false
            addSubview(overlay)
            NSLayoutConstraint.activate([
                overlay.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 40),
                overlay.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -64)
            ])
            clock = overlay
        }
    }

    func setScalingMode(_ mode: WallpaperScalingMode) {
        renderer?.setScalingMode(mode)
    }

    func setViewport(_ canvas: CGRect?) {
        guard let content = renderer?.view, role == .desktop else { return }
        if let aurora = renderer as? AuroraRenderer {
            aurora.setViewport(canvas, bounds: bounds)
            return
        }
        content.autoresizingMask = canvas == nil ? [.width, .height] : []
        content.frame = canvas ?? bounds
    }

    func setWebProperties(_ properties: WebProperties) {
        (renderer as? WebWallpaperRenderer)?.setProperties(properties)
    }

    func setVideoAppearance(_ appearance: VideoAppearance) {
        (renderer as? VideoWallpaperView)?.setAppearance(appearance)
    }

    func setAuroraSettings(_ settings: AuroraSettings) {
        (renderer as? AuroraRenderer)?.setSettings(settings)
    }

    private func detach() {
        guard let current = renderer else { return }
        renderer = nil
        current.onFailure = nil
        current.stop()
        current.view.removeFromSuperview()
    }

    func stop() {
        guard !stopped else { return }
        setClockVisible(false)
        stopped = true
        onFailure = nil
        detach()
    }

    isolated deinit { stop() }
}
