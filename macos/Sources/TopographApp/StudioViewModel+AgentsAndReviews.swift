import AppKit
import Foundation
import TopographCore

public enum SessionAgentFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case antigravity = "Antigravity"
    case claude = "Claude"

    public var id: String { rawValue }

    var agentKind: AgentKind? {
        switch self {
        case .all: return nil
        case .antigravity: return .antigravity
        case .claude: return .claude
        }
    }
}

public enum InspectorPanelTab: String, CaseIterable, Identifiable, Sendable {
    case inspector = "Inspector"
    case reviews = "Reviews"

    public var id: String { rawValue }
}

public enum CodeLensDiffScopeChoice: String, CaseIterable, Identifiable, Sendable {
    case workingTree = "Working Tree"
    case staged = "Staged"
    case lastCommit = "HEAD~1..HEAD"

    public var id: String { rawValue }

    var scope: CodeDiffScope {
        switch self {
        case .workingTree: return .workingTree
        case .staged: return .staged
        case .lastCommit: return .range(baseRef: "HEAD~1", headRef: "HEAD")
        }
    }
}

extension StudioViewModel {
    // MARK: - Live File Watcher & External Disk Conflict

    public func startAgentFileWatcher() {
        fileWatcher.onActiveFileChangedExternally = { [weak self] url in
            guard let self else { return }
            self.handleExternalFileChange(url: url)
        }
        fileWatcher.onSecondaryFileChangedExternally = { [weak self] _ in
            guard let self else { return }
            self.refreshSecondarySplitFromDiskIfChanged()
        }
        fileWatcher.onReviewsChangedExternally = { [weak self] in
            self?.refreshReviewThreads()
        }
        fileWatcher.onLensSidecarChangedExternally = { [weak self] in
            self?.reloadDiagramLensManifestAndSteps()
            if self?.isCodeLensDrawerVisible == true {
                self?.refreshCodeLensDiff()
            }
        }
        fileWatcher.onWorkspaceTreeChangedExternally = { [weak self] in
            self?.scheduleFolderWatchRefresh()
        }
        fileWatcher.onGitMetadataChangedExternally = { [weak self] in
            guard let self else { return }
            if let root = self.gitSnapshot.repoRootURL {
                self.lastKnownGitFingerprint = GitService.repoStateFingerprint(repoRootURL: root)
            }
            self.refreshGitStatus()
        }
        fileWatcher.updateTargets(activeFileURL: currentFileURL, secondaryFileURL: secondarySplitFileURL, workspaceURL: workspaceFolderURL)
        fileWatcher.start()
    }

    public func stopAgentFileWatcher() {
        fileWatcher.stop()
        stopStepScrubPlayback()
    }

    public func syncFileWatcherTargets() {
        fileWatcher.updateTargets(activeFileURL: currentFileURL, secondaryFileURL: secondarySplitFileURL, workspaceURL: workspaceFolderURL)
    }

    func handleExternalFileChange(url: URL, quietIfUnchanged: Bool = false) {
        guard let activeURL = currentFileURL,
              WorkspaceScanner.canonicalPath(for: activeURL) == WorkspaceScanner.canonicalPath(for: url) else {
            return
        }
        guard let diskText = try? String(contentsOf: url, encoding: .utf8) else { return }
        if diskText == sourceCode {
            hasExternalDiskConflict = false
            fileWatcher.acknowledgeActiveFileOnDisk(activeURL)
            return
        }
        if !isDirty {
            let previousSource = sourceCode
            let canonical = WorkspaceScanner.canonicalPath(for: activeURL)
            let isRecentAITurn = isAnyChatStreaming || Date().timeIntervalSince(lastAITurnCompletedAt) <= 3.0
            let mode = BPMNSupport.detectMode(for: url, content: diskText)
            fileWatcher.acknowledgeActiveFileOnDisk(activeURL)
            loadFreshContent(diskText, url: activeURL, savedBaseline: diskText, dirty: false, preferredMode: mode)
            hasExternalDiskConflict = false
            if isRecentAITurn {
                recordAIEditReview(
                    fileURL: activeURL,
                    canonicalPath: canonical,
                    previousSource: previousSource,
                    newSource: diskText
                )
            }
            showTransientStatus("Updated from disk: \(activeURL.lastPathComponent)")
        } else {
            hasExternalDiskConflict = true
            if !quietIfUnchanged {
                showTransientStatus("\(activeURL.lastPathComponent) changed on disk — review conflict banner", isWarning: true)
            }
        }
    }

