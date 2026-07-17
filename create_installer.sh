#!/bin/bash
set -e

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

APP_NAME="ComicReader"
APP_DIR="${APP_NAME}.app"
STAGING_DIR="installer-staging"

if [ ! -d "$APP_DIR" ]; then
  echo "App bundle not found. Building first..."
  ./build.sh
fi

if [ ! -d "$APP_DIR" ]; then
  echo "Error: $APP_DIR not found after build."
  exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP_DIR/Contents/Info.plist" 2>/dev/null || echo "unknown")"
ARCH="$(uname -m)"
DMG_NAME="${APP_NAME}-${VERSION}-${ARCH}.dmg"
VOLUME_NAME="${APP_NAME} ${VERSION}"

echo "Creating installer for ${APP_NAME} ${VERSION} (${ARCH})..."

rm -rf "$STAGING_DIR" "$DMG_NAME" "dist"
mkdir -p "dist/$STAGING_DIR"

cp -R "$APP_DIR" "dist/$STAGING_DIR/"
ln -s /Applications "dist/$STAGING_DIR/Applications"

cat > "dist/$STAGING_DIR/Install ComicReader.txt" <<EOF
ComicReader ${VERSION}
Copyright © 2026 Tim Bestler

Install:
1. Drag ComicReader.app to the Applications folder.
2. Open ComicReader from Applications or Launchpad.
3. Optional: double-click .cbz or .cb7 files to open comics.

ComicReader supports CBZ and CB7 comic archives.
EOF

hdiutil create \
  -volname "$VOLUME_NAME" \
  -srcfolder "dist/$STAGING_DIR" \
  -ov \
  -format UDZO \
  "dist/$DMG_NAME"

rm -rf "dist/$STAGING_DIR"
ln -sf "$DMG_NAME" "dist/${APP_NAME}-latest.dmg"

echo ""
echo "Installer created:"
echo "   $(pwd)/dist/$DMG_NAME"
echo ""
echo "Distribute the DMG file. Users open it and drag ComicReader to Applications."
echo ""