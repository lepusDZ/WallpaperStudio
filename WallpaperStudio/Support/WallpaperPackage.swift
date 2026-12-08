import Foundation
import ImageIO

enum PackageValidationError: Error, Equatable {
    case invalidRoot, invalidManifest, unsupportedSchema, invalidID, invalidMetadata
    case unsupportedType, invalidVersion, newerAppRequired, invalidPath
    case invalidTree, invalidVideo, invalidPreview
}

/// Paths are relative names, never durable access tokens.
struct WallpaperPackage: Codable, Hashable, Sendable {
    let schemaVersion: Int
    var id: String
    let revision: Int32
    let title: String
    let author: String
    let type: String
    var entrypoint: String
    var preview: String
    let tags: [String]?
    let minimumAppVersion: String

    var aurora: AuroraSettings? = nil

    var web: WebContent? = nil

    private typealias Failure = PackageValidationError
    static let manifestLimit = 64 * 1024
    private static let previewLimit = 8 * 1024 * 1024
    static let totalLimit: Int64 = 8 * 1024 * 1024 * 1024

    private struct Header: Decodable { let schemaVersion: Int }

    static func validate(_ data: Data, appVersion: String) throws -> Self {
        let decoder = JSONDecoder()
        guard data.count <= manifestLimit, !data.contains(0),
              String(data: data, encoding: .utf8) != nil,
              let header = try? decoder.decode(Header.self, from: data) else {
            throw Failure.invalidManifest
        }
        guard [1, 2, 3, 4].contains(header.schemaVersion) else { throw Failure.unsupportedSchema }
        guard let package = try? decoder.decode(Self.self, from: data) else {
            throw Failure.invalidManifest
        }
        let labels = package.id.components(separatedBy: ".")
        guard package.id.utf8.count <= 128, labels.count >= 2,
              let first = package.id.utf8.first, (97...122).contains(first),
              labels.allSatisfy({ label in
                  (1...63).contains(label.utf8.count) && !label.hasPrefix("-") &&
                  !label.hasSuffix("-") && label.utf8.allSatisfy {
                      (97...122).contains($0) || (48...57).contains($0) || $0 == 45
                  }
              }) else { throw Failure.invalidID }

        func validText(_ value: String, limit: Int) -> Bool {
            value.utf8.count <= limit && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                value.rangeOfCharacter(from: .controlCharacters) == nil
        }
        let tags = package.tags ?? []
        guard package.revision > 0, validText(package.title, limit: 160),
              validText(package.author, limit: 160), tags.count <= 16,
              tags.allSatisfy({ validText($0, limit: 40) }) else { throw Failure.invalidMetadata }

        let current = try version(appVersion)
        let minimum = try version(package.minimumAppVersion)
        guard !current.lexicographicallyPrecedes(minimum) else { throw Failure.newerAppRequired }
        if package.schemaVersion == 3 {
            guard package.type == "web", let web = package.web, package.aurora == nil,
                  package.entrypoint == "index.html", package.preview == "preview.png" else {
                throw Failure.invalidManifest
            }
            try web.validate()
            return package
        }
        guard package.web == nil else { throw Failure.invalidManifest }
        if [2, 4].contains(package.schemaVersion), package.type == "aurora" {
            guard package.entrypoint.isEmpty, package.preview.isEmpty,
                  let settings = package.aurora, settings.isValid,
                  package.schemaVersion == 4 || settings.packageSchema == 2 else { throw Failure.invalidManifest }
            return package
        }
        let allowed: [String]
        switch (package.schemaVersion, package.type) {
        case (1, "video"): allowed = ["mp4", "mov", "m4v"]
        case (2, "image"): allowed = ["png", "jpg", "jpeg", "heif", "heic"]
        default: throw Failure.unsupportedType
        }
        guard package.aurora == nil else { throw Failure.invalidManifest }
        guard validPath(package.entrypoint), validPath(package.preview),
              allowed.contains(package.videoExtension), package.entrypoint != package.preview,
              ["png", "jpg", "jpeg"].contains(package.previewExtension) else {
            throw Failure.invalidPath
        }
        return package
    }

    private static func version(_ value: String) throws -> [UInt32] {
        let parts = value.components(separatedBy: ".")
        guard parts.count == 3 else { throw Failure.invalidVersion }
        return try parts.map {
            guard let n = UInt32($0), String(n) == $0 else { throw Failure.invalidVersion }
            return n
        }
    }

    private static func validPath(_ path: String) -> Bool {
        let parts = path.components(separatedBy: "/")
        return parts.count <= 8 && parts.allSatisfy { part in
            guard let first = part.utf8.first, part.utf8.count <= 100,
                  part.last != ".", part.last != " " else { return false }
            func alphanumeric(_ c: UInt8) -> Bool {
                (48...57).contains(c) || (65...90).contains(c) || (97...122).contains(c)
            }
            return alphanumeric(first) && part.utf8.allSatisfy {
                alphanumeric($0) || [32, 45, 46, 95].contains($0)
            }
        }
    }

    private var videoExtension: String { (entrypoint as NSString).pathExtension.lowercased() }
    private var previewExtension: String { (preview as NSString).pathExtension.lowercased() }

