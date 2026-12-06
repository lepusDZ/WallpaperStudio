import Foundation
import ImageIO
import UniformTypeIdentifiers

enum StillImageError: LocalizedError {
    case unsupported
    var errorDescription: String? {
        "Choose a complete, single-image JPEG, PNG or HEIF up to 32 MiB and 32 megapixels."
    }
}

actor StillImageDecoder {
    static let shared = StillImageDecoder()
    static let byteLimit = 32 * 1024 * 1024

    func decode(_ url: URL, maxSide: Int) throws -> CGImage {
        let parent = try LocalDirectory.open(url.deletingLastPathComponent())
        let data = try parent.read(url.lastPathComponent, limit: Self.byteLimit)
        return try Self.decode(data, maxSide: maxSide, expectedExtension: url.pathExtension)
    }

    func thumbnailJPEG(_ url: URL) throws -> Data {
        try VideoThumbnailGenerator.encodeJPEG(decode(url, maxSide: 1280))
    }

    static func decode(_ data: Data, maxSide: Int, expectedExtension: String) throws -> CGImage {
        try Task.checkCancellation()
        guard let expected = UTType(filenameExtension: expectedExtension),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let identifier = CGImageSourceGetType(source),
              let actual = UTType(identifier as String),
              (actual == expected || ([UTType.heif, .heic].contains(actual) && [UTType.heif, .heic].contains(expected))),
              [UTType.jpeg.identifier, UTType.png.identifier, UTType.heic.identifier,
               UTType.heif.identifier].contains(identifier as String),
              CGImageSourceGetCount(source) == 1, CGImageSourceGetStatus(source) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...16384).contains(width), (1...16384).contains(height),
              width * height <= 32_000_000 else { throw StillImageError.unsupported }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceShouldCacheImmediately: true,
                       kCGImageSourceThumbnailMaxPixelSize: min(maxSide, 4096)]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else {
            throw StillImageError.unsupported
        }
        try Task.checkCancellation()
        return image
    }
}
