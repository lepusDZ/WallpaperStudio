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

The read-only loader expects a stable directory. Transfer work calls it outside
the main actor. It checks the root and manifest, schema, fields, compatibility,
paths, tree in sorted order, video header and preview. Validation describes one
snapshot. It does not authenticate a publisher or guarantee playback. Transfers
check the staged package with the same loader and ask AVFoundation for
playability and a video track. Package movies use AVFoundation reference
restrictions during validation, thumbnail generation, preview and playback.

## Storage and exchange

Raw imports keep the original `Library/<UUID>.<extension>` representation.
Legacy names and display identities still decode. No bulk rewrite is required.
On export the title is bounded to 160 bytes, author defaults to Unknown and the
revision is 1. The stable ID is `local.wallpaperstudio.w` plus the first 16 bytes
of SHA-256 of the uppercase local UUID string, in lowercase hex. This is a
per-entry identifier, not a content checksum. Reimport creates a package entry
separate from the raw entry. Local scaling and display choices never travel.

Package entries add an optional receipt to Library.json. A fresh installation
token and the local UUID select a unique directory under Packages. The manifest
is re-encoded with schema 1 fields, preserving content ID, revision, title,
author, tags and minimum app version. Unknown fields are dropped. Only the movie
and preview bytes are copied, under flat names such as movie.mp4 and preview.png.
The cover is used directly for library and menu thumbnails. Export uses the
content ID as the directory basename and refuses existing destinations. Export
outside managed storage and outside any package. No archives are opened.

The app cannot authenticate local sources. A matching ID with an equal or lower
revision is rejected. A higher revision requires explicit approval, even when
the author text matches. The saved UUID, creation date, scaling, favorite status
and display assignments survive. An update replaces the movie and preview.
Title, author and tags follow the new revision unless you edited that field
locally. Exports always use the installed manifest for those fields.

## Interrupted transfers

The destination must support exclusive same-directory rename. A hidden
`.ws-stage-<UUID>.wallpaperstudio` sibling holds the copy during validation.
The app checks cancellation between chunks, around validation and before
publication. The metadata save is the import commit point. A cancelled or failed
save rolls back the new directory. An update retires the old directory only
after the new metadata is saved. Cleanup checks the directory and its allowed
files and reports failures. Publication and metadata are separate filesystem
operations. They do not provide a single power-loss transaction.

After a crash, Library.json selects the active revision. Startup flags extra
package directories for review, including interrupted staging. It never deletes
them based on absence from the index. Check the current wallpaper first, then
move a complete unlinked copy outside managed storage before trying Import
Package. Keep backups if metadata is damaged. An interrupted export can leave
a hidden staging directory in the chosen external folder. Inspect it there
with Finder (Command-Shift-period). The app does not scan external folders on
launch. No background process owns or cleans up the exported package.
