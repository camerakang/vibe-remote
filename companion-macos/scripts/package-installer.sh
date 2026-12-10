#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

ARCH="${BUILD_ARCH:-$(uname -m)}"
DIST_DIR="$ROOT/dist"
APP_BUNDLE="$DIST_DIR/Vibe Remote.app"

# Build fresh Release app if missing or --rebuild requested
if [[ ! -d "$APP_BUNDLE" || "${1:-}" == "--rebuild" ]]; then
    "$ROOT/scripts/build-app.sh"
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_BUNDLE/Contents/Info.plist")"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_BUNDLE/Contents/Info.plist")"
DMG_NAME="Vibe-Remote-${VERSION}-${ARCH}.dmg"
PKG_NAME="Vibe-Remote-${VERSION}-${ARCH}.pkg"
DMG_PATH="$DIST_DIR/$DMG_NAME"
PKG_PATH="$DIST_DIR/$PKG_NAME"

STAGING="$(mktemp -d "${TMPDIR:-/tmp}/vibe-remote-installer.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT

export COPYFILE_DISABLE=1

echo "==> Verifying app bundle signature..."
codesign --verify --deep --strict "$APP_BUNDLE"

# 1. Build drag-and-drop DMG (LZFSE compressed, macOS 14+ native)
echo "==> Creating DMG installer: $DMG_NAME..."
DMG_STAGE="$STAGING/dmg-root"
mkdir -p "$DMG_STAGE"
cp -RX "$APP_BUNDLE" "$DMG_STAGE/Vibe Remote.app"
ln -s /Applications "$DMG_STAGE/Applications"

rm -f "$DMG_PATH"
hdiutil create \
    -volname "Vibe Remote ${VERSION}" \
    -srcfolder "$DMG_STAGE" \
    -ov \
    -format ULFO \
    "$DMG_PATH" >/dev/null

echo "==> Verifying DMG integrity..."
hdiutil verify "$DMG_PATH" >/dev/null

# 2. Build double-click macOS .pkg installer (installs into /Applications/Vibe Remote.app)
echo "==> Creating PKG installer: $PKG_NAME..."
COMPONENT_PKG="$STAGING/VibeRemoteComponent.pkg"
PKG_ROOT="$STAGING/pkg-root"
mkdir -p "$PKG_ROOT/Applications"
cp -RX "$APP_BUNDLE" "$PKG_ROOT/Applications/Vibe Remote.app"

# Disable bundle relocation so macOS Installer always writes to /Applications/Vibe Remote.app
COMPONENT_PLIST="$STAGING/component.plist"
pkgbuild --analyze --root "$PKG_ROOT" "$COMPONENT_PLIST" >/dev/null
/usr/libexec/PlistBuddy -c 'Set :0:BundleIsRelocatable false' "$COMPONENT_PLIST"

pkgbuild \
    --root "$PKG_ROOT" \
    --component-plist "$COMPONENT_PLIST" \
    --identifier "$BUNDLE_ID" \
    --version "$VERSION" \
    --install-location "/" \
    "$COMPONENT_PKG" >/dev/null

DIST_XML="$STAGING/distribution.xml"
cat > "$DIST_XML" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>Vibe Remote ${VERSION}</title>
    <options customize="never" require-scripts="false" hostArchitectures="${ARCH}"/>
    <domains enable_anywhere="false" enable_currentUserHome="false" enable_localSystem="true"/>
    <volume-check>
        <allowed-os-versions>
            <os-version min="14.0"/>
        </allowed-os-versions>
    </volume-check>
    <choices-outline>
        <line choice="default">
            <line choice="vibe-remote"/>
        </line>
    </choices-outline>
    <choice id="default"/>
    <choice id="vibe-remote" visible="false">
        <pkg-ref id="${BUNDLE_ID}"/>
    </choice>
    <pkg-ref id="${BUNDLE_ID}" version="${VERSION}" onConclusion="none">VibeRemoteComponent.pkg</pkg-ref>
</installer-gui-script>
XML

rm -f "$PKG_PATH"
productbuild \
    --distribution "$DIST_XML" \
    --package-path "$STAGING" \
    "$PKG_PATH" >/dev/null

# 3. Generate SHA256 checksums
(
    cd "$DIST_DIR"
    shasum -a 256 "$DMG_NAME" "$PKG_NAME" > SHA256SUMS.txt
)

echo "==> Packaging complete!"
ls -lh "$DMG_PATH" "$PKG_PATH" "$DIST_DIR/SHA256SUMS.txt"
cat "$DIST_DIR/SHA256SUMS.txt"
