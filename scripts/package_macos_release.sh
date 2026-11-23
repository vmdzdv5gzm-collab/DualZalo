#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

RAW_VERSION="${1:-${APP_VERSION:-1.0.0}}"
APP_VERSION="${RAW_VERSION#v}"

RELEASE_DIR="$ROOT_DIR/build/release"
APP_BUNDLE="$ROOT_DIR/build/DualZalo.app"
DMG_NAME="DualZalo-${APP_VERSION}-macOS-Universal.dmg"
ZIP_NAME="DualZalo-${APP_VERSION}-macOS-Universal.zip"
DMG_PATH="$RELEASE_DIR/$DMG_NAME"
ZIP_PATH="$RELEASE_DIR/$ZIP_NAME"

"$ROOT_DIR/scripts/build_app.sh" --universal --version="$APP_VERSION"

mkdir -p "$RELEASE_DIR"
rm -f "$DMG_PATH" "$ZIP_PATH" "$RELEASE_DIR/SHA256SUMS-macOS.txt"

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

cp -R "$APP_BUNDLE" "$STAGE_DIR/DualZalo.app"
ln -s /Applications "$STAGE_DIR/Applications"

cat > "$STAGE_DIR/README-First-Launch.txt" <<'EOF'
DualZalo for macOS (Universal: Apple Silicon + Intel)

1. Drag DualZalo.app into Applications.
2. Since free releases are ad-hoc signed without a paid Apple Developer ID certificate,
   macOS Gatekeeper may block the first launch.
3. To open DualZalo cleanly:
   - Option A: Right-click (Control-click) DualZalo.app in Applications -> Open -> Open.
   - Option B: Or run in Terminal:
       xattr -cr /Applications/DualZalo.app
   - Option C: Open System Settings -> Privacy & Security -> click "Open Anyway".

Requirements:
- macOS 14.0 Sonoma or later
- Official Zalo Desktop app installed at /Applications/Zalo.app (optional if using Split View web mode)
EOF

echo "==> Creating DMG: $DMG_PATH"
hdiutil create \
  -volname "DualZalo" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

echo "==> Creating ZIP: $ZIP_PATH"
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

(
  cd "$RELEASE_DIR"
  shasum -a 256 "$DMG_NAME" "$ZIP_NAME" > SHA256SUMS-macOS.txt
)

echo "==> macOS Release artifacts ready in $RELEASE_DIR:"
ls -lh "$RELEASE_DIR"
cat "$RELEASE_DIR/SHA256SUMS-macOS.txt"
