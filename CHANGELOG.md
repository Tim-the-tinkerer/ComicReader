# ComicReader Changelog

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