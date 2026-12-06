import AVFoundation
import Foundation

extension AVURLAsset {
    static func wallpaperMovie(_ url: URL) -> AVURLAsset {
        guard url.deletingLastPathComponent().pathExtension == "wallpaperstudio" else {
            return AVURLAsset(url: url)
        }
        return AVURLAsset(url: url, options: [
            AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue
        ])
    }
}

struct VideoImportValidator: Sendable {

    func validate(
        _ url: URL
    ) async throws {
        let isSecurityScoped =
            url.startAccessingSecurityScopedResource()

        defer {
            if isSecurityScoped {
                url.stopAccessingSecurityScopedResource()
            }
        }

        guard FileManager.default.fileExists(
            atPath: url.path
        ) else {
            throw VideoImportError.fileNotFound
        }

        guard FileManager.default.isReadableFile(
            atPath: url.path
        ) else {
            throw VideoImportError.fileNotReadable
        }

        let asset = AVURLAsset.wallpaperMovie(url)

        do {
            let isPlayable =
                try await asset.load(
                    .isPlayable
                )

            guard isPlayable else {
                throw VideoImportError.unsupportedVideo
            }

            let videoTracks =
                try await asset.loadTracks(
                    withMediaType: .video
                )

            guard !videoTracks.isEmpty else {
                throw VideoImportError.noVideoTrack
            }
            try Task.checkCancellation()
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as VideoImportError {
            throw error
        } catch {
            throw VideoImportError.couldNotReadMedia(
                error.localizedDescription
            )
        }
    }
}

enum VideoImportError: LocalizedError {
    case fileNotFound
    case fileNotReadable
    case invalidAppearance
    case unsupportedVideo
    case noVideoTrack
    case couldNotReadMedia(String)

    var errorDescription: String? {
        switch self {
        case .fileNotFound:
            return "The selected file no longer exists."

        case .fileNotReadable:
            return "Wallpaper Studio cannot read the selected file."

        case .invalidAppearance:
            return "Choose a loop of at least 0.1 seconds within this video's duration, or reset playback settings."

        case .unsupportedVideo:
            return "AVFoundation cannot play this codec or container. Try an H.264 MP4 or a compatible MOV."

        case .noVideoTrack:
            return "The selected file does not contain a playable video track."

        case .couldNotReadMedia(let message):
            return "The selected video could not be opened. \(message)"
        }
    }
}
