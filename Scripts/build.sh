#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/.build"
MODULES_DIR="$BUILD_DIR/modules"
BIN_DIR="$BUILD_DIR/bin"
DIST_APP="$ROOT_DIR/dist/PlantUMLStudio.app"
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"

SWIFTC="$(xcrun --find swiftc)"
SDK_PATH="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"
COMMON_FLAGS=(-O -whole-module-optimization -swift-version 6 -target "${ARCH}-apple-macosx14.0" -sdk "$SDK_PATH")

mkdir -p "$MODULES_DIR" "$BIN_DIR" "$ROOT_DIR/dist"

echo "[1/5] Building PlantUMLStudioCore static library & module..."
"$SWIFTC" "${COMMON_FLAGS[@]}" \
    -emit-library -static \
    -emit-module \
    -module-name PlantUMLStudioCore \
    -emit-module-path "$MODULES_DIR/PlantUMLStudioCore.swiftmodule" \
    -o "$BUILD_DIR/libPlantUMLStudioCore.a" \
    "$ROOT_DIR"/Sources/PlantUMLStudioCore/*.swift

echo "[2/5] Building PlantUMLStudioApp..."
"$SWIFTC" "${COMMON_FLAGS[@]}" \
    -I "$MODULES_DIR" \
    "$BUILD_DIR/libPlantUMLStudioCore.a" \
    "$ROOT_DIR"/Sources/PlantUMLStudioApp/*.swift \
    -o "$BIN_DIR/PlantUMLStudioApp"

echo "[3/5] Generating AppIcon.icns..."
rm -rf "$ICONSET_DIR"
swift "$ROOT_DIR/Scripts/generate_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$BUILD_DIR/AppIcon.icns"

echo "[4/5] Packaging & ad-hoc signing dist/PlantUMLStudio.app..."
rm -rf "$DIST_APP"
mkdir -p "$DIST_APP/Contents/MacOS" "$DIST_APP/Contents/Resources"
cp "$ROOT_DIR/Resources/Info.plist" "$DIST_APP/Contents/Info.plist"
cp "$BIN_DIR/PlantUMLStudioApp" "$DIST_APP/Contents/MacOS/PlantUMLStudioApp"
cp "$BUILD_DIR/AppIcon.icns" "$DIST_APP/Contents/Resources/AppIcon.icns"
chmod +x "$DIST_APP/Contents/MacOS/PlantUMLStudioApp"

PLANTUML_JAR=""
for candidate in \
    "/opt/homebrew/opt/plantuml/libexec/plantuml.jar" \
    "/usr/local/opt/plantuml/libexec/plantuml.jar" \
    "$HOME/.antigravity/extensions/jebbs.plantuml-2.18.1-universal/plantuml.jar"; do
    if [ -f "$candidate" ]; then
        PLANTUML_JAR="$candidate"
        break
    fi
done

if [ -n "$PLANTUML_JAR" ]; then
    cp "$PLANTUML_JAR" "$DIST_APP/Contents/Resources/plantuml.jar"
    echo "  Bundled plantuml.jar from: $PLANTUML_JAR"
else
    echo "  WARNING: plantuml.jar not found at known paths; app will probe runtime paths."
fi

codesign --force --deep --sign - "$DIST_APP"
codesign --verify --deep --strict "$DIST_APP"

echo "[5/5] Building & running automated verification suite..."
"$SWIFTC" "${COMMON_FLAGS[@]}" \
    -parse-as-library \
    -I "$MODULES_DIR" \
    "$BUILD_DIR/libPlantUMLStudioCore.a" \
    "$ROOT_DIR"/Tests/PlantUMLStudioCoreTests/*.swift \
    -o "$BIN_DIR/plantuml-studio-tests"

"$BIN_DIR/plantuml-studio-tests"

echo ""
echo "Build complete:"
echo "  App Bundle : $DIST_APP"
