import Cocoa

@MainActor
final class WallpaperDisplaySession {

    private(set) var display: DisplayDescriptor

    private let windowController: WallpaperWindowController

    private var globalPlaybackEnabled = false

    private(set) var isIndividuallyPaused = false

    init(
        display: DisplayDescriptor,
        screen: NSScreen,
        sourceURL: URL,
        scalingMode: WallpaperScalingMode
    ) throws {
        self.display = display

        windowController = try WallpaperWindowController(
            display: display,
            screen: screen,
            sourceURL: sourceURL,
            scalingMode: scalingMode
        )
    }

    // MARK: - Lifecycle

    func show(
        globalPlaybackEnabled: Bool
    ) {
        windowController.showWallpaper(
            playing: false
        )

        setGlobalPlaybackEnabled(
            globalPlaybackEnabled
        )
    }

    func setGlobalPlaybackEnabled(
        _ enabled: Bool
    ) {
        globalPlaybackEnabled = enabled
        updatePlayback()
    }

    func pauseIndependently() {
        guard !isIndividuallyPaused else {
            return
        }

        isIndividuallyPaused = true
        updatePlayback()
    }

    func resumeIndependently() {
        guard isIndividuallyPaused else {
            return
        }

        isIndividuallyPaused = false
        updatePlayback()
    }

    func stop() {
        windowController.stop()
    }

    // MARK: - Configuration

    func setScalingMode(
        _ mode: WallpaperScalingMode
    ) {
        windowController.setScalingMode(
            mode
        )
    }

    func update(
        display: DisplayDescriptor,
        screen: NSScreen
    ) {
        self.display = display

        windowController.updateDisplay(
            display,
            screen: screen
        )
    }

    // MARK: - Playback

    private func updatePlayback() {
        let shouldPlay =
            globalPlaybackEnabled
            && !isIndividuallyPaused

        if shouldPlay {
            windowController.resume()
        } else {
            windowController.pause()
        }
    }
}
