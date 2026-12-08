# Native scenes and local media

## Aurora packages

A schema-2 Aurora is a folder ending in `.wallpaperstudio` containing exactly one single-link regular file named `manifest.json` (64 KiB maximum). No source files, shader code or preview images are loaded. The gallery samples a fixed frame of the bundled shader. Preview and desktop sessions animate the same scene. The starter colors and shader come from the repository's existing MIT-licensed Aurora. No third-party artwork is required.

```json
{
  "schemaVersion": 2,
  "id": "studio.example.night",
  "revision": 1,
  "title": "Night",
  "author": "Example",
  "type": "aurora",
  "entrypoint": "",
  "preview": "",
  "tags": ["gradient"],
  "minimumAppVersion": "0.1.0",
  "aurora": {
    "violet": {"red": 0.38, "green": 0.19, "blue": 0.71},
    "teal": {"red": 0.02, "green": 0.64, "blue": 0.58},
    "speed": 1,
    "intensity": 1
  }
}
```

| Property | Allowed values | Built-in default |
|---|---|---|
| violet, teal | Opaque RGB triples with finite components from 0 to 1 | Colors above |
| speed | 0.25 through 3 in increments of 0.25 | 1 |
| intensity | 0 through 1.5 in increments of 0.05 | 1 |

Schema 4 extends the same manifest-only format with optional `style` (`aurora`, `dunes`, or `ripples`) and `followsPointer` (Boolean) inside `aurora`. Classic settings still export using schema 2. Pattern and palette determine the static thumbnail. Pointer-enabled live scenes sample the pointer during active frames, in the coordinates of the preview or desktop canvas. Desktop windows remain click-through. Reduce Motion pauses previews as well as desktop animation when **Follow Reduce Motion** is enabled.

Property types, ranges and shader are fixed by the app. The library stores the validated manifest as the publisher's defaults. A saved library edit overrides the whole appearance. A display can override that appearance for its assignment. Resetting the library appearance uses the current publisher defaults. Choosing **Use Library Appearance** on a display restores inheritance. Previewing a draft does not save or assign it.

Importing a higher revision of the same ID and type requires approval. Its defaults replace the old defaults. UUID, favorite, local metadata edits, saved appearance and display assignments survive. Equal or older revisions and type changes are rejected. An untouched scene exports with its original manifest values. Edited editions use a content-derived ID scoped to the library entry and revision 1. A scene created on this Mac retains its author when exporting an edit. Edits of imported scenes use the credit “Local variant”. Re-exporting the same edition will not overwrite an existing folder. Display overrides stay local. Schema-1 video packages retain their existing format and export behavior.

## Still-image packages

A schema-2 image package uses the same metadata fields as schema 1, with `type` set to `image`. The `entrypoint` names the supported image and `preview` names a separate JPEG or PNG cover. Omit the `aurora` object. The schema-1 path, link, tree, cover and revision checks apply. The staged image must pass the same ImageIO checks as a loose import. Exporting a loose image includes the managed original and a generated JPEG cover. An installed image package keeps its publisher cover on export.

## Local media

| Input | Admission and rendering |
|---|---|
| JPEG, PNG, HEIC/HEIF | ImageIO must report a supported type, a complete single image, dimensions within 16,384 per side and 32 million pixels, and successfully decode a thumbnail. Encoded file limit is 32 MiB. The original is copied intact. The orientation-adjusted render is capped at 4,096 pixels on its long side, and the gallery thumbnail at 1,280. The static layer has no display link or playback timer. |
| Video | Local movie files must pass AVFoundation playability and video-track checks. A container extension alone does not establish codec support. The existing video package validator accepts a narrower MP4, MOV or M4V subset. |
| Animated images | No animated GIF/APNG playback. Multi-image inputs are rejected. |

The inspector supports fill, fit and stretch. For video, **Save Playback** applies optional loop bounds in seconds, 0.5×/1×/2× playback, independent horizontal/vertical flips, 1×–3× zoom and placement within the zoomed viewport. The full-duration loop is the default. Changing a trim rebuilds the looper. Other desktop appearance changes adjust the existing layer or player. Customized video preview uses a separate muted looping player. Entering or leaving this preview mode replaces the inline transport player. Video edits are library preferences and are not written into schema-1 exports. A replacement movie shorter than a saved trim reports a playback error; reset the trim or choose bounds within its new duration.

## Mac acceptance

Back up the complete WallpaperStudio Application Support folder before opening an existing library with this build. Use a separate test library if older builds will be run. Check the following before accepting the patch.

1. Open a backed-up legacy library. Compare IDs, favorites, titles, managed movies, assignments and package receipts before and after relaunch.
2. Create two Aurora variants and apply them to different displays. Edit a draft with the preview open. Save, set one display override, import a higher revision, reset each level and relaunch. Round-trip both variants into an empty library.
3. Import portrait JPEG with orientation metadata, a color-profiled PNG and single-image HEIC. Check orientation, color, scaling, thumbnail regeneration and repeated swaps. Use Instruments to verify still rendering idles after load.
4. Exercise 4K HEVC, H.264, variable-frame-rate and portrait movies. Check muted looping across several boundaries, speed, clipping, transform order, pause/resume, sleep, and a package revision with a shorter movie. Verify desktop playback continuity during edits with AVFoundation Instruments.
5. Run the Xcode suite on Apple silicon and check Finder desktop interaction, keyboard controls, VoiceOver and display reconnect. Record actual OS, Xcode version, display arrangement and failures in the handoff.