    public func reloadExternalDiskConflict() {
        guard let url = currentFileURL,
              let diskText = try? String(contentsOf: url, encoding: .utf8) else {
            hasExternalDiskConflict = false
            return
        }
        hasExternalDiskConflict = false
        fileWatcher.acknowledgeActiveFileOnDisk(url)
        let mode = BPMNSupport.detectMode(for: url, content: diskText)
        loadFreshContent(diskText, url: url, savedBaseline: diskText, dirty: false, preferredMode: mode)
        showTransientStatus("Reloaded \(url.lastPathComponent) from disk")
    }

    public func compareExternalDiskConflict() {
        guard let url = currentFileURL,
              let diskText = try? String(contentsOf: url, encoding: .utf8) else { return }
        hasExternalDiskConflict = false
        enterCompareMode(
            baseDescriptor: CompareSideDescriptor(kind: .savedOnDisk, label: "\(url.lastPathComponent) (Disk)", fileURL: url, canonicalPath: WorkspaceScanner.canonicalPath(for: url)),
            targetDescriptor: CompareSideDescriptor(kind: .activeDocument, label: "\(url.lastPathComponent) (Unsaved)", fileURL: url, canonicalPath: WorkspaceScanner.canonicalPath(for: url)),
            baseSource: diskText,
            targetSource: sourceCode,
            baseFileURL: url,
            targetFileURL: url,
            documentMode: documentMode
        )
    }

    public func dismissExternalDiskConflict() {
        hasExternalDiskConflict = false
        if let url = currentFileURL {
            fileWatcher.acknowledgeActiveFileOnDisk(url)
        }
    }

    // MARK: - Deep Links & Cross-Process Agent Events

    public func handleDeepLink(_ link: TopographDeepLink) {
        switch link {
        case .open(let path, let workspace, let line, let mode, let lensID):
            if let workspace, !workspace.isEmpty {
                let wsURL = URL(fileURLWithPath: workspace).standardizedFileURL
                if workspaceFolderURL?.standardizedFileURL.path != wsURL.path {
                    openFolder(at: wsURL, autoSelectFirstDiagramIfCleanUntitled: false)
                }
            }
            if let path, !path.isEmpty {
                let fileURL = URL(fileURLWithPath: path).standardizedFileURL
                if FileManager.default.fileExists(atPath: fileURL.path) {
                    if !isDirty || confirmDiscardIfDirty() {
                        openFile(at: fileURL)
                    }
                }
            }
            if let line, line > 0 {
                navigateToSourceLine(line, label: "Line \(line)")
            }
            if let mode, (mode == "lens" || mode == "diff") {
                isCodeLensDrawerVisible = true
                if let lensID, !lensID.isEmpty {
                    selectedLensID = lensID
                }
                refreshCodeLensDiff()
            } else if let lensID, !lensID.isEmpty {
                isCodeLensDrawerVisible = true
                selectedLensID = lensID
                refreshCodeLensDiff()
            }

        case .session(let id, let workspace):
            if let workspace, !workspace.isEmpty {
                let wsURL = URL(fileURLWithPath: workspace).standardizedFileURL
                if workspaceFolderURL?.standardizedFileURL.path != wsURL.path {
                    openFolder(at: wsURL, autoSelectFirstDiagramIfCleanUntitled: false)
                }
            }
            isSidebarVisible = true
            sidebarTab = .sessions
            refreshAgentSessions(scanLocal: false)
            openSessionDetail(sessionID: id)

        case .focus(let workspace, let path, let agent, let summary):
            if let workspace, !workspace.isEmpty {
                let wsURL = URL(fileURLWithPath: workspace).standardizedFileURL
                if workspaceFolderURL?.standardizedFileURL.path != wsURL.path {
                    openFolder(at: wsURL, autoSelectFirstDiagramIfCleanUntitled: false)
                }
            }
            if let path, !path.isEmpty {
                let fileURL = URL(fileURLWithPath: path).standardizedFileURL
                if FileManager.default.fileExists(atPath: fileURL.path) {
                    if !isDirty {
                        openFile(at: fileURL)
                    }
                }
            }
            let badge = summary ?? "Activity from \(agent ?? "agent")"
            lastAgentActivityBanner = badge
            showTransientStatus(badge)
        }
    }

