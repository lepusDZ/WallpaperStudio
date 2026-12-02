# Wallpaper Studio

Wallpaper Studio is an open-source native dynamic wallpaper engine for macOS, built with Swift, SwiftUI, AppKit, and AVFoundation.

The goal is a small, maintainable macOS-native engine for animated wallpapers with reliable multi-display behavior, local-first storage, and a path toward additional renderer types later.

> **Status:** The local-video engine is now in the Phase 2 multi-display gate. The app can import playable local videos, copy them into managed Application Support storage, persist a local library and per-display assignments, restore known displays after relaunch/reconnect, manage wallpapers from a native searchable library, and switch wallpapers per connected display from a compact menu-bar controller. The physical two-monitor reliability/profile gate still needs to be run on macOS hardware before this phase should be considered complete.

## Current architecture

Wallpaper Studio deliberately keeps the main responsibilities separate:

- **Views** use a native `NavigationStack`, toolbar search, selectable media grid, trailing inspector, and a compact `MenuBarExtra` quick controller. Wallpaper cells receive plain values and actions; they do not own renderer state.
- **WallpaperPreview** owns a separate muted inspector player. Closing the preview, hiding the inspector, changing selection or closing the window ends its playback.
- **SystemStateMonitor** tracks workspace sleep, screen sleep, session activity, power source and Low Power Mode. **PerformancePolicy** combines those inputs with global and display preferences. The native video session consumes the play/suspend decision. Frame-rate limits are policy values only. Playback uses AVFoundation source timing.
- **WallpaperLibrary** owns durable wallpaper metadata and display assignments.
- **WallpaperLibraryPersistence** stores the library as atomic Codable JSON.
- **WallpaperStorage** owns filesystem paths and imports media into managed application storage.
- **WallpaperEngine** owns live per-display sessions and display topology reconciliation.
- **WallpaperDisplaySession** owns one display's wallpaper window lifecycle.
- **WallpaperWindowController** owns the desktop-level AppKit window.
- **VideoWallpaperRenderer** owns AVFoundation playback and looping.
- **DisplayReconnectMatcher** contains the pure matching rules used to restore returning displays without guessing between ambiguous monitors.

Managed data lives under:

```text
~/Library/Application Support/WallpaperStudio/
├── Library/
├── Thumbnails/
├── Packages/
└── Library.json
```

Imported media is copied into `Library/` using a generated wallpaper UUID. The original filename and extension remain metadata in `Library.json`; the app does not depend on a permanent security-scoped URL to the source file.

## Implemented local-video flow

1. Choose a local movie with the macOS file picker. MP4 and MOV are the formats surfaced in the UI copy, but AVFoundation decides whether the selected asset is actually playable.
2. Validate that the file exists, is readable, is playable, and contains a video track.
3. Copy it into managed Application Support storage through a temporary file and move it into place.
4. Generate a lightweight JPEG preview in `Thumbnails/` and add the wallpaper metadata to the Codable JSON library. Missing previews are regenerated on launch without blocking import recovery.
5. Select a wallpaper, optionally preview it in the inspector, then choose **Set Wallpaper**. One connected display is direct. With several displays choose a named destination or **All Displays**. The **Displays** sheet shows assignments. The menu bar offers recent wallpapers, clear, settings and access to Studio.
6. Persist the display identity and wallpaper assignment.
7. Restore exact display IDs first after relaunch/reconnect, then use a unique hardware match in both directions. External displays need a matching nonzero serial for fallback. A built-in screen can match by vendor, model and name. A missing display keeps a dormant assignment; an unknown display remains unassigned.

## Local verification on Apple silicon

Run the shared scheme on a Mac with Xcode and a macOS 26-compatible SDK.

```sh
xcodebuild -project WallpaperStudio.xcodeproj -scheme WallpaperStudio -destination 'platform=macOS,arch=arm64' test
```

The test action skips normal library startup in the hosted app. Storage tests use disposable directories. The test target includes a two-second synthetic H.264 clip for looper, failure-notification and thumbnail tests.

### Manual checks still required

Use a disposable macOS account and two distinguishable source movies for these checks.

