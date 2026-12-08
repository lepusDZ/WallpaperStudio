import Combine
import Foundation

@MainActor
final class WallpaperLibrary: ObservableObject {
    @Published private(set) var state = WallpaperLibraryState()
    @Published private(set) var missingAssetIDs: Set<UUID> = []
    @Published private(set) var thumbnailRevision = 0
    @Published var transferTask: Task<Void, Never>?
    @Published var importReport: ImportReport?
    @Published var importProgress: String?

    private let persistence: WallpaperLibraryPersistence

    var wallpapers: [Wallpaper] { state.wallpapers }
    var assignments: [WallpaperDisplayAssignment] { state.assignments }

    init(persistence: WallpaperLibraryPersistence) {
        self.persistence = persistence
    }

    func load() { state = persistence.load() }

    func wallpaper(withID id: UUID) -> Wallpaper? {
        wallpapers.first { $0.id == id }
    }

    func thumbnailsDidRegenerate() { thumbnailRevision += 1 }

    func refreshMissingAssets(in storage: WallpaperStorage) {
        let missing = Set(wallpapers.compactMap { wallpaper -> UUID? in
            guard wallpaper.type != .aurora else { return nil }
            guard let path = try? storage.assetURL(for: wallpaper).path else { return wallpaper.id }
            return FileManager.default.isReadableFile(atPath: path) ? nil : wallpaper.id
        })
        if missing != missingAssetIDs { missingAssetIDs = missing }
    }

    /// Adding the built-in wallpaper never assigns a display or creates a media file.
    func addAurora() throws -> Wallpaper {
        let now = Date()
        let titles = Set(wallpapers.map { $0.title.lowercased() })
        var number = 1
        while titles.contains(number == 1 ? "aurora" : "aurora \(number)") { number += 1 }
        let title = number == 1 ? "Aurora" : "Aurora \(number)"
        let item = Wallpaper(id: UUID(), title: title, assetRelativePath: "",
                             originalFilename: "", originalFileExtension: "", type: .aurora,
                             createdAt: now, updatedAt: now)
        try add(item)
        return item
    }

    func createScene(title: String, author: String, tags: [String], settings: AuroraSettings) throws -> Wallpaper {
        guard settings.isValid else { throw WallpaperLibraryError.invalidAuroraSettings }
        let name = try Wallpaper.cleaned(title, limit: 160)
        let author = author.trimmingCharacters(in: .whitespacesAndNewlines)
        let credit = author.isEmpty ? "Local creator" : try Wallpaper.cleaned(author, limit: 160)
        let tags = try Wallpaper.cleanedTags(tags)
        let now = Date()
        var item = Wallpaper(id: UUID(), title: name, assetRelativePath: "", originalFilename: "",
                             originalFileExtension: "", type: .aurora, createdAt: now, updatedAt: now)
        let manifest = WallpaperPackage(schemaVersion: settings.packageSchema, id: item.authoredSceneID, revision: 1,
                                       title: name, author: credit, type: "aurora", entrypoint: "", preview: "",
                                       tags: tags, minimumAppVersion: "0.1.0", aurora: settings)
        item.scenePackage = manifest
        item.applyPackageMetadata(manifest, replacing: nil)
        try add(item)
        return item
    }

    func add(_ wallpaper: Wallpaper) throws {
        guard self.wallpaper(withID: wallpaper.id) == nil else { throw WallpaperLibraryError.duplicateWallpaperID }
        var next = state
        next.wallpapers.append(wallpaper)
        next.wallpapers.sort { $0.createdAt < $1.createdAt }
        try commit(next)
    }

    /// A new raw import owns its files until the index write succeeds.
    func finishImport(_ wallpaper: Wallpaper, in storage: WallpaperStorage) throws {
        guard self.wallpaper(withID: wallpaper.id) == nil else { throw WallpaperLibraryError.duplicateWallpaperID }
        do {
            try Task.checkCancellation()
            try add(wallpaper)
        } catch {
            let failure = error
            do { try removeFiles(for: wallpaper, in: storage) }
            catch { throw PackageTransferError.cleanup }
            throw failure
        }
    }

    @discardableResult
    func remove(wallpaperID: UUID) throws -> Wallpaper {
        guard let first = try remove([wallpaperID]).first else { throw WallpaperLibraryError.wallpaperNotFound }
        return first
    }

