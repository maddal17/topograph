import AppKit
import Foundation
import TopographCore

public enum WorkspaceScopeFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case canonical = "Main"
    case sandbox = "Sandbox"

    public var id: String { rawValue }
}

public struct PendingPromotionItem: Identifiable, Sendable, Equatable {
    public var id: String { sourceCanonical }
    public let sourceURL: URL
    public let sourceCanonical: String
    public let sourceRelative: String
    public let destinationRelative: String
    public let moduleName: String
    public let replacesExisting: Bool
}

extension StudioViewModel {
    // MARK: - Workspace Config & Pinned Files

    public func reloadWorkbenchMetadata() {
        guard let wsURL = workspaceFolderURL else {
            workspaceLintConfig = TopographLintConfig()
            pinnedCanonicalPaths = []
            return
        }
        workspaceLintConfig = TopographLintConfig.load(workspaceURL: wsURL).config
        pinnedCanonicalPaths = PinnedFilesStore.loadPinnedPaths(for: wsURL, userDefaults: userDefaults)
    }

    public func isPinned(canonicalPath: String) -> Bool {
        pinnedCanonicalPaths.contains(canonicalPath)
    }

    public func togglePinned(url: URL) {
        guard let wsURL = workspaceFolderURL else { return }
        let canon = WorkspaceScanner.canonicalPath(for: url)
        pinnedCanonicalPaths = PinnedFilesStore.togglePin(canonicalPath: canon, for: wsURL, userDefaults: userDefaults)
        showTransientStatus(pinnedCanonicalPaths.contains(canon) ? "Pinned \(url.lastPathComponent)" : "Unpinned \(url.lastPathComponent)")
    }

