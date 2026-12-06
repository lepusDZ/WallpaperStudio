import AVFoundation
import Cocoa
import OSLog

@MainActor
final class VideoWallpaperView: NSView {

    private let renderer: VideoWallpaperRenderer
    private var videoAppearance = VideoAppearance()
    private var wantsPlayback = false

    var onFailure: ((String) -> Void)? {
        get { renderer.onFailure }
        set { renderer.onFailure = newValue }
    }

    var scalingMode: WallpaperScalingMode {
        didSet {
            guard scalingMode != oldValue else {
                return
            }

            applyScalingMode()
        }
    }

    convenience init(
        frame frameRect: NSRect,
        sourceURL: URL,
        scalingMode: WallpaperScalingMode = .fill
    ) throws {
        let renderer = try VideoWallpaperRenderer(
            sourceURL: sourceURL
        )

        self.init(
            frame: frameRect,
            renderer: renderer,
            scalingMode: scalingMode
        )
    }

    init(
        frame frameRect: NSRect,
        renderer: VideoWallpaperRenderer,
        scalingMode: WallpaperScalingMode = .fill
    ) {
        self.renderer = renderer
        self.scalingMode = scalingMode

        super.init(frame: frameRect)

        configurePlayerLayer()

        Logger.rendering.debug(
            "VideoWallpaperView initialized"
        )
    }

    required init?(coder: NSCoder) {
        fatalError(
            "VideoWallpaperView does not support initialization from NSCoder"
        )
    }

    deinit {
        Logger.rendering.debug(
            "VideoWallpaperView released"
        )
    }

    override func layout() {
        super.layout()

        layoutVideo()
    }

    func setAppearance(_ value: VideoAppearance) {
        renderer.loopRange = value.loop
        renderer.setSpeed(value.speed)
        videoAppearance = value
        layoutVideo()
    }

    private func layoutVideo() {
        let video = renderer.playerLayer
        let zoom = CGFloat(videoAppearance.zoom)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        video.bounds = CGRect(origin: .zero, size: bounds.size)
        video.position = CGPoint(x: bounds.midX + CGFloat(videoAppearance.horizontal) * bounds.width * (zoom - 1) / 2,
                                 y: bounds.midY + CGFloat(videoAppearance.vertical) * bounds.height * (zoom - 1) / 2)
        video.setAffineTransform(CGAffineTransform(scaleX: videoAppearance.mirrored ? -zoom : zoom,
                                                   y: videoAppearance.flipped ? -zoom : zoom))
        CATransaction.commit()
    }

    // MARK: - Lifecycle

    func pause() {
        renderer.pause()
    }

    func resume() {
        renderer.play()
    }

    func stop() {
        renderer.stop()
    }

    // MARK: - Setup

    private func configurePlayerLayer() {
        wantsLayer = true

        layer?.backgroundColor =
            NSColor.black.cgColor

        layer?.masksToBounds = true

        renderer.playerLayer.frame = bounds

        applyScalingMode()

        layer?.addSublayer(
            renderer.playerLayer
        )
    }

    private func applyScalingMode() {
        renderer.playerLayer.videoGravity =
            scalingMode.avVideoGravity
    }
}

extension VideoWallpaperView: WallpaperRenderer {
    var view: NSView { self }

    func apply(_ policy: PerformancePolicy) {
        // AVPlayerLayer follows the movie's presentation timestamps. Never
        // resample it through a display link or restart it on a rate-only change.
        let playing = policy != .paused
        guard wantsPlayback != playing else { return }
        wantsPlayback = playing
        if playing { resume() } else { pause() }
    }

    func setScalingMode(_ mode: WallpaperScalingMode) {
        scalingMode = mode
    }
}
