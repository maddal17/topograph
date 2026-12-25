#!/usr/bin/env bash
set -euo pipefail

MACOS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "$MACOS_DIR/.." && pwd)"
BUILD_DIR="$MACOS_DIR/.build"
MODULES_DIR="$BUILD_DIR/modules"
BIN_DIR="$BUILD_DIR/bin"
DIST_APP="$MACOS_DIR/dist/Topograph.app"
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

mkdir -p "$MODULES_DIR" "$BIN_DIR" "$MACOS_DIR/dist"

echo "[1/6] Building TopographCore static library & module..."
"$SWIFTC" "${COMMON_FLAGS[@]}" \
    -emit-library -static \
    -emit-module \
    -module-name TopographCore \
    -emit-module-path "$MODULES_DIR/TopographCore.swiftmodule" \
    -o "$BUILD_DIR/libTopographCore.a" \
    "$MACOS_DIR"/Sources/TopographCore/*.swift

echo "[2/6] Building TopographApp..."
"$SWIFTC" "${COMMON_FLAGS[@]}" \
    -I "$MODULES_DIR" \
    "$BUILD_DIR/libTopographCore.a" \
    -lsqlite3 \
    "$MACOS_DIR"/Sources/TopographApp/*.swift \
    -o "$BIN_DIR/TopographApp"

echo "[3/6] Building headless CLI (topograph)..."
"$SWIFTC" "${COMMON_FLAGS[@]}" \
    -parse-as-library \
    -I "$MODULES_DIR" \
    "$BUILD_DIR/libTopographCore.a" \
    -lsqlite3 \
    "$MACOS_DIR"/Sources/TopographCLI/*.swift \
    -o "$BIN_DIR/topograph"

echo "[4/6] Generating AppIcon.icns..."
rm -rf "$ICONSET_DIR"
swift "$MACOS_DIR/Scripts/generate_icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$BUILD_DIR/AppIcon.icns"

echo "[5/6] Packaging & ad-hoc signing dist/Topograph.app..."
rm -rf "$DIST_APP"
mkdir -p "$DIST_APP/Contents/MacOS" "$DIST_APP/Contents/Resources"
cp "$MACOS_DIR/Resources/Info.plist" "$DIST_APP/Contents/Info.plist"
cp "$BIN_DIR/TopographApp" "$DIST_APP/Contents/MacOS/TopographApp"
cp "$BIN_DIR/topograph" "$DIST_APP/Contents/MacOS/topograph"
cp "$BUILD_DIR/AppIcon.icns" "$DIST_APP/Contents/Resources/AppIcon.icns"
chmod +x "$DIST_APP/Contents/MacOS/TopographApp" "$DIST_APP/Contents/MacOS/topograph"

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

if [ -d "$REPO_ROOT/shared/bpmn" ]; then
    rm -rf "$DIST_APP/Contents/Resources/bpmn"
    cp -R "$REPO_ROOT/shared/bpmn" "$DIST_APP/Contents/Resources/bpmn"
    echo "  Bundled shared BPMN 2.0 modeler resources."
fi

if [ -d "$REPO_ROOT/shared/plantuml" ]; then
    rm -rf "$DIST_APP/Contents/Resources/plantuml"
    cp -R "$REPO_ROOT/shared/plantuml" "$DIST_APP/Contents/Resources/plantuml"
    echo "  Bundled shared PlantUML viewport resources."
fi

if [ -d "$REPO_ROOT/shared/compare" ]; then
    rm -rf "$DIST_APP/Contents/Resources/compare"
    cp -R "$REPO_ROOT/shared/compare" "$DIST_APP/Contents/Resources/compare"
    echo "  Bundled shared Compare overlay resources."
fi

if [ -d "$REPO_ROOT/shared/swagger" ]; then
    rm -rf "$DIST_APP/Contents/Resources/swagger"
    cp -R "$REPO_ROOT/shared/swagger" "$DIST_APP/Contents/Resources/swagger"
    echo "  Bundled shared Swagger / OpenAPI viewer resources."
fi

if [ -d "$REPO_ROOT/shared/markdown" ]; then
    rm -rf "$DIST_APP/Contents/Resources/markdown"
    cp -R "$REPO_ROOT/shared/markdown" "$DIST_APP/Contents/Resources/markdown"
    echo "  Bundled shared Markdown preview resources."
fi

if [ -d "$REPO_ROOT/shared/mermaid" ]; then
    rm -rf "$DIST_APP/Contents/Resources/mermaid"
    cp -R "$REPO_ROOT/shared/mermaid" "$DIST_APP/Contents/Resources/mermaid"
    echo "  Bundled shared offline Mermaid renderer resources."
fi

if [ -d "$REPO_ROOT/shared/likec4" ]; then
    rm -rf "$DIST_APP/Contents/Resources/likec4"
    cp -R "$REPO_ROOT/shared/likec4" "$DIST_APP/Contents/Resources/likec4"
    echo "  Bundled shared offline LikeC4 engine & SVG renderer resources."
fi

if [ -d "$REPO_ROOT/shared/impact" ]; then
    rm -rf "$DIST_APP/Contents/Resources/impact"
    cp -R "$REPO_ROOT/shared/impact" "$DIST_APP/Contents/Resources/impact"
    echo "  Bundled shared Workspace Impact Map resources."
fi

if [ -d "$REPO_ROOT/shared/drawio" ]; then
    rm -rf "$DIST_APP/Contents/Resources/drawio"
    cp -R "$REPO_ROOT/shared/drawio" "$DIST_APP/Contents/Resources/drawio"
    echo "  Bundled shared draw.io whiteboard resources."
fi

if [ -d "$REPO_ROOT/shared/sqlddl" ]; then
    rm -rf "$DIST_APP/Contents/Resources/sqlddl"
    cp -R "$REPO_ROOT/shared/sqlddl" "$DIST_APP/Contents/Resources/sqlddl"
    echo "  Bundled shared SQL DDL / DBML schema designer resources."
fi

if [ -d "$REPO_ROOT/shared/json" ]; then
    rm -rf "$DIST_APP/Contents/Resources/json"
    cp -R "$REPO_ROOT/shared/json" "$DIST_APP/Contents/Resources/json"
    echo "  Bundled shared JSON & structured data inspector resources."
fi

if [ -d "$REPO_ROOT/shared/manual" ]; then
    rm -rf "$DIST_APP/Contents/Resources/manual"
    cp -R "$REPO_ROOT/shared/manual" "$DIST_APP/Contents/Resources/manual"
    echo "  Bundled shared Topograph Manual documentation."
fi

codesign --force --deep --sign - "$DIST_APP"
codesign --verify --deep --strict "$DIST_APP"

echo "[6/6] Building & running automated verification suite..."
"$SWIFTC" "${COMMON_FLAGS[@]}" \
    -parse-as-library \
    -I "$MODULES_DIR" \
    "$BUILD_DIR/libTopographCore.a" \
    -lsqlite3 \
    "$MACOS_DIR"/Tests/TopographCoreTests/*.swift \
    -o "$BIN_DIR/topograph-tests"

"$BIN_DIR/topograph-tests"

echo ""
echo "Build complete:"
echo "  App Bundle : $DIST_APP"
echo "  CLI Binary : $DIST_APP/Contents/MacOS/topograph"
