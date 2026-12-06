import AVKit
import MetalKit
import Testing

@testable import WallpaperStudio

@MainActor
struct RendererTests {
    private let frame = CGRect(x: 0, y: 0, width: 320, height: 180)

    @MainActor
    private final class Recorder: WallpaperRenderer {
        let view = NSView(frame: .zero)
        var onFailure: ((String) -> Void)?
        var policies: [PerformancePolicy] = []
        var scaling: [WallpaperScalingMode] = []
        var stops = 0

        func apply(_ policy: PerformancePolicy) { policies.append(policy) }
        func setScalingMode(_ mode: WallpaperScalingMode) { scaling.append(mode) }
        func stop() { stops += 1 }
    }

    private final class BundleMarker: NSObject {}

    private func movie() throws -> WallpaperSource {
        let bundle = Bundle(for: BundleMarker.self)
        return .video(try #require(bundle.url(forResource: "loop-fixture", withExtension: "mp4")))
    }

    @Test
    func switchingSurfacesRetiresPreviousCallbacksAndRetainsPolicy() {
        let host = WallpaperSurface(frame: frame, role: .desktop)
        let first = Recorder()
        let second = Recorder()
        var messages: [String] = []
        host.onFailure = { messages.append($0) }
        host.install(first)
        let stale = first.onFailure
        host.apply(.active(.fps60))
        host.apply(.active(.fps30))
        host.apply(.reduced(.fps30))
        host.apply(.reduced(.fps30))
        host.install(second)
        stale?("Retired renderer")
        second.onFailure?("Current renderer")
        #expect(messages == ["Current renderer"])
        #expect(first.stops == 1 && first.view.superview == nil)
        #expect(first.policies == [.paused, .active(.fps60), .active(.fps30), .reduced(.fps30)])
        #expect(second.policies == [.reduced(.fps30)])
        #expect(host.subviews.count == 1 && second.view.superview === host)
        host.setScalingMode(.fit)
        #expect(first.scaling.isEmpty && second.scaling == [.fit])
        host.apply(.paused)
        host.stop()
        host.stop()
        host.apply(.active(.source))
        #expect(second.stops == 1 && second.onFailure == nil)
        #expect(second.policies == [.reduced(.fps30), .paused])
        #expect(host.subviews.isEmpty)
    }

    @Test
    func previewAndDesktopHaveIndependentLifetimes() {
        let desktop = WallpaperSurface(frame: frame, role: .desktop)
        let preview = WallpaperSurface(frame: frame, role: .preview)
        let first = Recorder()
        let second = Recorder()
        desktop.install(first)
        preview.install(second)
        desktop.apply(.paused)
        preview.apply(.active(.fps30))
        preview.stop()
        #expect(first.policies == [.paused] && first.stops == 0)
        #expect(second.stops == 1)
        desktop.apply(.active(.source))
        #expect(first.policies.last == .active(.source))
        desktop.stop()
    }

    @Test
    func onlyDesktopWindowsCountAsFullscreenEvidence() {
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = WallpaperSurface(frame: frame, role: .preview)
        #expect(!WallpaperSurface.ownsDesktop(window))
        window.contentView = WallpaperSurface(frame: frame, role: .desktop)
        #expect(WallpaperSurface.ownsDesktop(window))
        window.contentView = nil
        #expect(!WallpaperSurface.ownsDesktop(window))
    }

    @Test
    func powerAndVisibilityReachTheRendererWithoutBooleanConversion() {
        let host = WallpaperSurface(frame: frame, role: .desktop)
        let renderer = Recorder()
        host.install(renderer)
        defer { host.stop() }
        @MainActor func deliver(_ state: SystemState, _ profile: PerformanceProfile = .init(), covered: Bool = false) {
            host.apply(.evaluate(system: state, profile: profile, globalPlaybackEnabled: true,
                                 displayPaused: false, fullscreenCovered: covered))
        }
        deliver(.init())
        deliver(.init(onBattery: true))
        deliver(.init(onBattery: true), .init(frameRate: .fps20))
        deliver(.init(lowPowerMode: true))
        deliver(.init(lowPowerMode: true), .init(pauseInLowPowerMode: true))
        deliver(.init(screensAsleep: true))
        deliver(.init(sessionInactive: true))
        deliver(.init(), covered: true)
        deliver(.init(), .init(frameRate: .fps30))
        #expect(renderer.policies == [.paused, .active(.source), .reduced(.fps30), .reduced(.fps20),
                                      .reduced(.fps15), .paused, .active(.fps30)])
        #expect(renderer.policies.map(\.metalFramesPerSecond) == [nil, 60, 30, 20, 15, nil, 30])
    }

    @Test
    func pausedTimeDoesNotAdvanceTheGradient() {
        var clock = AuroraClock()
        clock.setRunning(true, at: 100)
        clock.setRunning(true, at: 109)
        let phase = clock.phase(at: 118)
        #expect(abs(phase - 0.4 * Float.pi) < 0.0001)
        clock.setRunning(false, at: 118)
        clock.setRunning(false, at: 200)
        #expect(clock.phase(at: 900) == phase)
        clock.setRunning(true, at: 900)
        #expect(clock.phase(at: 900) == phase)
        #expect(clock.phase(at: 972) == 0)
    }

    @Test
    func videoFactoryKeepsInlineControlsSeparateFromDesktopLayer() throws {
        let source = try movie()
        let desktop = try source.makeRenderer(for: .desktop, frame: frame, scaling: .fit)
        let preview = try source.makeRenderer(for: .preview, frame: frame, scaling: .fit)
        defer { desktop.stop(); preview.stop() }
        let video = try #require(desktop.view as? VideoWallpaperView)
        let controls = try #require(preview.view as? AVPlayerView)
        #expect(video.scalingMode == .fit)
        desktop.setScalingMode(.stretch)
        #expect(video.scalingMode == .stretch)
        #expect(controls.player?.isMuted == true)
        preview.stop()
        #expect(controls.player == nil)
        #expect(video.layer?.sublayers?.contains(where: { $0 is AVPlayerLayer }) == true)
    }

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func bundledMetalPipelineSwitchesToVideoAndBackWithoutOpeningAWindow() throws {
        let host = WallpaperSurface(frame: frame, role: .desktop)
        defer { host.stop() }
        let metal = try WallpaperSource.aurora.makeRenderer(for: .desktop, frame: frame, scaling: .fill)
        let canvas = try #require(metal.view as? MTKView)
        host.install(metal)
        #expect(canvas.isPaused && !canvas.enableSetNeedsDisplay && canvas.autoResizeDrawable)
        host.apply(.active(.source))
        #expect(!canvas.isPaused && canvas.preferredFramesPerSecond == 60)
        host.apply(.reduced(.fps30))
        #expect(canvas.preferredFramesPerSecond == 30)
        host.apply(.paused)
        #expect(canvas.isPaused)
        let video = try movie().makeRenderer(for: .desktop, frame: frame, scaling: .fill)
        host.install(video)
        #expect(canvas.delegate == nil && canvas.device == nil && canvas.superview == nil)
        let replacement = try WallpaperSource.aurora.makeRenderer(for: .desktop, frame: frame, scaling: .fill)
        host.install(replacement)
        let other = try #require(replacement.view as? MTKView)
        #expect(other.isPaused && other !== canvas && video.view.superview == nil)
        host.apply(.reduced(.fps15))
        #expect(!other.isPaused && other.preferredFramesPerSecond == 15)
        host.stop()
        #expect(other.isPaused && other.delegate == nil)
    }

    @Test
    func auroraRestoresWithoutMediaOrPackageAccess() throws {
        let storage = WallpaperStorage(rootURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        try storage.prepareDirectories()
        defer { try? FileManager.default.removeItem(at: storage.rootURL) }
        let library = WallpaperLibrary(persistence: .init(metadataURL: storage.metadataURL))
        let item = try library.addAurora()
        let again = try library.addAurora()
        #expect(item.id != again.id && library.wallpapers.count == 2 && library.assignments.isEmpty)
        try library.toggleFavorite(item.id)
        library.load()
        library.refreshMissingAssets(in: storage)
        let restored = try #require(library.wallpaper(withID: item.id))
        #expect(restored.isFavorite && restored.type == .aurora && library.missingAssetIDs.isEmpty)
        let source = WallpaperSource(restored) { _ in
            Issue.record("A procedural wallpaper requested a video")
            return storage.rootURL
        }
        #expect(source == .aurora && storage.thumbnailURL(for: restored) == nil)
        #expect(throws: WallpaperStorageError.self) { try storage.assetURL(for: restored) }
        let sentinel = storage.thumbnailURL(for: item.id)
        try Data([7]).write(to: sentinel)
        try library.removeFiles(for: library.remove(wallpaperID: item.id), in: storage)
        #expect(try Data(contentsOf: sentinel) == Data([7]))
        #expect(library.wallpapers.map(\.id) == [again.id])
    }
}
