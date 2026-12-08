import Foundation

enum WallpaperType: String, CaseIterable, Codable, Hashable, Sendable {
    case video
    case aurora
    case web
    case image

    var displayName: String {
        switch self {
        case .web: "Local web wallpaper"
        case .aurora: "Metal scene"
        case .image: "Image"
        case .video: "Video"
        }
    }
}

struct Wallpaper: Identifiable, Codable, Hashable, Sendable {
    enum LocalEdit: String, Codable, Sendable { case title, author, tags }

    let id: UUID
    var title: String
    var author: String?
    var tags: [String] = []
    var isFavorite = false
    private(set) var localEdits: Set<LocalEdit> = []

    let assetRelativePath: String
    let package: PackageReceipt?
    let originalFilename: String
    let originalFileExtension: String
    let type: WallpaperType
    var bundledWebDemo: Bool?
    var webDefaults: WebProperties?
    var webOverride: WebProperties?
    var webProperties: WebProperties { webOverride ?? webDefaults ?? .standard }
    var mediaFacts: MediaFacts?
    var videoOverride: VideoAppearance?
    var videoAppearance: VideoAppearance { videoOverride ?? VideoAppearance() }
    var scenePackage: WallpaperPackage?
    var contentID: String? { package?.contentID ?? scenePackage?.id }
    var packageDefaults: AuroraSettings {
        guard let defaults = scenePackage?.aurora, defaults.isValid else { return .defaults }
        return defaults
    }
    var auroraOverride: AuroraSettings?
    var auroraSettings: AuroraSettings { auroraOverride ?? packageDefaults }

    var scalingMode: WallpaperScalingMode
    let createdAt: Date
    var updatedAt: Date

    var displayName: String { title }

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
        self.assetRelativePath = assetRelativePath
        self.package = package
        self.originalFilename = originalFilename
        self.originalFileExtension = originalFileExtension
        self.type = type
        self.scalingMode = scalingMode
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        title = try values.decode(String.self, forKey: .title)
        author = try values.decodeIfPresent(String.self, forKey: .author)
        tags = try values.decodeIfPresent([String].self, forKey: .tags) ?? []
        isFavorite = try values.decodeIfPresent(Bool.self, forKey: .isFavorite) ?? false
        localEdits = try values.decodeIfPresent(Set<LocalEdit>.self, forKey: .localEdits) ?? []
        package = try values.decodeIfPresent(PackageReceipt.self, forKey: .package)
        assetRelativePath = try values.decode(String.self, forKey: .assetRelativePath)
        originalFilename = try values.decodeIfPresent(String.self, forKey: .originalFilename)
            ?? (assetRelativePath as NSString).lastPathComponent
        originalFileExtension = try values.decodeIfPresent(String.self, forKey: .originalFileExtension)
            ?? (originalFilename as NSString).pathExtension
        type = try values.decodeIfPresent(WallpaperType.self, forKey: .type) ?? .video
        bundledWebDemo = try values.decodeIfPresent(Bool.self, forKey: .bundledWebDemo)
        let defaults = try values.decodeIfPresent(WebProperties.self, forKey: .webDefaults)
        webDefaults = defaults?.isValid == true ? defaults : nil
        let edits = try values.decodeIfPresent(WebProperties.self, forKey: .webOverride)
        webOverride = edits?.isValid == true ? edits : nil
        let measured = try values.decodeIfPresent(MediaFacts.self, forKey: .mediaFacts)
        mediaFacts = measured.flatMap { $0.width > 0 && $0.height > 0 && $0.bytes > 0 ? $0 : nil }
        let appearance = try values.decodeIfPresent(VideoAppearance.self, forKey: .videoOverride)
        videoOverride = appearance?.isValid == true ? appearance : nil
        scenePackage = try values.decodeIfPresent(WallpaperPackage.self, forKey: .scenePackage)
        let settings = try values.decodeIfPresent(AuroraSettings.self, forKey: .auroraOverride)
        auroraOverride = settings?.isValid == true ? settings : nil
        scalingMode = try values.decodeIfPresent(WallpaperScalingMode.self, forKey: .scalingMode) ?? .fill
        createdAt = try values.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
        updatedAt = try values.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }

    func hasSameMedia(as other: Wallpaper) -> Bool {
        id == other.id && type == other.type && assetRelativePath == other.assetRelativePath
    }

    mutating func applyPackageMetadata(_ manifest: WallpaperPackage, replacing old: Wallpaper?) {
        isFavorite = old?.isFavorite ?? false
        localEdits = old?.localEdits ?? []
        if let old, localEdits.contains(.title) { title = old.title }
        author = localEdits.contains(.author) ? old?.author : manifest.author
        tags = localEdits.contains(.tags) ? old?.tags ?? [] : manifest.tags ?? []
    }

    mutating func edit(title: String, author: String?, tags: [String]) throws {
        let title = try Self.cleaned(title, limit: 160)
        if self.title != title {
            self.title = title
            if contentID != nil { localEdits.insert(.title) }
        }
        guard contentID != nil, let author else { return }
        let credit = try Self.cleaned(author, limit: 160)
        let unique = try Self.cleanedTags(tags)
        if self.author != credit {
            self.author = credit
            localEdits.insert(.author)
        }
        if self.tags != unique {
            self.tags = unique
            localEdits.insert(.tags)
        }
    }

    mutating func addLocalTag(_ input: String) throws {
        let tag = try Self.cleaned(input, limit: 40)
        guard !tags.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) else { return }
        guard tags.count < 16 else { throw WallpaperLibraryError.tooManyTags }
        tags.append(tag)
        if contentID != nil { localEdits.insert(.tags) }
    }

    var authoredSceneID: String { "local.wallpaperstudio.s" + id.uuidString.lowercased() }

    static func cleanedTags(_ tags: [String]) throws -> [String] {
        var unique: [String] = []
        for tag in tags {
            let value = try Self.cleaned(tag, limit: 40)
            if !unique.contains(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) {
                unique.append(value)
            }
        }
        guard unique.count <= 16 else { throw WallpaperLibraryError.tooManyTags }
        return unique
    }

    static func cleaned(_ value: String, limit: Int) throws -> String {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.utf8.count <= limit, text.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw WallpaperLibraryError.invalidText(limit) }
        return text
    }
}
