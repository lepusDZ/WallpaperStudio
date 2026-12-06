# Wallpaper Studio development handoff

## Work 02 · Local web wallpapers

Baseline: WallpaperStudio-main-3.zip, SHA-256 `3aea75bf834768791cb95a1d58d4066d6c186e47458e327ae16e5fc2907ae3eb`. The supplied archive includes the Work 01 videoAppearance rename. No upstream commit SHA or passing Mac test log was supplied.

- Schema 3 extends staged package import/export to bounded web asset trees, typed defaults, PNG covers and stable virtual resource names. Library schema 4 records web properties and demo selection. Existing schema-1 and schema-2 formats remain supported.
- Only the app-bundled Tidal Lines code is eligible to run. Imported packages render their cover. Desktop and preview have independently owned WKWebViews, one-way property delivery, coalesced updates, suspension teardown and bounded content-process recovery.
- Linux checks: offline Chromium loaded the real demo HTML, CSS and JS in two isolated pages. Animation pixels changed, palettes differed, viewport resizing worked and a cooperative pause stopped changes. A second Chromium check used two loopback HTTP ports. The observer received a positive control and no requests from the scene probe. Node checked the script syntax. Swift tree-sitter diagnostics matched baseline. The binary Git patch was checked against a separate extraction.
- Added app-hosted Swift tests for transfer/export, corrupt trees, route/range bounds, WebKit lifecycle and a TCP loopback observer. Xcode compilation, those tests and hardware checks were unavailable here. The Chromium check did not exercise Apple WebKit, its custom scheme or desktop windows.
- Next: run the Mac build and tests, then [local-web.md](local-web.md) on two displays. Verify network/DNS observations, scheme media/cancellation and energy after suspension. Third-party execution, local web media playback and Workshop delivery remain gated.

## December 5, 2026 · Work 01

Implementation baseline is the attached WallpaperStudio-main-2(1).zip, SHA-256 `98ec0068425e45911eaeacdd5d68a4337d348a0129f39223ef0a5464b07c4e5a`. The ZIP has no upstream commit metadata or earlier development handoff. The working checkout's temporary snapshot commit identifies the archive locally. Pre-existing uncommitted Aurora edits were reviewed and incorporated. The patch is relative to the ZIP.

| Area | Source in the archive | Work 01 change or remaining gap |
|---|---|---|
| Desktop and policy | Click-through desktop windows, per-display session ownership, reconnect matching, sleep/session and power policy, optional login item | Preserved. Physical reconnect, Finder, sleep and power behavior need Mac testing. Fullscreen stays a Debug experiment. |
| Library | Gallery, menu-bar choices, search, favorites, history, rename, assignment, independent preview, multi-import, managed copies and atomic JSON writes | Schema 3 adds optional source settings and Aurora assignment overrides. Earlier videos and Aurora entries retain their IDs. Opening a future schema stops normal startup and blocks library commits. |
| Aurora | Fixed Metal shader, shared resources, per-surface clock, one built-in entry | Independent named variants, typed color/speed/intensity, inspector drafts, library and display overrides, reset, uniform updates, palette swatches, schema-2 manifest-only import/export. |
| Still images | No image source or renderer | Loose and packaged single-image JPEG, PNG and HEIF paths. Bounded decode, generated thumbnails, static layer, scaling and removal. GIF/APNG playback deferred pending decode, disposal, timing and memory measurements. |
| Movies | Muted AVQueuePlayer/AVPlayerLooper, AVPlayerLayer, scaling, raw imports, schema-1 staged transfer with revision checks | Optional trim, speed, mirror/flip, zoom and position. Playback metadata persists separately from original bytes. Default preview retains inline controls. |
| Later roadmap | Basic library/display management, power rules and native rendering are foundations for Work 03–06 | No production web renderer, playlists, named display profiles, synchronized span, audio reactivity, layered scene editor, Steam/Workshop client or publishing flow. Signing, clean-machine install and commercial release readiness remain unverified. |

## Evidence

- Compared Swift, Metal, Xcode target and scheme definitions, transfer/persistence code and test sources against the attached archive.
- Linux source checks: `git diff --check` and a full-index binary patch apply check against a second untouched extraction. New application sources fall under existing synchronized target groups. New tests extend existing target files.
- Tree-sitter Swift syntax comparison found the same two parser diagnostics at unchanged test expressions in both trees. This is not Swift type checking. No Swift compiler, Apple SDK, Xcode, Metal compiler or physical display was available here.
- Six new Swift Testing cases cover scene round trip/revision and manifest replacement, appearance bounds/clock continuity, image copy/package round trip and failure cleanup, future-library write protection, invalid scene properties, and oversized image admission. Existing Aurora singleton assertions were updated for independent variants. None of the Mac tests have been run in this session.

## Next task

Validate Work 01 on Apple silicon before starting Work 02. Record the upstream commit, Xcode/macOS versions, build/test output and hardware observations below after running them. Use a backup or disposable copy for migration checks. The concrete two-display, still-image, trim, color and energy checks are in [native-content.md](native-content.md). No benchmark, certification or release approval is recorded.