    public func handleAgentEvent(_ event: TopographAgentEvent) {
        if let ws = event.workspacePath, let current = workspaceFolderURL {
            let evCanon = WorkspaceScanner.canonicalPath(for: URL(fileURLWithPath: ws))
            let curCanon = WorkspaceScanner.canonicalPath(for: current)
            if evCanon != curCanon && event.action != "open" && event.action != "session" {
                return
            }
        }
        switch event.action {
        case "open":
            handleDeepLink(.open(path: event.filePath, workspace: event.workspacePath, line: event.line, mode: event.mode, lensID: event.lensID))
        case "session":
            if let id = event.sessionID {
                handleDeepLink(.session(id: id, workspace: event.workspacePath))
            }
        case "fileUpdated", "refresh":
            if let summary = event.summary, !summary.isEmpty {
                lastAgentActivityBanner = summary
                showTransientStatus(summary)
            }
            refreshReviewThreads()
            reloadDiagramLensManifestAndSteps()
            if isCodeLensDrawerVisible { refreshCodeLensDiff() }
            if let fp = event.filePath, let cur = currentFileURL,
               WorkspaceScanner.canonicalPath(for: URL(fileURLWithPath: fp)) == WorkspaceScanner.canonicalPath(for: cur) {
                handleExternalFileChange(url: cur)
            }
            refreshMarkdownWalkthroughBlocks()
        default:
            break
        }
    }

    // MARK: - Agent Onboarding (Doctor / Setup)

    public func refreshAgentDoctorReport() {
        Task { [weak self] in
            let report = await Task.detached(priority: .userInitiated) {
                AgentIntegrationManager.doctor()
            }.value
            guard let self else { return }
            self.agentDoctorReport = report
        }
    }

    public func runAgentSetup(target: AgentTarget) {
        isRunningAgentSetup = true
        Task { [weak self] in
            let setupReport = await Task.detached(priority: .userInitiated) {
                AgentIntegrationManager.setup(options: AgentSetupOptions(target: target))
            }.value
            let doctor = await Task.detached(priority: .userInitiated) {
                AgentIntegrationManager.doctor()
            }.value
            guard let self else { return }
            self.isRunningAgentSetup = false
            self.agentDoctorReport = doctor
            let changedCount = setupReport.actions.filter { $0.action == "created" || $0.action == "updated" }.count
            let symlinkCount = setupReport.actions.filter { $0.action == "preserved_symlink" }.count
            if symlinkCount > 0 {
                self.showTransientStatus("Configured \(target.rawValue): \(changedCount) updated, \(symlinkCount) symlink preserved")
            } else {
                self.showTransientStatus("Configured \(target.rawValue): \(changedCount) item(s) updated")
            }
        }
    }

    // MARK: - Sessions & Traces (Phase 2)

