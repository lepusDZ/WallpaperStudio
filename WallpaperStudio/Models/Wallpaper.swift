import Foundation

enum WallpaperType: String, Codable, Hashable, Sendable {
    case video

    var displayName: String {
        rawValue.capitalized
    }
}

struct Wallpaper: Identifiable, Codable, Hashable, Sendable {

    let id: UUID
    var title: String

    let assetRelativePath: String
    let package: PackageReceipt?
    let originalFilename: String
    let originalFileExtension: String
    let type: WallpaperType

    var scalingMode: WallpaperScalingMode

    let createdAt: Date
    var updatedAt: Date

    var displayName: String {
        title
    }

    init(
        id: UUID,
        title: String,
        assetRelativePath: String,
        originalFilename: String,
        originalFileExtension: String,
        package: PackageReceipt? = nil,
        type: WallpaperType = .video,
        scalingMode: WallpaperScalingMode = .fill,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.title = title
        self.package = package
        self.assetRelativePath = assetRelativePath
        self.originalFilename = originalFilename
        self.originalFileExtension = originalFileExtension
        self.type = type
        self.scalingMode = scalingMode
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(
        from decoder: Decoder
    ) throws {
        let container =
            try decoder.container(
                keyedBy: CodingKeys.self
            )

        id = try container.decode(
            UUID.self,
            forKey: .id
        )

        title = try container.decode(
            String.self,
            forKey: .title
        )

        package = try container.decodeIfPresent(PackageReceipt.self, forKey: .package)
        assetRelativePath =
            try container.decode(
                String.self,
                forKey: .assetRelativePath
            )

        originalFilename =
            try container.decodeIfPresent(
                String.self,
                forKey: .originalFilename
            )
            ?? URL(
                fileURLWithPath:
                    assetRelativePath
            ).lastPathComponent

        originalFileExtension =
            try container.decodeIfPresent(
                String.self,
                forKey: .originalFileExtension
            )
            ?? URL(
                fileURLWithPath:
                    originalFilename
            ).pathExtension

        type =
            try container.decodeIfPresent(
                WallpaperType.self,
                forKey: .type
            )
            ?? .video

        scalingMode =
            try container.decodeIfPresent(
                WallpaperScalingMode.self,
                forKey: .scalingMode
            )
            ?? .fill

        let decodedCreatedAt =
            try container.decodeIfPresent(
                Date.self,
                forKey: .createdAt
            )
            ?? Date(timeIntervalSince1970: 0)

        createdAt = decodedCreatedAt

        updatedAt =
            try container.decodeIfPresent(
                Date.self,
                forKey: .updatedAt
            )
            ?? decodedCreatedAt
    }
}
