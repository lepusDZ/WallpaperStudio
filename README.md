# Wallpaper Studio

Use a still image, a looping video or a customizable Aurora scene as your Mac desktop. Set a different wallpaper on each display, or use one across all of them.

Requires an Apple silicon Mac running macOS 26 or later. Open `WallpaperStudio.xcodeproj` in Xcode, select the **WallpaperStudio** scheme and press **⌘R**.

## Set a wallpaper

Drag a local image, video or a [`.wallpaperstudio` folder](docs/package-v1.md) into the library. You can also use **Import Media…** or **Import Package…**. Select a wallpaper to preview it, then click **Set Wallpaper**. If you have multiple displays, choose a destination or **Clone on All Displays**.

Choose **Add Aurora** in the empty library or **Add Aurora Variant** in the **+** menu. Open the preview to try colors, speed and intensity. **Save Appearance** updates the library variant and its assigned displays. An assigned display can keep a separate appearance. Each variant can be renamed and exported. See the [scene format and media limits](docs/native-content.md).

Closing the window leaves your wallpaper running. Use the menu bar to switch wallpapers or reopen the library. Quick choices show favorites first, then recently applied wallpapers and new additions.

Choose **Add Tidal Lines** to install the bundled canvas wallpaper. Its inspector controls tempo and palette. Local web packages can also be imported and exported. Their preview and desktop use the package cover while third-party web execution is gated. See [local web packages](docs/local-web.md).

## Organize your library

- Use the library picker for Recent, Favorites, collections and bundled starters. **View** contains type, measured aspect and resolution filters, grid size, and storage inspection. Select Multiple (Shift-Command-M) enables batch actions. Command-A selects visible results in this mode.
- **Displays** shows the physical arrangement. Save a named profile, apply it from **Layouts**, or restore the previous layout. Restoring the macOS desktop closes Wallpaper Studio’s windows on connected displays. Movie crop and image/movie scaling can be set independently for a display.
- **View → Storage and Backup** checks managed file sizes and scans matching-size media for identical content. Missing loose media can be recovered through **Locate Original Media**. Back up the entire application support folder with the app closed.
- Click the heart in the inspector to add a favorite. Search matches titles, filenames, authors, tags and package IDs.
- Right-click a wallpaper to rename it. Reveal managed images and videos in Finder, or export any supported wallpaper as a package. **Duplicate** makes an independent copy of an individual video.
- Package titles, authors and tags are editable locally. Video exports keep the publisher’s original metadata. Exporting an edited Aurora produces a separate local edition. A newer revision asks before updating and keeps your edits, favorites and display assignments.
- Import up to 32 items at once. A repeated path is skipped within that batch. Cancel keeps completed imports. The summary lists each result and can retry failed or cancelled items.

The app stores its copies in `~/Library/Application Support/WallpaperStudio/`. Removing a wallpaper clears its assignments and removes its managed copy. Your source files stay where you put them. See [package recovery](docs/package-v1.md#interrupted-transfers) if a transfer was interrupted.

## Playback

Wallpaper Studio suspends playback when your Mac or displays sleep or your session becomes inactive. **Settings** also has options for Low Power Mode and opening at login. Fullscreen detection is [experimental](docs/fullscreen-experiment.md).

## Tests

```sh
xcodebuild -project WallpaperStudio.xcodeproj -scheme WallpaperStudio \
  -destination 'platform=macOS,arch=arm64' test
```

[Video checks](docs/local-video-checks.md) · [Aurora checks](docs/aurora.md) · [MIT license](LICENSE)
