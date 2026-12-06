# Local web wallpapers · Work 02

**Add Tidal Lines** installs the original canvas scene bundled with the app. Open its preview, change tempo or palette, then choose a display. A preview and each assigned desktop have separate players. An appearance edit is saved to the library and reaches the active views of that wallpaper. Close a preview or suspend a display to release its web view. Resume starts a fresh scene at phase zero. The native cover remains on a suspended desktop.

**Import Package** accepts local creator folders ending in `.wallpaperstudio`. The app validates and stores the declared files for offline export. An imported web wallpaper displays its PNG cover in both preview and desktop. Even an exported copy of the demo follows this rule. A creator copy and the app-owned starter can coexist, even with the same content ID. Package IDs, authors and revisions never authorize script execution. The only web renderer initializer reads resources from the application bundle. Editing an installed JS file cannot change what that renderer executes. An invalid library flag could select the bundled scene but cannot pass a file or URL to WebKit.

## Schema 3

The working example is [TidalLines.wallpaperstudio](../WallpaperStudio/TidalLines.wallpaperstudio/manifest.json). Use the existing package metadata rules for IDs, positive revisions, title, author, tags and minimum app version. Use type `web`, entrypoint `index.html`, cover `preview.png` and the following web fields.

| Field | Meaning |
|---|---|
| `web.assets` | Object mapping each logical URL path to its physical package-relative file. Both must have the same extension. HTML and CSS references use logical names. The entrypoint and cover are implicit. |
| `web.defaults.tempo` | Integer, 1 through 4. |
| `web.defaults.warm` | Boolean palette selector. |

At most 30 additional files, four path components, 64 ASCII bytes per component and 200 bytes per path. Components begin with a lowercase letter. Remaining characters can be lowercase letters, digits, hyphen, underscore or period. Paths with spaces, percent escapes, queries, absolute prefixes and dot segments are rejected. Physical and logical names must each be unique. File/directory collisions and undeclared files or directories fail validation.

The total package budget is 32 MiB. Each asset is limited to 8 MiB, each HTML/JS/CSS source to 512 KiB, and the UTF-8 JSON manifest to 64 KiB. The tree must contain single-link regular files on the package device. The app checks UTF-8 source, PNG/JPEG decoding, the PNG cover and the existing MP4 header policy. MP4 admission covers storage and export. It does not establish WebKit codec or playback support. Executables, SVG, additional HTML pages, archives and remote entrypoints are outside this version.

Import copies descriptor-relative files into an exclusively published staging directory. The staged manifest maps virtual names to flat managed files, so export/import preserves relative links without recursive deletion of user-controlled directories. The validated snapshot is checked before publication. Higher revisions use the existing approval and atomic library commit flow. Local appearance overrides survive revision updates. Export retains publisher defaults.

## Renderer and remaining gates

Each live instance has a nonpersistent website data store, a compiled content rule list, a fixed main document and an in-memory resource table. WebKit may retain its compiled rule list. The app stores no website data or web session state across instances. The scheme handler accepts GET and HEAD, exact logical names, and single byte ranges. It returns 416 for invalid ranges and stops callbacks after cancellation. It has no filesystem fallback. The document receives a restrictive CSP; the bundled HTML also supplies a CSP meta element. WebKit media playback is suspended. Popup creation, capture permission, upload panels, authentication challenges and external or download navigation are denied. The app installs no JavaScript message handler or privileged native bridge.

After the main document loads, the host calls `window.wallpaperState(state)` with version 1, validated properties, viewport size in CSS pixels, active/muted flags and a policy frame-rate request. One update can be in flight per view; subsequent changes coalesce. Document resize uses its own viewport. Canvas rendering is capped at a 2,048-pixel long edge. A hard pause drops the web view instead of waiting for JavaScript to cooperate. Content-process termination gets one retry per renderer instance. A persistent failure restores the desktop cover and exposes a reapply action through the existing error flow.

### Apple silicon acceptance

1. Build and run the app-hosted Swift Testing suite. Check relative CSS/JS, GET/HEAD, 206/416, preview/desktop independence, process termination and the loopback observer. Exercise scheme-task cancellation during a real media seek before enabling local video playback.
2. Import a copied demo folder, change its JS, export and re-import on a clean library. Confirm only the native cover appears. Try a newer revision while the old item is assigned. Check favorites, local edits, missing-cover behavior and rollback on failure.
3. With a controlled network observer, check external navigation, redirects, subresources, frames, workers, fetch/XHR, WebSockets, WebRTC and DNS on the target OS. The included TCP smoke test covers only its listed loopback requests and time window. CSP, a content rule list and a nonpersistent store do not prove network isolation.
4. Exercise repeated previews, display reconnect, sleep/wake, contention and memory pressure. Measure CPU/GPU and process lifetime after suspension and removal with Instruments. Check WebGL bounds and local media with controlled fixtures before advertising either. Arbitrary imported web execution and Workshop web content stay disabled until the isolation and resource gates pass.
