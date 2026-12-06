import Foundation
import OSLog

struct WallpaperLibraryPersistence: Sendable {

    let metadataURL: URL

    init(
        metadataURL: URL
    ) {
        self.metadataURL = metadataURL
    }

    func load() -> WallpaperLibraryState {
        let fileManager = FileManager.default

        guard fileManager.fileExists(
            atPath: metadataURL.path
        ) else {
            Logger.storage.info(
                "Wallpaper library metadata does not exist yet; starting with an empty library"
            )
            return WallpaperLibraryState()
        }

        do {
            try validateMetadataLocation()
            let data = try Data(
                contentsOf: metadataURL
            )

            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601

            struct Header: Decodable { let schemaVersion: Int? }
            if let version = try decoder.decode(Header.self, from: data).schemaVersion,
               version > WallpaperLibraryState.currentSchemaVersion {
                return WallpaperLibraryState(schemaVersion: version)
            }

            var state =
                try decoder.decode(
                    WallpaperLibraryState.self,
                    from: data
                )

            if state.schemaVersion
                < WallpaperLibraryState.currentSchemaVersion {
                state.schemaVersion =
                    WallpaperLibraryState.currentSchemaVersion

                do {
                    try save(state)

                    Logger.storage.info(
                        "Migrated wallpaper library metadata to schema \(WallpaperLibraryState.currentSchemaVersion)"
                    )
                } catch {
                    Logger.storage.error(
                        "Loaded legacy wallpaper metadata but could not persist the migrated schema: \(error.localizedDescription, privacy: .public)"
                    )
                }
            }

            Logger.storage.info(
                "Loaded wallpaper library metadata with \(state.wallpapers.count) wallpaper(s) and \(state.assignments.count) assignment(s)"
            )

            return state
        } catch {
            Logger.storage.error(
                "Wallpaper library metadata is corrupt or unreadable: \(error.localizedDescription, privacy: .public)"
            )

            if error is DecodingError { quarantineCorruptMetadata() }

            return WallpaperLibraryState()
        }
    }

    func save(
        _ state: WallpaperLibraryState
    ) throws {
        guard state.schemaVersion <= WallpaperLibraryState.currentSchemaVersion else { throw WallpaperLibraryError.newerLibrary }
        try validateMetadataLocation()
        let directoryURL =
            metadataURL.deletingLastPathComponent()

        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [
            .prettyPrinted,
            .sortedKeys
        ]
        encoder.dateEncodingStrategy = .iso8601

        let data = try encoder.encode(
            state
        )

        try data.write(
            to: metadataURL,
            options: .atomic
        )
    }

    private func validateMetadataLocation() throws {
        try WallpaperStorage.rejectLink(metadataURL.deletingLastPathComponent())
        try WallpaperStorage.rejectLink(metadataURL)
    }

    private func quarantineCorruptMetadata() {
        let fileManager = FileManager.default

        guard fileManager.fileExists(
            atPath: metadataURL.path
        ) else {
            return
        }

        let backupID = UUID().uuidString

        let backupURL =
            metadataURL
                .deletingPathExtension()
                .appendingPathExtension(
                    "corrupt-\(backupID).json"
                )

        do {
            try fileManager.moveItem(
                at: metadataURL,
                to: backupURL
            )

            Logger.storage.warning(
                "Moved corrupt wallpaper metadata to \(backupURL.lastPathComponent, privacy: .public)"
            )
        } catch {
            Logger.storage.error(
                "Could not quarantine corrupt wallpaper metadata: \(error.localizedDescription, privacy: .public)"
            )
        }
    }
}
