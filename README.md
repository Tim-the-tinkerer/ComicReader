# ComicReader for macOS

A lightweight native comic book reader for macOS. Open **CBZ** and **CB7** archives, flip through pages, and read comics without extracting them to disk.

Built with Swift, AppKit, and system archive tools — no external dependencies at runtime beyond what macOS provides.

## Features

- **CBZ support** — Comic Book ZIP archives (standard ZIP with images inside)
- **CB7 support** — Comic Book 7-Zip archives (bundled 7-Zip binary included in the app)
- **PDF comics** — multi-page PDF scans (page-by-page; password PDFs supported)
- **Nested folders / chapters** — archive paths sort by folder then file; root covers first
- **Password-protected archives** — prompts to unlock encrypted CBZ/CB7/PDF (password kept in memory only)
- **On-demand page loading** — pages are extracted only when needed, not unpacked entirely
- **Natural page sorting** — `page 2` comes before `page 10`
- **Scroll, keyboard, and button navigation**
- **Fit modes** — Fit Page, Fit Width, Fit Height, Actual Size (`⌘0`–`⌘3`, toolbar, or View menu)
- **Zoom & pan** — pinch, ⌘-scroll, `⌘+` / `⌘-` / `⌘*`; double-click toggles fit ↔ fill
- **Two-page spreads** — **View → Two-Page Spread** (`⌘T`); optional single-page cover
- **Page jump** — slider, **Go to Page…** (`⌘G`), bottom thumbnail strip
- **Resume reading** — restores page, zoom, fit, spread options, and window size per file
- **Fullscreen** — `⌃⌘F`, hide controls (`⌘.`), optional auto-hide chrome in fullscreen
- **First-run default prompt** for CBZ/CB7; **Preferences** (`⌘,`) shows handler status
- **Check for Updates…** via a simple JSON appcast (optional when you host DMGs)
- **Drag and drop** — drop a `.cbz`, `.cb7`, or `.pdf` file onto the reader window
- **Set as default** — **File → Make Default for Comic Files** so double-clicking `.cbz` / `.cb7` opens ComicReader
- **Archive icons** — Finder shows the ComicReader icon for `.cbz` and `.cb7` files when this app owns those types
- **Filenames with spaces** — handles paths like `images 4.cbz` correctly

## Supported Image Formats

Pages inside an archive are detected by file extension:

| Format | Extensions |
|--------|------------|
| JPEG | `.jpg`, `.jpeg` |
| PNG | `.png` |
| GIF | `.gif` |
| WebP | `.webp` |
| BMP | `.bmp` |
| AVIF | `.avif` |
| JPEG XL | `.jxl` |
| TIFF | `.tif`, `.tiff` |

Display uses macOS image decoding (`NSImage`). JPEG, PNG, GIF, BMP, and TIFF work everywhere. WebP, AVIF, and JXL depend on your macOS version.

## How to Build & Run

```bash
cd "/Volumes/Samsung9100Pro/My app projects/ComicReader"

./build.sh
open ComicReader.app
```

Or use the helper script:

```bash
./run.sh
```

Open a specific comic:

```bash
./run.sh ~/Downloads/my-comic.cbz
./run.sh ~/Downloads/images\ 4.cb7
```

### Requirements

- macOS 11.0 or later
- Xcode Command Line Tools (`xcode-select --install`)
- For building CB7 support: `brew install p7zip` (the build bundles the 7-Zip binary into the app)

## Installer

Create a distributable DMG installer:

```bash
./create_installer.sh
```

This builds `dist/ComicReader-<version>-<arch>.dmg`. Users open the DMG and drag **ComicReader** to **Applications**.

### Updates

By default, **Check for Updates…** uses **GitHub Releases** for this project:

https://github.com/Tim-the-tinkerer/ComicReader/releases

It calls the GitHub API for the latest release, prefers a `.dmg` matching this Mac’s architecture, and offers Download / View on GitHub.

**Publishing a new version**

1. Build a DMG: `./create_installer.sh`
2. Create a GitHub Release (tag e.g. `1.0.9`) and attach `ComicReader-*-*.dmg`
3. Users with an older build will see the update

