#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG="${CONFIGURATION:-release}"
ARCH="${BUILD_ARCH:-$(uname -m)}"
DIST_DIR="$ROOT/dist"
APP_BUNDLE="$DIST_DIR/Vibe Remote.app"

STAGING="$(mktemp -d "${TMPDIR:-/tmp}/vibe-remote-app.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT

STAGE_APP="$STAGING/Vibe Remote.app"
mkdir -p "$STAGE_APP/Contents/MacOS" "$STAGE_APP/Contents/Resources"

if [[ "$CONFIG" == "release" ]]; then
    echo "==> Building VibeRemoteCompanion (release / $ARCH, LLVM Full LTO + -Osize + internalize + no-reflection)..."
    LTO_DIR="$STAGING/lto"
    mkdir -p "$LTO_DIR"

    CORE_SRCS=()
    while IFS= read -r f; do CORE_SRCS+=("$f"); done < <(find "$ROOT/Sources/VibeRemoteCore" -name '*.swift' | sort)
    APP_SRCS=()
    while IFS= read -r f; do APP_SRCS+=("$f"); done < <(find "$ROOT/Sources/VibeRemoteCompanion" -name '*.swift' | sort)

    TARGET_TRIPLE="${ARCH}-apple-macosx14.0"

    swiftc -Osize -wmo -lto=llvm-full -parse-as-library \
        -target "$TARGET_TRIPLE" \
        -swift-version 5 \
        -Xfrontend -internalize-at-link \
        -Xfrontend -disable-reflection-metadata \
        -Xfrontend -disable-reflection-names \
        -Xllvm -enable-machine-outliner=always \
        -module-name VibeRemoteCore \
        -emit-module -emit-module-path "$LTO_DIR/VibeRemoteCore.swiftmodule" \
        -emit-bc -o "$LTO_DIR/VibeRemoteCore.bc" \
        "${CORE_SRCS[@]}"

    swiftc -Osize -wmo -lto=llvm-full -parse-as-library \
        -target "$TARGET_TRIPLE" \
        -swift-version 5 \
        -I "$LTO_DIR" \
        -Xfrontend -internalize-at-link \
        -Xfrontend -disable-reflection-metadata \
        -Xfrontend -disable-reflection-names \
        -Xllvm -enable-machine-outliner=always \
        -module-name VibeRemoteCompanion \
        -emit-bc -o "$LTO_DIR/VibeRemoteCompanion.bc" \
        "${APP_SRCS[@]}"

    swiftc -Osize -lto=llvm-full \
        -target "$TARGET_TRIPLE" \
        "$LTO_DIR/VibeRemoteCore.bc" "$LTO_DIR/VibeRemoteCompanion.bc" \
        -framework AppKit \
        -framework SwiftUI \
        -framework IOKit \
        -framework CoreAudio \
        -framework ApplicationServices \
        -framework ServiceManagement \
        -Xlinker -exported_symbol -Xlinker _main \
        -Xlinker -dead_strip \
        -Xlinker -dead_strip_dylibs \
        -Xlinker -S \
        -o "$STAGE_APP/Contents/MacOS/VibeRemoteCompanion"

    echo "==> Stripping symbol table for minimal binary size..."
    strip "$STAGE_APP/Contents/MacOS/VibeRemoteCompanion"
else
    echo "==> Building VibeRemoteCompanion (debug / $ARCH)..."
    swift build -c debug --arch "$ARCH" --product VibeRemoteCompanion
    BIN_DIR="$(swift build -c debug --arch "$ARCH" --show-bin-path)"
    cp "$BIN_DIR/VibeRemoteCompanion" "$STAGE_APP/Contents/MacOS/VibeRemoteCompanion"
fi

cp "$ROOT/Resources/Info.plist" "$STAGE_APP/Contents/Info.plist"

