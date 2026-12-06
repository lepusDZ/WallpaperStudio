import Foundation

/// Virtual resource names stay stable when an install flattens physical filenames.
struct WebContent: Codable, Hashable, Sendable {
    var assets: [String: String]
    let defaults: WebProperties

    static let totalBytes = 32 * 1024 * 1024
    static let assetBytes = 8 * 1024 * 1024
    static let mime = ["html": "text/html", "css": "text/css", "js": "text/javascript",
                       "png": "image/png", "jpg": "image/jpeg", "mp4": "video/mp4"]

    static var demoURL: URL? {
        Bundle.main.url(forResource: "TidalLines", withExtension: "wallpaperstudio")
    }

    static func validName(_ name: String) -> Bool {
        let parts = name.components(separatedBy: "/")
        return parts.count <= 4 && name.utf8.count <= 200 && parts.allSatisfy { part in
            guard let first = part.utf8.first, (97...122).contains(first),
                  part.utf8.count <= 64, part.last != "." else { return false }
            return part.utf8.allSatisfy {
                (97...122).contains($0) || (48...57).contains($0) || [45, 46, 95].contains($0)
            }
        }
    }

    func validate() throws {
        let reserved: Set<String> = ["manifest.json", "index.html", "preview.png"]
        guard defaults.isValid, assets.count <= 30, Set(assets.values).count == assets.count else {
            throw PackageValidationError.invalidManifest
        }
        for (name, path) in assets {
            let ext = (name as NSString).pathExtension
            guard Self.validName(name), Self.validName(path), Self.mime[ext] != nil, ext != "html",
                  (path as NSString).pathExtension == ext,
                  !reserved.contains(name), !reserved.contains(path) else {
                throw PackageValidationError.invalidPath
            }
        }
        for paths in [Set(assets.keys).union(reserved), Set(assets.values).union(reserved)] {
            for file in paths where paths.contains(where: { $0.hasPrefix(file + "/") }) {
                throw PackageValidationError.invalidPath
            }
        }
    }

    func flattened() -> Self {
        var result = self
        for (index, key) in assets.keys.sorted().enumerated() {
            result.assets[key] = "asset-\(index)." + (key as NSString).pathExtension
        }
        return result
    }
}

struct WebProperties: Codable, Hashable, Sendable {
    var tempo: Int
    var warm: Bool
    static let standard = Self(tempo: 2, warm: false)
    var isValid: Bool { (1...4).contains(tempo) }
}
