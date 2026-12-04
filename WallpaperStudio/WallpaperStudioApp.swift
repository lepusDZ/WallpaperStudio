import SwiftUI

@main
struct WallpaperStudioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("Wallpaper Studio", id: "main-control") {
            ContentView(
                engine: appDelegate.wallpaperEngine,
                library: appDelegate.wallpaperLibrary,
                onImport: appDelegate.importWallpaper,
                onImportPackage: appDelegate.importPackage,
                onDropFiles: appDelegate.importFiles,
                onDuplicate: appDelegate.duplicateWallpaper,
                onReveal: appDelegate.revealWallpaper,
                onExport: appDelegate.exportPackage,
                onApply: appDelegate.applyWallpaper(_:to:),
                onClear: appDelegate.clearWallpaper(for:),
                onRemove: appDelegate.removeWallpaper,
                onScalingModeChange: { appDelegate.setScalingMode($1, for: $0) },
                thumbnailURL: appDelegate.wallpaperStorage.thumbnailURL(for:),
                assetURL: { try? appDelegate.wallpaperStorage.assetURL(for: $0) }
            )
        }
        .defaultSize(width: 1050, height: 680)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.presented)

        Settings {
            PerformanceSettingsView(engine: appDelegate.wallpaperEngine)
        }

        MenuBarExtra("Wallpaper Studio", systemImage: "photo.on.rectangle") {
            MenuBarControlView(
                engine: appDelegate.wallpaperEngine,
                library: appDelegate.wallpaperLibrary,
                onApply: appDelegate.applyWallpaper(_:to:),
                onClearWallpaper: appDelegate.clearWallpaper(for:),
                thumbnailURL: appDelegate.wallpaperStorage.thumbnailURL(for:)
            )
        }
        .menuBarExtraStyle(.window)
    }
}
