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
    var rotation: WallpaperRotation?
    var span: SpanMembership?
    var videoCrop: Double?
    var scalingOverride: WallpaperScalingMode?
    var auroraOverride: AuroraSettings?
    let wallpaperID: UUID

    init(
        displayIdentity: DisplayIdentity,
        wallpaperID: UUID
    ) {
        self.displayIdentity = displayIdentity
        self.wallpaperID = wallpaperID
    }

    func applyingAppearance(to wallpaper: Wallpaper) -> Wallpaper {
        var item = wallpaper
        if let mode = scalingOverride { item.scalingMode = mode }
        if let crop = videoCrop, item.type == .video {
            var appearance = item.videoAppearance
            appearance.zoom = crop
            item.videoOverride = appearance
        }
        if let settings = auroraOverride { item.auroraOverride = settings }
        return item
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

        try container.encodeIfPresent(rotation, forKey: .rotation)
        try container.encodeIfPresent(videoCrop, forKey: .videoCrop)
        try container.encodeIfPresent(span, forKey: .span)
        try container.encodeIfPresent(scalingOverride, forKey: .scalingOverride)
        try container.encodeIfPresent(auroraOverride, forKey: .auroraOverride)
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

        rotation = try container.decodeIfPresent(WallpaperRotation.self, forKey: .rotation)
        let crop = try container.decodeIfPresent(Double.self, forKey: .videoCrop)
        videoCrop = crop.flatMap { (1...3).contains($0) ? $0 : nil }
        span = try container.decodeIfPresent(SpanMembership.self, forKey: .span)
        scalingOverride = try container.decodeIfPresent(WallpaperScalingMode.self, forKey: .scalingOverride)
        let settings = try container.decodeIfPresent(AuroraSettings.self, forKey: .auroraOverride)
        auroraOverride = settings?.isValid == true ? settings : nil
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
        case span, scalingOverride, videoCrop, rotation
        case auroraOverride
        case wallpaperID
    }
}

struct WallpaperLibraryState: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 7
    static let quickLimit = 6

    var schemaVersion: Int
    var wallpapers: [Wallpaper]
    var assignments: [WallpaperDisplayAssignment]
    var collections: [WallpaperCollection] = []
    var displayProfiles: [DisplayProfile] = []
    var previousLayout: [WallpaperDisplayAssignment]?
    var recentlyApplied: [UUID] = []

    init(
        schemaVersion: Int = Self.currentSchemaVersion,
        wallpapers: [Wallpaper] = [],
        assignments: [WallpaperDisplayAssignment] = []
    ) {
        self.schemaVersion = schemaVersion
        self.wallpapers = wallpapers
        self.assignments = assignments
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try values.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        wallpapers = try values.decodeIfPresent([Wallpaper].self, forKey: .wallpapers) ?? []
        assignments = try values.decodeIfPresent([WallpaperDisplayAssignment].self, forKey: .assignments) ?? []
        collections = try values.decodeIfPresent([WallpaperCollection].self, forKey: .collections) ?? []
        displayProfiles = try values.decodeIfPresent([DisplayProfile].self, forKey: .displayProfiles) ?? []
        previousLayout = try values.decodeIfPresent([WallpaperDisplayAssignment].self, forKey: .previousLayout)
        let history = try values.decodeIfPresent([UUID].self, forKey: .recentlyApplied) ?? []
        recentlyApplied = Array(history.prefix(Self.quickLimit))
    }

    func visible(query: String, favoritesOnly: Bool, sortByName: Bool) -> [Wallpaper] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return wallpapers.filter { item in
            guard !favoritesOnly || item.isFavorite else { return false }
            guard !search.isEmpty else { return true }
            let fields = [item.title, item.originalFilename, item.author ?? "", item.contentID ?? ""]
            return (fields + item.tags).contains { $0.localizedStandardContains(search) }
        }.sorted { lhs, rhs in
            if sortByName {
                let order = lhs.title.localizedStandardCompare(rhs.title)
                if order != .orderedSame { return order == .orderedAscending }
            }
            return Self.newer(lhs, rhs)
        }
    }

    func quickChoices(excluding missing: Set<UUID>) -> [Wallpaper] {
        let available = wallpapers.filter { !missing.contains($0.id) }
        let sorted = available.sorted { lhs, rhs in
            if lhs.isFavorite != rhs.isFavorite { return lhs.isFavorite }
            let left = recentlyApplied.firstIndex(of: lhs.id) ?? Int.max
            let right = recentlyApplied.firstIndex(of: rhs.id) ?? Int.max
            return left == right ? Self.newer(lhs, rhs) : left < right
        }
        return Array(sorted.prefix(Self.quickLimit))
    }

    private static func newer(_ lhs: Wallpaper, _ rhs: Wallpaper) -> Bool {
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}
