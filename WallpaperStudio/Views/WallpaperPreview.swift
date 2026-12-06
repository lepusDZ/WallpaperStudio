import AVKit
import SwiftUI

/// Inline playback controls belong to the inspector's player only.
@MainActor
final class VideoPreviewRenderer: WallpaperRenderer {
    private let playerView: AVPlayerView
    private var observation: NSKeyValueObservation?
    private var active = false
    private var resumeOnActivation = true
    var onFailure: ((String) -> Void)?
    var view: NSView { playerView }

    init(url: URL, frame: CGRect) {
        let item = AVPlayerItem(asset: AVURLAsset.wallpaperMovie(url))
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        playerView = AVPlayerView(frame: frame)
        playerView.controlsStyle = .inline
        playerView.player = player
        observation = item.observe(\.status, options: [.initial, .new]) { @Sendable [weak self] _, _ in
            Task { @MainActor in
                guard let self, let item = self.playerView.player?.currentItem, item.status == .failed else { return }
                self.onFailure?(item.error?.localizedDescription ?? "Unable to preview this video.")
            }
        }
    }

    func apply(_ policy: PerformancePolicy) {
        guard let player = playerView.player, active != (policy != .paused) else { return }
        active = policy != .paused
        if active {
            if resumeOnActivation { player.play() }
        } else {
            resumeOnActivation = player.timeControlStatus != .paused
            player.pause()
        }
    }

    func setScalingMode(_ mode: WallpaperScalingMode) {
        playerView.videoGravity = mode.avVideoGravity
    }

    func stop() {
        observation?.invalidate()
        observation = nil
        onFailure = nil
        playerView.player?.pause()
        playerView.player?.replaceCurrentItem(with: nil)
        playerView.player = nil
    }
}

struct WallpaperPreview: NSViewRepresentable {
    let source: WallpaperSource
    var webProperties = WebProperties.standard
    var videoAppearance = VideoAppearance()
    var scaling: WallpaperScalingMode = .fit
    var auroraSettings = AuroraSettings.defaults
    let policy: PerformancePolicy
    let onWindowClose: () -> Void

    final class PreviewSurface: WallpaperSurface {
        var onWindowClose: (() -> Void)?
        var requestedPolicy: PerformancePolicy = .paused {
            didSet { refreshVisibility() }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            let center = NotificationCenter.default
            if let window {
                center.removeObserver(self, name: NSWindow.willCloseNotification, object: window)
                center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: window)
            }
            apply(.paused)
            if let newWindow {
                center.addObserver(self, selector: #selector(windowClosing(_:)),
                                   name: NSWindow.willCloseNotification, object: newWindow)
                center.addObserver(self, selector: #selector(visibilityChanged(_:)),
                                   name: NSWindow.didChangeOcclusionStateNotification, object: newWindow)
            }
            super.viewWillMove(toWindow: newWindow)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            refreshVisibility()
        }

        @objc private func visibilityChanged(_ notification: Notification) { refreshVisibility() }

        private func refreshVisibility() {
            apply(window?.occlusionState.contains(.visible) == true ? requestedPolicy : .paused)
        }

        @objc private func windowClosing(_ notification: Notification) {
            stop()
            onWindowClose?()
        }

        func showFailure(_ message: String) {
            stop()
            let label = NSTextField(wrappingLabelWithString: message)
            label.textColor = .white
            label.alignment = .center
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: centerXAnchor),
                label.centerYAnchor.constraint(equalTo: centerYAnchor),
                label.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.9)
            ])
        }
    }

    func makeNSView(context: Context) -> PreviewSurface {
        let surface = PreviewSurface(frame: .zero, role: .preview)
        surface.onWindowClose = onWindowClose
        surface.onFailure = { [weak surface] message in surface?.showFailure(message) }
        do {
            // Customized video uses the desktop renderer on a separate player so transforms never flip controls.
            let customized = videoAppearance != VideoAppearance()
            surface.install(try source.makeRenderer(for: customized ? .desktop : .preview,
                                                    frame: surface.bounds, scaling: scaling))
            surface.setVideoAppearance(videoAppearance)
        } catch {
            surface.showFailure(error.localizedDescription)
        }
        return surface
    }

    func updateNSView(_ surface: PreviewSurface, context: Context) {
        surface.onWindowClose = onWindowClose
        surface.setVideoAppearance(videoAppearance)
        surface.setScalingMode(scaling)
        surface.setWebProperties(webProperties)
        surface.setAuroraSettings(auroraSettings)
        surface.requestedPolicy = policy
    }

    static func dismantleNSView(_ surface: PreviewSurface, coordinator: ()) {
        surface.onWindowClose = nil
        surface.stop()
    }
}
