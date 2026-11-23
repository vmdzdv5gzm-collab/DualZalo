#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

if [[ -z "${DEVELOPER_DIR:-}" && -d "/Applications/Xcode.app/Contents/Developer" ]]; then
  export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi

APP_NAME="DualZalo"
BUNDLE_ID="com.dualzalo.app"
APP_VERSION="${APP_VERSION:-1.0.0}"
CODESIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
BUILD_UNIVERSAL="${BUILD_UNIVERSAL:-0}"
EXPORT_ICON_PNG="${EXPORT_ICON_PNG:-}"

for arg in "$@"; do
  case "$arg" in
    --universal)
      BUILD_UNIVERSAL=1
      ;;
    --version=*)
      APP_VERSION="${arg#*=}"
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      exit 2
      ;;
  esac
done

BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

UNI_TMP=""
ENTITLEMENTS_PLIST=""
cleanup() {
  [[ -n "$UNI_TMP" ]] && rm -rf "$UNI_TMP"
  [[ -n "$ENTITLEMENTS_PLIST" ]] && rm -f "$ENTITLEMENTS_PLIST"
}
trap cleanup EXIT

echo "==> Assembling ${APP_BUNDLE} (v${APP_VERSION})..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

if [[ "$BUILD_UNIVERSAL" == "1" ]]; then
  UNI_TMP="$(mktemp -d)"

  echo "==> Building ${APP_NAME} (release, arm64)..."
  swift build -c release --triple arm64-apple-macosx
  ARM_BIN_DIR="$(swift build -c release --triple arm64-apple-macosx --show-bin-path)"
  if [[ ! -x "$ARM_BIN_DIR/$APP_NAME" ]]; then
    echo "Error: arm64 binary missing in $ARM_BIN_DIR" >&2
    exit 1
  fi
  cp "$ARM_BIN_DIR/$APP_NAME" "$UNI_TMP/${APP_NAME}-arm64"
  shopt -s nullglob
  for resource_bundle in "$ARM_BIN_DIR"/*.bundle; do
    cp -R "$resource_bundle" "$RESOURCES_DIR/"
  done
  shopt -u nullglob

  echo "==> Building ${APP_NAME} (release, x86_64)..."
  swift build -c release --triple x86_64-apple-macosx
  X64_BIN_DIR="$(swift build -c release --triple x86_64-apple-macosx --show-bin-path)"
  if [[ ! -x "$X64_BIN_DIR/$APP_NAME" ]]; then
    echo "Error: x86_64 binary missing in $X64_BIN_DIR" >&2
    exit 1
  fi
  cp "$X64_BIN_DIR/$APP_NAME" "$UNI_TMP/${APP_NAME}-x86_64"

  lipo -create "$UNI_TMP/${APP_NAME}-arm64" "$UNI_TMP/${APP_NAME}-x86_64" -output "$MACOS_DIR/$APP_NAME"
else
  echo "==> Building ${APP_NAME} (release)..."
  swift build -c release
  BIN_DIR="$(swift build -c release --show-bin-path)"
  BIN_PATH="$BIN_DIR/$APP_NAME"

  if [[ ! -x "$BIN_PATH" ]]; then
    echo "Error: Compiled binary not found at $BIN_PATH" >&2
    exit 1
  fi

  cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
  # Copy SwiftPM resource bundles (e.g. Pow_Pow.bundle) so Bundle.module resolves inside the .app.
  shopt -s nullglob
  for resource_bundle in "$BIN_DIR"/*.bundle; do
    cp -R "$resource_bundle" "$RESOURCES_DIR/"
  done
  shopt -u nullglob
fi

chmod +x "$MACOS_DIR/$APP_NAME"

printf 'APPL????' > "$CONTENTS_DIR/PkgInfo"

generate_app_icon() {
  local out_icns="$1"
  local tmp_dir
  tmp_dir="$(mktemp -d)"
  local base_png="$tmp_dir/base_1024.png"
  local iconset_dir="$tmp_dir/AppIcon.iconset"
  mkdir -p "$iconset_dir"

  /usr/bin/swift - "$base_png" <<'SWIFT'
import AppKit
import Foundation

guard CommandLine.arguments.count > 1 else { exit(1) }
let outPath = CommandLine.arguments[1]
let size = NSSize(width: 1024, height: 1024)

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: 1024,
    pixelsHigh: 1024,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else { exit(1) }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let fullRect = NSRect(origin: .zero, size: size)
let insetRect = fullRect.insetBy(dx: 72, dy: 72)
let squircle = NSBezierPath(roundedRect: insetRect, xRadius: 210, yRadius: 210)

let gradient = NSGradient(
    colors: [
        NSColor(srgbRed: 0.00, green: 0.41, blue: 1.00, alpha: 1.0),
        NSColor(srgbRed: 0.06, green: 0.72, blue: 0.51, alpha: 1.0)
    ]
)
gradient?.draw(in: squircle, angle: -45)

// Subtle inner highlight border
NSColor.white.withAlphaComponent(0.22).setStroke()
squircle.lineWidth = 10
squircle.stroke()

if let symbol = NSImage(systemSymbolName: "bubble.left.and.bubble.right.fill", accessibilityDescription: nil) {
    let config = NSImage.SymbolConfiguration(pointSize: 440, weight: .semibold)
    let configured = symbol.withSymbolConfiguration(config) ?? symbol
    let symbolSize = configured.size
    let targetWidth: CGFloat = 560
    let scale = targetWidth / max(symbolSize.width, 1)
    let drawSize = NSSize(width: symbolSize.width * scale, height: symbolSize.height * scale)
    let drawRect = NSRect(
        x: (size.width - drawSize.width) / 2,
        y: (size.height - drawSize.height) / 2,
        width: drawSize.width,
        height: drawSize.height
    )

    let tinted = NSImage(size: drawSize)
    tinted.lockFocus()
    configured.draw(in: NSRect(origin: .zero, size: drawSize))
    NSColor.white.set()
    NSRect(origin: .zero, size: drawSize).fill(using: .sourceAtop)
    tinted.unlockFocus()

    tinted.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 0.96)
}

NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else { exit(1) }
try pngData.write(to: URL(fileURLWithPath: outPath))
SWIFT

  if [[ -f "$base_png" ]]; then
    if [[ -n "$EXPORT_ICON_PNG" ]]; then
      mkdir -p "$(dirname "$EXPORT_ICON_PNG")"
      sips -z 512 512 "$base_png" --out "$EXPORT_ICON_PNG" >/dev/null
    fi
    sips -z 16 16     "$base_png" --out "$iconset_dir/icon_16x16.png" >/dev/null
    sips -z 32 32     "$base_png" --out "$iconset_dir/icon_16x16@2x.png" >/dev/null
    sips -z 32 32     "$base_png" --out "$iconset_dir/icon_32x32.png" >/dev/null
    sips -z 64 64     "$base_png" --out "$iconset_dir/icon_32x32@2x.png" >/dev/null
    sips -z 128 128   "$base_png" --out "$iconset_dir/icon_128x128.png" >/dev/null
    sips -z 256 256   "$base_png" --out "$iconset_dir/icon_128x128@2x.png" >/dev/null
    sips -z 256 256   "$base_png" --out "$iconset_dir/icon_256x256.png" >/dev/null
    sips -z 512 512   "$base_png" --out "$iconset_dir/icon_256x256@2x.png" >/dev/null
    sips -z 512 512   "$base_png" --out "$iconset_dir/icon_512x512.png" >/dev/null
    cp "$base_png"    "$iconset_dir/icon_512x512@2x.png"
    iconutil -c icns "$iconset_dir" -o "$out_icns"
  fi

  rm -rf "$tmp_dir"
}

ICON_DEST="$RESOURCES_DIR/AppIcon.icns"
if ! generate_app_icon "$ICON_DEST" || [[ ! -f "$ICON_DEST" ]]; then
  if [[ -f "/Applications/Zalo.app/Contents/Resources/icon.icns" ]]; then
    cp "/Applications/Zalo.app/Contents/Resources/icon.icns" "$ICON_DEST"
  fi
fi

cat > "$CONTENTS_DIR/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon.icns</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <false/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>DualZalo requires microphone access so Zalo voice and video calls work inside isolated instances.</string>
    <key>NSCameraUsageDescription</key>
    <string>DualZalo requires camera access so Zalo video calls work inside isolated instances.</string>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>DualZalo requires Bluetooth access for audio headsets during Zalo calls.</string>
</dict>
</plist>
EOF

ENTITLEMENTS_PLIST="$(mktemp -t dualzalo-entitlements)"
cat > "$ENTITLEMENTS_PLIST" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.cs.allow-jit</key>
    <true/>
    <key>com.apple.security.cs.allow-unsigned-executable-memory</key>
    <true/>
    <key>com.apple.security.device.audio-input</key>
    <true/>
    <key>com.apple.security.device.camera</key>
    <true/>
</dict>
</plist>
EOF

echo "==> Code signing ${APP_BUNDLE} (${CODESIGN_IDENTITY})..."
if [[ "$CODESIGN_IDENTITY" == "-" ]]; then
  codesign --force --deep --sign - --entitlements "$ENTITLEMENTS_PLIST" "$APP_BUNDLE"
else
  codesign --force --deep --options runtime --timestamp --sign "$CODESIGN_IDENTITY" --entitlements "$ENTITLEMENTS_PLIST" "$APP_BUNDLE"
fi

echo "==> Verifying bundle and signature..."
plutil -lint "$CONTENTS_DIR/Info.plist"
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
lipo -info "$MACOS_DIR/$APP_NAME"

echo "==> Successfully packaged: ${APP_BUNDLE}"
