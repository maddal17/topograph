# PlantUML Studio

A native macOS real-time PlantUML IDE featuring live vector preview, syntax highlighting, context-aware autocomplete, bidirectional visual parameter editing, an IDE workspace folder explorer, and high-resolution JPEG/PNG/SVG export.

## Features

- **Real-Time Live Rendering**: Uses a persistent local PlantUML PicoWeb rendering daemon over loopback HTTP for low-latency SVG updates while keeping the last valid diagram visible during incomplete edits. Local `!include` directives resolve via process piping against the active file or workspace folder.
- **Native Code Editor**: Custom syntax highlighting for PlantUML directives, preprocessor commands, comments, strings, hex colors, arrows, and keywords, plus context-aware autocomplete (`⌃Space` / `Tab`) and error-line jumping.
- **Visual Parameters Inspector**: Bidirectional synchronization between diagram UI controls (target dimensions, layout direction, routing style, spacing, themes, colors, fonts, shadows, monochrome, handwritten mode) and `.puml` directives.
- **IDE Workspace Explorer**: Resizable file tree sidebar supporting folder browsing, filename filtering, a **PUML**-only filter, external filesystem monitoring, multi-file in-memory unsaved buffers with persistent orange indicators and **Save All**, context-menu actions (`New Diagram Here…`, `Copy !include Directive`, `Reveal in Finder`), and folder drag-and-drop.
- **Toggleable 4-Pane Layout**: Show or hide **Files** (`⌘B`), **Text** (`⌘1`), **Diagram** (`⌘2`), and **Params** (`⌘3`) independently, with pan/zoom gestures and Light / Grid / Dark canvas backdrops.
- **High-Resolution Export**: Exports crisp opaque RGB JPEG images at `1x`–`4x` presets or custom pixel widths with embedded DPI metadata, alongside `2×` PNG and vector SVG export.
- **Headless CLI (`plantuml-studio`)**: Render PNG/JPEG/SVG diagrams, validate syntax, encode payloads, and list templates directly from scripts or AI agents without opening the GUI.

## Headless CLI (`plantuml-studio`)

After `make install`, `plantuml-studio` is symlinked on your `PATH` (for example `/opt/homebrew/bin/plantuml-studio`):

```bash
# Render a .puml file to high-DPI PNG with structured JSON output
plantuml-studio render diagram.puml -o diagram.png --scale 2 --json

# Render custom-width JPEG from stdin
cat diagram.puml | plantuml-studio render -i - -o diagram.jpg --width 1600 --json

# Render vector SVG
plantuml-studio render diagram.puml -o diagram.svg

# Validate PlantUML syntax (exit 0 = valid, exit 2 = syntax error with line info)
plantuml-studio validate diagram.puml --json

# Encode diagram text for PlantUML server URLs
plantuml-studio encode diagram.puml
```

## Requirements

- macOS 14.0 or later
- Apple Xcode Command Line Tools (`swiftc`)
- Homebrew runtime dependencies:

```bash
brew install openjdk plantuml graphviz
```

## Build, Test & Install

```bash
# Build core library, macOS app bundle, automated tests, and run verification suite
make build

# Build and install to /Applications/PlantUML Studio.app (or ~/Applications)
make install

# Build and launch the app bundle
make run

# Remove build artifacts
make clean
```

## Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘N` | New Diagram |
| `⌥⌘N` | New Diagram in Folder… |
| `⌘O` | Open File… |
| `⇧⌘O` | Open Folder… |
| `⌘S` / `⇧⌘S` / `⌥⌘S` | Save / Save As… / Save All |
| `⇧⌘E` | Export High-Res JPEG… |
| `⌘B` | Toggle Files Sidebar |
| `⌘1` | Toggle Text Pane |
| `⌘2` | Toggle Diagram Pane |
| `⌘3` | Toggle Params Pane |
| `⌃Space` | Trigger Autocomplete |

## Project Layout

- `Sources/PlantUMLStudioCore` — Transcoding, syntax highlighting, autocomplete, bidirectional parameter sync, workspace tree scanning, rendering service, and high-DPI export pipeline.
- `Sources/PlantUMLStudioApp` — Native macOS UI (`AppKit` + `SwiftUI` + `WKWebView`), application lifecycle, menus, and interactive workspace views.
- `Tests/PlantUMLStudioCoreTests` — Automated verification suite covering encoding, parameter sync, tokenization, autocomplete, workspace scanning, live rendering, and JPEG output validation.
- `Resources/Info.plist` — macOS bundle metadata and document/folder associations.
- `Scripts/` — Build/packaging script and programmatic app icon generator.
