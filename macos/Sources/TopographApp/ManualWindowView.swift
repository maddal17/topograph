import AppKit
import SwiftUI
import TopographCore

public struct ManualChapter: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let icon: String
    public let file: String
    public let summary: String
}

enum ManualCatalogLoader {
    static func manualDirectoryURL() -> URL? {
        let fm = FileManager.default
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("manual", isDirectory: true)
            if fm.fileExists(atPath: bundled.appendingPathComponent("manifest.json").path) {
                return bundled
            }
        }
        let candidates = [
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("shared/manual", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("../shared/manual", isDirectory: true),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("shared/manual", isDirectory: true)
        ]
        for candidate in candidates {
            if fm.fileExists(atPath: candidate.appendingPathComponent("manifest.json").path) {
                return candidate
            }
        }
        return nil
    }

    static func loadChapters() -> (directory: URL?, chapters: [ManualChapter]) {
        guard let dir = manualDirectoryURL() else {
            return (nil, [])
        }
        let manifestURL = dir.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: manifestURL),
              let chapters = try? JSONDecoder().decode([ManualChapter].self, from: data) else {
            return (dir, [])
        }
        return (dir, chapters)
    }

    static func loadContent(for chapter: ManualChapter, in directory: URL?) -> String {
        guard let directory else { return "# Manual Not Found\n\nBundled documentation could not be located." }
        let fileURL = directory.appendingPathComponent(chapter.file)
        return (try? String(contentsOf: fileURL, encoding: .utf8))
            ?? "# Chapter Missing\n\nCould not read `\(chapter.file)`."
    }
}

@MainActor
final class ManualWindowViewModel: ObservableObject {
    @Published var chapters: [ManualChapter] = []
    @Published var selectedChapterID: String = ""
    @Published var searchQuery: String = ""
    @Published var markdownSource: String = ""
    @Published var contentRevision: UInt64 = 0
    @Published var embeddedDiagramsJSON: String = "[]"
    @Published var embeddedDiagramsRevision: UInt64 = 0
    @Published var zoomPercent: Int = 100
    @Published var backdrop: CanvasBackdrop = .light
    @Published var reloadNonce: UUID = UUID()
    @Published var appearanceTheme: StudioAppearanceTheme = .system

    private let manualDirectory: URL?
    private var chapterContentsByID: [String: String] = [:]
    private let renderService: PlantUMLRenderService
    private var diagramCache: [String: (svg: String?, error: String?)] = [:]
    private var diagramTask: Task<Void, Never>?

    init(renderService: PlantUMLRenderService, appearanceTheme: StudioAppearanceTheme = .system) {
        self.renderService = renderService
        self.appearanceTheme = appearanceTheme
        let loaded = ManualCatalogLoader.loadChapters()
        self.manualDirectory = loaded.directory
        self.chapters = loaded.chapters
        for chapter in loaded.chapters {
            chapterContentsByID[chapter.id] = ManualCatalogLoader.loadContent(for: chapter, in: loaded.directory)
        }
        if let first = loaded.chapters.first {
            selectChapter(id: first.id)
        }
    }

