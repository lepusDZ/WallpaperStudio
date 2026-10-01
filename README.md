# Wallpaper Studio

Wallpaper Studio is an open-source native dynamic wallpaper engine for macOS, built with Swift, SwiftUI, AppKit, and AVFoundation.

The goal is a small, maintainable macOS-native engine for animated wallpapers with reliable multi-display behavior, local-first storage, and a path toward additional renderer types later.

> **Status:** The local-video engine is now in the Phase 2 multi-display gate. The app can import playable local videos, copy them into managed Application Support storage, persist a local library and per-display assignments, restore known displays after relaunch/reconnect, manage wallpapers from a native searchable library, and switch wallpapers per connected display from a compact menu-bar controller. The physical two-monitor reliability/profile gate still needs to be run on macOS hardware before this phase should be considered complete.

## Current architecture

Wallpaper Studio deliberately keeps the main responsibilities separate:

- **Views** use a native `NavigationSplitView`, toolbar search, selectable media grid, trailing inspector, and a compact `MenuBarExtra` quick controller. Wallpaper cells receive plain values and actions; they do not own renderer state.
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
5. Choose a connected display in the sidebar, select a wallpaper in the library, and apply it from the inspector. For quick changes, use the menu-bar controller to switch the wallpaper for each connected display without opening the main window.
6. Persist the display identity and wallpaper assignment.
7. Restore exact display IDs first after relaunch/reconnect, then use an unambiguous hardware fallback based on vendor/model/serial. A missing display keeps a dormant assignment; an unknown display remains unassigned.

## Phase 2 multi-display gate

The following checks are intentionally not marked as completed by source changes alone. Run them on the target Mac before moving on to policy/system-integration work:

- Assign two different videos to the built-in display and LG display and verify independent playback.
- Quit and relaunch with both displays connected.
- Quit with the LG disconnected, relaunch on the built-in display, then reconnect the LG and verify its dormant assignment returns without replacing the built-in assignment.
- If practical, launch with only the external display connected and verify the known assignment is restored.
- Run a 10-minute two-display session and use Instruments/Activity Monitor to check for sustained memory growth, leaked windows/renderers, unexpected CPU spikes, or playback sessions that survive removal/disconnect/quit.
- Repeat import/apply/remove and display disconnect/reconnect cycles before treating the phase as reliable.

Lifecycle cleanup explicitly stops display observation, tears down wallpaper windows, detaches AVPlayer layers, disables looping, and removes queued player items during shutdown.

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

- [ ] Sleep/wake handling
- [ ] Fullscreen-aware playback policies
- [ ] Battery/performance policies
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
- [ ] Configurable frame-rate policies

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
