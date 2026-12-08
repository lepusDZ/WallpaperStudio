import Foundation

struct VideoPackageOptions: Encodable, Equatable, Sendable {
    let title: String
    let author: String
    let tags: [String]
    let coverFraction: Double?

    init(title: String, author: String, tags: [String], coverFraction: Double?) throws {
        self.title = try Wallpaper.cleaned(title, limit: 160)
        self.author = try Wallpaper.cleaned(author, limit: 160)
        self.tags = try Wallpaper.cleanedTags(tags)
        guard coverFraction.map({ (0...1).contains($0) }) ?? true else { throw VideoThumbnailError.invalidPosition }
        self.coverFraction = coverFraction
    }
}