    var filteredChapters: [ManualChapter] {
        let needle = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return chapters }
        return chapters.filter { chapter in
            if chapter.title.lowercased().contains(needle) || chapter.summary.lowercased().contains(needle) {
                return true
            }
            return (chapterContentsByID[chapter.id] ?? "").lowercased().contains(needle)
        }
    }

    var selectedChapter: ManualChapter? {
        chapters.first(where: { $0.id == selectedChapterID })
    }

    func selectChapter(id: String) {
        guard let chapter = chapters.first(where: { $0.id == id }) else { return }
        selectedChapterID = chapter.id
        let text = chapterContentsByID[chapter.id] ?? ManualCatalogLoader.loadContent(for: chapter, in: manualDirectory)
        markdownSource = text
        contentRevision &+= 1
        refreshEmbeddedDiagrams(for: text)
    }

    func copyText(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    func reload() {
        diagramCache.removeAll()
        reloadNonce = UUID()
        refreshEmbeddedDiagrams(for: markdownSource)
    }

    private func refreshEmbeddedDiagrams(for markdown: String) {
        diagramTask?.cancel()
        let blocks = MarkdownPlantUMLSupport.extractBlocks(from: markdown)

        func publish(transientErrors: [String: String] = [:], markPending: Bool) {
            let entries: [MarkdownEmbeddedDiagramEntry] = blocks.map { block in
                if let cached = diagramCache[block.contentHash] {
                    return MarkdownEmbeddedDiagramEntry(
                        index: block.index,
                        hash: block.contentHash,
                        svg: cached.svg,
                        error: cached.error,
                        startLine: block.startLine,
                        pending: false
                    )
                }
                if let err = transientErrors[block.contentHash] {
                    return MarkdownEmbeddedDiagramEntry(
                        index: block.index,
                        hash: block.contentHash,
                        svg: nil,
                        error: err,
                        startLine: block.startLine,
                        pending: false
                    )
                }
                return MarkdownEmbeddedDiagramEntry(
                    index: block.index,
                    hash: block.contentHash,
                    svg: nil,
                    error: nil,
                    startLine: block.startLine,
                    pending: markPending
                )
            }
            if let data = try? JSONEncoder().encode(entries),
               let json = String(data: data, encoding: .utf8) {
                embeddedDiagramsJSON = json
            } else {
                embeddedDiagramsJSON = "[]"
            }
            embeddedDiagramsRevision &+= 1
        }

        if blocks.isEmpty {
            embeddedDiagramsJSON = "[]"
            embeddedDiagramsRevision &+= 1
            return
        }

        var uncached: [MarkdownPlantUMLBlock] = []
        var seen: Set<String> = []
        for block in blocks where diagramCache[block.contentHash] == nil && !seen.contains(block.contentHash) {
            seen.insert(block.contentHash)
            uncached.append(block)
        }

        publish(markPending: !uncached.isEmpty)
        guard !uncached.isEmpty else { return }

        let targetSource = markdown
        diagramTask = Task { [weak self] in
            var transientErrors: [String: String] = [:]
            for block in uncached {
                guard let self, !Task.isCancelled, self.markdownSource == targetSource else { return }
                do {
                    let result = try await self.renderService.renderSVG(source: block.normalizedSource, documentURL: nil)
                    if let err = result.syntaxError {
                        self.diagramCache[block.contentHash] = (svg: nil, error: "Line \(err.line): \(err.message)")
                    } else {
                        self.diagramCache[block.contentHash] = (svg: result.svgString, error: nil)
                    }
                } catch is CancellationError {
                    return
                } catch {
                    transientErrors[block.contentHash] = error.localizedDescription
                }
            }
            guard let self, !Task.isCancelled, self.markdownSource == targetSource else { return }
            publish(transientErrors: transientErrors, markPending: false)
        }
    }
}

@MainActor
final class ManualWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let viewModel: ManualWindowViewModel
    private let onOpenMediaLightbox: ((MarkdownMediaItem) -> Void)?

    init(
        renderService: PlantUMLRenderService,
        appearanceTheme: StudioAppearanceTheme,
        onOpenMediaLightbox: ((MarkdownMediaItem) -> Void)? = nil
    ) {
        self.viewModel = ManualWindowViewModel(renderService: renderService, appearanceTheme: appearanceTheme)
        self.onOpenMediaLightbox = onOpenMediaLightbox
        super.init()
    }

    func show(chapterID: String? = nil, appearanceTheme: StudioAppearanceTheme? = nil) {
        if let appearanceTheme {
            viewModel.appearanceTheme = appearanceTheme
            viewModel.backdrop = (appearanceTheme == .dark) ? .dark : .light
        }
        if let chapterID, !chapterID.isEmpty {
            viewModel.selectChapter(id: chapterID)
        }

        if let existing = window {
            applyAppearance(viewModel.appearanceTheme, to: existing)
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = ManualWindowView(viewModel: viewModel, onOpenMediaLightbox: onOpenMediaLightbox)
        let hosting = NSHostingController(rootView: rootView)
        let win = NSWindow(contentViewController: hosting)
        win.title = "Topograph Manual"
        win.setContentSize(NSSize(width: 980, height: 680))
        win.minSize = NSSize(width: 760, height: 500)
        if !win.setFrameUsingName("Topograph.ManualWindowFrame") {
            win.center()
        }
        win.setFrameAutosaveName("Topograph.ManualWindowFrame")
        win.isReleasedWhenClosed = false
        win.delegate = self
        applyAppearance(viewModel.appearanceTheme, to: win)
        win.makeKeyAndOrderFront(nil)
        self.window = win
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        window?.delegate = nil
        window?.contentViewController = nil
        window = nil
    }

    private func applyAppearance(_ theme: StudioAppearanceTheme, to window: NSWindow) {
        switch theme {
        case .dark: window.appearance = NSAppearance(named: .darkAqua)
        case .light: window.appearance = NSAppearance(named: .aqua)
        case .system: window.appearance = nil
        }
    }
}

