# Per-display fullscreen experiment

This Debug-only probe answers a narrow question: **on which screen do the observed wallpaper window, foreground application and window geometry agree with fullscreen playback?** With the probe flag, every result is diagnostic. A second Debug mode lets you test actual playback suspension. Both modes are opt-in.

## Public signals

| Signal | What it establishes | Where it falls short |
|---|---|---|
| The app's own wallpaper window, its screen, active Space and occlusion state | AppKit reporting any part visible vetoes a fullscreen candidate. The probe requires exactly one ordered, non-minimized wallpaper window matching the screen frame. | AppKit describes a window's visibility. A library window or a collection of unrelated windows can obscure the wallpaper. An off-Space or missing wallpaper yields unknown. [Window occlusion](https://developer.apple.com/documentation/appkit/nswindow/occlusionstate-swift.property), [occlusion caveats](https://developer.apple.com/documentation/appkit/nswindow/occlusionstate-swift.struct/visible), [active Space](https://developer.apple.com/documentation/appkit/nswindow/isonactivespace) |
| Frontmost application PID and current system presentation options | The active application's fullscreen bit provides independent evidence of fullscreen presentation. | These values have no display identifier. Dock/menu-bar hiding alone, a borderless window and a filled work area are insufficient. [Presentation options](https://developer.apple.com/documentation/appkit/nsapplication/currentsystempresentationoptions), [fullscreen bit](https://developer.apple.com/documentation/appkit/nsapplication/presentationoptions-swift.struct/fullscreen) |
| Onscreen Quartz window metadata, front to back, excluding desktop elements | Bounds, owner PID, window ID, window level and window alpha permit a per-display geometry check. Both window bounds and display bounds have a top-left main-display origin. AppKit frames are compared only to other AppKit frames. | Rectangles and window alpha cannot reveal per-pixel transparency, content or native fullscreen Space membership. WindowServer can return incomplete or unavailable data. Screen pixels, window titles and sharing state are unused. [Window list](https://developer.apple.com/documentation/coregraphics/cgwindowlistcopywindowinfo(_:_:)), [ordering](https://developer.apple.com/documentation/coregraphics/cgwindowlistoption/optiononscreenonly), [window coordinates](https://developer.apple.com/documentation/coregraphics/kcgwindowbounds), [display coordinates](https://developer.apple.com/documentation/coregraphics/cgdisplaybounds(_:)), [Apple's privacy discussion at 16:26](https://developer.apple.com/videos/play/wwdc2019/701/?time=986) |

## Reading a sample

- **wallpaper-visible** means AppKit reported some part of the owned surface visible. This is sufficient to abstain even if another signal suggests fullscreen.
- **fullscreen-candidate** requires an occluded wallpaper, fullscreen presentation, and a frontmost intersecting window of the active PID at normal level, alpha 1 and exactly the display bounds. Any visible window of that PID on a second display prevents attribution. The same display, window and PID must qualify twice in succession.
- **ambiguous** means signals conflict or do not identify one display. Examples include mirrored screens, a partial overlay, a maximized window, a spanning window, and the first candidate awaiting a repeat.
- **unknown** means required observations were absent, invalid or changing. A malformed window row invalidates the whole window list. An unstable context produces one sample-wide unknown and discards prior candidates. Unknown and ambiguous carry no playback action.

Sampling runs only after explicit Debug opt-in. Public Space and activation signals alone can miss same-app video, borderless resizes and overlays. The probe takes at most 90 samples per launch, waits two seconds after each sample, and never catches up on missed ticks. Only a viable occluded/fullscreen context triggers a window-list query. At most one such query runs at a time on a utility task. Lists over 512 rows are discarded without classifying a partial list. Quartz still incurs the cost of constructing its list. An active Space change during collection, changed AppKit observations across the query, or a gap over five seconds prevents reuse of an earlier candidate. Quitting cancels the loop; an already-issued synchronous Quartz call may finish. No screenshots, AX requests, private Space identifiers, persistent traces or release controls are involved.

## Run on macOS

1. Apply Batch 03 and this patch. Use the shared WallpaperStudio scheme with a Debug build. Run the synthetic tests from the repository root.

   ```sh
   xcodebuild -project WallpaperStudio.xcodeproj -scheme WallpaperStudio -configuration Debug \
     -destination 'platform=macOS,arch=arm64' -only-testing:WallpaperStudioTests/FullscreenEvidenceTests test
   ```

2. In Xcode's **Edit Scheme → Run → Arguments → Environment Variables**, enable `WALLPAPER_STUDIO_FULLSCREEN_PROBE=1` locally. Run the app, assign a distinctive wallpaper to each screen, and close the library. Use your normal Screen Recording and Accessibility settings. Record their initial state. An unexpected permission prompt is a failed experiment; record it and stop.
3. Start the following log stream **before launching**. Keep Terminal off the display under test or minimize it. The sample lines include display ID and Quartz origin for mapping to physical screens. They omit PIDs, window IDs, application names and titles. Relaunch for another 90 samples. Disable the environment variable when finished.

   ```sh
   log stream --level info --style compact \
     --predicate 'subsystem == "io.github.lepusDZ.WallpaperStudio" AND category == "FullscreenProbe"'
   ```

4. Record macOS build, hardware, app/game/browser version, screen sizes, arrangements, scaling, mirroring, menu-bar/Dock auto-hide and **Displays have separate Spaces**. Note the time of every transition. Hold each stable state for at least eight seconds. Repeat each transition three times in both directions. Swap the primary and external screens. Keep the wallpaper assignments and Low Power Mode setting constant.

## Try the playback policy

Set `WALLPAPER_STUDIO_FULLSCREEN_POLICY=1` in the Debug scheme and relaunch. Use the same two videos and display layout as the diagnostic run. The policy flag takes precedence if both flags are set. Release builds have no fullscreen observation source.

The live test listens for Space, app, presentation, topology, wake and wallpaper-window visibility changes. After events settle for two seconds it checks for candidates. If there are any, it checks once more two seconds later. Both observations must identify the same foreground process and window on the same display. These intervals are provisional and reuse the probe's sampling scale. The worker exits after the check. It does not keep enumerating windows while a game is running.

A changed Space, presentation or topology drops the old fullscreen hold. An occlusion event for a wallpaper invalidates that display. An unknown result clears its fullscreen reason. The engine then recomputes the existing policy, including internal pauses, system/screen sleep, session inactivity and the Low Power Mode setting. There is no separate unlock inference. The experiment depends on macOS delivering a relevant event; same-app borderless changes can be missed. The live monitor cannot establish native fullscreen independently of the evidence described above.

Watch the **FullscreenPolicy** log category for `display` and `fullscreenHold` transitions. A cleared fullscreen hold can coincide with a wallpaper still paused for another reason.

```sh
log stream --level info --style compact \
  --predicate 'subsystem == "io.github.lepusDZ.WallpaperStudio" AND category == "FullscreenPolicy"'
```

Repeat the matrix below. In addition, enter fullscreen on A while B plays, exit before the second observation, and disconnect A during confirmation. Check for a late hold on B or after reconnect. With a confirmed hold on A, enable **Pause wallpapers in Low Power Mode** and turn Low Power Mode on. Exit fullscreen, sleep and wake the Mac, then switch back to the login session. Both screens should stay paused until Low Power Mode is off. Repeat with fullscreen still active on A and record the timing on each display. Quit during confirmation, clear both environment flags and relaunch to finish. Hardware results and release enablement are pending.

## Manual experiment matrix — unverified

| Case | Action | What to record on each screen |
|---|---|---|
| Desktop and partial coverage | Show Desktop, open a small Finder window, tile two windows, then maximize one. Repeat with Dock/menu bar auto-hidden. | Any candidate is a false positive, including when ordinary windows cover every pixel. AppKit can legitimately report occlusion. |
| Native fullscreen | Toggle a single app with Control–Command–F on the external screen. Keep the built-in desktop exposed. Exit and repeat on the other screen. | A candidate is expected only on the fullscreen screen when all evidence is available. Record abstentions, transition time, and any candidate on the exposed display. |
| Browser video | In the same tab switch between inline, theater, picture-in-picture and actual video fullscreen. Move a second window of the same browser to the other display, then repeat. | Only actual fullscreen is a positive case. Record same-app multi-display ambiguity, transient browser controls and any candidate that persists after Escape. |
| Game presentation | Compare a game's native fullscreen, borderless full-display and windowed modes. Command-Tab out and back. Record the game's setting. | Count borderless/windowed candidates separately as false positives for native fullscreen. True fullscreen may abstain when a game uses another layer, helper PID or presentation mode. |
| Spaces and Mission Control | Switch between an ordinary Space and a fullscreen Space on each screen. Enter Mission Control, hold it, exit to each Space and use Show Desktop. Repeat with separate Spaces off if practical, after the system-required logout. | During overview and animations label transitions separately. A positive on a visible wallpaper or ordinary Space is a false positive. Record off-Space unknowns and time to first stable observation after return. |
| Geometry and topology | Put the external screen left of and then above the built-in screen. Use mixed scaling. Drag a window across the boundary. Mirror, unmirror and disconnect during fullscreen. | A candidate must keep the correct physical screen. Spanning windows and mirrored layouts should abstain. A disconnected display must disappear from subsequent samples. |
| Missing or conflicting evidence | Clear the assignment on one display. On the assigned display open a floating panel over fullscreen and reveal system UI. | The unassigned screen should be unknown. Intersecting foreground overlays that appear in the list should prevent a candidate. Record overlays absent from metadata. |

Establish ground truth independently of the logs. For a native app, enter fullscreen with the system control and verify its dedicated Space in Mission Control before the stable trial. For browser video, record the player action and whether a dedicated Space appeared. For games, record the selected display mode and observable Space behavior. Return to the test scene before starting the stable interval. Use the moving wallpaper itself to identify exposed regions.

For each observation record `time | sample | physical screen | actual presentation | wallpaper visibly exposed? | stable/transition | result/reason`. Score per display. Count stable **false positives** whenever a candidate appears outside verified native fullscreen or while wallpaper is visibly exposed. Count candidates on the wrong display separately. For verified fullscreen record candidates, unknowns and ambiguities separately so high abstention cannot look like high accuracy. Report false-positive rate as false positives divided by stable negative samples, and candidate coverage as correct candidates divided by stable positives. Report denominators and transition samples separately. If the game's true mode cannot be established, retain its observations as unlabelled.

These signals can disagree across Spaces, during animations and in applications that simulate fullscreen. A two-sample repeat cannot prove continuous coverage between observations. The prototype has no access to composited pixels or authoritative third-party per-window fullscreen state. Record counterexamples before considering any production policy change.