Updates always use GitHub Releases for this project (no custom feed URL in Preferences).

## Controls

| Input | Action |
|-------|--------|
| **←** | Previous page |
| **→** or **Space** | Next page |
| **Scroll up / left** | Previous page |
| **Scroll down / right** | Next page |
| **Esc** | Close window |
| **⌘O** | Open comic |
| **⌘W** | Close window |
| **⌘Q** | Quit |
| **⌘⇧?** | Open help |

Use the **Previous**, **Next**, and **Open…** buttons in the toolbar, or drag a comic file onto the window.

## Menu Bar

- **ComicReader** — About, Preferences (`⌘,`), Check for Updates…, Hide, Quit
- **File** — Open, Make Default for Comic Files, Close Window
- **View** — Fit/zoom/spread, Thumbnail Strip, Hide Controls (`⌘.`), Full Screen (`⌃⌘F`)
- **Go** — Go to Page… (`⌘G`)
- **Help** — ComicReader Help (`⌘⇧?`)

### Two-page spreads

| Setting | Behavior |
|---------|----------|
| **Two-Page Spread** | Show two pages at once (left \| right). Navigation steps by spreads. |
| **Cover is Single Page** (default) | Page 1 alone, then 2–3, 4–5, … |
| Cover option off | Pairs 1–2, 3–4, … from the start |

Both settings are saved between launches. Fit modes and zoom apply to the whole spread.

### Fit modes

| Mode | Behavior |
|------|----------|
| **Fit Page** | Whole page visible (default). Scroll wheel / trackpad turns pages. |
| **Fit Width** | Page fills the window width; scroll vertically if needed. |
| **Fit Height** | Page fills the window height; scroll horizontally if needed. |
| **Actual Size** | 100% scale; pan if the page is larger than the window. |

Choice is saved between launches. Also available from the toolbar popup.

### Zoom & pan

| Input | Action |
|-------|--------|
| Pinch | Zoom in/out |
| **⌘-scroll** | Zoom toward cursor |
| **⌘+** / **⌘-** | Zoom in / out |
| **⌘*** | Reset zoom to 100% of current fit mode |
| **Double-click** | Toggle fit ↔ fill (cover window), anchored on click |
| Scroll (when zoomed) | Pan the page |

Zoom multiplies the current fit mode (range 25%–800%).

### Make Default for Comic Files

Choose **File → Make Default for Comic Files** to register ComicReader as the system default opener for `.cbz` and `.cb7`. That also associates the **ComicReader app icon** with those archives in Finder. A checkmark appears on the menu item when it is already the default.

You can also set this from Finder (**Get Info → Open with → Change All…**). If file icons don’t refresh right away, reopen the folder or relaunch Finder.

## Project Layout

```
ComicReader/
  main.swift              App entry, menus, help window
  LaunchPathResolver.swift  Fixes split file paths with spaces
  DefaultHandler.swift    Set ComicReader as default for CBZ/CB7
  ReadingPositionStore.swift  Per-file resume bookmarks
  ThumbnailStripView.swift    Bottom page thumbnail strip
  ComicArchive.swift      Archive protocol and shared utilities
  CBZArchive.swift        CBZ (ZIP) reader
  CB7Archive.swift        CB7 (7-Zip) reader
  PDFComicArchive.swift   PDF comic reader
  ComicViewer.swift       Reader window and page rendering
  Help.html               In-app help content
  Info.plist              Bundle metadata
  build.sh / run.sh       Build and launch scripts
  build_icon.sh           Generates AppIcon.icns
```

## Technical Notes

- CBZ pages are extracted with the system `unzip` tool
- CB7 pages use a bundled `p7zip` binary and codec plugin (`7z` + `7z.so`)
- Large images are streamed safely — stdout/stderr pipes are drained while archive tools run to avoid deadlocks
- Pages are rendered in a custom view that scales and centers each image in the window

## Changelog

See [CHANGELOG.md](CHANGELOG.md).

## Help

Full documentation is available in-app via **Help → ComicReader Help** (`⌘⇧?`), or as `Help.html` in the app bundle.