struct ManualWindowView: View {
    @ObservedObject var viewModel: ManualWindowViewModel
    var onOpenMediaLightbox: ((MarkdownMediaItem) -> Void)? = nil
    @Environment(\.colorScheme) private var colorScheme

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 268)

            Rectangle().fill(theme.hairline).frame(width: 1)

            VStack(spacing: 0) {
                contentHeader
                Rectangle().fill(theme.hairline).frame(height: 1)

                MarkdownPreviewWebView(
                    markdownSource: viewModel.markdownSource,
                    contentRevision: viewModel.contentRevision,
                    embeddedDiagramsJSON: viewModel.embeddedDiagramsJSON,
                    embeddedDiagramsRevision: viewModel.embeddedDiagramsRevision,
                    documentIdentity: "manual:\(viewModel.selectedChapterID)",
                    documentURL: nil,
                    workspaceRootURL: nil,
                    zoomPercent: viewModel.zoomPercent,
                    backdrop: viewModel.backdrop,
                    reloadNonce: viewModel.reloadNonce,
                    onRendered: { _, _ in },
                    onOpenLinkedFile: { _ in },
                    onOpenMediaLightbox: onOpenMediaLightbox,
                    onZoomChangedFromViewport: { newZoom in
                        viewModel.zoomPercent = newZoom
                    },
                    onReloadRequested: {
                        viewModel.reload()
                    },
                    onResetZoomRequested: {
                        viewModel.zoomPercent = 100
                    },
                    onCopyText: { text, _ in
                        viewModel.copyText(text)
                    }
                )
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(theme.windowBackground)
        .preferredColorScheme(viewModel.appearanceTheme.preferredColorScheme)
        .tint(theme.accent)
        .onAppear {
            viewModel.backdrop = theme.isDark ? .dark : .light
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accent)
                    Text("Topograph Manual")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                }

                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.tertiaryText)
                    TextField("Search handbook…", text: $viewModel.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                    if !viewModel.searchQuery.isEmpty {
                        Button {
                            viewModel.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(theme.isDark ? theme.cardBackground : Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.cornerRadius)
                        .stroke(theme.hairline, lineWidth: 1)
                )
            }
            .padding(12)
            .background(theme.toolbarBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if viewModel.filteredChapters.isEmpty {
                        Text("No chapters match “\(viewModel.searchQuery)”")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                            .padding(14)
                    } else {
                        ForEach(viewModel.filteredChapters) { chapter in
                            let isSelected = chapter.id == viewModel.selectedChapterID
                            Button {
                                viewModel.selectChapter(id: chapter.id)
                            } label: {
                                HStack(alignment: .top, spacing: 9) {
                                    Image(systemName: chapter.icon)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(isSelected ? theme.accent : theme.secondaryText)
                                        .frame(width: 16, height: 18)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(chapter.title)
                                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                            .foregroundStyle(theme.primaryText)
                                            .lineLimit(1)
                                        Text(chapter.summary)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(theme.tertiaryText)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(isSelected ? theme.accent.opacity(theme.isDark ? 0.16 : 0.14) : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .pointingHandCursor()
                        }
                    }
                }
                .padding(8)
            }
        }
        .background(theme.sidebarBackground)
    }

    private var contentHeader: some View {
        HStack(spacing: 10) {
            if let chapter = viewModel.selectedChapter {
                Image(systemName: chapter.icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.accent)
                Text(chapter.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
            }
            Spacer()

            HStack(spacing: 4) {
                Button {
                    viewModel.zoomPercent = max(50, viewModel.zoomPercent - 10)
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                }
                .buttonStyle(.borderless)
                .help("Zoom Out")

                Text("\(viewModel.zoomPercent)%")
                    .font(.system(size: 10.5, design: .monospaced).monospacedDigit())
                    .foregroundStyle(theme.secondaryText)
                    .frame(minWidth: 36)

                Button {
                    viewModel.zoomPercent = min(200, viewModel.zoomPercent + 10)
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .buttonStyle(.borderless)
                .help("Zoom In")
            }

            Divider().frame(height: 14)

            Picker("Backdrop", selection: $viewModel.backdrop) {
                ForEach(CanvasBackdrop.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 150)

            Button {
                viewModel.reload()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Reload chapter & re-render embedded diagrams")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.toolbarBackground)
    }
}