    public func refreshAgentSessions(scanLocal: Bool = false) {
        let wsURL = workspaceFolderURL
        let filterKind = sessionAgentFilter.agentKind
        let query = sessionSearchQuery
        agentSessionsTask?.cancel()
        isLoadingAgentSessions = true
        agentSessionsTask = Task { [weak self] in
            let list = await Task.detached(priority: .userInitiated) {
                let store = AgentTraceStore.shared
                let repoPaths = wsURL.map { LinkedRepoResolver.allCanonicalRepoPaths(workspaceURL: $0) } ?? []
                if scanLocal {
                    _ = store.scanAndIndexLocalSessions(matchingRepos: repoPaths, limit: 60)
                }
                return store.sessions(matchingRepos: repoPaths, agent: filterKind, query: query.isEmpty ? nil : query, limit: 60)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.agentSessions = list
            self.isLoadingAgentSessions = false
        }
    }

    public func refreshActiveFileLinkedSessions() {
        linkedSessionsTask?.cancel()
        guard let fileURL = currentFileURL else {
            activeFileLinkedSessions = []
            return
        }
        let commitSHAs = activeFileProvenance?.recentCommits.map(\.hash) ?? []
        linkedSessionsTask = Task { [weak self] in
            let linked = await Task.detached(priority: .userInitiated) {
                let store = AgentTraceStore.shared
                var byID: [String: AgentSessionRecord] = [:]
                for s in store.sessions(forFilePath: fileURL.path, limit: 10) {
                    byID[s.sessionID] = s
                }
                for sha in commitSHAs.prefix(10) {
                    for s in store.sessions(forCommitSHA: sha, limit: 5) {
                        byID[s.sessionID] = s
                    }
                }
                return Array(byID.values).sorted { $0.updatedAt > $1.updatedAt }
            }.value
            guard let self, !Task.isCancelled else { return }
            self.activeFileLinkedSessions = linked
        }
    }

    public func openSessionDetail(sessionID: String) {
        Task { [weak self] in
            let detail = await Task.detached(priority: .userInitiated) { () -> (AgentSessionRecord, AgentTranscriptPage)? in
                let store = AgentTraceStore.shared
                guard let rec = store.session(id: sessionID) else { return nil }
                let page: AgentTranscriptPage
                if let path = rec.transcriptPath, FileManager.default.fileExists(atPath: path) {
                    page = AgentTranscriptParser.readTurns(
                        from: URL(fileURLWithPath: path),
                        agent: rec.agent,
                        sessionID: rec.sessionID,
                        offset: 0,
                        limit: 80,
                        redact: true
                    )
                } else {
                    page = AgentTranscriptPage(sessionID: rec.sessionID, agent: rec.agent, totalTurns: 0, offset: 0, turns: [], redactionCount: 0)
                }
                return (rec, page)
            }.value
            guard let self, let detail else {
                self?.showTransientStatus("Session transcript not found", isWarning: true)
                return
            }
            self.selectedSessionRecord = detail.0
            self.selectedSessionTranscript = detail.1
            self.isSessionDetailSheetPresented = true
        }
    }

    public func copyRedactedSessionSummary(_ session: AgentSessionRecord) {
        let bundle = AgentTraceStore.shared.exportRedactedBundle(sessionID: session.sessionID, maxTurns: 30)
        if let bundle,
           let data = try? JSONSerialization.data(withJSONObject: bundle, options: [.prettyPrinted, .sortedKeys]),
           let str = String(data: data, encoding: .utf8) {
            copyTextWithStatus(str, label: "Redacted session summary")
        }
    }

    // MARK: - Walkthrough Boards (Phase 3)

    public func refreshMarkdownWalkthroughBlocks() {
        walkthroughTask?.cancel()
        guard documentMode == .markdown else {
            markdownWalkthroughJSON = "{\"isWalkthrough\":false,\"codePeeks\":[],\"evidence\":[],\"goDeeper\":[],\"pages\":[]}"
            markdownWalkthroughRevision &+= 1
            return
        }
        let src = sourceCode
        let docURL = currentFileURL
        let wsURL = workspaceFolderURL
        walkthroughTask = Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                WalkthroughBoardSupport.parseAndResolve(source: src, documentURL: docURL, workspaceURL: wsURL)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.isActiveDocWalkthrough = res.isWalkthrough
            self.markdownWalkthroughJSON = res.toJSONString()
            self.markdownWalkthroughRevision &+= 1
        }
    }

