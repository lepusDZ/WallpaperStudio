import Foundation

struct DisplayIdentity: Codable, Equatable, Hashable, Sendable {
    let persistentID: String
    let vendorID: UInt32
    let modelID: UInt32
    let serialNumber: UInt32
    let name: String
    let isBuiltIn: Bool

    init(
        display: DisplayDescriptor
    ) {
        persistentID = display.id.rawValue
        vendorID = display.vendorID
        modelID = display.modelID
        serialNumber = display.serialNumber
        name = display.name
        isBuiltIn = display.isBuiltIn
    }

    init(
        persistentID: String,
        vendorID: UInt32 = 0,
        modelID: UInt32 = 0,
        serialNumber: UInt32 = 0,
        name: String = "",
        isBuiltIn: Bool = false
    ) {
        self.persistentID = persistentID
        self.vendorID = vendorID
        self.modelID = modelID
        self.serialNumber = serialNumber
        self.name = name
        self.isBuiltIn = isBuiltIn
    }
}

struct WallpaperDisplayAssignment: Codable, Equatable, Hashable, Sendable {
    var displayIdentity: DisplayIdentity
    let wallpaperID: UUID

    init(
        displayIdentity: DisplayIdentity,
        wallpaperID: UUID
    ) {
        self.displayIdentity = displayIdentity
        self.wallpaperID = wallpaperID
    }

    func encode(
        to encoder: Encoder
    ) throws {
        var container =
            encoder.container(
                keyedBy: CodingKeys.self
            )

        try container.encode(
            displayIdentity,
            forKey: .displayIdentity
        )

        try container.encode(
            wallpaperID,
            forKey: .wallpaperID
        )
    }

    init(
        from decoder: Decoder
    ) throws {
        let container =
            try decoder.container(
                keyedBy: CodingKeys.self
            )

        wallpaperID = try container.decode(
            UUID.self,
            forKey: .wallpaperID
        )

        if let displayIdentity =
            try container.decodeIfPresent(
                DisplayIdentity.self,
                forKey: .displayIdentity
            ) {

            self.displayIdentity = displayIdentity
            return
        }

        let legacyDisplayID =
            try container.decode(
                String.self,
                forKey: .displayID
            )

        displayIdentity = DisplayIdentity(
            persistentID: legacyDisplayID
        )
    }

    private enum CodingKeys: String, CodingKey {
        case displayIdentity
        case displayID
        case wallpaperID
    }
}

struct WallpaperLibraryState: Codable, Equatable, Sendable {

    static let currentSchemaVersion = 2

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
