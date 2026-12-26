import AppKit
import Foundation
import TopographCore

extension StudioViewModel {
    // MARK: - Workspace Config & Branch-Scoped Pinned Files/Folders

    public var currentPinBranchName: String? {
        guard isGitRepository, !gitSnapshot.branchName.isEmpty else { return nil }
        return gitSnapshot.branchName
    }

    public func reloadWorkbenchMetadata() {
        guard let wsURL = workspaceFolderURL else {
            workspaceLintConfig = TopographLintConfig()
            pinnedCanonicalPaths = []
            pinnedItems = []
            return
        }
        workspaceLintConfig = TopographLintConfig.load(workspaceURL: wsURL).config
        pinnedCanonicalPaths = PinnedFilesStore.loadPinnedPaths(
            for: wsURL,
            branchName: currentPinBranchName,
            userDefaults: userDefaults
        )
        rebuildPinnedItems()
    }

    public func reloadPinnedItemsForCurrentBranch() {
        guard let wsURL = workspaceFolderURL else {
            pinnedCanonicalPaths = []
            pinnedItems = []
            return
        }
        pinnedCanonicalPaths = PinnedFilesStore.loadPinnedPaths(
            for: wsURL,
            branchName: currentPinBranchName,
            userDefaults: userDefaults
        )
        rebuildPinnedItems()
    }

