import AppIntents
import Foundation

/// Shortcuts can ask for entities during a cold launch, before the library has loaded.
@MainActor
final class StudioAutomation {
    static let shared = StudioAutomation()
    private weak var app: AppDelegate?
    private var failure: Error?
    private var waiters: [CheckedContinuation<AppDelegate, any Error>] = []

    func ready() async throws -> AppDelegate {
        if let app { return app }
        if let failure { throw failure }
        return try await withCheckedThrowingContinuation { waiters.append($0) }
    }

    func attach(_ app: AppDelegate) {
        self.app = app
        for waiter in waiters { waiter.resume(returning: app) }
        waiters.removeAll()
    }

    func fail(_ error: Error) {
        failure = error
        for waiter in waiters { waiter.resume(throwing: error) }
        waiters.removeAll()
    }
}

protocol StudioChoice: AppEntity {
    var name: String { get }
    @MainActor static func choices(in app: AppDelegate) -> [Self]
}

extension StudioChoice {
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

protocol StudioChoiceQuery: EntityStringQuery where Entity: StudioChoice {}

extension StudioChoiceQuery {
    @MainActor func suggestedEntities() async throws -> [Entity] {
        Entity.choices(in: try await StudioAutomation.shared.ready())
    }

    func entities(for identifiers: [Entity.ID]) async throws -> [Entity] {
        let available = Dictionary(try await suggestedEntities().map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return identifiers.compactMap { available[$0] }
    }

    func entities(matching string: String) async throws -> [Entity] {
        try await suggestedEntities().filter { $0.name.localizedStandardContains(string) }
    }
}

struct WallpaperChoiceQuery: StudioChoiceQuery { typealias Entity = StudioWallpaperChoice }

struct StudioWallpaperChoice: StudioChoice {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Wallpaper"
    static let defaultQuery = WallpaperChoiceQuery()
    let id: UUID
    let name: String

    @MainActor static func choices(in app: AppDelegate) -> [Self] {
        let library = app.wallpaperLibrary
        return library.state.visible(query: "", favoritesOnly: false, sortByName: true)
            .filter { !library.missingAssetIDs.contains($0.id) }.map { Self(id: $0.id, name: $0.title) }
    }
}

struct DisplayChoiceQuery: StudioChoiceQuery { typealias Entity = StudioDisplayChoice }

struct StudioDisplayChoice: StudioChoice {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Display"
    static let defaultQuery = DisplayChoiceQuery()
    let id: String
    let name: String

    @MainActor static func choices(in app: AppDelegate) -> [Self] {
        app.wallpaperEngine.displays.map { Self(id: $0.id.rawValue, name: $0.name) }
    }
}

struct ProfileChoiceQuery: StudioChoiceQuery { typealias Entity = StudioProfileChoice }

struct StudioProfileChoice: StudioChoice {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Display Profile"
    static let defaultQuery = ProfileChoiceQuery()
    let id: UUID
    let name: String

    @MainActor static func choices(in app: AppDelegate) -> [Self] {
        app.wallpaperLibrary.state.displayProfiles.map { Self(id: $0.id, name: $0.name) }
    }
}

struct SetStudioWallpaper: AppIntent {
    static let title: LocalizedStringResource = "Set Studio Wallpaper"
    @Parameter(title: "Wallpaper") var wallpaper: StudioWallpaperChoice
    @Parameter(title: "Display") var display: StudioDisplayChoice
    static var parameterSummary: some ParameterSummary { Summary("Set \(\.$wallpaper) on \(\.$display)") }

    @MainActor func perform() async throws -> some IntentResult {
        let app = try await StudioAutomation.shared.ready()
        try Task.checkCancellation()
        try app.setWallpaper(wallpaper.id, on: DisplayID(rawValue: display.id))
        return .result()
    }
}

struct NextStudioWallpaper: AppIntent {
    static let title: LocalizedStringResource = "Next Wallpaper in Rotation"
    @Parameter(title: "Display") var display: StudioDisplayChoice
    static var parameterSummary: some ParameterSummary { Summary("Advance the rotation on \(\.$display)") }

    @MainActor func perform() async throws -> some IntentResult {
        let app = try await StudioAutomation.shared.ready()
        try Task.checkCancellation()
        try app.rotation.advance(DisplayID(rawValue: display.id))
        return .result()
    }
}

struct ApplyStudioProfile: AppIntent {
    static let title: LocalizedStringResource = "Apply Wallpaper Display Profile"
    @Parameter(title: "Display Profile") var profile: StudioProfileChoice
    static var parameterSummary: some ParameterSummary { Summary("Apply \(\.$profile)") }

    @MainActor func perform() async throws -> some IntentResult {
        let app = try await StudioAutomation.shared.ready()
        try Task.checkCancellation()
        try app.changeLayout(.profile(profile.id))
        return .result()
    }
}

struct StudioShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SetStudioWallpaper(), phrases: ["Set a wallpaper with \(.applicationName)"],
                    shortTitle: "Set Wallpaper", systemImageName: "photo")
        AppShortcut(intent: NextStudioWallpaper(), phrases: ["Next wallpaper in \(.applicationName)"],
                    shortTitle: "Next Wallpaper", systemImageName: "forward.end")
        AppShortcut(intent: ApplyStudioProfile(), phrases: ["Apply a display profile in \(.applicationName)"],
                    shortTitle: "Apply Display Profile", systemImageName: "display.2")
    }
}