# Generate crisp, ultra-compact vector-rendered AppIcon.icns (~16 KB vs 125 KB)
ICONSET="$STAGING/AppIcon.iconset"
mkdir -p "$ICONSET"
swift - "$ICONSET" <<'SWIFT'
import AppKit
import ImageIO
import UniformTypeIdentifiers

let outDir = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (32, "icon_16x16@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
]

for (px, name) in sizes {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let rect = NSRect(x: 0, y: 0, width: s, height: s)

    // Squircle dark anodized icon tile
    let pad = s * 0.08
    let tile = rect.insetBy(dx: pad, dy: pad)
    let bgPath = NSBezierPath(roundedRect: tile, xRadius: s * 0.21, yRadius: s * 0.21)
    NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.16, alpha: 1).setFill()
    bgPath.fill()
    NSColor(calibratedWhite: 1.0, alpha: 0.14).setStroke()
    bgPath.lineWidth = max(1, s * 0.014)
    bgPath.stroke()

    // Minimalist silver Vibe Remote silhouette centered
    let rw = s * 0.30
    let rh = s * 0.64
    let rRect = NSRect(x: (s - rw) / 2, y: (s - rh) / 2, width: rw, height: rh)
    let body = NSBezierPath(roundedRect: rRect, xRadius: rw * 0.30, yRadius: rw * 0.30)
    NSColor(calibratedRed: 0.87, green: 0.89, blue: 0.92, alpha: 1).setFill()
    body.fill()

    // Opal green voice LED at top
    let ledR = rw * 0.095
    let ledRect = NSRect(x: s/2 - ledR, y: rRect.maxY - rh * 0.14 - ledR, width: ledR * 2, height: ledR * 2)
    NSColor(calibratedRed: 0.19, green: 0.82, blue: 0.35, alpha: 1).setFill()
    NSBezierPath(ovalIn: ledRect).fill()

    // 7-in-1 dark dial
    let dialR = rw * 0.33
    let dialRect = NSRect(x: s/2 - dialR, y: rRect.maxY - rh * 0.35 - dialR, width: dialR * 2, height: dialR * 2)
    NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.15, alpha: 1).setFill()
    NSBezierPath(ovalIn: dialRect).fill()

    // Centered wheel bar
    let ww = rw * 0.15
    let wh = rh * 0.17
    let wRect = NSRect(x: s/2 - ww/2, y: rRect.minY + rh * 0.34, width: ww, height: wh)
    NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.15, alpha: 1).setFill()
    NSBezierPath(roundedRect: wRect, xRadius: ww/2, yRadius: ww/2).fill()

    // Bottom pill hints
    let br = rw * 0.10
    for dx in [-rw * 0.24, rw * 0.24] {
        let dot = NSRect(x: s/2 + dx - br, y: rRect.minY + rh * 0.16 - br, width: br * 2, height: br * 2)
        NSColor(calibratedRed: 0.14, green: 0.15, blue: 0.18, alpha: 1).setFill()
        NSBezierPath(ovalIn: dot).fill()
    }

    NSGraphicsContext.restoreGraphicsState()
    if let cg = rep.cgImage,
       let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: "\(outDir)/\(name)") as CFURL, UTType.png.identifier as CFString, 1, nil) {
        CGImageDestinationAddImage(dest, cg, nil)
        CGImageDestinationFinalize(dest)
    }
}
SWIFT

if command -v iconutil >/dev/null 2>&1; then
    iconutil -c icns "$ICONSET" -o "$STAGE_APP/Contents/Resources/AppIcon.icns" || true
fi

echo "==> Ad-hoc signing bundle..."
codesign --force --deep --sign - "$STAGE_APP"

mkdir -p "$DIST_DIR"
rm -rf "$APP_BUNDLE"
mv "$STAGE_APP" "$APP_BUNDLE"

echo "==> Done: $APP_BUNDLE"
du -sh "$APP_BUNDLE"
ls -lh "$APP_BUNDLE/Contents/MacOS/VibeRemoteCompanion" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
