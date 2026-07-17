# ComicReader for macOS

A lightweight native comic book reader for macOS. Open **CBZ** and **CB7** archives, flip through pages, and read comics without extracting them to disk.

Built with Swift, AppKit, and system archive tools — no external dependencies at runtime beyond what macOS provides.

## Features

- **CBZ support** — Comic Book ZIP archives (standard ZIP with images inside)
- **CB7 support** — Comic Book 7-Zip archives (bundled 7-Zip binary included in the app)
- **On-demand page loading** — pages are extracted only when needed, not unpacked entirely
- **Natural page sorting** — `page 2` comes before `page 10`
- **Scroll, keyboard, and button navigation**
- **Drag and drop** — drop a `.cbz` or `.cb7` file onto the reader window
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
cd /Users/tim/ComicReader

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

- **ComicReader** — About, Hide, Quit
- **File** — Open, Close Window
- **Help** — ComicReader Help (`⌘⇧?`)

## Project Layout

```
ComicReader/
  main.swift              App entry, menus, help window
  LaunchPathResolver.swift  Fixes split file paths with spaces
  ComicArchive.swift      Archive protocol and shared utilities
  CBZArchive.swift        CBZ (ZIP) reader
  CB7Archive.swift        CB7 (7-Zip) reader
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