1. Import both movies. With one screen, select one, preview, then set it. Close Studio during preview and reopen it from the menu bar. Confirm the desktop kept playing, the preview ended and you can start it again. Hide the inspector, select another cell, close and reopen Studio, and verify details stay hidden until requested.
2. Connect a second screen. Assign different movies, open **Displays → Change Wallpaper** for the external screen, then unplug it before clicking **Set Wallpaper**. The built-in assignment should stay intact. Reconnect, explicitly choose **All Displays**, then verify both assignments. Clear just one through the menu bar.
3. Quit with different assignments, relaunch with the external monitor absent, then reconnect. Verify restoration on the same physical monitors. Try matching external models if available and record their serial availability. An unmatched monitor should await explicit assignment.
4. Enable **Pause wallpapers in Low Power Mode**. Toggle Low Power Mode, unplug AC, sleep/wake the displays and system, and switch away from and back to the login session. Leave Low Power Mode on through wake and session return. Playback should stay suspended until the last applicable reason clears. Repeat with the preference off. Record lock/unlock separately from fast user switching. The app observes public workspace session and sleep notifications. Lock-screen notification delivery requires hardware verification.
5. With separate assignments active, move one managed movie out of `Library/`. Only its display should report an error. Move it back, reapply, and verify a fresh loop starts. Remove that wallpaper and relaunch. Check the original movie, the other display and its assignment. In this disposable account, quit, save a copy of `Library.json`, replace it with invalid JSON, then launch. Check for a uniquely named corrupt backup and preserved media before restoring the saved metadata with the app closed.
6. With Studio open, delete a generated JPEG from `Thumbnails/`. Check the gallery and menu bar fall back to placeholders. Relaunch to regenerate it. Repeat preview/close, apply/remove and disconnect/reconnect twenty times, then run both displays for ten minutes. Inspect allocations, open windows and AVPlayer instances with Instruments. Record hardware, media, CPU, energy and memory trends.

## Roadmap

### v0.1 — Desktop proof of concept

- [x] Desktop-level borderless AppKit window
- [x] Mouse-event passthrough
- [x] Single-display rendering
- [x] Looping local video with AVFoundation
- [x] Initial Spaces/fullscreen window behavior work

### v0.2 — Wallpaper engine

- [x] Display discovery
- [x] One wallpaper surface per display
- [x] Video scaling modes
- [x] Local video import and AVFoundation validation
- [x] Managed local media storage
- [x] Codable wallpaper-library persistence
- [x] Per-display assignment persistence
- [x] Returning-display matching and dormant assignments
- [x] First native local-library UI
- [ ] Complete the physical Phase 2 multi-display gate above

### v0.3 — System integration

- [x] Workspace system/screen sleep and session activity handling
- [ ] Fullscreen-aware playback policies. A [Debug-only per-display experiment](docs/fullscreen-experiment.md) records evidence for the hardware evaluation.
- [x] Battery and Low Power Mode policy decisions and optional Low Power Mode suspension
- [x] Menu bar controls
- [ ] Launch at login
- [ ] Instruments profiling and policy tuning

### v0.4 — Local library

- [x] Real thumbnails
- [ ] Editable metadata
- [ ] Favorites
- [x] Search
- [ ] Additional filtering
- [ ] Additional library-management polish

### v0.5 — Extensible rendering

- [ ] Shared renderer lifecycle
- [x] Video renderer
- [ ] Metal renderer
- [x] Internal frame-rate policy evaluation
- [ ] Hardware playback and energy measurements

### Later

- Signed and notarized releases
- Optional Steam Workshop integration
- Wallpaper publishing tools
- Web wallpapers
- Interactive and audio-reactive wallpapers
- Playlists
- Screen saver integration

## Development

Open `WallpaperStudio.xcodeproj` in Xcode.

The project targets modern macOS SDKs and currently uses Swift 6 strict concurrency. Keep new code small and purpose-specific; avoid adding persistence or architecture frameworks when simple Codable/filesystem services are sufficient. Lifecycle regressions belong in the test target rather than in user-facing debug commands; performance profiling is done with Instruments/Activity Monitor when a physical multi-display run is needed.

## License

Wallpaper Studio is available under the MIT License.
