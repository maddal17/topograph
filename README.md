# Topograph (macOS)

Native **macOS** systems & process drafting studio for **PlantUML**, **Mermaid**, **BPMN 2.0**, **Whiteboard (draw.io)**, **SQL DDL / DBML**, **Markdown**, **Swagger / OpenAPI**, and **JSON / YAML / HTTP / TOML** — featuring real-time offline preview, interactive BPMN simulation, a local Docker PostgreSQL workbench, embedded PlantUML & Mermaid diagrams in Markdown, 6-format Compare Mode with Report Export, Workspace Impact Map, Sandbox Promotion with exact Git Commit Provenance, Workspace Design-Code Linting, an in-app Manual, a headless CLI (`topograph`), and a local stdio MCP server (`topograph mcp`).

> **Note:** The Windows version lives in its own separate repository: https://github.com/maddal17/topograph-win

## Repository Layout

- `macos/` — Native macOS application (`Swift` + `AppKit` + `SwiftUI` + `WKWebView`), core library, headless CLI (`topograph`), build/packaging scripts, and automated test suite.
- `shared/` — Offline webview assets and documentation bundled into `Topograph.app/Contents/Resources/`:
  - `shared/bpmn/` — Offline `bpmn-js` modeler + token simulation bundle.
  - `shared/compare/` — Visual diff overlay viewer.
  - `shared/drawio/` — Offline draw.io whiteboard viewer/editor.
  - `shared/impact/` — Interactive Workspace Impact Map graph viewer.
  - `shared/json/` — Offline JSON / YAML / HTTP / TOML structured data inspector.
  - `shared/manual/` — Searchable in-app Topograph Manual chapters (with live embedded PlantUML diagrams).
  - `shared/markdown/` — Offline GitHub-Flavored Markdown renderer with live embedded PlantUML & Mermaid support and frontmatter metadata bar.
  - `shared/mermaid/` — Offline Mermaid 11 diagram renderer.
  - `shared/plantuml/` — Interactive SVG pan/zoom/hit-test viewport.
  - `shared/sqlddl/` — Offline dbdiagram-style SQL DDL & DBML ER canvas and dialect converter.
  - `shared/swagger/` — Offline OpenAPI 3.1 / 3.0 / Swagger 2.0 viewer.

## Features

- **Streamlined File-Type Start Screen**: Quick-start cards organized by file type with per-card template dropdowns, recent workspaces, and direct links to the Manual and Keyboard Shortcuts.
- **Mermaid** (`.mmd`, `.mermaid`): Fully offline Mermaid 11 rendering (Flowchart, Sequence, State, ER templates), native syntax validation, Compare Mode diffing, and SVG/PNG/JPEG export.
- **PlantUML** (`.puml`, `.plantuml`, `.iuml`, `.wsd`, `.pu`): Real-time local PicoWeb SVG rendering (with tracked lifecycle & orphan cleanup), snippet & design-code toolbar (Participants, Flow, Notes, C4, `!pragma layout smetana`, Apply Design Code, Copy Standalone), `!include` resolution, syntax highlighting, autocomplete (`⌃Space`), right-click **Go to Code**, and bidirectional Visual Parameters Inspector.
- **BPMN 2.0** (`.bpmn`, `.bpmn2`): Two-way visual/XML modeling, validation with line numbers, CallActivity drill-down, and interactive **Token Simulation**.
- **Whiteboard** (`.drawio`, `.topograph`): Freeform architecture sketches with snap-to-grid, shapes, connectors, and Format Inspector.
- **SQL DDL, DBML & Local PostgreSQL Workbench** (`.sql`, `.ddl`, `.dbml`):
  - Visual ER canvas with drag-to-connect Foreign Keys, Quick-Entry composer, and **SQL ↔ DBML** conversion across PostgreSQL, MySQL, SQL Server, Oracle, and SQLite.
  - Local Docker PostgreSQL Navigator (`⇧⌘D`), SQL Query Console (`⌘↩` statement / `⇧⌘↩` script / `EXPLAIN ANALYZE`), typed data grid with CSV/JSON/Markdown export, and query history.
  - **Reverse-Engineer live PG schema → ER Diagram**, **Diff active SQL or EF Core snapshot vs. live local PG DB** with generated `ALTER TABLE` migration SQL, and **EF Core Migrations Extractor**.