    func remove(_ ids: Set<UUID>) throws -> [Wallpaper] {
        var next = state
        let removed = next.wallpapers.filter { ids.contains($0.id) }
        guard !ids.isEmpty, removed.count == ids.count else { throw WallpaperLibraryError.wallpaperNotFound }
        next.wallpapers.removeAll { ids.contains($0.id) }
        next.assignments.removeAll { ids.contains($0.wallpaperID) }
        next.forget(ids)
        try commit(next)
        missingAssetIDs.subtract(ids)
        return removed
    }

    func removeFiles(for removed: Wallpaper, in storage: WallpaperStorage) throws {
        guard removed.type != .aurora, wallpaper(withID: removed.id) == nil else { return }
        if removed.package == nil { try storage.removeThumbnail(for: removed.id) }
        // A legacy filename can belong to several library entries.
        guard !wallpapers.contains(where: {
            $0.assetRelativePath.caseInsensitiveCompare(removed.assetRelativePath) == .orderedSame
        }) else { return }
        try storage.removeAsset(for: removed)
    }

    func assign(wallpaperID: UUID, to display: DisplayDescriptor) throws {
        guard wallpaper(withID: wallpaperID) != nil else { throw WallpaperLibraryError.wallpaperNotFound }
        if assignments.contains(where: {
            $0.wallpaperID == wallpaperID && $0.rotation == nil && $0.span == nil && $0.displayIdentity == DisplayIdentity(display: display)
        }) { return }
        var next = state
        next.assignments.removeAll { $0.displayIdentity.persistentID == display.id.rawValue }
        next.assignments.append(.init(displayIdentity: DisplayIdentity(display: display), wallpaperID: wallpaperID))
        try commit(next)
    }

    func updateAuroraOverride(_ settings: AuroraSettings?, wallpaperID: UUID, displayID: DisplayID) throws {
        guard wallpaper(withID: wallpaperID)?.type == .aurora, settings?.isValid != false,
              let index = assignments.firstIndex(where: {
                  $0.wallpaperID == wallpaperID && $0.displayIdentity.persistentID == displayID.rawValue
              }) else { throw WallpaperLibraryError.invalidAuroraSettings }
        var next = state
        next.assignments[index].auroraOverride = settings
        try commit(next)
    }

    func recordApplication(_ id: UUID) throws {
        guard wallpaper(withID: id) != nil, state.recentlyApplied.first != id else { return }
        var next = state
        next.recentlyApplied.removeAll { $0 == id }
        next.recentlyApplied.insert(id, at: 0)
        next.recentlyApplied = Array(next.recentlyApplied.prefix(WallpaperLibraryState.quickLimit))
        try commit(next)
    }

    func clearAssignment(for display: DisplayDescriptor) throws {
        var next = state
        next.assignments.removeAll { $0.displayIdentity.persistentID == display.id.rawValue }
        try commit(next)
    }

    func refreshDisplayIdentity(for assignment: WallpaperDisplayAssignment, using display: DisplayDescriptor) throws {
        guard let index = assignments.firstIndex(of: assignment) else { return }
        var next = state
        next.assignments[index].displayIdentity = DisplayIdentity(display: display)
        try commit(next)
    }

    @discardableResult
    func toggleFavorite(_ id: UUID) throws -> Wallpaper {
        try update(id) { $0.isFavorite.toggle() }
    }

    @discardableResult
    func edit(_ id: UUID, title: String, author: String? = nil, tags: [String] = []) throws -> Wallpaper {
        try update(id) { try $0.edit(title: title, author: author, tags: tags) }
    }

    func updateScalingMode(_ mode: WallpaperScalingMode, for id: UUID) throws -> Wallpaper {
        try update(id) { $0.scalingMode = mode }
    }

    func updateVideoAppearance(_ appearance: VideoAppearance, for id: UUID) throws -> Wallpaper {
        try update(id) { wallpaper in
            guard wallpaper.type == .video, appearance.isValid else { throw VideoImportError.invalidAppearance }
            wallpaper.videoOverride = appearance == VideoAppearance() ? nil : appearance
        }
    }

    func updateWebProperties(_ properties: WebProperties, for id: UUID) throws -> Wallpaper {
        try update(id) { item in
            guard item.type == .web, properties.isValid else { throw PackageTransferError.invalidPackage }
            item.webOverride = properties == item.webDefaults ? nil : properties
        }
    }