    public func openCodePeekTarget(repoAlias: String?, relativePath: String, line: Int?) {
        guard let root = workspaceFolderURL ?? currentFileURL?.deletingLastPathComponent() else { return }
        guard let resolved = LinkedRepoResolver.resolveFile(
            spec: relativePath,
            explicitRepoAlias: repoAlias,
            workspaceURL: root,
            config: workspaceLintConfig
        ), resolved.exists else {
            showTransientStatus("Target file not found: \(relativePath)", isWarning: true)
            return
        }
        if confirmDiscardIfDirty() {
            openFile(at: resolved.fileURL)
            if let line, line > 0 {
                navigateToSourceLine(line, label: "\(resolved.relativePath):\(line)")
            }
        }
    }

    // MARK: - Review Annotations (Phase 3)

    public func refreshReviewThreads() {
        guard let wsURL = workspaceFolderURL else {
            reviewThreads = ephemeralPendingComments
            workspacePendingComments = ephemeralPendingComments
            workspaceAllComments = ephemeralPendingComments
            var counts: [String: Int] = [:]
            for t in ephemeralPendingComments where t.status == .open {
                counts[t.filePath, default: 0] += 1
            }
            openReviewCountsByRelativePath = counts
            totalOpenReviewsCached = ephemeralPendingComments.filter { $0.status == .open && !$0.isGhostSuggestion }.count
            let validIDs = Set(ephemeralPendingComments.map(\.id))
            excludedPendingCommentIDs = excludedPendingCommentIDs.intersection(validIDs)
            sentPendingCommentIDs = sentPendingCommentIDs.intersection(validIDs)
            markdownFileCommentsRevision &+= 1
            return
        }
        let store = ReviewAnnotationStore(workspaceURL: wsURL)
        let all = store.loadAll()
        workspaceAllComments = all
        var counts: [String: Int] = [:]
        var totalOpenNonGhost = 0
        for t in all where t.status == .open {
            counts[t.filePath, default: 0] += 1
            if !t.isGhostSuggestion {
                totalOpenNonGhost += 1
            }
        }
        openReviewCountsByRelativePath = counts
        totalOpenReviewsCached = totalOpenNonGhost
        if reviewShowAllWorkspace {
            reviewThreads = all
        } else if let fileURL = currentFileURL {
            let rel = store.relativePath(for: fileURL)
            reviewThreads = all.filter { $0.filePath == rel }
        } else {
            reviewThreads = []
        }
        let openNonGhost = all.filter { $0.status == .open && !$0.isGhostSuggestion }
        workspacePendingComments = openNonGhost
        let openIDs = Set(openNonGhost.map(\.id))
        excludedPendingCommentIDs = excludedPendingCommentIDs.intersection(openIDs)
        sentPendingCommentIDs = sentPendingCommentIDs.intersection(openIDs)
        markdownFileCommentsRevision &+= 1
    }

    public var openReviewCountForActiveFile: Int {
        guard let fileURL = currentFileURL else { return 0 }
        let rel = workspaceFolderURL.map { ReviewAnnotationStore(workspaceURL: $0).relativePath(for: fileURL) } ?? fileURL.lastPathComponent
        return openReviewCountsByRelativePath[rel] ?? 0
    }

    public func startReviewComment(kind: ReviewTargetKind, anchor: String) {
        beginInlineComment(kind: kind, anchor: anchor, sourceLine: nil)
    }

    public func addReviewThread(body: String, asGhost: Bool = false) {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let wsURL = workspaceFolderURL else { return }
        let store = ReviewAnnotationStore(workspaceURL: wsURL)
        let relPath = currentFileURL.map { store.relativePath(for: $0) } ?? "untitled"
        do {
            try store.addThread(
                filePath: relPath,
                targetKind: draftReviewTargetKind,
                targetAnchor: draftReviewTargetAnchor,
                body: trimmed,
                author: asGhost ? "agent" : currentCommentAuthorName,
                isGhost: asGhost
            )
            fileWatcher.acknowledgeReviewsOnDisk(workspaceURL: wsURL)
            refreshReviewThreads()
            draftReviewBody = ""
            showTransientStatus(asGhost ? "Added ghost suggestion" : "Added review annotation")
        } catch {
            showTransientStatus("Failed to save review: \(error.localizedDescription)", isWarning: true)
        }
    }

