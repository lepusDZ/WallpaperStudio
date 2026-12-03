# Wallpaper Studio

Loop a video on your Mac desktop. You can put a different movie on each display and switch between recent wallpapers from the menu bar.

## Run it

On an Apple silicon Mac running macOS 26 or later, open `WallpaperStudio.xcodeproj` in Xcode. Select the **WallpaperStudio** scheme and press **⌘R**.

Click **Import Video…** in the empty library and pick a local video. MP4 and MOV are good places to start. Select its thumbnail, preview the clip in the inspector, then click **Set Wallpaper**. If you have a second monitor plugged in, pick a display or choose **All Displays**.

Close the library window when you're done. The wallpaper keeps playing. Use **Open Studio** in the menu bar to get back to your library.

To start Wallpaper Studio when you sign in, turn on **Settings → Open at login**. If macOS asks for approval, click **Open Login Items…** and allow Wallpaper Studio there. At the next login, the library opens and your saved wallpapers are restored for connected displays.

## Where your videos go

Wallpaper Studio copies imported videos into `~/Library/Application Support/WallpaperStudio/Library/`. You can move the original afterward. Removing a wallpaper from the app deletes the managed copy and clears its display assignments.

## Package format

The [version 1 directory format](docs/package-v1.md) has a read-only video package validator. Package import and export are unavailable. **Import Video…** still accepts individual movies.

## Playback

Wallpapers pause when the Mac or its screens sleep, or when your login session becomes inactive. To pause on low power too, turn on **Pause wallpapers in Low Power Mode** in Settings.

Fullscreen detection is experimental. The [fullscreen experiment](docs/fullscreen-experiment.md) explains how to try it in a Debug build and compare the results across displays.

## Tests

```sh
xcodebuild -project WallpaperStudio.xcodeproj -scheme WallpaperStudio \
  -destination 'platform=macOS,arch=arm64' test
```

For checks that need a real desktop, see [local video checks](docs/local-video-checks.md).

[MIT license](LICENSE)