    func updateAurora(_ settings: AuroraSettings, for id: UUID) throws -> Wallpaper {
        try update(id) { wallpaper in
            guard wallpaper.type == .aurora, settings.isValid else {
                throw WallpaperLibraryError.invalidAuroraSettings
            }
            wallpaper.auroraOverride = settings == wallpaper.packageDefaults ? nil : settings
        }
    }

    private func update(_ id: UUID, change: (inout Wallpaper) throws -> Void) throws -> Wallpaper {
        guard let index = wallpapers.firstIndex(where: { $0.id == id }) else {
            throw WallpaperLibraryError.wallpaperNotFound
        }
        var next = state
        try change(&next.wallpapers[index])
        guard next.wallpapers[index] != wallpapers[index] else { return wallpapers[index] }
        next.wallpapers[index].updatedAt = Date()
        try commit(next)
        return next.wallpapers[index]
    }

    func commit(_ next: WallpaperLibraryState) throws {
        guard next != state else { return }
        try persistence.save(next)
        state = next
    }

    // Older entries lack credits. Backfill them without forcing a write on launch.
    func loadMissingCredits(using transfer: WallpaperPackageTransfer) async {
        var credits: [UUID: WallpaperPackage] = [:]
        for item in wallpapers where item.package != nil && item.author == nil {
            guard !Task.isCancelled else { return }
            if let receipt = item.package, let manifest = try? await transfer.metadata(for: item) {
                credits[receipt.installation] = manifest
            }
        }
        guard !credits.isEmpty, !Task.isCancelled else { return }
        var next = state
        for index in next.wallpapers.indices {
            let item = next.wallpapers[index]
            guard item.author == nil, let receipt = item.package,
                  let manifest = credits[receipt.installation] else { continue }
            next.wallpapers[index].author = manifest.author
            next.wallpapers[index].tags = manifest.tags ?? []
        }
        state = next
    }
}

enum WallpaperLibraryError: LocalizedError {
    case newerLibrary, duplicateWallpaperID, wallpaperNotFound, displayNotFound, tooManyTags
    case invalidText(Int), invalidAuroraSettings

    var errorDescription: String? {
        switch self {
        case .newerLibrary: return "This library needs a newer version of Wallpaper Studio. Its files have been preserved."
        case .duplicateWallpaperID: return "A wallpaper with this ID already exists in the library."
        case .wallpaperNotFound: return "The selected wallpaper is no longer in the library."
        case .displayNotFound: return "The selected display is no longer connected."
        case .tooManyTags: return "Use up to 16 tags."
        case .invalidAuroraSettings: return "Choose Aurora colors, speed and intensity within the supported ranges."
        case .invalidText(let limit): return "Enter nonblank text without control characters, up to \(limit) UTF-8 bytes per field."
        }
    }
}

