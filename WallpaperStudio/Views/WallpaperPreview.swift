import AVKit
import SwiftUI

/// The player belongs to this inspector only. Window closure can precede SwiftUI teardown.
struct WallpaperPreview: NSViewRepresentable {
    let url: URL
    let onWindowClose: () -> Void

    final class PlayerView: NSView {
        var onWindowClose: (() -> Void)?
        let playbackView = AVPlayerView()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            playbackView.frame = bounds
            playbackView.autoresizingMask = [.width, .height]
            playbackView.controlsStyle = .inline
            addSubview(playbackView)
        }

        required init?(coder: NSCoder) { return nil }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if let window {
                NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: window)
            }
            if let newWindow {
                NotificationCenter.default.addObserver(self, selector: #selector(windowClosing(_:)),
                    name: NSWindow.willCloseNotification, object: newWindow)
            } else {
                stopPreview()
            }
            super.viewWillMove(toWindow: newWindow)
        }

        @objc private func windowClosing(_ notification: Notification) {
            stopPreview()
            onWindowClose?()
        }

        func stopPreview() {
            let player = playbackView.player
            player?.pause()
            player?.replaceCurrentItem(with: nil)
            playbackView.player = nil
        }
    }

    func makeNSView(context: Context) -> PlayerView {
        let view = PlayerView(frame: .zero)
        view.onWindowClose = onWindowClose
        let player = AVPlayer(playerItem: AVPlayerItem(asset: AVURLAsset.wallpaperMovie(url)))
        player.isMuted = true
        view.playbackView.player = player
        player.play()
        return view
    }

    func updateNSView(_ nsView: PlayerView, context: Context) {}

    static func dismantleNSView(_ nsView: PlayerView, coordinator: ()) {
        nsView.onWindowClose = nil
        nsView.stopPreview()
    }
}