    public func replyToReviewThread(threadID: String, body: String) {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let wsURL = workspaceFolderURL else { return }
        let store = ReviewAnnotationStore(workspaceURL: wsURL)
        _ = try? store.addReply(threadID: threadID, author: currentCommentAuthorName, body: trimmed)
        fileWatcher.acknowledgeReviewsOnDisk(workspaceURL: wsURL)
        refreshReviewThreads()
    }

    public func acceptGhostReview(threadID: String) {
        guard let wsURL = workspaceFolderURL else { return }
        let store = ReviewAnnotationStore(workspaceURL: wsURL)
        _ = try? store.acceptGhost(threadID: threadID)
        fileWatcher.acknowledgeReviewsOnDisk(workspaceURL: wsURL)
        refreshReviewThreads()
    }

    public func dismissGhostReview(threadID: String) {
        guard let wsURL = workspaceFolderURL else { return }
        let store = ReviewAnnotationStore(workspaceURL: wsURL)
        _ = try? store.dismissGhost(threadID: threadID)
        fileWatcher.acknowledgeReviewsOnDisk(workspaceURL: wsURL)
        refreshReviewThreads()
    }

    public func resolveReviewThread(threadID: String) {
        guard let wsURL = workspaceFolderURL else {
            ephemeralPendingComments.removeAll { $0.id == threadID }
            refreshReviewThreads()
            return
        }
        let store = ReviewAnnotationStore(workspaceURL: wsURL)
        _ = try? store.resolveThread(threadID: threadID, resolutionNote: "Resolved in Topograph")
        fileWatcher.acknowledgeReviewsOnDisk(workspaceURL: wsURL)
        refreshReviewThreads()
        refreshGitStatus()
    }

    public func reopenReviewThread(threadID: String) {
        guard let wsURL = workspaceFolderURL else { return }
        let store = ReviewAnnotationStore(workspaceURL: wsURL)
        _ = try? store.reopenThread(threadID: threadID)
        fileWatcher.acknowledgeReviewsOnDisk(workspaceURL: wsURL)
        refreshReviewThreads()
        refreshGitStatus()
    }

    public func copyAgentResolvePrompt() {
        let openThreads = reviewThreads.filter { $0.status == .open && !$0.isGhostSuggestion }
        guard !openThreads.isEmpty else {
            showTransientStatus("No open review threads to send", isWarning: true)
            return
        }
        let wsPath = workspaceFolderURL?.path ?? ""
        var lines: [String] = [
            "Resolve the following open Topograph review annotations in workspace `\(wsPath)` using `topograph_reviews_list` and `topograph_review_resolve`:",
            ""
        ]
        for t in openThreads {
            let firstMsg = t.messages.first?.body ?? ""
            lines.append("- [\(t.id)] \(t.filePath) (\(t.targetKind.rawValue): \(t.targetAnchor)): \(firstMsg)")
        }
        copyTextWithStatus(lines.joined(separator: "\n"), label: "Agent resolve prompt")
    }

    // MARK: - Code Lenses & Step Scrubbing (Phase 4)

    public func toggleCodeLensDrawer() {
        isCodeLensDrawerVisible.toggle()
        if isCodeLensDrawerVisible {
            reloadDiagramLensManifestAndSteps()
            refreshCodeLensDiff()
        } else {
            stopStepScrubPlayback()
            highlightedDiagramSourceLine = nil
            highlightedBPMNElementID = nil
        }
    }

    public func reloadDiagramLensManifestAndSteps() {
        let steps = DiagramStepExtractor.extract(source: sourceCode, mode: documentMode)
        diagramSteps = steps
        if let fileURL = currentFileURL {
            activeLensManifest = DiagramLensStore.load(for: fileURL)
        } else {
            activeLensManifest = nil
        }
        if activeStepIndex >= steps.count {
            activeStepIndex = 0
        }
        if isCodeLensDrawerVisible {
            applyCurrentStepHighlight()
        }
    }

