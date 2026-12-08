# Wallpaper Studio

Use photos, looping videos, native Metal scenes, or the bundled Tidal Lines wallpaper on your Mac desktop. Choose a wallpaper for each display, rotate through a collection, or apply a saved layout across displays.

Requires an Apple silicon Mac running macOS 26 or later. Open `WallpaperStudio.xcodeproj` in Xcode, select the **WallpaperStudio** scheme and press **⌘R**.

## Set a wallpaper

Drag a local image, video or a [`.wallpaperstudio` folder](docs/package-v1.md) into the library. You can also use **Import Media…** or **Import Package…**. Select a wallpaper to preview it, then click **Set Wallpaper**. If you have multiple displays, choose a destination or **Clone on All Displays**.

Choose **Create Scene…** in the empty library or the **+** menu. Start with **Aurora**, **Dunes**, or **Ripples** and preview colors, speed, intensity, and optional pointer reaction. **Add to Library** saves your scene. **Set Wallpaper** applies it. To try a variation, choose **Save as New Scene…** in the scene’s options. The inspector can also save changes to the original scene or a single assigned display. See the [scene format and media limits](docs/native-content.md).

To share a loose video as a wallpaper package, choose **Export Package…** in its options. Enter a title, author, and tags. For a custom cover, turn on **Choose cover frame** and scrub the movie. **Choose Folder…** exports the original movie with the selected cover. Movie trim and framing settings stay in the local library.

Closing the window leaves your wallpaper running. Use the menu bar to switch wallpapers or reopen the library. Quick choices show favorites first, then recently applied wallpapers and new additions.

Choose **Add Tidal Lines** to install the bundled canvas wallpaper. Its inspector controls tempo and palette. Local web packages can also be imported and exported. Their preview and desktop use the package cover while third-party web execution is gated. See [local web packages](docs/local-web.md).

## Rotate wallpapers on a display

1. Open **Displays & Rotation** in the sidebar (⇧⌘D). Choose **Set Up Rotation…** beside a display.
2. Pick **All Wallpapers**, **Favorites**, or a collection. Choose an interval from one minute to one day and either name order or shuffle.
3. Click **Start Rotation**. The display keeps its current wallpaper if it qualifies. Otherwise it starts with the first available item by name. The menu bar shows the next change time and a **Next Wallpaper** button for the selected display.

Shuffle visits each available item once per cycle. Missing files are skipped. Each display gets its own timer. Sleep, session inactivity, and playback pause rules suspend the affected timer. On resume it waits a full interval. Changing one display manually ends its rotation. **Stop Rotation** keeps the current wallpaper. Saved layouts include their rotation settings.

## Organize your library

- Use the sidebar for favorites, recently applied wallpapers, collections, and starter previews. **New Collection…** lets you search and check wallpapers. Control-click a collection to edit or delete it. **View Options** contains type, aspect and resolution filters, grid size, and storage inspection. **Select** (⇧⌘M) enables batch actions. ⌘A selects visible results in that mode.
- **Displays** shows the physical arrangement. Save a named profile, apply it from **Layouts**, or restore the previous layout. Restoring the macOS desktop closes Wallpaper Studio’s windows on connected displays. Movie crop and image/movie scaling can be set independently for a display.
- **View Options → Storage and Backup** checks managed file sizes and scans matching-size media for identical content. Missing loose media can be recovered through **Locate Original Media**. Back up the entire application support folder with the app closed.
- Click the heart in the inspector to add a favorite. Search matches titles, filenames, authors, tags and package IDs.
- Right-click a wallpaper to rename it. Reveal managed images and videos in Finder, or export any supported wallpaper as a package. **Duplicate** makes an independent copy of an individual video.
- Package titles, authors and tags are editable locally. Video exports keep the publisher’s original metadata. Exporting an edited Aurora produces a separate local edition. A newer revision asks before updating and keeps your edits, favorites and display assignments.
- Import up to 32 items at once. A repeated path is skipped within that batch. Cancel keeps completed imports. The summary lists each result and can retry failed or cancelled items.

The app stores its copies in `~/Library/Application Support/WallpaperStudio/`. Removing a wallpaper clears its assignments and removes its managed copy. Your source files stay where you put them. See [package recovery](docs/package-v1.md#interrupted-transfers) if a transfer was interrupted.

## Playback

Wallpaper Studio suspends playback when your Mac or displays sleep or your session becomes inactive. **Settings** can follow Reduce Motion, pause wallpapers in Low Power Mode, or pause while specific applications are in front. Serious thermal pressure reduces animation rates on compatible renderers. Critical thermal pressure pauses playback.

Turn on **Show clock and date** in Settings to add a localized, minute-updating clock to each Studio desktop. **Open at login** is also available in Settings. Fullscreen detection is [experimental](docs/fullscreen-experiment.md).

## Use Shortcuts

In the macOS Shortcuts app, search for **Set Studio Wallpaper**, **Next Wallpaper in Rotation**, or **Apply Wallpaper Display Profile**. Choose a library wallpaper, a connected display, or a saved layout by name. Use these actions on their own or include them in a personal automation. **Next Wallpaper in Rotation** requires an active rotation on that display.

## Tests

```sh
xcodebuild -project WallpaperStudio.xcodeproj -scheme WallpaperStudio \
  -destination 'platform=macOS,arch=arm64' test
```

[Video checks](docs/local-video-checks.md) · [Aurora checks](docs/aurora.md) · [MIT license](LICENSE)
