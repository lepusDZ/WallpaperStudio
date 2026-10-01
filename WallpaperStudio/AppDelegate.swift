import Cocoa
import OSLog
import UniformTypeIdentifiers

@MainActor
final class AppDelegate:
    NSObject,
    NSApplicationDelegate {

    let wallpaperEngine =
        WallpaperEngine()

    private let videoImportValidator =
        VideoImportValidator()

    lazy var performanceBenchmark =
        DebugPerformanceBenchmark(
            engine: wallpaperEngine
        )

    func applicationDidFinishLaunching(
        _ notification: Notification
    ) {
        Logger.app.info(
            "Application finished launching"
        )

        wallpaperEngine
            .startDisplayMonitoring()
    }

    func applicationWillTerminate(
        _ notification: Notification
    ) {
        Logger.app.info(
            "Wallpaper Studio is terminating"
        )

        performanceBenchmark.cancel()
        wallpaperEngine.stop()
    }

    // MARK: - Wallpaper Assignment

    func chooseWallpaper(
        for displayID: DisplayID
    ) {
        let panel = NSOpenPanel()

        panel.title =
            "Choose Video Wallpaper"

        panel.message =
            "Choose a local video. MP4 and MOV are recommended; the file is checked with AVFoundation before it is used."

        panel.prompt =
            "Choose"

        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        panel.allowedContentTypes = [
            .movie
        ]

        guard
            panel.runModal() == .OK,
            let url = panel.url
        else {
            return
        }

        Task {
            do {
                try await videoImportValidator
                    .validate(url)

                let wallpaper =
                    Wallpaper(
                        sourceURL: url
                    )

                guard wallpaperEngine
                    .assignWallpaper(
                        wallpaper,
                        to: displayID
                    )
                else {
                    return
                }

                Logger.engine.info(
                    "Selected \(url.lastPathComponent, privacy: .public) for display \(displayID.rawValue, privacy: .public)"
                )
            } catch {
                Logger.engine.error(
                    "Video import failed: \(error.localizedDescription, privacy: .public)"
                )

                presentError(
                    title: "Could Not Use Video",
                    message: error.localizedDescription
                )
            }
        }
    }

    func clearWallpaper(
        for displayID: DisplayID
    ) {
        wallpaperEngine
            .clearWallpaper(
                for: displayID
            )
    }

    // MARK: - Global Controls

    func startWallpaper() {
        _ = wallpaperEngine.start()
    }

    func pauseWallpaper() {
        wallpaperEngine.pause()
    }

    func resumeWallpaper() {
        wallpaperEngine.resume()
    }

    func stopWallpaper() {
        wallpaperEngine.stop()
    }

    // MARK: - Per-Display Controls

    func pauseWallpaper(
        on displayID: DisplayID
    ) {
        wallpaperEngine
            .pauseDisplay(
                displayID
            )
    }

    func resumeWallpaper(
        on displayID: DisplayID
    ) {
        wallpaperEngine
            .resumeDisplay(
                displayID
            )
    }

    // MARK: - Configuration

    func setScalingMode(
        _ mode: WallpaperScalingMode
    ) {
        wallpaperEngine
            .setScalingMode(
                mode
            )
    }

    // MARK: - Errors

    private func presentError(
        title: String,
        message: String
    ) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(
            withTitle: "OK"
        )
        alert.runModal()
    }

    // MARK: - Debug

    func runLifecycleStressTest() {
        Logger.engine.info(
            "Starting 20-cycle lifecycle stress test"
        )

        guard wallpaperEngine
            .hasAnyWallpaperAssignment
        else {
            Logger.engine.warning(
                "Lifecycle test requires at least one wallpaper assignment"
            )
            return
        }

        wallpaperEngine.stop()

        for iteration in 1...20 {
            Logger.engine.debug(
                "Lifecycle test iteration \(iteration)"
            )

            _ = wallpaperEngine.start()
            wallpaperEngine.pause()
            wallpaperEngine.resume()
            wallpaperEngine.stop()
        }

        Logger.engine.info(
            "20-cycle lifecycle stress test completed"
        )
    }
}
