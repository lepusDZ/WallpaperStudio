import Cocoa

@MainActor
final class WallpaperDisplaySession {
    private(set) var display: DisplayDescriptor
    private let windowController: WallpaperWindowController

    var onFailure: ((String) -> Void)? {
        get { windowController.surface.onFailure }
        set { windowController.surface.onFailure = newValue }
    }

    init(display: DisplayDescriptor, screen: NSScreen, source: WallpaperSource,
         scalingMode: WallpaperScalingMode) throws {
        self.display = display
        windowController = try WallpaperWindowController(
            display: display, screen: screen, source: source, scalingMode: scalingMode
        )
    }

    func show() { windowController.window?.orderFront(nil) }
    func apply(_ policy: PerformancePolicy) { windowController.surface.apply(policy) }
    func stop() { windowController.stop() }
    func setScalingMode(_ mode: WallpaperScalingMode) { windowController.surface.setScalingMode(mode) }

    func setClockVisible(_ visible: Bool) { windowController.surface.setClockVisible(visible) }

    func setViewport(_ frame: CGRect?) { windowController.surface.setViewport(frame) }

    func setWebProperties(_ properties: WebProperties) {
        windowController.surface.setWebProperties(properties)
    }

    func setVideoAppearance(_ appearance: VideoAppearance) {
        windowController.surface.setVideoAppearance(appearance)
    }

    func setAuroraSettings(_ settings: AuroraSettings) {
        windowController.surface.setAuroraSettings(settings)
    }

    func update(display: DisplayDescriptor, screen: NSScreen) {
        self.display = display
        windowController.updateDisplay(display, screen: screen)
    }
}
