import AVFoundation
import OSLog

@MainActor
final class VideoWallpaperRenderer {

    let playerLayer: AVPlayerLayer

    private let player: AVQueuePlayer

    // AVPlayerLooper must remain strongly referenced
    // for looping to continue.
    private var looper: AVPlayerLooper?
    private let templateItem: AVPlayerItem
    var loopRange: VideoAppearance.Loop?
    private var preparation: Task<Void, Never>?
    private var itemObservation: NSKeyValueObservation?

    var onFailure: ((String) -> Void)?
    private var observations: [NSKeyValueObservation] = []
    private var notificationTokens: [NSObjectProtocol] = []

    private let sourceName: String

    private var isStopped = false

    var isMuted: Bool {
        player.isMuted
    }

    convenience init(
        sourceURL: URL
    ) throws {
        guard FileManager.default.fileExists(
            atPath: sourceURL.path
        ) else {
            Logger.rendering.error(
                "Video file not found: \(sourceURL.path, privacy: .public)"
            )

            throw VideoWallpaperRendererError.fileNotFound(
                sourceURL
            )
        }

        Logger.rendering.info(
            "Loading video: \(sourceURL.lastPathComponent, privacy: .public)"
        )

        let playerItem = AVPlayerItem(asset: AVURLAsset.wallpaperMovie(sourceURL))

        self.init(
            playerItem: playerItem,
            sourceName: sourceURL.lastPathComponent
        )
    }

    init(
        playerItem: AVPlayerItem,
        sourceName: String
    ) {
        let player = AVQueuePlayer()
        player.isMuted = true

        self.player = player

        playerLayer = AVPlayerLayer(
            player: player
        )

        templateItem = playerItem
        self.sourceName = sourceName

        Logger.rendering.info(
            "Video source configured: \(sourceName, privacy: .public)"
        )
    }

    isolated deinit {
        stop()
        Logger.rendering.debug(
            "VideoWallpaperRenderer released: \(self.sourceName, privacy: .public)"
        )
    }

    func play() {
        guard !isStopped else {
            Logger.rendering.warning(
                "Play ignored because renderer has already been stopped"
            )
            return
        }

        if looper != nil {
            player.play()
            return
        }
        guard preparation == nil else { return }

        let asset = templateItem.asset
        preparation = Task { [weak self] in
            do {
                let duration = try await asset.load(.duration)
                guard duration.isNumeric, duration.seconds > 0 else {
                    throw VideoImportError.unsupportedVideo
                }
                let tracks = try await asset.loadTracks(withMediaType: .video)
                guard !tracks.isEmpty else { throw VideoImportError.noVideoTrack }

                guard !Task.isCancelled, let self else { return }
                let loop: AVPlayerLooper
                if let range = self.loopRange {
                    guard range.isValid, range.end <= duration.seconds else { throw VideoImportError.invalidAppearance }
                    let start = CMTime(seconds: range.start, preferredTimescale: 60000)
                    let end = CMTime(seconds: range.end, preferredTimescale: 60000)
                    loop = AVPlayerLooper(player: self.player, templateItem: self.templateItem,
                                          timeRange: CMTimeRange(start: start, end: end))
                } else {
                    loop = AVPlayerLooper(player: self.player, templateItem: self.templateItem)
                }
                self.looper = loop
                self.observePlayerStatus(loop)
                self.preparation = nil
                self.player.play()
            } catch {
                guard !Task.isCancelled else { return }
                self?.fail(error.localizedDescription)
            }
        }

        Logger.rendering.info(
            "Playing video: \(self.sourceName, privacy: .public)"
        )
    }

    func setSpeed(_ speed: VideoAppearance.Speed) {
        let rate = Float(speed.rawValue)
        guard player.defaultRate != rate else { return }
        let playing = player.rate != 0
        player.defaultRate = rate
        if playing { player.rate = rate }
    }

    func pause() {
        guard !isStopped else {
            return
        }

        preparation?.cancel()
        preparation = nil
        player.pause()

        Logger.rendering.info(
            "Paused video: \(self.sourceName, privacy: .public)"
        )
    }

    func stop() {
        guard !isStopped else {
            return
        }

        isStopped = true

        onFailure = nil
        observations.forEach { $0.invalidate() }
        observations.removeAll()
        notificationTokens.forEach { NotificationCenter.default.removeObserver($0) }
        notificationTokens.removeAll()

        preparation?.cancel()
        preparation = nil
        player.pause()
        itemObservation?.invalidate()
        itemObservation = nil
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()

        playerLayer.player = nil

        Logger.rendering.info(
            "Stopped video: \(self.sourceName, privacy: .public)"
        )
    }

    // MARK: - Player State

    private func observePlayerStatus(_ loop: AVPlayerLooper) {
        // AVPlayerLooper plays replicas, so observe the queue's actual item.
        observations = [
            player.observe(\.status, options: [.initial, .new]) { @Sendable [weak self] _, _ in
                Task { @MainActor in
                    guard let self, self.player.status == .failed else { return }
                    self.fail(self.player.error?.localizedDescription ?? "Player failed.")
                }
            },
            loop.observe(\.status, options: [.initial, .new]) { @Sendable [weak self] _, _ in
                Task { @MainActor in
                    guard let self, let looper = self.looper, looper.status == .failed else { return }
                    self.fail(looper.error?.localizedDescription ?? "Unable to loop this video.")
                }
            },
            player.observe(\.currentItem, options: [.initial, .new]) { @Sendable [weak self] _, _ in
                Task { @MainActor in self?.observeCurrentItem() }
            }
        ]

        for name in [AVPlayerItem.failedToPlayToEndTimeNotification, AVPlayerItem.playbackStalledNotification] {
            let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] notification in
                guard let object = notification.object as? AVPlayerItem else { return }
                let id = ObjectIdentifier(object)
                let error = notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                let message = error?.localizedDescription ?? "Local video playback was interrupted."
                MainActor.assumeIsolated {
                    guard let self,
                          self.player.currentItem.map(ObjectIdentifier.init) == id ||
                          self.looper?.loopingPlayerItems.contains(where: { ObjectIdentifier($0) == id }) == true
                    else { return }
                    self.fail(message)
                }
            }
            notificationTokens.append(token)
        }
    }

    private func observeCurrentItem() {
        guard !isStopped else { return }
        itemObservation?.invalidate()
        itemObservation = player.currentItem?.observe(\.status, options: [.initial, .new]) {
            @Sendable [weak self] item, _ in
            if item.status == .failed {
                let message = item.error?.localizedDescription ?? "Unable to decode this video."
                let id = ObjectIdentifier(item)
                Task { @MainActor in
                    guard let self, self.player.currentItem.map(ObjectIdentifier.init) == id else { return }
                    self.fail(message)
                }
            }
        }
    }

    private func fail(_ message: String) {
        guard !isStopped else { return }
        let report = onFailure
        stop()
        report?(message)
    }

}

enum VideoWallpaperRendererError: LocalizedError {
    case fileNotFound(URL)

    var errorDescription: String? {
        switch self {
        case .fileNotFound(let url):
            return "Video file was not found at \(url.path)"
        }
    }
}
