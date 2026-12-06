import AppKit
import QuartzCore

@MainActor
final class StillImageRenderer: WallpaperRenderer {
    let view: NSView
    var onFailure: ((String) -> Void)?
    private var loading: Task<Void, Never>?

    init(url: URL, frame: CGRect, scaling: WallpaperScalingMode) {
        view = NSView(frame: frame)
        view.layer = CALayer()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        view.layer?.masksToBounds = true
        setScalingMode(scaling)
        loading = Task { [weak self] in
            do {
                let image = try await StillImageDecoder.shared.decode(url, maxSide: 4096)
                try Task.checkCancellation()
                self?.view.layer?.contents = image
            } catch {
                if !Task.isCancelled { self?.onFailure?(error.localizedDescription) }
            }
        }
    }

    func setScalingMode(_ mode: WallpaperScalingMode) {
        switch mode {
        case .fill: view.layer?.contentsGravity = .resizeAspectFill
        case .fit: view.layer?.contentsGravity = .resizeAspect
        case .stretch: view.layer?.contentsGravity = .resize
        }
    }

    func apply(_ policy: PerformancePolicy) {}

    func stop() {
        loading?.cancel()
        loading = nil
        onFailure = nil
        view.layer?.contents = nil
    }
}