    private func rebuildPinnedItems() {
        let fm = FileManager.default
        pinnedItems = pinnedCanonicalPaths.compactMap { path in
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return nil }
            return PinnedWorkspaceItem(
                canonicalPath: path,
                url: URL(fileURLWithPath: path, isDirectory: isDir.boolValue),
                isDirectory: isDir.boolValue
            )
        }
    }

    public func isPinned(canonicalPath: String) -> Bool {
        pinnedCanonicalPaths.contains(canonicalPath)
    }

    public func togglePinned(url: URL) {
        guard let wsURL = workspaceFolderURL else { return }
        let canon = WorkspaceScanner.canonicalPath(for: url)
        pinnedCanonicalPaths = PinnedFilesStore.togglePin(
            canonicalPath: canon,
            for: wsURL,
            branchName: currentPinBranchName,
            userDefaults: userDefaults
        )
        rebuildPinnedItems()
        let label = isPinned(canonicalPath: canon) ? "Pinned" : "Unpinned"
        let branchSuffix = currentPinBranchName.map { " on \($0)" } ?? ""
        showTransientStatus("\(label) \(url.lastPathComponent)\(branchSuffix)")
    }

    // MARK: - Dual-File Side-by-Side Split View

    public func openInSecondarySplit(_ url: URL) {
        secondarySplitRenderTask?.cancel()
        guard let content = try? String(contentsOf: url, encoding: .utf8) else {
            showTransientStatus("Could not read \(url.lastPathComponent)", isWarning: true)
            return
        }
        let mode = BPMNSupport.detectMode(for: url, content: content)
        secondarySplitFileURL = url
        secondarySplitSource = content
        secondarySplitMode = mode
        secondarySplitSVG = ""
        secondarySplitRevision &+= 1
        secondarySplitMarkdownEmbedsJSON = "[]"
        secondarySplitMarkdownEmbedsRevision &+= 1
        syncFileWatcherTargets()

        if mode == .plantUML {
            secondarySplitRenderTask = Task { [weak self] in
                guard let self else { return }
                let res = try? await self.renderService.renderSVG(source: content, documentURL: url)
                guard !Task.isCancelled, self.secondarySplitFileURL == url else { return }
                self.secondarySplitSVG = res?.svgString ?? ""
            }
        } else if mode == .markdown {
            let blocks = MarkdownPlantUMLSupport.extractBlocks(from: content)
            guard !blocks.isEmpty else { return }
            secondarySplitRenderTask = Task { [weak self] in
                guard let self else { return }
                var entries: [MarkdownEmbeddedDiagramEntry] = []
                for block in blocks {
                    guard !Task.isCancelled, self.secondarySplitFileURL == url else { return }
                    if let res = try? await self.renderService.renderSVG(source: block.normalizedSource, documentURL: url) {
                        entries.append(MarkdownEmbeddedDiagramEntry(
                            index: block.index,
                            hash: block.contentHash,
                            svg: res.syntaxError == nil ? res.svgString : nil,
                            error: res.syntaxError.map { "Line \($0.line): \($0.message)" },
                            startLine: block.startLine,
                            pending: false
                        ))
                    }
                }
                guard !Task.isCancelled, self.secondarySplitFileURL == url else { return }
                if let data = try? JSONEncoder().encode(entries), let json = String(data: data, encoding: .utf8) {
                    self.secondarySplitMarkdownEmbedsJSON = json
                    self.secondarySplitMarkdownEmbedsRevision &+= 1
                }
            }
        }
    }

    public func closeSecondarySplit() {
        secondarySplitRenderTask?.cancel()
        secondarySplitRenderTask = nil
        secondarySplitFileURL = nil
        secondarySplitSource = ""
        secondarySplitSVG = ""
        secondarySplitMarkdownEmbedsJSON = "[]"
        syncFileWatcherTargets()
    }

    public func refreshSecondarySplitFromDiskIfChanged() {
        guard let url = secondarySplitFileURL,
              let diskText = try? String(contentsOf: url, encoding: .utf8) else {
            return
        }
        guard diskText != secondarySplitSource else {
            fileWatcher.acknowledgeSecondaryFileOnDisk(url)
            return
        }
        fileWatcher.acknowledgeSecondaryFileOnDisk(url)
        openInSecondarySplit(url)
    }

    // MARK: - Inline Media Lightbox Overlay

    public func openInlineMediaLightbox(_ item: MarkdownMediaItem, gallery: [MarkdownMediaItem] = [], startIndex: Int = 0) {
        let vm = inlineMediaViewModel ?? MarkdownMediaWindowViewModel(renderService: renderService, appearanceTheme: appearanceTheme)
        vm.appearanceTheme = appearanceTheme
        vm.backdrop = .dark
        vm.open(item: item, gallery: gallery, startIndex: startIndex)
        if inlineMediaViewModel !== vm {
            inlineMediaViewModel = vm
        }
    }

    public func closeInlineMediaLightbox() {
        inlineMediaViewModel?.clearOnClose()
        inlineMediaViewModel = nil
    }

    public func popOutInlineMediaLightbox() {
        guard let vm = inlineMediaViewModel, let item = vm.item else { return }
        let gallery = vm.gallery
        let idx = vm.currentIndex
        closeInlineMediaLightbox()
        if gallery.count > 1, let onGallery = onRequestOpenMediaGallery {
            onGallery(item, gallery, idx)
        } else {
            onRequestOpenMediaLightbox?(item)
        }
    }

    public func swapPrimaryAndSecondarySplit() {
        guard let secondaryURL = secondarySplitFileURL else { return }
        let oldPrimary = currentFileURL
        guard confirmDiscardIfDirty() else { return }
        openFile(at: secondaryURL, historyBehavior: .preserve, asPreview: false)
        if let oldPrimary {
            openInSecondarySplit(oldPrimary)
        } else {
            closeSecondarySplit()
        }
    }

    public func openPinnedItem(url: URL) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return }
        if isDir.boolValue {
            let canon = WorkspaceScanner.canonicalPath(for: url)
            if let rootURL = workspaceFolderURL {
                var cur = url.standardizedFileURL
                let rootCanon = WorkspaceScanner.canonicalPath(for: rootURL)
                while WorkspaceScanner.canonicalPath(for: cur) != rootCanon {
                    expandedFolderPaths.insert(WorkspaceScanner.canonicalPath(for: cur))
                    let parent = cur.deletingLastPathComponent()
                    if parent.path == cur.path { break }
                    cur = parent
                }
            }
            expandedFolderPaths.insert(canon)
            focusedTreeEntryID = canon
            sidebarScrollToEntryRequest = (id: canon, nonce: UUID())
        } else {
            openFile(at: url, historyBehavior: .preserve, asPreview: true)
        }
    }

    public func openFileInNewWindow(_ url: URL) {
        onRequestOpenFileInNewWindow?(url)
    }

    public func moveOpenEditorToNewWindow(_ item: OpenEditorItem) {
        guard let url = item.url else { return }
        if item.isDirty {
            saveOpenEditor(item)
        }
        onRequestOpenFileInNewWindow?(url)
        closeOpenEditor(item)
    }

    public var pinnedFileURLs: [URL] {
        pinnedCanonicalPaths.compactMap { path in
            FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
    }

    // MARK: - Workspace Topology Roles (Single Root Common Sandbox Only)

    public func workspaceRole(for url: URL) -> WorkspaceRole {
        guard let wsURL = workspaceFolderURL else { return .root }
        return WorkspaceTopology.role(for: url, workspaceURL: wsURL, config: workspaceLintConfig)
    }

    public func isCommonSandboxFile(_ url: URL) -> Bool {
        workspaceRole(for: url).isCommonSandbox
    }

    // MARK: - File Git Provenance

    public var activeFileLastCommit: GitFileLastCommit? {
        guard let canon = activeCanonicalFilePath else { return nil }
        return fileLastCommit(forCanonicalPath: canon)
    }

    public func openProvenancePopover() {
        guard isGitRepository,
              let repoRoot = gitSnapshot.repoRootURL,
              let fileURL = currentFileURL else { return }
        fileProvenanceTask?.cancel()
        isProvenancePopoverPresented = true
        isLoadingFileProvenance = true
        fileProvenanceTask = Task { [weak self] in
            let prov = await Task.detached(priority: .userInitiated) {
                GitService.fileProvenance(fileURL: fileURL, repoRootURL: repoRoot, maxCommits: 20)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.activeFileProvenance = prov
            self.isLoadingFileProvenance = false
            self.refreshActiveFileLinkedSessions()
        }
    }

    // MARK: - PlantUML Snippet, Design Code & Standalone Copy

    public func insertSnippetIntoEditor(_ snippet: String) {
        insertTextTrigger = (text: snippet, nonce: UUID())
    }

    public func applyWorkspaceDesignCodeToActive() {
        guard documentMode == .plantUML else { return }
        guard let tplURL = WorkspaceTopology.resolveDesignCodeTemplate(
            forPlantUMLSource: sourceCode,
            workspaceURL: workspaceFolderURL,
            config: workspaceLintConfig
        ) else {
            showTransientStatus("No matching design-code template found (configure designCodePath in .topograph.json)", isWarning: true)
            return
        }
        guard let tplSource = try? String(contentsOf: tplURL, encoding: .utf8) else {
            showTransientStatus("Could not read design-code template \(tplURL.lastPathComponent)", isWarning: true)
            return
        }
        let updated = DiagramParamsSyncEngine.applyDesignCode(from: tplSource, to: sourceCode)
        if updated != sourceCode {
            updateCodeFromEditor(updated)
            showTransientStatus("Applied design code from \(tplURL.lastPathComponent)")
        } else {
            showTransientStatus("Diagram already matches \(tplURL.lastPathComponent)")
        }
    }

    public func copyStandalonePlantUML() {
        guard documentMode == .plantUML else { return }
        var warnings: [String] = []
        if workspaceLintConfig.plantUMLRequireSmetanaForGraphvizDiagrams || WorkspaceLintEngine.requiresSmetanaLayout(sourceCode) {
            if WorkspaceLintEngine.requiresSmetanaLayout(sourceCode) && !WorkspaceLintEngine.hasSmetanaPragma(sourceCode) {
                warnings.append("missing !pragma layout smetana")
            }
        }
        if sourceCode.components(separatedBy: "\n").contains(where: { $0.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("!include ") && !$0.contains("<") }) {
            warnings.append("contains external !include")
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(sourceCode, forType: .string)
        if warnings.isEmpty {
            showTransientStatus("Copied standalone PlantUML to clipboard")
        } else {
            showTransientStatus("Copied PlantUML (warning: \(warnings.joined(separator: ", ")))", isWarning: true)
        }
    }

    // MARK: - Phase 4: Impact Map, OpenAPI → PlantUML, Compare Report Export

    public func openImpactMap() {
        guard workspaceFolderURL != nil else {
            showTransientStatus("Open a workspace folder to view the Impact Map", isWarning: true)
            return
        }
        isImpactMapPresented = true
        refreshImpactMap()
    }

    public func refreshImpactMap() {
        guard let wsURL = workspaceFolderURL else { return }
        let cfg = workspaceLintConfig
        Task { [weak self] in
            let json = await Task.detached(priority: .userInitiated) {
                WorkspaceImpactEngine.buildGraph(workspaceURL: wsURL, config: cfg).toJSONString()
            }.value
            guard let self else { return }
            self.impactGraphJSON = json
        }
    }

    public func convertActiveOpenAPIToPlantUML() {
        guard documentMode == .swagger else { return }
        var designTpl: String?
        if let tplURL = WorkspaceTopology.resolveDesignCodeTemplate(
            forPlantUMLSource: "class Endpoint",
            workspaceURL: workspaceFolderURL,
            config: workspaceLintConfig
        ) {
            designTpl = try? String(contentsOf: tplURL, encoding: .utf8)
        }
        do {
            let puml = try OpenAPIToPlantUMLConverter.convert(
                specSource: sourceCode,
                designCodeTemplateSource: designTpl,
                includeSmetana: true
            )
            suggestedUntitledStem = "\(documentBaseName)-overview"
            loadFreshContent(puml, url: nil, savedBaseline: nil, dirty: true, preferredMode: .plantUML)
            showTransientStatus("Generated PlantUML overview from OpenAPI")
        } catch {
            presentErrorAlert(title: "Could Not Convert OpenAPI", message: error.localizedDescription)
        }
    }

    public func exportCompareReportPanel(asHTML: Bool) {
        guard let report = compareReport else { return }
        let baseLabel = compareBaseDescriptor?.label ?? "Base"
        let targetLabel = compareTargetDescriptor?.label ?? "Target"
        let panel = NSSavePanel()
        panel.title = asHTML ? "Export Compare Report (HTML)" : "Export Compare Report (Markdown)"
        panel.nameFieldStringValue = asHTML ? "compare-report.html" : "compare-report.md"
        guard panel.runModal() == .OK, let outURL = panel.url else { return }
        let content = asHTML
            ? CompareReportExporter.toHTML(report: report, baseLabel: baseLabel, targetLabel: targetLabel, migrationSQL: compareGeneratedMigrationSQL)
            : CompareReportExporter.toMarkdown(report: report, baseLabel: baseLabel, targetLabel: targetLabel, migrationSQL: compareGeneratedMigrationSQL)
        do {
            try content.write(to: outURL, atomically: true, encoding: .utf8)
            showTransientStatus("Exported \(outURL.lastPathComponent)")
        } catch {
            presentErrorAlert(title: "Export Failed", message: error.localizedDescription)
        }
    }
}
