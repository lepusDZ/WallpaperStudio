# Wallpaper Studio development handoff

## December 7, 2026 · Native scenes and video authoring

- Roadmap batches 13 and 17 now include optional pointer reaction and a template-based scene creator. Aurora, Dunes, and Ripples share settings, live previews, and static Metal covers. A creator can save a separate scene from an inspector draft. Schema-2 classic packages remain supported. Schema 4 carries extended scene settings, and library schema 7 preserves them across relaunches.
- The video portion of batch 16 supports titles, credits, tags, and choosing a cover frame when exporting a loose video. The movie and cover are validated in the staged package. The web-project creator and a cross-format publishing validation report remain open.
- Xcode 27 on macOS 27.2.1 ran 138 tests across four suites. Coverage includes scene and video package round trips, distinct Metal output for each pattern, classic encoding, scene-copy independence, and pointer mapping across a spanned canvas. Physical multi-display pointer tracking, Finder interaction, and sustained energy use still need hands-on checks.

## December 6, 2026 · Work 03, pending Mac acceptance

Baseline is the main-3 archive plus the Work 02 patch and WebKit callback correction. The user reported a pass for that baseline. The reconstructed Git tree is `1607896698ab522be31b53f00fcdc80f5ddd74e5`. The archive supplies no upstream commit SHA.

- Schema 5 preserves legacy media IDs, assignments and settings. It adds collections, named layout snapshots, one previous layout, optional per-display settings and measured media dimensions. Profile snapshots include offline displays. Applying a complete profile clears connected displays absent from that snapshot.
- Gallery adds recent and collection views, starters, measured filters, grid size, batch editing and guarded metadata undo. Deletion requires confirmation and commits index changes before managed cleanup. Retry retains unsuccessful import URLs for the current summary. Size reporting counts logical regular-file bytes. Duplicate detection compares SHA-256 for same-size managed image/movie payloads. Loose-media repair validates a staged file before exclusive publication. Full-library backup and package recovery use a Finder copy with the app closed.
- Displays adds arrangement, atomic clone/profile changes, scaling, video zoom, restore and clear. Synchronous preparation and index-write failures keep the prior layout. Later decoder or playback failures use existing display errors and explicit Restore Previous Layout. Playback clocks are independent. Desktop clearing removes owned windows.
- Span is gated to Debug with the scheme environment variable `WALLPAPER_STUDIO_SPAN=1`. Only complete non-mirrored arrangements within the render-size budget receive shared viewports. Disconnected and unsupported arrangements fall back to independent windows. Web spanning stays disabled.
- Linux checks cover Git whitespace, patch application on a separate corrected archive, and a tree-sitter Swift comparison against that baseline. Swift, Xcode, the macOS SDK and Metal compilation were unavailable. New Swift Testing cases cover 1,000 entries, migration and batch failure, profile cleanup, mixed-scale geometry, duplicate bytes and a persistence-error path. They await execution on macOS.
- Next: build and test the patch on Apple silicon. On a disposable library, exercise repair, backup/restore, retry and profile switching. Test one through three displays, mixed DPI/refresh, negative origins, portrait, mirroring, sleep, disconnect, clamshell, Spaces/Stage Manager and Finder clicks. Check keyboard-only use, VoiceOver, resizing, light/dark appearance and gallery responsiveness. Validate span seams and GPU/memory with Instruments before enabling it in release. Work 04 follows this gate.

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
