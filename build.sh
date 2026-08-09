#!/bin/bash
set -e

APP_NAME="ComicReader"
BUNDLE_ID="com.comicreader.app"
BUILD_DIR=".build"
APP_DIR="$APP_NAME.app"

echo "Building ComicReader for macOS..."

if [ -f build_icon.sh ]; then
  chmod +x build_icon.sh
  ./build_icon.sh
fi

rm -rf "$APP_DIR" "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

ARCH="$(uname -m)"
case "$ARCH" in
  arm64)  TARGET="arm64-apple-macos11.0" ;;
  x86_64) TARGET="x86_64-apple-macos11.0" ;;
  *)
    echo "Error: unsupported architecture: $ARCH"
    exit 1
    ;;
esac

if ! command -v swiftc >/dev/null 2>&1; then
  echo "Error: swiftc not found. Install Xcode Command Line Tools:"
  echo "  xcode-select --install"
  exit 1
fi

echo "Target: $TARGET"

swiftc \
  -O \
  -target "$TARGET" \
  -o "$BUILD_DIR/$APP_NAME" \
  main.swift \
  LaunchPathResolver.swift \
  DefaultHandler.swift \
  ComicArchive.swift \
  CBZArchive.swift \
  CB7Archive.swift \
  PDFComicArchive.swift \
  ReadingPositionStore.swift \
  ThumbnailStripView.swift \
  UpdateChecker.swift \
  PreferencesWindow.swift \
  ComicViewer.swift \
  -framework AppKit \
  -framework Foundation \
  -framework CoreServices \
  -framework UniformTypeIdentifiers \
  -framework PDFKit \
  -framework WebKit

mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

cp "$BUILD_DIR/$APP_NAME" "$APP_DIR/Contents/MacOS/$APP_NAME"
chmod +x "$APP_DIR/Contents/MacOS/$APP_NAME"
cp Info.plist "$APP_DIR/Contents/Info.plist"

if [ -f AppIcon.icns ]; then
  cp AppIcon.icns "$APP_DIR/Contents/Resources/AppIcon.icns"
fi

if [ -f Help.html ]; then
  cp Help.html "$APP_DIR/Contents/Resources/Help.html"
fi

# Bundle the real 7-Zip Mach-O binary (not the Homebrew shell wrapper).
SEVEN_ZIP_SOURCE=""
for candidate in \
  "/opt/homebrew/Cellar/p7zip/"*/lib/p7zip/7z \
  "/usr/local/Cellar/p7zip/"*/lib/p7zip/7z \
  "/opt/homebrew/bin/7zz" \
  "/usr/local/bin/7zz"
do
  if [ -f "$candidate" ] && [ -x "$candidate" ] && file "$candidate" | grep -q "Mach-O"; then
    SEVEN_ZIP_SOURCE="$candidate"
    break
  fi
done

if [ -n "$SEVEN_ZIP_SOURCE" ]; then
  P7ZIP_DIR="$(dirname "$SEVEN_ZIP_SOURCE")"
  mkdir -p "$APP_DIR/Contents/Resources/p7zip"
  cp "$P7ZIP_DIR/7z" "$APP_DIR/Contents/Resources/p7zip/7z"
  cp "$P7ZIP_DIR/7z.so" "$APP_DIR/Contents/Resources/p7zip/7z.so"
  chmod +x "$APP_DIR/Contents/Resources/p7zip/7z"
  echo "Bundled 7-Zip from $P7ZIP_DIR"
else
  echo "Warning: 7-Zip not found. .cb7 files require: brew install p7zip"
fi

codesign --force --deep -s - "$APP_DIR" 2>/dev/null || true

echo ""
echo "Build complete!"
echo "   App: $(pwd)/$APP_DIR"
echo ""
echo "Run with: open $APP_DIR"
echo ""