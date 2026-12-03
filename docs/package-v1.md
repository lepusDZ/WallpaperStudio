# Wallpaper Studio directory packages, schema 1

A local directory ending in `.wallpaperstudio` contains exactly three regular
files and only their enclosing directories. No archive extraction, scripts,
plugins, sidecars, hidden files, links, mounted subtrees or special files.
Remove Finder metadata before distribution. Example layout for Lake.wallpaperstudio
with this UTF-8 JSON object at its root in `manifest.json`:

```json
{
  "schemaVersion": 1,
  "id": "org.example.lake",
  "revision": 1,
  "title": "Lake",
  "author": "Example",
  "type": "video",
  "entrypoint": "content/loop.mp4",
  "preview": "cover.png",
  "tags": ["nature"],
  "minimumAppVersion": "0.1.0"
}
```

All fields except tags are required. Unknown fields have no effect. Use unique
object keys. Schema 1 uses Foundation JSONDecoder semantics.

* The publisher chooses a stable, lowercase reverse-DNS id (at most 128 ASCII
  bytes, two or more dot-separated labels of 1–63 alphanumerics or interior
  hyphens, first character a letter). A positive 32-bit signed integer revision
  increases when content changes. Compare revisions only within the same trusted
  source and id. Equal revisions do not prove byte equality. Neither field
  authenticates a publisher or replaces a local UUID, assignments or preferences.
* Title and author are nonblank, control-free strings up to 160 UTF-8 bytes each.
  Tags may be omitted or null, or contain up to 16 such strings of 40 bytes each.
* The caller supplies the running marketing version. Both versions are exactly
  three decimal UInt32 components without leading zeroes, suffixes or signs.
  Compare numerically from the left. Equality passes. Schema compatibility is
  separate. Only video is supported. Web and scene (keys `web`, `scene`) are reserved.
* Paths are exact, relative, slash-separated and at most eight components deep.
  Each component starts with an ASCII alphanumeric followed by ASCII alphanumerics,
  spaces, dots, underscores or hyphens, at most 100 bytes, no trailing dot or space.
  No escaping or URL decoding. Case collisions are invalid. The ASCII subset
  excludes Unicode normalization aliases.
* Maximum 64 KiB manifest, 8 MiB preview, 8 GiB total logical file bytes,
  three files and fourteen subdirectories. Video requires an mp4, mov or m4v
  extension and an initial bounded ISO BMFF ftyp box with a recognized brand.
  A single PNG or JPEG must match its extension, decode with Image I/O and fit
  within 8192 pixels per side and 16,777,216 pixels total.

The read-only loader expects a stable directory and runs synchronous work off
the UI thread when invoked by a future caller. It checks the root and manifest,
schema, fields, compatibility, paths, tree in sorted order, video header and
preview, stopping on the first error. File system failures are reported as
invalid input. Cancellation propagates separately. Validation is a snapshot,
not a grant of trust. No playback, network access, library import or deletion
is authorized by a result. Before future import, revalidate a private copy and
check playability and video tracks separately. A header cannot prove decodability.
