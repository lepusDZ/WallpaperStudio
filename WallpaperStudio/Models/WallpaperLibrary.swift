import Combine
import Foundation

@MainActor
final class WallpaperLibrary: ObservableObject {

    @Published
    private(set) var state:
        WallpaperLibraryState

    private let persistence:
        WallpaperLibraryPersistence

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

    func assign(
        wallpaperID: UUID,
        to displayID: DisplayID
    ) throws {
        guard wallpaper(
            withID: wallpaperID
        ) != nil else {
            throw WallpaperLibraryError.wallpaperNotFound
        }

        var nextState = state

        nextState.assignments.removeAll {
            $0.displayID == displayID.rawValue
        }

        nextState.assignments.append(
            WallpaperDisplayAssignment(
                displayID: displayID.rawValue,
                wallpaperID: wallpaperID
            )
        )

        try commit(nextState)
    }

    func clearAssignment(
        for displayID: DisplayID
    ) throws {
        var nextState = state

        let previousCount =
            nextState.assignments.count

        nextState.assignments.removeAll {
            $0.displayID == displayID.rawValue
        }

        guard nextState.assignments.count
            != previousCount else {
            return
        }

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

    var errorDescription: String? {
        switch self {
        case .duplicateWallpaperID:
            return "A wallpaper with this ID already exists in the library."

        case .wallpaperNotFound:
            return "The selected wallpaper is no longer in the library."
        }
    }
}