- **Markdown** (`.md`, `.markdown`, `.mdown`, `.mkd`):
  - Offline GFM preview with **live embedded PlantUML SVG blocks** (cached by SHA-256 content hash).
  - Dedicated **Markdown Formatting Toolbar** & **Edit → Markdown Format** menu (`⇧⌘B` Bold, `⌘I` Italic, `⇧⌘K` Inline Code, `⌘K` Link, Headings, Lists, Task Checklists, Blockquotes, Table, Code Block, and one-click PlantUML block insertion).
  - **Smart List Continuation**, **Markdown Outline & Diagrams Inspector (`⌘3`)**, and **PDF / Standalone HTML export**.
- **Swagger / OpenAPI** (JSON & YAML): Offline OpenAPI 3.1 / 3.0 / Swagger 2.0 viewer with fast native validation and **BREAKING vs. NON-BREAKING** contract Compare Mode.
- **JSON, YAML, HTTP & TOML / INI**: Tree & Table views, quick formatting/conversion actions, and HTTP request review cards.
- **5-Format Compare Mode**: Visual overlays for PlantUML & BPMN plus structural diffs for SQL/DBML (with migration SQL), OpenAPI (JSON & YAML), and JSON/YAML/TOML (`⌥⇧⌘D` file, `⌥⌘D` Git `HEAD`, saved on disk, pasted snippet, live snapshot, or live PG DB).
- **Productivity & Workspace Tooling**:
  - **Multi-window sessions** sharing a single PlantUML engine (`⇧⌘N`, `⌥⇧⌘O`), Recent Workspaces, native tab close (`⌘W` / `⇧⌘W`), preview vs. pinned tabs, and breadcrumbs.
  - **In-Editor Find & Replace** (`⌘F` / `⌥⌘F`), **Workspace Full-Text Search** (`⇧⌘F`), **Quick Open** (`⌘P`), **Command Palette** (`⇧⌘P`), and smart editing (`Tab`/`⇧Tab` indent/dedent, `⌥⌘/` toggle comment, `⌘D` duplicate line, `⌥↑`/`⌥↓` move lines).
  - **Git Source Control** (`⇧⌘G`): working tree changes (including unsaved edits), staging, commit & push, branch creation, history, and diff against `HEAD` or commits.
  - **Workspace Design-Code Linting** (`⇧⌘I`): live cross-file checks with optional `.topograph.json` configuration (broken `!include`, PlantUML design-code rules, unresolved BPMN `callActivity`, SQL missing PK / unindexed FK, broken OpenAPI `$ref`).
  - **In-App Manual (`⇧⌘/`)** and **Keyboard Shortcuts Cheat Sheet (`⌘/`)**.
- **High-DPI Export**: Opaque RGB JPEG (`1×`–`4×` or custom pixel width with DPI metadata), `2×` PNG, vector SVG, and clipboard JPEG copy.

