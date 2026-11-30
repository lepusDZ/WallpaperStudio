import Cocoa

@MainActor
final class WallpaperDisplaySession {

    private(set) var display: DisplayDescriptor

    private let windowController: WallpaperWindowController

    var onFailure: ((String) -> Void)? {
        get { windowController.onFailure }
        set { windowController.onFailure = newValue }
    }

    private var isPlaying = false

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

    func show() {
        windowController.showWallpaper(playing: false)
    }

    func setPlaying(_ playing: Bool) {
        guard playing != isPlaying else { return }
        isPlaying = playing
        if playing {
            windowController.resume()
        } else {
            windowController.pause()
        }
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
}