    public var pinnedFileURLs: [URL] {
        pinnedCanonicalPaths.compactMap { path in
            FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
    }

    // MARK: - Workspace Topology Roles & Sandbox Scope

    public func workspaceRole(for url: URL) -> WorkspaceRole {
        guard let wsURL = workspaceFolderURL else { return .root }
        return WorkspaceTopology.role(for: url, workspaceURL: wsURL, config: workspaceLintConfig)
    }

    public func isSandboxFile(_ url: URL) -> Bool {
        workspaceRole(for: url).isSandbox
    }

    public func sandboxCounterpart(for url: URL) -> WorkspaceCounterpart? {
        guard let wsURL = workspaceFolderURL else { return nil }
        return WorkspaceTopology.counterpartURL(for: url, workspaceURL: wsURL, config: workspaceLintConfig)
    }

    public func containsMatchingScopeDescendant(_ node: FileTreeNode, wsURL: URL, scope: WorkspaceScopeFilter) -> Bool {
        for child in node.children {
            if child.isDirectory {
                if containsMatchingScopeDescendant(child, wsURL: wsURL, scope: scope) {
                    return true
                }
            } else {
                let role = WorkspaceTopology.role(for: child.url, workspaceURL: wsURL, config: workspaceLintConfig)
                if scope == .sandbox && role.isSandbox { return true }
                if scope == .canonical && !role.isSandbox { return true }
            }
        }
        return false
    }

    public var canCompareActiveWithModuleBaseline: Bool {
        guard let fileURL = currentFileURL,
              documentMode.supportsCompareMode,
              let cp = sandboxCounterpart(for: fileURL),
              cp.isSandboxToCanonical,
              cp.exists else { return false }
        return true
    }

    public func compareWithModuleBaseline(sandboxURL: URL? = nil) {
        guard let targetURL = sandboxURL ?? currentFileURL,
              let cp = sandboxCounterpart(for: targetURL),
              cp.isSandboxToCanonical,
              cp.exists else {
            showTransientStatus("No parent module baseline found for this sandbox file", isWarning: true)
            return
        }

        let targetContent: String
        if WorkspaceScanner.canonicalPath(for: targetURL) == activeCanonicalFilePath {
            targetContent = sourceCode
        } else if let text = try? String(contentsOf: targetURL, encoding: .utf8) {
            targetContent = text
        } else {
            showTransientStatus("Could not read sandbox file", isWarning: true)
            return
        }

        guard let baseContent = try? String(contentsOf: cp.url, encoding: .utf8) else {
            showTransientStatus("Could not read module baseline \(cp.relativePath)", isWarning: true)
            return
        }

        let mode = BPMNSupport.detectMode(for: targetURL, content: targetContent)
        enterCompareMode(
            baseDescriptor: CompareSideDescriptor(kind: .file, label: "\(cp.relativePath) (Main)", fileURL: cp.url, canonicalPath: WorkspaceScanner.canonicalPath(for: cp.url)),
            targetDescriptor: CompareSideDescriptor(kind: .file, label: "\(targetURL.lastPathComponent) (Sandbox)", fileURL: targetURL, canonicalPath: WorkspaceScanner.canonicalPath(for: targetURL)),
            baseSource: baseContent,
            targetSource: targetContent,
            baseFileURL: cp.url,
            targetFileURL: targetURL,
            documentMode: mode
        )
    }

    public func canPromoteToModule(_ url: URL) -> Bool {
        guard workspaceFolderURL != nil else { return false }
        if case .moduleSandbox = workspaceRole(for: url) {
            return true
        }
        return false
    }

    public func openPromoteSheet(for url: URL) {
        guard let wsURL = workspaceFolderURL,
              case .moduleSandbox(let moduleName) = workspaceRole(for: url),
              let cp = sandboxCounterpart(for: url),
              cp.isSandboxToCanonical else {
            showTransientStatus("Only files inside <module>/\(workspaceLintConfig.sandboxFolderName)/ can be promoted", isWarning: true)
            return
        }
        let wsPrefix = wsURL.standardizedFileURL.path.hasSuffix("/") ? wsURL.standardizedFileURL.path : wsURL.standardizedFileURL.path + "/"
        let srcPath = url.standardizedFileURL.path
        let srcRel = srcPath.hasPrefix(wsPrefix) ? String(srcPath.dropFirst(wsPrefix.count)) : url.lastPathComponent
        let item = PendingPromotionItem(
            sourceURL: url.standardizedFileURL,
            sourceCanonical: WorkspaceScanner.canonicalPath(for: url),
            sourceRelative: srcRel,
            destinationRelative: cp.relativePath,
            moduleName: moduleName,
            replacesExisting: cp.exists
        )
        pendingPromotionItems = [item]
        let action = cp.exists ? "update" : "add"
        promoteCommitSummary = "\(action) \(url.lastPathComponent)"
        promoteCreateGitCommit = isGitRepository
        promoteErrorMessage = nil
        isPromoteSheetPresented = true
    }

    public func executePendingPromotion() {
        guard let wsURL = workspaceFolderURL, !pendingPromotionItems.isEmpty else { return }
        if hasAnyUnsavedChanges {
            let pendingCanon = Set(pendingPromotionItems.map(\.sourceCanonical))
            if let active = activeCanonicalFilePath, pendingCanon.contains(active), isDirty {
                guard saveDocument() else { return }
            }
            for canon in pendingCanon where unsavedBuffers[canon] != nil {
                guard saveBuffer(forCanonicalPath: canon) else { return }
            }
        }

        let urls = pendingPromotionItems.map(\.sourceURL)
        let summary = promoteCommitSummary
        let doCommit = promoteCreateGitCommit && isGitRepository
        let sandboxName = workspaceLintConfig.sandboxFolderName

        do {
            let result = try GitService.promoteSandboxFiles(
                sandboxFileURLs: urls,
                workspaceRoot: wsURL,
                sandboxFolderName: sandboxName,
                summary: summary,
                createCommit: doCommit
            )
            isPromoteSheetPresented = false
            pendingPromotionItems = []
            refreshWorkspaceTree(silent: true)
            refreshGitStatus()
            if let first = result.promotedFiles.first {
                openFile(at: first.destinationURL, historyBehavior: .preserve, asPreview: false)
            }
            if let shortSHA = result.commitShortHash {
                showTransientStatus("Promoted & committed (\(shortSHA))")
            } else {
                showTransientStatus("Promoted \(result.promotedFiles.count) file(s) to module")
            }
        } catch {
            promoteErrorMessage = error.localizedDescription
        }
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
        isProvenancePopoverPresented = true
        isLoadingFileProvenance = true
        Task { [weak self] in
            let prov = await Task.detached(priority: .userInitiated) {
                GitService.fileProvenance(fileURL: fileURL, repoRootURL: repoRoot, maxCommits: 20)
            }.value
            guard let self else { return }
            self.activeFileProvenance = prov
            self.isLoadingFileProvenance = false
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
