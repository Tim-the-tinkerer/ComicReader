# ComicReader Changelog

## 1.1.0 — 2026-08-09

### Added
- **PDF comics** — open `.pdf` scans page-by-page (PDFKit render, password-protected PDFs supported)

### Fixed
- PDF pages rendered upside down (removed incorrect Y-flip in `PDFComicArchive`)
  - Open panel, drag-and-drop, and launch paths accept PDF
  - Registered as an **Alternate** PDF viewer (does not steal Preview’s default)
- **Nested folders / chapters** in CBZ & CB7
  - Pages sort by full path so chapter folders stay contiguous (`ch01/` then `ch02/`)
  - Root **cover** images (`cover.jpg`, `front`, `folder`, etc.) are ordered first
  - Natural sort applies to each path segment (not only the filename)

## 1.0.10 — 2026-08-09

### Added
- **Password-protected archives** for CBZ (ZIP) and CB7 (7-Zip)
  - Detects encrypted archives and prompts with a secure password field
  - Retries on incorrect password; Cancel leaves the previous comic open
  - Password is kept only in memory for the open session (not saved to disk)
  - Window title shows a lock mark when the comic was unlocked with a password

### Fixed
- Encrypted **CBZ** now prompts for a password (unzip’s `unable to get password` was misclassified as a generic extract error)
- Encrypted **CB7** first prompt no longer says “Incorrect Password” when none was entered yet
- 7z listings that show `Encrypted = +` request a password before extraction
- Extracted payloads are validated so textual unzip skip messages are not treated as page images
- Opening a new comic no longer resets zoom/cancels loads before the file successfully opens (password Cancel keeps the previous comic intact)
- Session restore no longer triggers intermediate page loads when applying fit/two-page settings
- Hide Controls collapses chrome in Auto Layout (no leftover empty strips)
- Empty password Unlock no longer infinite-loops on password-required
- Default-handler registration is thread-safe across concurrent type callbacks
- Reading-position store evicts oldest bookmarks first
- Two-page compose uses a 2× pixel buffer for sharper Retina spreads
- **Password dialog** rewritten: sheet with focused secure field; never nested inside the Open panel sheet (that made the field unusable)
- Archive open/password prompt runs async so the UI stays responsive

## 1.0.9 — 2026-08-09

