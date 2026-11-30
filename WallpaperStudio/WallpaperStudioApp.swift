import OSLog
import SwiftUI

@main
struct WallpaperStudioApp: App {

    @NSApplicationDelegateAdaptor(
        AppDelegate.self
    )
    private var appDelegate

    init() {
        Logger.app.debug(
            "WallpaperStudioApp initialized"
        )
    }

    var body: some Scene {
        Window(
            "Wallpaper Studio",
            id: "main-control"
        ) {
            ContentView(
                engine:
                    appDelegate
                        .wallpaperEngine,
                library:
                    appDelegate
                        .wallpaperLibrary,
                onImport: {
                    appDelegate
                        .importWallpaper()
                },
                onApply: {
                    wallpaperID,
                    displayID in

                    appDelegate
                        .applyWallpaper(
                            wallpaperID,
                            to: displayID
                        )
                },
                onRemove: {
                    wallpaperID in

                    appDelegate
                        .removeWallpaper(
                            wallpaperID
                        )
                },
                onScalingModeChange: {
                    wallpaperID,
                    mode in

                    appDelegate
                        .setScalingMode(
                            mode,
                            for: wallpaperID
                        )
                },
                thumbnailURL: {
                    wallpaperID in

                    appDelegate
                        .wallpaperStorage
                        .thumbnailURL(
                            for: wallpaperID
                        )
                }
            )
            .onAppear {
                Logger.app.info(
                    "Main control window appeared"
                )
            }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(
            width: 1180,
            height: 760
        )
        .restorationBehavior(
            .disabled
        )
        .defaultLaunchBehavior(
            .presented
        )

        Settings {
            PerformanceSettingsView(engine: appDelegate.wallpaperEngine)
        }

        MenuBarExtra(
            "Wallpaper Studio",
            systemImage: "photo.on.rectangle"
        ) {
            MenuBarControlView(
                engine:
                    appDelegate
                        .wallpaperEngine,
                library:
                    appDelegate
                        .wallpaperLibrary,
                onApply: {
                    wallpaperID,
                    displayID in

                    appDelegate
                        .applyWallpaper(
                            wallpaperID,
                            to: displayID
                        )
                },
                onClearWallpaper: {
                    displayID in

                    appDelegate
                        .clearWallpaper(
                            for: displayID
                        )
                },
                onScalingModeChange: {
                    wallpaperID,
                    mode in

                    appDelegate
                        .setScalingMode(
                            mode,
                            for: wallpaperID
                        )
                },
                thumbnailURL: {
                    wallpaperID in

                    appDelegate
                        .wallpaperStorage
                        .thumbnailURL(
                            for: wallpaperID
                        )
                }
            )
        }
        .menuBarExtraStyle(.window)

    }
}
