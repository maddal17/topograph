#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/.build"
MODULES_DIR="$BUILD_DIR/modules"
BIN_DIR="$BUILD_DIR/bin"
DIST_APP="$ROOT_DIR/dist/PlantUMLStudio.app"
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"

SWIFTC="$(xcrun --find swiftc)"
SDK_PATH="${SDK_PATH:-$(xcrun --show-sdk-path)}"
if grep -q "StateMacro" "$SDK_PATH"/System/Library/Frameworks/SwiftUI*.framework/Modules/SwiftUI*.swiftmodule/*.swiftinterface 2>/dev/null; then
    TOOLCHAIN_DIR="$(dirname "$(dirname "$SWIFTC")")"
    if [ ! -e "$TOOLCHAIN_DIR/lib/swift/host/plugins/libSwiftUIMacros.dylib" ]; then
        for candidate_sdk in /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk /Library/Developer/CommandLineTools/SDKs/MacOSX15*.sdk /Library/Developer/CommandLineTools/SDKs/MacOSX14*.sdk; do
            if [ -d "$candidate_sdk" ] && ! grep -q "StateMacro" "$candidate_sdk"/System/Library/Frameworks/SwiftUI*.framework/Modules/SwiftUI*.swiftmodule/*.swiftinterface 2>/dev/null; then
                SDK_PATH="$candidate_sdk"
                echo "Note: Using compatible SDK $SDK_PATH (active CLT SDK requires Xcode SwiftUIMacros plugin)"
                break
            fi
        done
    fi
fi
ARCH="$(uname -m)"
COMMON_FLAGS=(-O -whole-module-optimization -swift-version 6 -target "${ARCH}-apple-macosx14.0" -sdk "$SDK_PATH")

mkdir -p "$MODULES_DIR" "$BIN_DIR" "$ROOT_DIR/dist"

echo "[1/6] Building PlantUMLStudioCore static library & module..."
"$SWIFTC" "${COMMON_FLAGS[@]}" \
    -emit-library -static \
    -emit-module \
    -module-name PlantUMLStudioCore \
    -emit-module-path "$MODULES_DIR/PlantUMLStudioCore.swiftmodule" \
    -o "$BUILD_DIR/libPlantUMLStudioCore.a" \
    "$ROOT_DIR"/Sources/PlantUMLStudioCore/*.swift

echo "[2/6] Building PlantUMLStudioApp..."
"$SWIFTC" "${COMMON_FLAGS[@]}" \
    -I "$MODULES_DIR" \
    "$BUILD_DIR/libPlantUMLStudioCore.a" \
    "$ROOT_DIR"/Sources/PlantUMLStudioApp/*.swift \
    -o "$BIN_DIR/PlantUMLStudioApp"

echo "[3/6] Building headless CLI (plantuml-studio)..."
"$SWIFTC" "${COMMON_FLAGS[@]}" \
    -parse-as-library \
    -I "$MODULES_DIR" \
    "$BUILD_DIR/libPlantUMLStudioCore.a" \
    "$ROOT_DIR"/Sources/PlantUMLStudioCLI/*.swift \
    -o "$BIN_DIR/plantuml-studio"

echo "[4/6] Generating AppIcon.icns..."
rm -rf "$ICONSET_DIR"
swift "$ROOT_DIR/Scripts/generate_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$BUILD_DIR/AppIcon.icns"

echo "[5/6] Packaging & ad-hoc signing dist/PlantUMLStudio.app..."
rm -rf "$DIST_APP"
mkdir -p "$DIST_APP/Contents/MacOS" "$DIST_APP/Contents/Resources"
cp "$ROOT_DIR/Resources/Info.plist" "$DIST_APP/Contents/Info.plist"
cp "$BIN_DIR/PlantUMLStudioApp" "$DIST_APP/Contents/MacOS/PlantUMLStudioApp"
cp "$BIN_DIR/plantuml-studio" "$DIST_APP/Contents/MacOS/plantuml-studio"
cp "$BUILD_DIR/AppIcon.icns" "$DIST_APP/Contents/Resources/AppIcon.icns"
chmod +x "$DIST_APP/Contents/MacOS/PlantUMLStudioApp" "$DIST_APP/Contents/MacOS/plantuml-studio"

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

echo "[6/6] Building & running automated verification suite..."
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
echo "  CLI Binary : $DIST_APP/Contents/MacOS/plantuml-studio"
