import Combine
import Foundation

@MainActor
final class WallpaperLibrary: ObservableObject {

    @Published
    private(set) var state:
        WallpaperLibraryState

    private let persistence:
        WallpaperLibraryPersistence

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
            try? storage.removeAsset(for: wallpaper)
            try? storage.removeThumbnail(for: wallpaper.id)
            throw error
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
        try storage.removeThumbnail(for: removed.id)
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