    static func load(at url: URL, appVersion: String) throws -> Self {
        try Task.checkCancellation()
        guard url.pathExtension == "wallpaperstudio",
              let root = try? LocalDirectory.open(url) else { throw Failure.invalidRoot }
        let manifest: Data
        do {
            manifest = try root.read("manifest.json", limit: manifestLimit)
        } catch is CancellationError { throw CancellationError() }
        catch { throw Failure.invalidManifest }

        let package = try validate(manifest, appVersion: appVersion)
        do {
            if package.type == "aurora" {
                guard try root.names(limit: 1) == ["manifest.json"] else { throw Failure.invalidTree }
                return package
            }
            try package.checkTree(root)
            try Task.checkCancellation()
            if let web = package.web {
                for path in [package.entrypoint] + Array(web.assets.values) {
                    try Task.checkCancellation()
                    let ext = (path as NSString).pathExtension
                    if ["html", "js", "css"].contains(ext) {
                        let bytes = try read(path, in: root, limit: 512 * 1024)
                        guard !bytes.contains(0), String(data: bytes, encoding: .utf8) != nil else {
                            throw Failure.invalidTree
                        }
                    } else if ["jpg", "png"].contains(ext) {
                        let bytes = try read(path, in: root, limit: WebContent.assetBytes)
                        _ = try StillImageDecoder.decode(bytes, maxSide: 256, expectedExtension: ext)
                    } else if ext == "mp4" {
                        let prefix = try read(path, in: root, limit: 4097, prefixOnly: true)
                        guard validVideo(prefix) else { throw Failure.invalidVideo }
                    }
                }
            } else if package.type == "image" {
                let data = try read(package.entrypoint, in: root, limit: StillImageDecoder.byteLimit)
                _ = try StillImageDecoder.decode(data, maxSide: 1280, expectedExtension: package.videoExtension)
            } else {
                let header = try read(package.entrypoint, in: root, limit: 4097, prefixOnly: true)
                guard validVideo(header) else { throw Failure.invalidVideo }
            }
            try Task.checkCancellation()
            let cover = try read(package.preview, in: root, limit: previewLimit)
            guard package.validPreview(cover) else { throw Failure.invalidPreview }
            try Task.checkCancellation()
            return package
        } catch is CancellationError { throw CancellationError() }
        catch let error as Failure { throw error }
        catch { throw Failure.invalidTree }
    }

    private static func read(_ path: String, in root: LocalDirectory,
                             limit: Int, prefixOnly: Bool = false) throws -> Data {
        var parts = path.components(separatedBy: "/")
        let leaf = parts.removeLast()
        var directory = root
        for part in parts { directory = try directory.child(part) }
        return try directory.read(leaf, limit: limit, prefixOnly: prefixOnly)
    }

    private func checkTree(_ root: LocalDirectory) throws {
        let device = try root.info().st_dev
        var remaining = web == nil ? Self.totalLimit : Int64(WebContent.totalBytes)
        var files: Set<String> = ["manifest.json", entrypoint, preview]
        if let web { files.formUnion(web.assets.values) }
        var folders = Set<String>()
        for path in files {
            var prefix = ""
            for part in path.split(separator: "/").dropLast() {
                prefix += String(part) + "/"
                folders.insert(prefix)
            }
        }

        func walk(_ directory: LocalDirectory, prefix: String) throws {
            try Task.checkCancellation()
            let names = try directory.names(limit: files.count + folders.count)
            guard Set(names.map { $0.lowercased() }).count == names.count else {
                throw Failure.invalidTree
            }
            for name in names {
                let path = prefix + name
                guard Self.validPath(path), let item = try directory.info(name),
                      item.st_dev == device else { throw Failure.invalidTree }
                if item.isFolder {
                    guard folders.remove(path + "/") != nil else { throw Failure.invalidTree }
                    try walk(directory.child(name), prefix: path + "/")
                } else {
                    guard files.remove(path) != nil, item.isSingleFile,
                          item.st_size > 0, item.st_size <= remaining else { throw Failure.invalidTree }
                    if web != nil && item.st_size > WebContent.assetBytes { throw Failure.invalidTree }
                    remaining -= item.st_size
                    if path == preview && item.st_size > Self.previewLimit { throw Failure.invalidPreview }
                    if path == entrypoint && type == "image" && item.st_size > StillImageDecoder.byteLimit { throw Failure.invalidTree }
                    if path == entrypoint && type == "video" && item.st_size < 16 { throw Failure.invalidVideo }
                }
            }
        }
        try walk(root, prefix: "")
        guard files.isEmpty, folders.isEmpty else { throw Failure.invalidTree }
    }

    private static func validVideo(_ data: Data) -> Bool {
        guard data.count >= 16, data[4..<8].elementsEqual("ftyp".utf8) else { return false }
        let size = data.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
        let brand = String(decoding: data[8..<12], as: UTF8.self)
        return (16...4096).contains(size) && size < data.count && size.isMultiple(of: 4) &&
            ["isom", "iso2", "iso4", "iso5", "iso6", "mp41", "mp42", "avc1", "qt  ", "M4V "].contains(brand)
    }

    private func validPreview(_ data: Data) -> Bool {
        let png = previewExtension == "png"
        let signature: [UInt8] = png ? [137, 80, 78, 71, 13, 10, 26, 10] : [255, 216, 255]
        guard data.starts(with: signature) else { return false }
        let expected = png ? "public.png" : "public.jpeg"
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source), type as String == expected,
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Int,
              (1...8192).contains(width), (1...8192).contains(height),
              width * height <= 16_777_216 else { return false }
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, options),
              image.width == width, image.height == height else { return false }
        return CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
    }
}