extension WallpaperLibrary {
    /// No suspension between exclusive install and the atomic Library.json write.
    /// Other library operations may run during copying, so compare the old receipt again.
    func importPackage(from source: URL, using transfer: WallpaperPackageTransfer,
                       approveUpdate: (Wallpaper, WallpaperPackage) -> Bool,
                       didCommit: (Wallpaper) -> Void = { _ in }) async throws -> Wallpaper {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let manifest = try await transfer.inspect(source)
        let bundledDemo = manifest.type == "web" && source.standardizedFileURL == WebContent.demoURL?.standardizedFileURL
        let previous = try existingPackage(manifest, bundledDemo: bundledDemo)
        if let previous, !approveUpdate(previous, manifest) { throw CancellationError() }
        if manifest.type == "aurora" {
            // All scene data is in the validated value. Never reopen an imported resource at render time.
            guard try await transfer.inspect(source) == manifest else { throw PackageTransferError.changed }
            try Task.checkCancellation()
            let current = try existingPackage(manifest, bundledDemo: bundledDemo)
            guard current?.id == previous?.id, current?.scenePackage == previous?.scenePackage else {
                throw PackageTransferError.changed
            }
            let now = Date()
            var item = Wallpaper(id: current?.id ?? UUID(), title: manifest.title, assetRelativePath: "",
                                 originalFilename: "", originalFileExtension: "", type: .aurora,
                                 createdAt: current?.createdAt ?? now, updatedAt: now)
            item.scenePackage = manifest
            item.auroraOverride = current?.auroraOverride
            item.applyPackageMetadata(manifest, replacing: current)
            if let current {
                let replacement = item
                item = try update(current.id) { $0 = replacement }
            } else {
                try add(item)
            }
            didCommit(item)
            return item
        }
        let staged = try await transfer.stageImport(source, expected: manifest)
        var owned = staged
        var installed: Wallpaper
        let replaced: Wallpaper?
        do {
            try Task.checkCancellation()
            let current = try existingPackage(manifest, bundledDemo: bundledDemo)
            guard previous?.id == current?.id, previous?.package == current?.package else {
                throw PackageTransferError.changed
            }
            replaced = current
            let owner = current?.id ?? UUID()
            let receipt = PackageReceipt(contentID: manifest.id, revision: manifest.revision,
                                         installation: UUID(), movie: staged.manifest.entrypoint,
                                         cover: staged.manifest.preview, webFiles: staged.manifest.web.map { $0.assets.values.sorted() })
            let now = Date()
            guard let type = WallpaperType(rawValue: manifest.type) else { throw PackageTransferError.invalidPackage }
            installed = Wallpaper(
                id: owner, title: manifest.title, assetRelativePath: receipt.path(owner),
                originalFilename: (manifest.entrypoint as NSString).lastPathComponent,
                originalFileExtension: (manifest.entrypoint as NSString).pathExtension,
                package: receipt, type: type, scalingMode: current?.scalingMode ?? .fill,
                createdAt: current?.createdAt ?? now, updatedAt: now
            )
            if let web = manifest.web {
                installed.bundledWebDemo = bundledDemo
                installed.webDefaults = web.defaults
                installed.webOverride = current?.webOverride
            }
            installed.videoOverride = current?.videoOverride
            installed.applyPackageMetadata(manifest, replacing: current)
            var next = state
            if let index = next.wallpapers.firstIndex(where: { $0.id == owner }) {
                guard current != nil else { throw WallpaperLibraryError.duplicateWallpaperID }
                next.wallpapers[index] = installed
            } else {
                next.wallpapers.append(installed)
            }
            owned = try staged.publish(as: receipt.directory(owner))
            _ = try transfer.storage.assetURL(for: installed)
            try Task.checkCancellation()
            try commit(next)
        } catch {
            try owned.discard()
            throw error
        }

        missingAssetIDs.remove(installed.id)
        didCommit(installed)
        if let replaced {
            do { try transfer.storage.removeAsset(for: replaced) }
            catch { throw PackageTransferError.previousCopyRetained }
        }
        return installed
    }

    private func existingPackage(_ manifest: WallpaperPackage, bundledDemo: Bool) throws -> Wallpaper? {
        // A creator copy can never replace or prevent installation of the app-owned starter.
        let matches = wallpapers.filter { $0.contentID == manifest.id && ($0.bundledWebDemo == true) == bundledDemo }
        guard matches.count <= 1 else { throw PackageTransferError.duplicate }
        guard let item = matches.first else { return nil }
        guard item.type.rawValue == manifest.type,
              let revision = item.scenePackage?.revision ?? item.package?.revision else {
            throw PackageTransferError.changed
        }
        guard revision != manifest.revision else { throw PackageTransferError.duplicate }
        guard revision < manifest.revision else { throw PackageTransferError.older }
        return item
    }

    /// Library.json is the commit point. Never infer that unreferenced folders
    /// are disposable, especially when metadata recovery returned an empty library.
    func hasInterruptedPackageTransfer(in storage: WallpaperStorage) throws -> Bool {
        let names = try LocalDirectory.open(storage.packagesURL).names(limit: 100_000)
        let active = Set(wallpapers.compactMap { $0.package?.directory($0.id) })
        let found = Set(names.filter { $0.hasSuffix(".wallpaperstudio") })
        guard active == found else { return true }
        for item in wallpapers {
            guard let receipt = item.package else { continue }
            let folder = try LocalDirectory.open(receipt.root(for: item, in: storage))
            for leaf in [receipt.movie, receipt.cover, "manifest.json"] + (receipt.webFiles ?? []) {
                guard let file = try folder.info(leaf), file.isSingleFile, file.st_size > 0 else { return true }
            }
        }
        return false
    }
}
