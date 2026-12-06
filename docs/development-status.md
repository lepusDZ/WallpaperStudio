# Wallpaper Studio development handoff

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
