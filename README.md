# Topograph

Native **macOS** and **Windows** systems & process drafting studio for **PlantUML**, **BPMN 2.0**, **Whiteboard (draw.io)**, **SQL DDL / DBML**, **Markdown**, and **Swagger / OpenAPI**, featuring real-time vector preview, interactive BPMN token simulation, dbdiagram-style SQL ER visualization with visual schema authoring & Quick-Entry shorthand composer, offline Markdown and Swagger UI WebViews, a Blueprint CAD theme, bidirectional visual parameter editing, an IDE workspace explorer with Quick Open, high-resolution JPEG/PNG/SVG export, and a headless CLI (`topograph`).

## Repository Layout

- `macos/` — Native macOS app (`Swift` + `AppKit` + `SwiftUI` + `WKWebView`), `TopographCore`, `topograph` CLI, and `TopographCoreTests`.
- `windows/` — Native Windows app (`.NET 10 WPF` + `WebView2` + `AvalonEdit` + `SixLabors.ImageSharp`), portable `Topograph.Core`, `topograph.exe` CLI, `Topograph.Core.Tests` (xUnit), packaging script (`scripts/build.ps1`), and Inno Setup installer (`scripts/installer.iss`).
- `shared/` — Cross-platform webview assets shared by macOS and Windows:
  - `shared/bpmn/` — Offline `bpmn-js` modeler + `bpmn-js-token-simulation` bundle.
  - `shared/compare/` — Visual diff overlay viewer (`compare.html`).
  - `shared/drawio/` — Offline draw.io / Topograph SVG Whiteboard (`whiteboard.html`).
  - `shared/markdown/` — Offline `marked` GitHub-Flavored Markdown reader (`markdown.html`).
  - `shared/plantuml/` — Interactive SVG pan/zoom/hit-test viewport (`viewport.html`).
  - `shared/sqlddl/` — Offline dbdiagram-style SQL DDL & DBML ER canvas, visual column/FK builder, Quick-Entry composer, and multi-dialect converter (`sqlddl.html`).
  - `shared/swagger/` — Offline `swagger-ui-dist` OpenAPI 3.1 / 3.0 / 2.0 viewer (`swagger.html`) with fast native JSON parsing.

## Features

- **Modeling & Document Modes**:
  - **PlantUML** (`.puml`, `.plantuml`, `.iuml`, `.wsd`, `.pu`): Real-time local PicoWeb SVG rendering, local `!include` resolution, syntax highlighting, context-aware autocomplete (`⌃Space` on macOS / `Ctrl+Space` on Windows), right-click **Go to Code**, and bidirectional Visual Parameters Inspector.
  - **BPMN 2.0** (`.bpmn`, `.bpmn2`): Two-way XML & visual canvas modeling, XML validation with line numbers, and interactive **Token Simulation** ("run marbles").
  - **SQL DDL & DBML** (`.sql`, `.ddl`, `.dbml`): dbdiagram-style interactive ER canvas with crow's-foot connectors, drag-to-connect Foreign Keys (1:1, 1:N, auto M:N join tables), visual Table/Column/Index Inspector, **Quick-Entry Composer** (compact shorthand → clean SQL DDL/DBML with inferred FK types & auto-named constraints/indexes), instant **SQL ↔ DBML** & 5-dialect conversion (**PostgreSQL**, **MySQL**, **SQL Server**, **Oracle**, **SQLite**), context-aware SQL autocomplete, and **Export to PlantUML ER**.
  - **Markdown** (`.md`, `.markdown`, `.mdown`, `.mkd`): Live GitHub-Flavored Markdown WebView preview with local image and relative file link support, Light / Grid / Dark backdrops, and native zoom.
  - **Swagger / OpenAPI** (`*swagger*.json`, `*openapi*.json`, and OpenAPI JSON/YAML specs): Offline Swagger UI WebView supporting OpenAPI 3.1, 3.0, and Swagger 2.0, fast native JSON parsing for multi-MB specs, operation filtering, endpoint telemetry, and native `pageZoom`.
- **Blueprint CAD & Native Themes**: Toggle between the dark engineering **Blueprint CAD** theme and OS-native styling (`⌥⌘T` on macOS / `Ctrl+Alt+T` on Windows).
- **IDE Workspace Explorer & Quick Open**: Left **Activity Bar** (Files / Quick Open / Source Control), **Open Editors** & editor tab bar with VS Code-style **Preview vs. Pinned tabs** (`Close`, `Close All to the Right`, `Close All`), editor-header breadcrumbs, multi-file unsaved buffers, filesystem watcher, customizable **Beside / Below** viewer placement, **Whole Screen** preview mode (`⇧⌘F` / `Esc`), and fuzzy **Quick Open** (`⌘P` / `Ctrl+P`).
- **High-DPI Export**: Opaque RGB JPEG (`1×`–`4×` or custom pixel width with embedded DPI metadata), `2×` PNG, vector SVG, and clipboard JPEG copy.
- **Headless CLI (`topograph`)**: Render PNG/JPEG/SVG, validate PlantUML & BPMN 2.0 XML, encode payloads, and list templates with optional `--json` output.

## macOS Build & Install

### Requirements
- macOS 14.0+ and Apple Command Line Tools (`swiftc`)
- Runtime dependencies:

```bash
brew install openjdk plantuml graphviz
```

### Commands

```bash
# Build, test, and install /Applications/Topograph.app + /opt/homebrew/bin/topograph
make macos-install

# Run macOS core & CLI tests only
make macos-test

# Launch GUI self-test
"/Applications/Topograph.app/Contents/MacOS/TopographApp" --self-test-ui
```

## Windows Build & Package

### Requirements
- Windows 10/11 (x64) with [.NET 10 SDK](https://dotnet.microsoft.com/) (or cross-build on macOS/Linux via .NET SDK with `EnableWindowsTargeting=true`)
- Runtime dependencies on Windows:
  - Java 17+ (`Temurin` / `OpenJDK`)
  - [Graphviz](https://graphviz.org/download/)
  - [Microsoft Edge WebView2 Runtime](https://developer.microsoft.com/en-us/microsoft-edge/webview2/) (preinstalled on Windows 11)

### Commands

```powershell
# Run core & CLI xUnit tests
dotnet test windows/Topograph.sln

# Build Release solution
dotnet build windows/Topograph.sln -c Release

# On Windows: test, publish self-contained win-x64, bundle plantuml.jar, and zip
./windows/scripts/build.ps1
```

From macOS/Linux, you can also run `make windows-test`, `make windows-build`, or `make windows-publish` (produces `windows/dist/Topograph-win-x64.zip`).

## Headless CLI (`topograph`)

```bash
topograph render diagram.puml -o diagram.png --scale 2 --json
topograph render diagram.puml -o diagram.jpg --width 1600 --json
topograph render diagram.puml -o diagram.svg
topograph validate diagram.puml --json
topograph validate process.bpmn --json
topograph validate swagger.json --json
topograph validate README.md --json
topograph encode diagram.puml
topograph templates --json
```
