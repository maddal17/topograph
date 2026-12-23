#!/usr/bin/env bash
set -euo pipefail

MACOS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$MACOS_DIR/dist"
DIST_APP="$DIST_DIR/Topograph.app"
PLIST="$MACOS_DIR/Resources/Info.plist"

bash "$MACOS_DIR/Scripts/build.sh"

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")"
ARCH="$(uname -m)"
ZIP_NAME="Topograph-${VERSION}-macos-${ARCH}.zip"
ZIP_PATH="$DIST_DIR/$ZIP_NAME"
SHA_PATH="$ZIP_PATH.sha256"

rm -f "$ZIP_PATH" "$SHA_PATH"
(
  cd "$DIST_DIR"
  ditto -c -k --sequesterRsrc --keepParent "Topograph.app" "$ZIP_NAME"
  shasum -a 256 "$ZIP_NAME" > "$ZIP_NAME.sha256"
)

SHA256="$(awk '{print $1}' "$SHA_PATH")"
echo ""
echo "Release package created:"
echo "  Archive : $ZIP_PATH"
echo "  SHA-256 : $SHA256"
echo "  Checksum: $SHA_PATH"
