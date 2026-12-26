import AppKit
import Foundation
import TopographCore

extension StudioViewModel {
    // MARK: - Markdown Formatting, Smart Editor Utilities & PDF/HTML Export

    public func applyMarkdownFormat(_ action: MarkdownFormatAction) {
        guard hasActiveDocument, documentMode == .markdown else {
            showTransientStatus("Markdown formatting tools are available in Markdown files")
            return
        }
        if isDiagramFullScreen {
            isDiagramFullScreen = false
        }
        if !isTextVisible {
            isTextVisible = true
        }
        markdownFormatTrigger = (action, UUID())
    }

    public func applyEditorUtility(_ action: EditorTextUtilityAction) {
        guard hasActiveDocument else { return }
        if isDiagramFullScreen {
            isDiagramFullScreen = false
        }
        if !isTextVisible {
            isTextVisible = true
        }
        editorUtilityTrigger = (action, UUID())
    }

    public func exportMarkdownPDFPanel() {
        guard documentMode == .markdown else { return }
        guard let bridge = markdownExportBridge else {
            showTransientStatus("Open the Markdown preview pane first to export PDF", isWarning: true)
            return
        }
        let panel = NSSavePanel()
        panel.title = "Export Markdown as PDF"
        panel.nameFieldStringValue = "\(documentBaseName).pdf"
        panel.allowedContentTypes = [.pdf]
        panel.directoryURL = currentFileURL?.deletingLastPathComponent() ?? workspaceFolderURL
        guard panel.runModal() == .OK, let outURL = panel.url else { return }
        Task { [weak self] in
            do {
                let data = try await bridge.createPDFData()
                try data.write(to: outURL, options: .atomic)
                self?.showTransientStatus("Exported PDF: \(outURL.lastPathComponent)")
            } catch {
                self?.presentErrorAlert(title: "PDF Export Failed", message: error.localizedDescription)
            }
        }
    }

    public func exportMarkdownHTMLPanel() {
        guard documentMode == .markdown else { return }
        guard let bridge = markdownExportBridge else {
            showTransientStatus("Open the Markdown preview pane first to export HTML", isWarning: true)
            return
        }
        let panel = NSSavePanel()
        panel.title = "Export Markdown as Standalone HTML"
        panel.nameFieldStringValue = "\(documentBaseName).html"
        panel.allowedContentTypes = [.html]
        panel.directoryURL = currentFileURL?.deletingLastPathComponent() ?? workspaceFolderURL
        guard panel.runModal() == .OK, let outURL = panel.url else { return }
        let title = documentBaseName
        Task { [weak self] in
            do {
                let html = try await bridge.createStandaloneHTML(title: title)
                try html.write(to: outURL, atomically: true, encoding: .utf8)
                self?.showTransientStatus("Exported HTML: \(outURL.lastPathComponent)")
            } catch {
                self?.presentErrorAlert(title: "HTML Export Failed", message: error.localizedDescription)
            }
        }
    }

    // MARK: - Command Palette & Workspace Design-Code Linting

    public func openCommandPalette() {
        isCommandPalettePresented = true
    }

    public func openLintDiagnostics() {
        isLintDiagnosticsPresented = true
        if workspaceLintReport == nil && workspaceFolderURL != nil {
            runWorkspaceLint(silent: true)
        }
    }

    public func runWorkspaceLint(silent: Bool = false) {
        guard let rootURL = workspaceFolderURL, let scan = workspaceScanResult else {
            workspaceLintReport = nil
            return
        }
        let (cfg, _) = TopographLintConfig.load(workspaceURL: rootURL)
        let files = WorkspaceLintEngine.collectFiles(from: scan.rootNode, ignoredPaths: cfg.ignoredPaths)
        var mutableOverrides: [String: String] = [:]
        for (canonical, buf) in unsavedBuffers {
            mutableOverrides[canonical] = buf.content
        }
        if let activePath = activeCanonicalFilePath, isDirty {
            mutableOverrides[activePath] = sourceCode
        }
        let overrides = mutableOverrides
        isLintingWorkspace = true

        Task { [weak self] in
            let report = await Task.detached(priority: .utility) {
                WorkspaceLintEngine.lintWorkspace(
                    rootURL: rootURL,
                    files: files,
                    unsavedOverrides: overrides,
                    config: cfg
                )
            }.value
            guard let self else { return }
            self.workspaceLintReport = report
            self.isLintingWorkspace = false
            if !silent {
                self.showTransientStatus("Lint: \(report.errorCount) error(s), \(report.warningCount) warning(s) across \(report.scannedFileCount) file(s)")
            }
        }
    }

