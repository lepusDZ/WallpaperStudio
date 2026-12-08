import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct VideoThumbnailGenerator: Sendable {

    private let maximumSize = CGSize(
        width: 1280,
        height: 720
    )

    func generate(
        from videoURL: URL,
        to destinationURL: URL
    ) async throws {
        let data = try await jpeg(from: videoURL)
        try Task.checkCancellation()
        try WallpaperStorage.validateFile(destinationURL)
        try data.write(to: destinationURL, options: .atomic)
    }

    func jpeg(from videoURL: URL, fraction: Double? = nil) async throws -> Data {
        let asset = AVURLAsset.wallpaperMovie(videoURL)

        let duration =
            try await asset.load(
                .duration
            )

        let generator =
            AVAssetImageGenerator(
                asset: asset
            )

        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = maximumSize

        let time: CMTime
        if let fraction {
            guard (0...1).contains(fraction), duration.isNumeric, duration.seconds > 0 else {
                throw VideoThumbnailError.invalidPosition
            }
            let last = CMTimeSubtract(duration, CMTime(value: 1, timescale: duration.timescale))
            let requested = CMTimeMultiplyByFloat64(duration, multiplier: fraction)
            time = CMTimeMinimum(last, requested)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
        } else {
            time = Self.thumbnailTime(for: duration)
        }

        let result =
            try await generator.image(
                at: time
            )

        try Task.checkCancellation()
        return try Self.encodeJPEG(result.image)
    }

    private static func thumbnailTime(
        for duration: CMTime
    ) -> CMTime {
        let seconds = duration.seconds

        guard seconds.isFinite,
              seconds > 0
        else {
            return .zero
        }

        let previewSecond = min(
            seconds * 0.12,
            5
        )

        return CMTime(
            seconds: previewSecond,
            preferredTimescale: 600
        )
    }

    static func encodeJPEG(_ image: CGImage) throws -> Data {
        let data = NSMutableData()

        guard let destination =
            CGImageDestinationCreateWithData(
                data,
                UTType.jpeg.identifier as CFString,
                1,
                nil
            )
        else {
            throw VideoThumbnailError
                .couldNotCreateDestination
        }

        let properties = [
            kCGImageDestinationLossyCompressionQuality:
                0.86
        ] as CFDictionary

        CGImageDestinationAddImage(
            destination,
            image,
            properties
        )

        guard CGImageDestinationFinalize(
            destination
        ) else {
            throw VideoThumbnailError
                .couldNotWriteImage
        }

        return data as Data
    }
}

enum VideoThumbnailError: LocalizedError {
    case invalidPosition
    case couldNotCreateDestination
    case couldNotWriteImage

    var errorDescription: String? {
        switch self {
        case .invalidPosition:
            return "Choose a frame within the video."
        case .couldNotCreateDestination:
            return "Wallpaper Studio could not create a thumbnail file."

        case .couldNotWriteImage:
            return "Wallpaper Studio could not save the generated thumbnail."
        }
    }
}
