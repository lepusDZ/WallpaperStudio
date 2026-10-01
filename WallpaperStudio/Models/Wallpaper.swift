import Foundation

enum WallpaperType: String, Hashable, Sendable {
    case video

    var displayName: String {
        rawValue.capitalized
    }
}

struct Wallpaper: Identifiable, Hashable, Sendable {

    let id: UUID
    var title: String

    let assetRelativePath: String
    let originalFilename: String
    let originalFileExtension: String
    let type: WallpaperType

    var scalingMode: WallpaperScalingMode

    let createdAt: Date
    var updatedAt: Date

    var displayName: String {
        title
    }
}