- **Workspace Impact Map & Bridges**: Interactive module-clustered graph visualizing cross-file Markdown links, PlantUML `!include`s, BPMN `callActivity` targets, SQL Foreign Keys, and sandbox override pairs; **OpenAPI → PlantUML** overview generator; and **Compare Report Export** (Markdown & HTML).
- **New Git Project Scaffolding & Authoritative Blueprint**: Create ready-to-use Git architecture workspaces with a tailored `README.md`, `.topograph.json`, `common/` starter diagram, single root `sandbox/`, optional setup wizard, and AI-guided onboarding inside Branch Chat (`⌃⌘N`, `topograph init`, `topograph blueprint`). Even if a repo's `README.md` is altered, AI agents can fetch Topograph's canonical project rules directly from the app via `topograph_project_blueprint`.
- **Git Branch Workbench & Prominent Branch Bar**: Replaces per-module sandboxes with real Git feature branches (only root `sandbox/` remains as the single common scratchpad). Enforces `[ISSUE ID]: [up to 5 words english summary]` display titles (`branch.<ref>.description`) mapped to `<ISSUE-ID>/<slug>` refs (e.g. `MAD-544: OAuth token refresh flow` → `MAD-544/oauth-token-refresh-flow`), with a full-width active Branch Bar, Branch Manager (create/switch/merge/delete), and 1-click **Compare vs `main`**.
- **Live Branch-Scoped AI Chat (`⌘L`)**: Docked right-side streaming chat powered by **Antigravity (`agy`)** or **Claude Code (`claude`)** with **1 persistent primary chat per branch** (plus `+ New Chat`), Edit/Plan mode, live tool-event pills, quick branch chips, project onboarding card, and direct forwarding from inline review comments, diagram right-click menus, and Compare Mode diff items.
- **Local MCP Server (`topograph mcp`)**: Exposes 26 tools over stdio JSON-RPC 2.0 — project blueprint & init (`blueprint`, `init`), branch management (`list`, `create`, `switch`, `merge`, `diff`), workspace catalog, Git provenance, validation/lint (incl. stale `code_peek`/evidence/lens checks), rendering, structured diff, impact map (incl. diagram-to-linked-code edges), OpenAPI → PlantUML, EF Core DDL extraction, templates, sessions, walkthroughs, evidence, inline reviews, lenses, function-context code diffs, and live app deep-linking.
- **Agent Onboarding, Hooks & Multi-Repo Config (`topograph setup` / `doctor`)**: Idempotent setup for **Antigravity** (`~/.gemini/config/`) and **Claude Code** (`~/.claude/` + `~/.claude.json`) preserving existing configs and symlinked skills, fail-open session hooks, `topograph://` deep links, conflict-safe external file watching, and `linkedRepos` support in `.topograph.json`.
- **Local Trace Archaeology (`Sessions` sidebar & Provenance)**: Normalized SQLite trace index (`~/Library/Application Support/Topograph/traces.db`) linking Antigravity and Claude Code sessions to commits and files with deterministic secret redaction.
- **Walkthrough Boards, Evidence & Review Annotations**: Markdown RFC boards with live ```` ```code_peek ```` snippets (fresh/shifted/stale badges), ```` ```evidence ```` attachments (`.topograph-attachments/`), ```` ```go_deeper ```` navigation cards, multi-page `pages:` steppers, and workspace review threads + ghost suggestions (`.topograph/reviews.json`) readable and resolvable by agents via MCP.
- **Code-Linked Lenses & Step Scrubbing**: Zero-pollution `<diagram>.topograph-lenses.json` sidecars paired with a read-only function-context Git diff drawer (`Lens` toggle) and PlantUML/BPMN step scrubbing (`◀ Prev`, `▶ Play`, `Next ▶`).

## Homebrew Tap (Packaging)

Build a versioned release archive and SHA-256 checksum locally with:

```bash
make release   # produces macos/dist/Topograph-<version>-macos-<arch>.zip(.sha256)
```

A ready-to-publish Cask template lives at `packaging/homebrew/Casks/topograph.rb` (for `brew install --cask maddal17/topograph/topograph` once published to your `homebrew-topograph` tap repository), and `.github/workflows/release-macos.yml` automates tagged GitHub Releases.

## Requirements

- macOS 14.0+ and Apple Command Line Tools (`swiftc`)
- Runtime dependencies:

```bash
brew install openjdk plantuml graphviz
```

*(Optional: Docker Desktop for the local PostgreSQL Workbench.)*

## Build, Test & Install

```bash
# Build, run all automated tests, and install /Applications/Topograph.app + /opt/homebrew/bin/topograph
make install   # (or: make macos-install)

# Build and run automated tests only
make test      # (or: make macos-test)

# Run live GUI self-test
"/Applications/Topograph.app/Contents/MacOS/TopographApp" --self-test-ui
```

## Headless CLI (`topograph`)

```bash
# Render PNG, High-DPI JPEG, or SVG
topograph render diagram.puml -o diagram.png --scale 2 --json
topograph render diagram.puml -o diagram.jpg --width 1600 --json
topograph render diagram.puml -o diagram.svg

# Validate a single file (with optional lint rules)
topograph validate diagram.puml --lint --json
topograph validate process.bpmn --json
topograph validate schema.sql --lint --json

# Lint an entire workspace directory in CI
topograph validate ./my-diagrams --json
topograph validate ./my-diagrams --strict

# Extract PostgreSQL DDL from EF Core migrations
topograph extract-ddl ./Migrations -o schema.sql --json

# Other utilities
topograph encode diagram.puml
topograph templates --json
```
