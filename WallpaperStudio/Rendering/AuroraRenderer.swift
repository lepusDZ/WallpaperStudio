import MetalKit
import QuartzCore

extension PerformancePolicy {
    var metalFramesPerSecond: Int? {
        switch self {
        case .paused: return nil
        case .active(let rate): return rate == .source ? 60 : rate.rawValue
        case .reduced(let rate): return rate == .source ? 30 : min(rate.rawValue, 30)
        }
    }
}

/// Time advances only while the surface is active. Rate changes leave the phase intact.
struct AuroraClock {
    private var accumulated: TimeInterval = 0
    private var started: TimeInterval?
    private var speed: Double = 1

    mutating func setRunning(_ running: Bool, at now: TimeInterval) {
        if running {
            if started == nil { started = now }
        } else if started != nil {
            accumulated = elapsed(at: now)
            started = nil
        }
    }

    mutating func setSpeed(_ speed: Double, at now: TimeInterval) {
        guard speed != self.speed else { return }
        accumulated = elapsed(at: now)
        if started != nil { started = now }
        self.speed = speed
    }

    private func elapsed(at now: TimeInterval) -> TimeInterval {
        accumulated + (started.map { max(0, now - $0) * speed } ?? 0)
    }

    func phase(at now: TimeInterval) -> Float {
        Float(elapsed(at: now).truncatingRemainder(dividingBy: 90) * (2 * Double.pi / 90))
    }
}

enum ScenePointer {
    // Map AppKit points through the display's viewport into the shared, top-down scene.
    static func offset(at point: CGPoint, bounds: CGRect, flipped: Bool,
                       viewport: SIMD4<Float>) -> SIMD2<Float> {
        guard bounds.width > 0, bounds.height > 0 else { return .zero }
        let x = Float((point.x - bounds.minX) / bounds.width)
        let y = Float((point.y - bounds.minY) / bounds.height)
        let u = viewport.x + x * viewport.z
        let v = viewport.y + (flipped ? y : 1 - y) * viewport.w
        guard (0...1).contains(u), (0...1).contains(v) else { return .zero }
        return SIMD2(u * 2 - 1, v * 2 - 1)
    }
}

enum AuroraError: LocalizedError {
    case device, shader, command

    var errorDescription: String? {
        switch self {
        case .device: return "Metal is unavailable on this Mac."
        case .shader: return "The Aurora shaders are missing from the app."
        case .command: return "Metal couldn’t prepare a frame for Aurora."
        }
    }
}

/// Active displays and previews can share immutable state and a submission queue.
/// The last surface to stop releases the resources.
@MainActor
private final class AuroraResources {
    private static weak var shared: AuroraResources?
    static let format = MTLPixelFormat.bgra8Unorm
    let device: any MTLDevice
    let queue: any MTLCommandQueue
    let pipeline: any MTLRenderPipelineState

    static func acquire() throws -> AuroraResources {
        if let shared { return shared }
        let resources = try AuroraResources()
        shared = resources
        return resources
    }

    private init() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw AuroraError.device }
        guard let queue = device.makeCommandQueue() else { throw AuroraError.command }
        guard let library = device.makeDefaultLibrary(),
              let vertex = library.makeFunction(name: "auroraVertex"),
              let fragment = library.makeFunction(name: "auroraFragment") else { throw AuroraError.shader }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.label = "Aurora"
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = Self.format
        self.device = device
        self.queue = queue
        pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
    }
}

@MainActor
final class AuroraRenderer: NSObject, WallpaperRenderer, MTKViewDelegate {
    private let canvas: MTKView
    private var resources: AuroraResources?
    private var clock = AuroraClock()
    private var settings = AuroraSettings.defaults

    // Five float4 values match the Metal uniform layout on all supported targets.
    private struct Uniforms {
        var frame: SIMD4<Float>
        var firstColor: SIMD4<Float>
        var secondColor: SIMD4<Float>
        var viewport: SIMD4<Float>
        var interaction: SIMD4<Float>
    }
    private var needsStillFrame = true
    private var viewport = SIMD4<Float>(0, 0, 1, 1) {
        didSet { if oldValue != viewport { invalidateStillFrame() } }
    }
    private let slots = DispatchSemaphore(value: 2)
    private var drawableSize: CGSize
    var view: NSView { canvas }
    var onFailure: ((String) -> Void)?

