import Combine
import Foundation

@MainActor
final class WallpaperLibrary: ObservableObject {

    @Published
    private(set) var state:
        WallpaperLibraryState

    private let persistence:
        WallpaperLibraryPersistence

    @Published var packageTask: Task<Void, Never>?
    @Published private(set) var missingAssetIDs: Set<UUID> = []

    func refreshMissingAssets(in storage: WallpaperStorage) {
        let missing = Set(wallpapers.compactMap { wallpaper -> UUID? in
            guard let path = try? storage.assetURL(for: wallpaper).path else { return wallpaper.id }
            return FileManager.default.isReadableFile(atPath: path) ? nil : wallpaper.id
        })
        if missing != missingAssetIDs { missingAssetIDs = missing }
    }

    var wallpapers: [Wallpaper] {
        state.wallpapers
    }

    var assignments: [WallpaperDisplayAssignment] {
        state.assignments
    }

    init(
        persistence: WallpaperLibraryPersistence
    ) {
        self.persistence = persistence
        state = WallpaperLibraryState()
    }

    @Published private(set) var thumbnailRevision = 0

    func thumbnailsDidRegenerate() { thumbnailRevision += 1 }

    func load() {
        state = persistence.load()
    }

    func wallpaper(
        withID id: UUID
    ) -> Wallpaper? {
        state.wallpapers.first {
            $0.id == id
        }
    }

    func add(
        _ wallpaper: Wallpaper
    ) throws {
        var nextState = state

        guard !nextState.wallpapers.contains(
            where: {
                $0.id == wallpaper.id
            }
        ) else {
            throw WallpaperLibraryError.duplicateWallpaperID
        }

        nextState.wallpapers.append(
            wallpaper
        )

        nextState.wallpapers.sort {
            $0.createdAt < $1.createdAt
        }

        try commit(nextState)
    }

    /// Called only for a newly copied import. The caller owns its files until metadata commits.
    func finishImport(_ wallpaper: Wallpaper, in storage: WallpaperStorage) throws {
        do {
            try Task.checkCancellation()
            try add(wallpaper)
        } catch {
            let failure = error
            do {
                try storage.removeAsset(for: wallpaper)
                try storage.removeThumbnail(for: wallpaper.id)
            } catch { throw PackageTransferError.cleanup }
            throw failure
        }
    }

    @discardableResult
    func remove(
        wallpaperID: UUID
    ) throws -> Wallpaper {
        var nextState = state

        guard let index =
            nextState.wallpapers.firstIndex(
                where: {
                    $0.id == wallpaperID
                }
            )
        else {
            throw WallpaperLibraryError.wallpaperNotFound
        }

        let wallpaper =
            nextState.wallpapers.remove(
                at: index
            )

        nextState.assignments.removeAll {
            $0.wallpaperID == wallpaperID
        }

        try commit(nextState)
        missingAssetIDs.remove(wallpaperID)

        return wallpaper
    }

    func removeFiles(for removed: Wallpaper, in storage: WallpaperStorage) throws {
        // Legacy entries may share a filename. Delete only after the last reference commits.
        guard wallpaper(withID: removed.id) == nil else { return }
        if removed.package == nil { try storage.removeThumbnail(for: removed.id) }
        if !wallpapers.contains(where: {
            $0.assetRelativePath.caseInsensitiveCompare(removed.assetRelativePath) == .orderedSame
        }) {
            try storage.removeAsset(for: removed)
        }
    }

    func assign(
        wallpaperID: UUID,
        to display: DisplayDescriptor
    ) throws {
        guard wallpaper(
            withID: wallpaperID
        ) != nil else {
            throw WallpaperLibraryError.wallpaperNotFound
        }

        var nextState = state

        nextState.assignments.removeAll {
            $0.displayIdentity.persistentID == display.id.rawValue
        }

        nextState.assignments.append(
            WallpaperDisplayAssignment(
                displayIdentity:
                    DisplayIdentity(
                        display: display
                    ),
                wallpaperID: wallpaperID
            )
        )

        try commit(nextState)
    }

    func clearAssignment(
        for display: DisplayDescriptor
    ) throws {
        var nextState = state

        let previousCount =
            nextState.assignments.count

        nextState.assignments.removeAll {
            $0.displayIdentity.persistentID == display.id.rawValue
        }

        guard nextState.assignments.count
            != previousCount else {
            return
        }

        try commit(nextState)
    }

