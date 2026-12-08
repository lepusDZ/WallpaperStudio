import SwiftUI

@main
struct WallpaperStudioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("Wallpaper Studio", id: "main-control") {
            ContentView(
                engine: appDelegate.wallpaperEngine,
                library: appDelegate.wallpaperLibrary,
                rotation: appDelegate.rotation,
                onImport: appDelegate.importWallpaper,
                onImportPackage: appDelegate.importPackage,
                onDropFiles: appDelegate.importFiles,
                onDuplicate: appDelegate.duplicateWallpaper,
                onReveal: appDelegate.revealWallpaper,
                onExport: appDelegate.exportPackage,
                onApply: appDelegate.applyWallpaper(_:to:),
                onClear: appDelegate.clearWallpaper(for:),
                onRepair: appDelegate.repair,
                storage: appDelegate.wallpaperStorage,
                onBackup: appDelegate.revealBackupFolder,
                onLayout: appDelegate.changeLayout,
                onRemoveMany: appDelegate.removeWallpapers,
                onRemove: appDelegate.removeWallpaper,
                onScalingModeChange: { appDelegate.setScalingMode($1, for: $0) },
                thumbnailURL: appDelegate.wallpaperStorage.thumbnailURL(for:),
                assetURL: appDelegate.wallpaperStorage.assetURL(for:)
            )
        }
        .defaultSize(width: 1180, height: 680)
        .restorationBehavior(.disabled)
        .defaultLaunchBehavior(.presented)

        Settings {
            PerformanceSettingsView(engine: appDelegate.wallpaperEngine)
        }

        MenuBarExtra("Wallpaper Studio", systemImage: "photo.on.rectangle") {
            MenuBarControlView(
                engine: appDelegate.wallpaperEngine,
                library: appDelegate.wallpaperLibrary,
                rotation: appDelegate.rotation,
                onClone: appDelegate.cloneOnConnectedDisplays,
                onApply: appDelegate.applyWallpaper(_:to:),
                onClearWallpaper: appDelegate.clearWallpaper(for:),
                thumbnailURL: appDelegate.wallpaperStorage.thumbnailURL(for:)
            )
        }
        .menuBarExtraStyle(.window)
    }
}
