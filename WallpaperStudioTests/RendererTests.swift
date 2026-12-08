import Darwin
import WebKit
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
        // A newly installed, paused Aurora still needs one drawable for its initial appearance.
        #expect(canvas.isPaused && canvas.enableSetNeedsDisplay && canvas.autoResizeDrawable)
        host.apply(.active(.source))
        #expect(!canvas.isPaused && !canvas.enableSetNeedsDisplay && canvas.preferredFramesPerSecond == 60)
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

extension RendererTests {
    @Test
    func webDemoUsesRelativeAssetsAndReleasesEachSuspendedView() async throws {
        let desktop = try WebWallpaperRenderer(frame: frame)
        let preview = try WebWallpaperRenderer(frame: frame)
        defer { desktop.stop(); preview.stop() }
        desktop.setProperties(.init(tempo: 4, warm: true))
        desktop.apply(.reduced(.fps15))
        preview.apply(.active(.fps30))

        func waitForState(_ renderer: WebWallpaperRenderer, expected: Int) async throws -> WKWebView {
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(10))
            while clock.now < deadline {
                if let web = renderer.browser,
                   let state = try? await web.evaluateJavaScript("typeof state === 'object' && state.tempo"),
                   let value = state as? NSNumber, value.intValue == expected { return web }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw URLError(.timedOut)
        }

        let first = try await waitForState(desktop, expected: 4)
        let other = try await waitForState(preview, expected: 2)
        #expect(first !== other && !first.configuration.websiteDataStore.isPersistent)
        let color = try await first.evaluateJavaScript("getComputedStyle(document.body).backgroundColor") as? String
        #expect(color == "rgb(16, 29, 48)")
        try await verifyLoopbackRequestsAreBlocked(in: first)
        desktop.setProperties(.init(tempo: 1, warm: false))
        let edited = try await waitForState(desktop, expected: 1)
        #expect(edited === first)
        desktop.apply(.paused)
        #expect(desktop.browser == nil && first.superview == nil && preview.browser === other)
        desktop.apply(.active(.fps30))
        let resumed = try await waitForState(desktop, expected: 1)
        #expect(resumed !== first)
        desktop.webViewWebContentProcessDidTerminate(resumed)
        let recovered = try await waitForState(desktop, expected: 1)
        desktop.webViewWebContentProcessDidTerminate(recovered)
        #expect(desktop.browser == nil)
    }
}

private extension RendererTests {
    /// Observe actual TCP connection attempts, including requests whose response is hidden by CORS.
    func verifyLoopbackRequestsAreBlocked(in web: WKWebView) async throws {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        guard listener >= 0 else { throw POSIXError(.EIO) }
        defer { close(listener) }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { addr in
                bind(listener, addr, size) == 0 && listen(listener, 16) == 0 &&
                    getsockname(listener, addr, &size) == 0
            }
        }
        guard bound, fcntl(listener, F_SETFL, O_NONBLOCK) == 0 else { throw POSIXError(.EIO) }
        let endpoint = "http://127.0.0.1:" + String(UInt16(bigEndian: address.sin_port))
        let probe = """
        fetch(base + '/fetch').catch(() => {});
        const xhr = new XMLHttpRequest(); xhr.open('GET', base + '/xhr'); xhr.send();
        const image = new Image(); image.src = base + '/image'; document.body.append(image);
        const link = document.createElement('link'); link.rel = 'stylesheet'; link.href = base + '/style';
        document.head.append(link);
        const frame = document.createElement('iframe'); frame.src = base + '/frame'; document.body.append(frame);
        try { new Worker(base + '/worker'); } catch {}
        try { new WebSocket(base.replace('http:', 'ws:') + '/socket'); } catch {}
        return true;
        """
        _ = try await web.callAsyncJavaScript(probe, arguments: ["base": endpoint], in: nil, contentWorld: .page)
        try await Task.sleep(for: .milliseconds(750))
        let client = accept(listener, nil, nil)
        if client >= 0 {
            close(client)
            Issue.record("A local web wallpaper opened a connection to the loopback observer")
        } else {
            #expect(errno == EAGAIN || errno == EWOULDBLOCK)
        }
        #expect(web.url == WebResources.entry)
    }
}

private final class CancelledResourceTask: NSObject, WKURLSchemeTask {
    let request = URLRequest(url: WebResources.entry)
    var cancel: (() -> Void)?
    var events: [String] = []
    func didReceive(_ response: URLResponse) { events.append("response"); cancel?() }
    func didReceive(_ data: Data) { events.append("data") }
    func didFinish() { events.append("finish") }
    func didFailWithError(_ error: Error) { events.append("error") }
}

extension RendererTests {
    @Test
    func cancelledSchemeTaskReceivesNoLaterCallbacks() throws {
        let web = WKWebView(frame: frame, configuration: WKWebViewConfiguration())
        let handler = try WebSchemeHandler(WebResources())
        let task = CancelledResourceTask()
        task.cancel = { [weak task] in
            if let task { handler.webView(web, stop: task) }
        }
        handler.webView(web, start: task)
        #expect(task.events == ["response"])
    }
}

extension RendererTests {
    @Test func clockSurvivesRendererReplacementAndIsRemovedWithItsDesktop() {
        let desktop = WallpaperSurface(frame: frame, role: .desktop)
        let preview = WallpaperSurface(frame: frame, role: .preview)
        let first = Recorder()
        let next = Recorder()
        desktop.install(first)
        desktop.setClockVisible(true)
        desktop.setClockVisible(true)
        preview.setClockVisible(true)
        #expect(desktop.subviews.count == 2)
        #expect(preview.subviews.isEmpty)
        let clock = desktop.subviews.last
        desktop.install(next)
        #expect(desktop.subviews.first === next.view && desktop.subviews.last === clock)
        desktop.apply(.paused)
        #expect(desktop.subviews.last === clock)
        desktop.setClockVisible(false)
        #expect(desktop.subviews.count == 1)
        desktop.setClockVisible(true)
        desktop.stop()
        #expect(desktop.subviews.isEmpty)
    }
}

extension RendererTests {
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) func galleryCoverUsesTheAuroraPaletteAndCachesStaticPixels() async throws {
        let cache = AuroraCoverCache()
        var settings = AuroraSettings.defaults
        let first = try #require(await cache.image(for: .init(settings)))
        #expect(first.width == 384 && first.height == 216)
        settings.speed = 2
        let same = try #require(await cache.image(for: .init(settings)))
        #expect(first === same)
        settings.intensity = 0
        let dark = try #require(await cache.image(for: .init(settings)))
        let originalPixels = try #require(first.dataProvider?.data) as Data
        let darkPixels = try #require(dark.dataProvider?.data) as Data
        #expect(originalPixels != darkPixels)
    }
}

extension RendererTests {
    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil)) func eachSceneTemplateRendersDistinctCoverPixelsWithTheSameColors() async throws {
        let cache = AuroraCoverCache()
        var results = Set<Data>()
        for style in SceneStyle.allCases {
            var settings = AuroraSettings.defaults
            settings.style = style
            let image = try #require(await cache.image(for: .init(settings)))
            results.insert(try #require(image.dataProvider?.data) as Data)
            settings.followsPointer = true
            #expect(await cache.image(for: .init(settings)) === image)
        }
        #expect(results.count == SceneStyle.allCases.count)
    }
}
