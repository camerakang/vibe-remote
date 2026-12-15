#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG="${CONFIGURATION:-release}"
ARCH="${BUILD_ARCH:-$(uname -m)}"
DIST_DIR="$ROOT/dist"
APP_BUNDLE="$DIST_DIR/Vibe Remote.app"

build_single_arch() {
    local target_arch="$1"
    if [[ "$CONFIG" == "release" ]]; then
        swift build -c release \
            --arch "$target_arch" \
            --product VibeRemoteCompanion \
            -Xswiftc -Osize \
            -Xlinker -dead_strip >&2
        echo "$(swift build -c release --arch "$target_arch" --show-bin-path)/VibeRemoteCompanion"
    else
        swift build -c debug \
            --arch "$target_arch" \
            --product VibeRemoteCompanion >&2
        echo "$(swift build -c debug --arch "$target_arch" --show-bin-path)/VibeRemoteCompanion"
    fi
}

STAGING="$(mktemp -d "${TMPDIR:-/tmp}/vibe-remote-app.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT

echo "==> Building VibeRemoteCompanion ($CONFIG / $ARCH, -Osize + dead_strip)..."
if [[ "$ARCH" == "universal" ]]; then
    ARM64_BIN="$(build_single_arch arm64)"
    X86_BIN="$(build_single_arch x86_64)"
    BIN_PATH="$STAGING/VibeRemoteCompanion-universal"
    lipo -create "$ARM64_BIN" "$X86_BIN" -output "$BIN_PATH"
else
    BIN_PATH="$(build_single_arch "$ARCH")"
fi

if [[ ! -x "$BIN_PATH" ]]; then
    echo "ERROR: Built binary not found at $BIN_PATH" >&2
    exit 1
fi

if command -v lipo >/dev/null 2>&1; then
    lipo -info "$BIN_PATH" || true
fi

STAGE_APP="$STAGING/Vibe Remote.app"
mkdir -p "$STAGE_APP/Contents/MacOS" "$STAGE_APP/Contents/Resources" "$STAGE_APP/Contents/Frameworks"

cp "$BIN_PATH" "$STAGE_APP/Contents/MacOS/VibeRemoteCompanion"
cp "$ROOT/Resources/Info.plist" "$STAGE_APP/Contents/Info.plist"

# Embed dynamic CTranscribe.framework (universal arm64 Metal + x86_64 CPU)
CTRANSCRIBE_FW="$(find "$ROOT/.build" -type d -path "*/macos-arm64_x86_64/CTranscribe.framework" -print -quit 2>/dev/null || true)"
if [[ -z "$CTRANSCRIBE_FW" ]]; then
    CTRANSCRIBE_FW="$(find "$ROOT/.build" -type d -name "CTranscribe.framework" -print -quit 2>/dev/null || true)"
fi
if [[ -z "$CTRANSCRIBE_FW" ]]; then
    echo "ERROR: CTranscribe.framework not found under $ROOT/.build" >&2
    exit 1
fi
echo "==> Embedding CTranscribe.framework from $CTRANSCRIBE_FW..."
cp -R "$CTRANSCRIBE_FW" "$STAGE_APP/Contents/Frameworks/CTranscribe.framework"

# Ensure executable searches Contents/Frameworks for @rpath/CTranscribe.framework
if ! otool -l "$STAGE_APP/Contents/MacOS/VibeRemoteCompanion" | grep -q "@executable_path/../Frameworks"; then
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$STAGE_APP/Contents/MacOS/VibeRemoteCompanion"
fi

if [[ "$CONFIG" == "release" ]]; then
    echo "==> Stripping non-essential symbols for minimal footprint..."
    strip -x "$STAGE_APP/Contents/MacOS/VibeRemoteCompanion" || true
fi

# Generate compact vector-rendered AppIcon.icns
ICONSET="$STAGING/AppIcon.iconset"
mkdir -p "$ICONSET"
swift - "$ICONSET" <<'SWIFT'
import AppKit

let outDir = CommandLine.arguments[1]
let sizes: [(Int, String)] = [
    (32, "icon_16x16@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (512, "icon_256x256@2x.png"),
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
    let grad = NSGradient(starting: NSColor(calibratedRed: 0.17, green: 0.18, blue: 0.21, alpha: 1),
                          ending: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.11, alpha: 1))!
    grad.draw(in: bgPath, angle: -90)
    NSColor(calibratedWhite: 1.0, alpha: 0.14).setStroke()
    bgPath.lineWidth = max(1, s * 0.014)
    bgPath.stroke()

    // Minimalist silver Vibe Remote silhouette centered
    let rw = s * 0.30
    let rh = s * 0.64
    let rRect = NSRect(x: (s - rw) / 2, y: (s - rh) / 2, width: rw, height: rh)
    let body = NSBezierPath(roundedRect: rRect, xRadius: rw * 0.30, yRadius: rw * 0.30)
    let alu = NSGradient(starting: NSColor(calibratedRed: 0.93, green: 0.94, blue: 0.96, alpha: 1),
                         ending: NSColor(calibratedRed: 0.77, green: 0.80, blue: 0.84, alpha: 1))!
    alu.draw(in: body, angle: 0)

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
    if let png = rep.representation(using: .png, properties: [:]) {
        try? png.write(to: URL(fileURLWithPath: "\(outDir)/\(name)"))
    }
}
SWIFT

if command -v iconutil >/dev/null 2>&1; then
    iconutil -c icns "$ICONSET" -o "$STAGE_APP/Contents/Resources/AppIcon.icns" || true
fi

echo "==> Ad-hoc signing embedded framework and bundle..."
codesign --force --sign - "$STAGE_APP/Contents/Frameworks/CTranscribe.framework"
codesign --force --deep --sign - "$STAGE_APP"
codesign --verify --deep --strict "$STAGE_APP"
otool -L "$STAGE_APP/Contents/MacOS/VibeRemoteCompanion" | head -n 12

mkdir -p "$DIST_DIR"
rm -rf "$APP_BUNDLE"
mv "$STAGE_APP" "$APP_BUNDLE"

echo "==> Done: $APP_BUNDLE"
du -sh "$APP_BUNDLE"
ls -lh "$APP_BUNDLE/Contents/MacOS/VibeRemoteCompanion"