    public func refreshCodeLensDiff() {
        guard let wsURL = workspaceFolderURL ?? currentFileURL?.deletingLastPathComponent() else {
            codeLensDiffResult = nil
            return
        }
        let alias = selectedCodeLensRepoAlias.isEmpty ? nil : selectedCodeLensRepoAlias
        let scope = selectedCodeLensDiffScope.scope
        let manifest = activeLensManifest
        let lensID = selectedLensID.isEmpty ? nil : selectedLensID
        let stepFilter: Int? = (lensID != nil && lensID != "__uncategorized__" && filterDiffByActiveStep) ? activeStepIndex : nil
        isLoadingCodeLensDiff = true
        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                CodeDiffLensEngine.loadDiff(
                    workspaceURL: wsURL,
                    repoAlias: alias,
                    scope: scope,
                    manifest: manifest,
                    lensID: lensID,
                    stepIndex: stepFilter
                )
            }.value
            guard let self else { return }
            self.codeLensDiffResult = res
            self.isLoadingCodeLensDiff = false
        }
    }

    public func selectStep(index: Int) {
        guard !diagramSteps.isEmpty else { return }
        let clamped = max(0, min(index, diagramSteps.count - 1))
        activeStepIndex = clamped
        applyCurrentStepHighlight()
        if filterDiffByActiveStep && !selectedLensID.isEmpty {
            refreshCodeLensDiff()
        }
    }

    public func stepForward() {
        guard !diagramSteps.isEmpty else { return }
        selectStep(index: (activeStepIndex + 1) % diagramSteps.count)
    }

    public func stepBackward() {
        guard !diagramSteps.isEmpty else { return }
        selectStep(index: (activeStepIndex - 1 + diagramSteps.count) % diagramSteps.count)
    }

    public func toggleStepScrubPlayback() {
        if isStepScrubPlaying {
            stopStepScrubPlayback()
        } else {
            guard !diagramSteps.isEmpty else { return }
            isStepScrubPlaying = true
            stepScrubTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.stepForward()
                }
            }
        }
    }

    public func stopStepScrubPlayback() {
        stepScrubTimer?.invalidate()
        stepScrubTimer = nil
        isStepScrubPlaying = false
    }

    public func applyCurrentStepHighlight() {
        guard activeStepIndex >= 0, activeStepIndex < diagramSteps.count else {
            highlightedDiagramSourceLine = nil
            highlightedBPMNElementID = nil
            return
        }
        let step = diagramSteps[activeStepIndex]
        highlightedDiagramSourceLine = step.sourceLine
        highlightedBPMNElementID = step.elementID
    }

    public func syncStepFromDiagramClick(sourceLine: Int?, bpmnElementID: String?) {
        guard isCodeLensDrawerVisible, !diagramSteps.isEmpty else { return }
        if let bpmnElementID,
           let idx = diagramSteps.firstIndex(where: { $0.elementID == bpmnElementID }) {
            selectStep(index: idx)
            return
        }
        if let sourceLine,
           let idx = diagramSteps.firstIndex(where: { $0.sourceLine == sourceLine }) {
            selectStep(index: idx)
        }
    }

    public func syncStepFromDiffFile(_ relativePath: String) {
        guard let manifest = activeLensManifest else { return }
        let norm = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        for lens in manifest.lenses {
            for step in lens.steps {
                if step.codeTargets.contains(where: { $0.filePath.trimmingCharacters(in: CharacterSet(charactersIn: "/")) == norm }) {
                    selectedLensID = lens.id
                    if let sIdx = diagramSteps.firstIndex(where: { $0.index == step.stepIndex || $0.sourceLine == step.sourceLine || $0.elementID == step.bpmnElementID }) {
                        selectStep(index: sIdx)
                    }
                    return
                }
            }
        }
    }

    public var linkedRepoAliases: [String] {
        workspaceLintConfig.linkedRepos.keys.sorted()
    }
}