    func refreshDisplayIdentity(
        for assignment: WallpaperDisplayAssignment,
        using display: DisplayDescriptor
    ) throws {
        let currentIdentity =
            DisplayIdentity(
                display: display
            )

        guard assignment.displayIdentity
            != currentIdentity else {
            return
        }

        var nextState = state

        guard let index =
            nextState.assignments.firstIndex(
                of: assignment
            )
        else {
            return
        }

        nextState.assignments[index]
            .displayIdentity = currentIdentity

        try commit(nextState)
    }

    func updateScalingMode(
        _ scalingMode: WallpaperScalingMode,
        for wallpaperID: UUID
    ) throws -> Wallpaper {
        var nextState = state

        guard let index =
            nextState.wallpapers.firstIndex(
                where: {
                    $0.id == wallpaperID
                }
            )
        else {
            throw WallpaperLibraryError.wallpaperNotFound
        }

        nextState.wallpapers[index]
            .scalingMode = scalingMode

        nextState.wallpapers[index]
            .updatedAt = Date()

        let updatedWallpaper =
            nextState.wallpapers[index]

        try commit(nextState)

        return updatedWallpaper
    }

    private func commit(
        _ nextState: WallpaperLibraryState
    ) throws {
        try persistence.save(
            nextState
        )

        state = nextState
    }
}

enum WallpaperLibraryError: LocalizedError {
    case duplicateWallpaperID
    case wallpaperNotFound
    case displayNotFound

    var errorDescription: String? {
        switch self {
        case .duplicateWallpaperID:
            return "A wallpaper with this ID already exists in the library."

        case .wallpaperNotFound:
            return "The selected wallpaper is no longer in the library."

        case .displayNotFound:
            return "The selected display is no longer connected."
        }
    }
}

extension WallpaperLibrary {
    /// No suspension between exclusive install and the atomic Library.json write.
    /// Other library operations may run during copying, so compare the old receipt again.
    func importPackage(from source: URL, using transfer: VideoPackageTransfer,
                       approveUpdate: (Wallpaper, WallpaperPackage) -> Bool,
                       didCommit: (Wallpaper) -> Void = { _ in }) async throws -> Wallpaper {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let manifest = try await transfer.inspect(source)
        let previous = try existingPackage(manifest)
        if let previous, !approveUpdate(previous, manifest) { throw CancellationError() }
        let staged = try await transfer.stageImport(source, expected: manifest)
        var owned = staged
        let installed: Wallpaper
        let replaced: Wallpaper?
        do {
            try Task.checkCancellation()
            let current = try existingPackage(manifest)
            guard previous?.id == current?.id, previous?.package == current?.package else {
                throw PackageTransferError.changed
            }
            replaced = current
            let owner = current?.id ?? UUID()
            let receipt = PackageReceipt(contentID: manifest.id, revision: manifest.revision,
                                         installation: UUID(), movie: staged.manifest.entrypoint,
                                         cover: staged.manifest.preview)
            let now = Date()
            installed = Wallpaper(
                id: owner, title: manifest.title, assetRelativePath: receipt.path(owner),
                originalFilename: (manifest.entrypoint as NSString).lastPathComponent,
                originalFileExtension: (manifest.entrypoint as NSString).pathExtension,
                package: receipt, scalingMode: current?.scalingMode ?? .fill,
                createdAt: current?.createdAt ?? now, updatedAt: now
            )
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

    private func existingPackage(_ manifest: WallpaperPackage) throws -> Wallpaper? {
        let matches = wallpapers.filter { $0.package?.contentID == manifest.id }
        guard matches.count <= 1 else { throw PackageTransferError.duplicate }
        guard let item = matches.first, let old = item.package else { return nil }
        guard old.revision != manifest.revision else { throw PackageTransferError.duplicate }
        guard old.revision < manifest.revision else { throw PackageTransferError.older }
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
            for leaf in [receipt.movie, receipt.cover, "manifest.json"] {
                guard let file = try folder.info(leaf), file.isSingleFile, file.st_size > 0 else { return true }
            }
        }
        return false
    }
}