    init(frame: CGRect) throws {
        let resources = try AuroraResources.acquire()
        self.resources = resources
        let canvas = MTKView(frame: frame, device: resources.device)
        canvas.isPaused = true
        canvas.enableSetNeedsDisplay = false
        canvas.colorPixelFormat = AuroraResources.format
        canvas.framebufferOnly = true
        canvas.autoResizeDrawable = true
        self.canvas = canvas
        drawableSize = canvas.drawableSize
        super.init()
        canvas.delegate = self
    }

    func apply(_ policy: PerformancePolicy) {
        guard resources != nil else { return }
        let rate = policy.metalFramesPerSecond
        clock.setRunning(rate != nil, at: CACurrentMediaTime())
        if let rate {
            if canvas.preferredFramesPerSecond != rate { canvas.preferredFramesPerSecond = rate }
            canvas.enableSetNeedsDisplay = false
            canvas.isPaused = false
        } else {
            canvas.isPaused = true
            canvas.enableSetNeedsDisplay = true
            if needsStillFrame { canvas.needsDisplay = true }
        }
    }

    func setViewport(_ canvas: CGRect?, bounds: CGRect) {
        guard let canvas, canvas.width > 0, canvas.height > 0, bounds.width > 0, bounds.height > 0 else {
            viewport = SIMD4(0, 0, 1, 1)
            return
        }
        // AppKit's origin is bottom-left. Metal fragment positions start at the top.
        viewport = SIMD4(Float(-canvas.minX / canvas.width), Float((canvas.maxY - bounds.height) / canvas.height),
                         Float(bounds.width / canvas.width), Float(bounds.height / canvas.height))
    }

    func setSettings(_ next: AuroraSettings) {
        guard next != settings else { return }
        clock.setSpeed(next.speed, at: CACurrentMediaTime())
        settings = next
        invalidateStillFrame()
    }

    // There is no source rectangle to crop. The shader fills the current drawable.
    func setScalingMode(_ mode: WallpaperScalingMode) {}

    func stop() {
        guard resources != nil else { return }
        canvas.isPaused = true
        canvas.delegate = nil
        canvas.releaseDrawables()
        canvas.device = nil
        resources = nil
        onFailure = nil
    }

    isolated deinit { stop() }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        drawableSize = size
        invalidateStillFrame()
    }

    private func invalidateStillFrame() {
        needsStillFrame = true
        if canvas.isPaused { canvas.needsDisplay = true }
    }

    func draw(in view: MTKView) {
        guard let resources, (!view.isPaused || needsStillFrame), view.window != nil,
              drawableSize.width > 0, drawableSize.height > 0,
              slots.wait(timeout: .now()) == .success else { return }

        var submitted = false
        defer { if !submitted { slots.signal() } }
        // A drawable can be temporarily unavailable during a display move or resize.
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable else { return }
        guard let command = resources.queue.makeCommandBuffer(),
              let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
            fail(AuroraError.command.localizedDescription)
            return
        }

        // Use the acquired texture's pixels, even during a backing-scale transition.
        let first = settings.violet
        let second = settings.teal
        var pointer = SIMD2<Float>.zero
        if settings.followsPointer, !view.isPaused, let window = view.window {
            let local = view.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
            pointer = ScenePointer.offset(at: local, bounds: view.bounds, flipped: view.isFlipped, viewport: viewport)
        }
        var uniforms = Uniforms(
            frame: SIMD4(Float(drawable.texture.width), Float(drawable.texture.height),
                         clock.phase(at: CACurrentMediaTime()), Float(settings.intensity)),
            firstColor: SIMD4(Float(first.red), Float(first.green), Float(first.blue), 0),
            secondColor: SIMD4(Float(second.red), Float(second.green), Float(second.blue), 0),
            viewport: viewport,
            interaction: SIMD4(pointer.x, pointer.y, settings.style.shaderIndex, 0)
        )
        encoder.setRenderPipelineState(resources.pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        command.addCompletedHandler { [weak self, slots] buffer in
            slots.signal()
            guard buffer.status == .error else { return }
            let message = buffer.error?.localizedDescription ?? "Metal failed to render Aurora."
            Task { @MainActor [weak self] in self?.fail(message) }
        }
        needsStillFrame = false
        command.present(drawable)
        submitted = true
        command.commit()
    }

    private func fail(_ message: String) {
        guard resources != nil else { return }
        let report = onFailure
        stop()
        report?(message)
    }
}
