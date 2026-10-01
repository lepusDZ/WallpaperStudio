import Foundation

struct WallpaperDisplayAssignment: Codable, Hashable, Sendable {
    let displayID: String
    let wallpaperID: UUID
}

struct WallpaperLibraryState: Codable, Equatable, Sendable {

    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var wallpapers: [Wallpaper]
    var assignments: [WallpaperDisplayAssignment]

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        wallpapers: [Wallpaper] = [],
        assignments: [WallpaperDisplayAssignment] = []
    ) {
        self.schemaVersion = schemaVersion
        self.wallpapers = wallpapers
        self.assignments = assignments
    }

    init(
        from decoder: Decoder
    ) throws {
        let container =
            try decoder.container(
                keyedBy: CodingKeys.self
            )

        schemaVersion =
            try container.decodeIfPresent(
                Int.self,
                forKey: .schemaVersion
            )
            ?? Self.currentSchemaVersion

        wallpapers =
            try container.decodeIfPresent(
                [Wallpaper].self,
                forKey: .wallpapers
            )
            ?? []

        assignments =
            try container.decodeIfPresent(
                [WallpaperDisplayAssignment].self,
                forKey: .assignments
            )
            ?? []
    }
}