    public func openLintIssue(_ issue: WorkspaceLintIssue) {
        let url = URL(fileURLWithPath: issue.filePath).standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            showTransientStatus("File no longer exists: \(issue.relativePath)", isWarning: true)
            return
        }
        if WorkspaceScanner.canonicalPath(for: url) != activeCanonicalFilePath {
            openFile(at: url, asPreview: true)
        }
        if isDiagramFullScreen {
            isDiagramFullScreen = false
        }
        if !isTextVisible {
            isTextVisible = true
        }
        let line = max(1, issue.line)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.jumpToLineTrigger = (line, UUID())
        }
    }

    public func createOrOpenTopographConfig() {
        guard let rootURL = workspaceFolderURL else {
            showTransientStatus("Open a workspace folder first to configure .topograph.json", isWarning: true)
            return
        }
        let cfgURL = rootURL.appendingPathComponent(TopographLintConfig.configFilename)
        if !FileManager.default.fileExists(atPath: cfgURL.path) {
            do {
                try TopographLintConfig.sampleConfigJSON.write(to: cfgURL, atomically: true, encoding: .utf8)
                refreshWorkspaceTree(silent: true)
                showTransientStatus("Created .topograph.json")
            } catch {
                presentErrorAlert(title: "Could Not Create .topograph.json", message: error.localizedDescription)
                return
            }
        }
        openFile(at: cfgURL)
    }

    // MARK: - Cross-Artifact Drift Ghost Comments & Local References Graph

    public func createGhostCommentsFromDriftIssues() {
        guard let wsURL = workspaceFolderURL, let report = workspaceLintReport else { return }
        let driftIssues = report.issues.filter { $0.ruleID.hasPrefix("drift.") }
        guard !driftIssues.isEmpty else {
            showTransientStatus("No drift issues to convert")
            return
        }
        let store = ReviewAnnotationStore(workspaceURL: wsURL)
        let existingKeys = Set(store.loadAll().map { "\($0.filePath)|\($0.targetAnchor)" })
        var created = 0
        for issue in driftIssues {
            let anchor = "Line \(issue.line) — \(issue.ruleID)"
            let key = "\(issue.relativePath)|\(anchor)"
            if existingKeys.contains(key) { continue }
            do {
                try store.addThread(
                    filePath: issue.relativePath,
                    targetKind: .diffLine,
                    targetAnchor: anchor,
                    body: "\(issue.message)" + (issue.suggestion.map { "\nSuggestion: \($0)" } ?? ""),
                    author: "drift-checker",
                    title: issue.ruleID,
                    isGhost: true
                )
                created += 1
            } catch {
                continue
            }
        }
        fileWatcher.acknowledgeReviewsOnDisk(workspaceURL: wsURL)
        refreshReviewThreads()
        showTransientStatus(created > 0 ? "Added \(created) ghost comment\(created == 1 ? "" : "s") from drift warnings" : "All drift warnings already have ghost comments")
    }

    public func refreshLocalReferencesGraph() {
        guard let wsURL = workspaceFolderURL else {
            cachedImpactGraph = nil
            return
        }
        let config = workspaceLintConfig
        impactGraphTask?.cancel()
        impactGraphTask = Task { [weak self] in
            let graph = await Task.detached(priority: .utility) {
                WorkspaceImpactEngine.buildGraph(workspaceURL: wsURL, config: config)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.cachedImpactGraph = graph
        }
    }

    public var activeFileUpstreamReferences: [WorkspaceImpactEdge] {
        guard let graph = cachedImpactGraph, let wsURL = workspaceFolderURL, let fileURL = currentFileURL else { return [] }
        let rel = ReviewAnnotationStore(workspaceURL: wsURL).relativePath(for: fileURL)
        return graph.upstreamDependents(of: rel)
    }

    public var activeFileDownstreamReferences: [WorkspaceImpactEdge] {
        guard let graph = cachedImpactGraph, let wsURL = workspaceFolderURL, let fileURL = currentFileURL else { return [] }
        let rel = ReviewAnnotationStore(workspaceURL: wsURL).relativePath(for: fileURL)
        return graph.downstreamDependencies(of: rel)
    }
}