### Added
- **First-run prompt** — asks once: “Make ComicReader default for CBZ/CB7?” (skipped if already default)
- **Preferences** (`⌘,`) — default-handler status for `.cbz`/`.cb7`, Make Default, update feed URL, check-on-launch
- **About** panel lists current default apps for comic types
- **Check for Updates…** — defaults to **GitHub Releases** for [Tim-the-tinkerer/ComicReader](https://github.com/Tim-the-tinkerer/ComicReader); optional JSON appcast override in Preferences
- `appcast.json` / `appcast.example.json` for optional custom feeds

## 1.0.8 — 2026-08-09

### Added
- **Page jump**
  - Page **slider** under the reader (with `current/total` label)
  - **Go → Go to Page…** (`⌘G`)
  - **Thumbnail strip** along the bottom (toggle via **View → Thumbnail Strip**)
- **Remember position** per file (path + archive modification time): page, zoom, fit mode, two-page settings, window frame; restores on reopen
- **Fullscreen / distraction-free**
  - **View → Enter Full Screen** (`⌃⌘F`)
  - **View → Hide/Show Controls** (`⌘.`)
  - **View → Auto-Hide Controls in Full Screen** (default on) — chrome reappears on mouse move, hides after idle
  - Esc shows controls if hidden, or exits fullscreen

## 1.0.7 — 2026-08-09

### Added
- **Two-page / spread mode** — show left + right pages side by side
  - **View → Two-Page Spread** (`⌘T`), remembered between launches
  - **View → Cover is Single Page** (default on) — first page alone, then pairs 2–3, 4–5, …
  - When cover option is off, pairs are 1–2, 3–4, …
  - Next/Previous, arrows, Space, and scroll page-turn advance by full spreads
  - Status bar shows e.g. `Pages 2–3 of 24` or `Page 1 of 24 (cover)`
  - Spreads work with fit modes, zoom, and pan (composed as one image)

## 1.0.6 — 2026-08-09

### Added
- **Zoom & pan** on top of fit modes (25%–800%):
  - Pinch on trackpad to zoom
  - **⌘-scroll** to zoom toward the cursor
  - **View → Zoom In / Zoom Out / Reset Zoom** (`⌘+`, `⌘-`, `⌘*`)
  - **Double-click** toggles **fit** (current fit mode) ↔ **fill** (cover the window; or 2× if already filling)
- Zoom anchors on the pinch/click/cursor point so dense panels stay under the pointer
- Status bar shows zoom percent when not at 100% (e.g. `Fit Page 150%`)
- While zoomed, scroll/trackpad pans the page instead of turning pages (arrows/space still change pages)
- Zoom level is kept when turning pages; reset when changing fit mode or opening a new comic

## 1.0.5 — 2026-08-09

### Added
- **Fit modes** for page display:
  - **Fit Page** — entire page visible (default; scroll wheel turns pages)
  - **Fit Width** — scale to window width; scroll vertically when taller
  - **Fit Height** — scale to window height; scroll horizontally when wider
  - **Actual Size** — 100% scale; pan when larger than the window
- **View** menu with shortcuts: `⌘0` Fit Page, `⌘1` Fit Width, `⌘2` Fit Height, `⌘3` Actual Size
- Toolbar popup to change fit mode
- Fit mode preference remembered between launches
- Status bar shows the current fit mode

### Changed
- Page area uses a scroll view so Fit Width / Height / Actual Size can pan oversized pages

## 1.0.4 — 2026-08-09

### Added
- ComicReader **app icon** is declared as the document icon for `.cbz` and `.cb7` (Finder file icons)
- Exported UTIs `com.comicreader.cbz` and `com.comicreader.cb7` with `UTTypeIconFile` / `CFBundleTypeIconFile` → `AppIcon`
- Launch Services re-registration on launch and when setting as default so icons and handlers stay in sync

### Changed
- Document types use `LSHandlerRank` **Owner** so this app is the primary handler for its exported comic types
- App icon redesigned: removed the old dark bezel/frame; full-bleed modern macOS rounded-corner (squircle) look with transparent corners

## 1.0.3 — 2026-08-09

### Added
- **File → Make Default for Comic Files** — set ComicReader as the default app for `.cbz` and `.cb7` (double-click in Finder)
- Menu checkmark when ComicReader is already the default handler for both types
- Status dialog shows current handlers and fallback instructions (Finder Get Info) if registration fails

## 1.0.2 — 2026-07-09 (continued)

### Added
- `create_installer.sh` — builds a DMG installer in `dist/` for distribution

## 1.0.2 — 2026-07-09

### Fixed
- Archive pipe reading rewritten to avoid data races and potential deadlocks on process launch failure
- CB7 binary detection now requires a real Mach-O executable (skips Homebrew shell wrappers)
- ZIP/7z paths normalized (`\` → `/`) and macOS metadata entries (`__MACOSX`, `._` files) filtered out
- Missing or unreadable comic files reported clearly before archive parsing
- Opening a new comic cancels in-flight page loads and resets scroll state
- Scroll wheel navigation debounced to avoid skipping multiple pages per gesture
- Image decoding moved off the main thread during page extraction
- Removed incorrect legacy key codes that could trigger page navigation unexpectedly
- Force-unwrapped window and UTType references replaced with safe handling
- Open panel falls back to file-type filter if UTType registration is unavailable

## 1.0.1 — 2026-07-09

### Fixed
- Help menu shortcut (`⌘⇧?`) now works correctly; reader window no longer intercepts Command-key shortcuts before the menu bar

### Changed
- Documentation updated to show Help shortcut as `⌘⇧?` (Command+Shift+?)

## 1.0.0 — 2026-07-09

### Added
- Native macOS comic reader for **CBZ** (ZIP) and **CB7** (7-Zip) archives
- Page viewer with fit-to-window scaling and centered rendering
- Natural sort for page filenames (`01`, `02`, … `10`)
- Keyboard navigation: arrow keys, Space, Esc
- Scroll wheel / trackpad navigation between pages
- Drag and drop to open comics
- Command-line and `open --args` launch support
- Filenames with spaces handled correctly (split argument rejoining)
- Menu bar with About, File, and Help menus
- Standard About panel and app icon
- In-app help window (`Help.html`)
- Bundled 7-Zip binary and codec for CB7 support

### Supported page formats
- JPEG, PNG, GIF, WebP, BMP, AVIF, JPEG XL, TIFF

### Fixed
- Pipe deadlock when extracting large pages from archives (images over ~64 KB)
- CB7 bundled binary missing `7z.so` codec plugin
- Homebrew `7z` shell wrapper copied instead of real Mach-O binary
- `NSImageView` layout bug causing pages to appear at the bottom of the window with empty space above
- Stale page display when navigating quickly through a comic
- Command+Q not working (no application menu)
- Error alerts failing silently in async page loader