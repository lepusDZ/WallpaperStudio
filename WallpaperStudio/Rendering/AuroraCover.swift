import Metal
import SwiftUI

struct AuroraPalette: Hashable, Sendable {
    let violet: AuroraSettings.RGB
    let teal: AuroraSettings.RGB
    let intensity: Double
    let style: SceneStyle

    init(_ settings: AuroraSettings) {
        violet = settings.violet
        teal = settings.teal
        intensity = settings.intensity
        style = settings.style
    }
}

/// Renders each palette once on a serial actor. The gallery owns no Metal views or display links.
actor AuroraCoverCache {
    static let shared = AuroraCoverCache()
    private let queue: (any MTLCommandQueue)?
    private let pipeline: (any MTLComputePipelineState)?
    private var images: [AuroraPalette: CGImage] = [:]
    private var insertionOrder: [AuroraPalette] = []

    init() {
        let device = MTLCreateSystemDefaultDevice()
        queue = device?.makeCommandQueue()
        let function = device?.makeDefaultLibrary()?.makeFunction(name: "auroraCover")
        pipeline = function.flatMap { try? device?.makeComputePipelineState(function: $0) }
    }

    func image(for palette: AuroraPalette) -> CGImage? {
        if let image = images[palette] { return image }
        guard !Task.isCancelled, let pipeline, let queue else { return nil }
        let width = 384, height = 216, rowBytes = width * 4
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
                                                                   width: width, height: height, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = .shaderWrite
        guard let texture = queue.device.makeTexture(descriptor: descriptor),
              let command = queue.makeCommandBuffer(), let encoder = command.makeComputeCommandEncoder()
        else { return nil }
        let colors: [SIMD4<Float>] = [
            SIMD4(Float(palette.violet.red), Float(palette.violet.green), Float(palette.violet.blue), Float(palette.intensity)),
            SIMD4(Float(palette.teal.red), Float(palette.teal.green), Float(palette.teal.blue), palette.style.shaderIndex)
        ]
        encoder.setComputePipelineState(pipeline)
        encoder.setTexture(texture, index: 0)
        colors.withUnsafeBytes { bytes in
            encoder.setBytes(bytes.baseAddress!, length: bytes.count, index: 0)
        }
        encoder.dispatchThreads(MTLSize(width: width, height: height, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, height: 1, depth: 1))
        encoder.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        guard command.status == .completed else { return nil }
        var pixels = Data(count: rowBytes * height)
        pixels.withUnsafeMutableBytes { bytes in
            texture.getBytes(bytes.baseAddress!, bytesPerRow: rowBytes, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }
        guard let provider = CGDataProvider(data: pixels as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: rowBytes, space: space,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        // 32 covers occupy about 10 MiB of pixel storage.
        if insertionOrder.count == 32 { images.removeValue(forKey: insertionOrder.removeFirst()) }
        insertionOrder.append(palette)
        images[palette] = image
        return image
    }
}

struct AuroraCoverView: View {
    let settings: AuroraSettings
    @State private var loaded: (palette: AuroraPalette, image: CGImage)?

    var body: some View {
        let palette = AuroraPalette(settings)
        LinearGradient(colors: [settings.violet.color, settings.teal.color],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                if let loaded, loaded.palette == palette {
                    Image(decorative: loaded.image, scale: 1).resizable()
                }
            }
            .task(id: palette) {
                guard let image = await AuroraCoverCache.shared.image(for: palette), !Task.isCancelled else { return }
                loaded = (palette, image)
            }
    }
}
