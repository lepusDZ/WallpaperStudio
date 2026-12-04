import Cocoa

@MainActor
final class WallpaperWindowController: NSWindowController {
    let displayID: DisplayID
    let surface: WallpaperSurface
    private var stopped = false

    init(display: DisplayDescriptor, screen: NSScreen, source: WallpaperSource,
         scalingMode: WallpaperScalingMode) throws {
        displayID = display.id
        let frame = CGRect(origin: .zero, size: screen.frame.size)
        let surface = WallpaperSurface(frame: frame, role: .desktop)
        surface.install(try source.makeRenderer(for: .desktop, frame: frame, scaling: scalingMode))
        self.surface = surface

        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.backgroundColor = .black
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        window.contentView = surface
        super.init(window: window)
    }

    required init?(coder: NSCoder) { return nil }

    func updateDisplay(_ display: DisplayDescriptor, screen: NSScreen) {
        guard !stopped, display.id == displayID else { return }
        window?.setFrame(screen.frame, display: true)
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        surface.stop()
        window?.contentView = nil
        window?.close()
        window = nil
    }
}
