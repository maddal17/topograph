import AppKit
import Foundation
import TopographCore

public struct NewProjectLinkedRepoDraft: Identifiable, Sendable, Equatable {
    public let id: UUID
    public var alias: String
    public var path: String

    public init(id: UUID = UUID(), alias: String = "", path: String = "") {
        self.id = id
        self.alias = alias
        self.path = path
    }
}

public enum CommentTrayFilter: String, CaseIterable, Identifiable, Sendable {
    case open = "Open"
    case all = "All"
    case resolved = "Resolved"

    public var id: String { rawValue }
}

public struct InlineCommentDraft: Sendable, Equatable {
    public let filePath: String
    public let targetKind: ReviewTargetKind
    public let targetAnchor: String
    public let sourceLine: Int?
    public var body: String

    public init(
        filePath: String,
        targetKind: ReviewTargetKind,
        targetAnchor: String,
        sourceLine: Int? = nil,
        body: String = ""
    ) {
        self.filePath = filePath
        self.targetKind = targetKind
        self.targetAnchor = targetAnchor
        self.sourceLine = sourceLine
        self.body = body
    }
}

extension StudioViewModel {
    // MARK: - New Git Project Creation & AI Onboarding

    public func openNewProjectSheet() {
        let existingParent = newProjectParentPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let parentURL = existingParent.isEmpty
            ? WorkspaceProjectBlueprint.defaultParentDirectoryURL()
            : URL(fileURLWithPath: existingParent, isDirectory: true)
        let defaults = WorkspaceProjectBlueprint.randomDefaults(parentDirectoryURL: parentURL)
        newProjectName = defaults.projectName
        newProjectFolderName = defaults.folderName
        newProjectParentPath = defaults.parentDirectoryURL.path
        newProjectIssuePrefix = defaults.issueIDPrefix
        newProjectBaseBranch = defaults.defaultBaseBranch
        newProjectGoal = ""
        newProjectModulesText = ""
        newProjectLinkedRepos = []
        newProjectEnableDesignCode = true
        newProjectIncludeStarterDiagram = true
        newProjectOpenAIChat = true
        newProjectErrorMessage = nil
        isCreatingProject = false
        isNewProjectSheetPresented = true
    }

    public func randomizeNewProjectDefaults() {
        let parentURL = newProjectParentPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? WorkspaceProjectBlueprint.defaultParentDirectoryURL()
            : URL(fileURLWithPath: newProjectParentPath, isDirectory: true)
        let defaults = WorkspaceProjectBlueprint.randomDefaults(parentDirectoryURL: parentURL)
        newProjectName = defaults.projectName
        newProjectFolderName = defaults.folderName
        newProjectIssuePrefix = defaults.issueIDPrefix
    }

    public func chooseNewProjectParentDirectory() {
        let panel = NSOpenPanel()
        panel.title = "Choose Parent Folder for New Git Project"
        panel.prompt = "Select"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if !newProjectParentPath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: newProjectParentPath, isDirectory: true)
        }
        if panel.runModal() == .OK, let url = panel.url {
            newProjectParentPath = url.standardizedFileURL.path
        }
    }

    public func addNewProjectLinkedRepo(alias: String = "", path: String = "") {
        newProjectLinkedRepos.append(NewProjectLinkedRepoDraft(alias: alias, path: path))
    }

    public func pickNewProjectLinkedRepoFolder(id: UUID) {
        let panel = NSOpenPanel()
        panel.title = "Select Linked Code Repository"
        panel.prompt = "Link"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url,
           let idx = newProjectLinkedRepos.firstIndex(where: { $0.id == id }) {
            let std = url.standardizedFileURL
            newProjectLinkedRepos[idx].path = std.path
            if newProjectLinkedRepos[idx].alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                newProjectLinkedRepos[idx].alias = WorkspaceProjectBlueprint.slugifyFolderName(std.lastPathComponent)
            }
        }
    }

    public func createGitProjectFromSheet() {
        let parentStr = newProjectParentPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let parentURL = parentStr.isEmpty
            ? WorkspaceProjectBlueprint.defaultParentDirectoryURL()
            : URL(fileURLWithPath: (parentStr as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
        let folderSlug = WorkspaceProjectBlueprint.slugifyFolderName(
            newProjectFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? newProjectName
                : newProjectFolderName
        )
        let modules = WorkspaceProjectBlueprint.parseModulesList(newProjectModulesText)
        var linkedMap: [String: String] = [:]
        for item in newProjectLinkedRepos {
            let alias = item.alias.trimmingCharacters(in: .whitespacesAndNewlines)
            let path = item.path.trimmingCharacters(in: .whitespacesAndNewlines)
            if !alias.isEmpty && !path.isEmpty {
                linkedMap[alias] = path
            }
        }

        let options = WorkspaceProjectOptions(
            projectName: newProjectName,
            folderName: folderSlug,
            parentDirectoryURL: parentURL,
            issueIDPrefix: newProjectIssuePrefix,
            defaultBaseBranch: newProjectBaseBranch,
            projectGoal: newProjectGoal,
            initialModules: modules,
            linkedRepos: linkedMap,
            enableDesignCodeLint: newProjectEnableDesignCode,
            includeStarterDiagram: newProjectIncludeStarterDiagram
        )

        let openChat = newProjectOpenAIChat
        let goalCopy = newProjectGoal.trimmingCharacters(in: .whitespacesAndNewlines)
        newProjectErrorMessage = nil
        isCreatingProject = true

        Task { [weak self] in
            let outcome: Result<WorkspaceProjectCreationResult, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    return .success(try WorkspaceProjectScaffolder.createProject(options))
                } catch {
                    return .failure(error)
                }
            }.value

            guard let self else { return }
            self.isCreatingProject = false
            switch outcome {
            case .success(let result):
                self.isNewProjectSheetPresented = false
                self.openFolder(at: result.projectURL, autoSelectFirstDiagramIfCleanUntitled: false)
                self.openFile(at: result.readmeURL, historyBehavior: .preserve, asPreview: false)
                if openChat {
                    self.isProjectOnboardingActive = true
                    self.isBranchChatVisible = true
                    if !goalCopy.isEmpty {
                        self.branchChatComposerText = "Set up this project based on this description:\n\(goalCopy)"
                    }
                    self.loadBranchChatsForCurrentBranch()
                }
                self.showTransientStatus("Created Git project \(result.projectURL.lastPathComponent)")
            case .failure(let err):
                self.newProjectErrorMessage = err.localizedDescription
            }
        }
    }

    public func activateProjectOnboardingInChat() {
        isBranchChatVisible = true
        isProjectOnboardingActive = true
        loadBranchChatsForCurrentBranch()
    }

    // MARK: - Branch Identity & Compare vs Base

    public var isOnBaseBranch: Bool {
        guard isGitRepository, !gitSnapshot.isDetachedHead else { return false }
        return gitSnapshot.branchName == gitSnapshot.baseBranchName
    }

    public var currentBranchDisplayTitle: String {
        guard isGitRepository else { return "" }
        if gitSnapshot.isDetachedHead {
            return "Detached @ \(gitSnapshot.branchName)"
        }
        return BranchNamingHelper.displayTitle(
            forBranchName: gitSnapshot.branchName,
            description: gitSnapshot.currentBranchDescription
        )
    }

    public var canCompareActiveFileWithBaseBranch: Bool {
        guard isGitRepository,
              !isOnBaseBranch,
              let fileURL = currentFileURL,
              documentMode.supportsCompareMode,
              let repoRoot = gitSnapshot.repoRootURL,
              GitService.relativePath(for: fileURL, repoRootURL: repoRoot) != nil else {
            return false
        }
        return true
    }

    public func compareActiveFileWithBaseBranch() {
        guard let repoRoot = gitSnapshot.repoRootURL,
              let fileURL = currentFileURL,
              let rel = GitService.relativePath(for: fileURL, repoRootURL: repoRoot) else {
            showTransientStatus("Open a file inside the Git repository first", isWarning: true)
            return
        }
        let base = gitSnapshot.baseBranchName
        let baseContent = GitService.fileContentAtRevision(revision: base, relativePath: rel, repoRootURL: repoRoot) ?? ""
        enterCompareMode(
            baseDescriptor: CompareSideDescriptor(
                kind: .gitRevision,
                label: "\(rel) (\(base))",
                fileURL: fileURL,
                canonicalPath: WorkspaceScanner.canonicalPath(for: fileURL)
            ),
            targetDescriptor: CompareSideDescriptor(
                kind: .activeDocument,
                label: "\(rel) (\(gitSnapshot.branchName))",
                fileURL: fileURL,
                canonicalPath: WorkspaceScanner.canonicalPath(for: fileURL)
            ),
            baseSource: baseContent,
            targetSource: sourceCode,
            baseFileURL: fileURL,
            targetFileURL: fileURL,
            documentMode: documentMode
        )
    }

    public func openBranchManager(focusCreate: Bool = false) {
        branchManagerErrorMessage = nil
        pendingMergeBranch = nil
        isBranchManagerPresented = true
        if isGitRepository {
            refreshGitStatus()
        }
    }

    public func createFeatureBranchFromManager() {
        if isBranchChatStreaming {
            branchManagerErrorMessage = "Stop the active Branch Chat turn before changing branches."
            return
        }
        guard let repoRoot = gitSnapshot.repoRootURL else { return }
        branchManagerErrorMessage = nil
        let issueID = newBranchIssueID
        let summary = newBranchSummary
        let base = gitSnapshot.baseBranchName
        let openChat = newBranchAutoOpenChat
        let agent = branchChatSelectedAgent
        isRunningGitAction = true

        Task { [weak self] in
            let outcome: Result<GitBranchInfo, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let info = try GitService.createFeatureBranch(
                        issueID: issueID,
                        summary: summary,
                        baseBranch: base,
                        checkout: true,
                        repoRootURL: repoRoot
                    )
                    return .success(info)
                } catch {
                    return .failure(error)
                }
            }.value

            guard let self else { return }
            self.isRunningGitAction = false
            switch outcome {
            case .success(let info):
                self.newBranchIssueID = ""
                self.newBranchSummary = ""
                self.isBranchManagerPresented = false
                self.refreshGitStatus()
                self.loadBranchChatsForCurrentBranch(defaultAgent: agent)
                if openChat {
                    self.isBranchChatVisible = true
                }
                self.showTransientStatus("Switched to \(info.displayTitle)")
            case .failure(let err):
                self.branchManagerErrorMessage = err.localizedDescription
            }
        }
    }

    public func mergeFeatureBranch(source: GitBranchInfo, squash: Bool, deleteSource: Bool) {
        if isBranchChatStreaming {
            branchManagerErrorMessage = "Stop the active Branch Chat turn before merging branches."
            return
        }
        guard let repoRoot = gitSnapshot.repoRootURL else { return }
        branchManagerErrorMessage = nil
        let target = gitSnapshot.baseBranchName
        isRunningGitAction = true
        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                GitService.mergeBranch(
                    sourceBranch: source.name,
                    into: target,
                    squash: squash,
                    deleteSource: deleteSource,
                    repoRootURL: repoRoot
                )
            }.value
            guard let self else { return }
            self.isRunningGitAction = false
            if res.succeeded {
                self.pendingMergeBranch = nil
                self.isBranchManagerPresented = false
                self.refreshGitStatus()
                self.reloadActiveFileFromDiskIfClean()
                self.loadBranchChatsForCurrentBranch()
                self.showTransientStatus("Merged \(source.displayTitle) into \(target)")
            } else {
                self.branchManagerErrorMessage = res.displayMessage
            }
        }
    }

    public func deleteFeatureBranch(_ branch: GitBranchInfo, force: Bool = false) {
        if isBranchChatStreaming {
            branchManagerErrorMessage = "Stop the active Branch Chat turn before deleting branches."
            return
        }
        guard let repoRoot = gitSnapshot.repoRootURL else { return }
        branchManagerErrorMessage = nil
        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                GitService.deleteBranch(branch.name, force: force, repoRootURL: repoRoot)
            }.value
            guard let self else { return }
            if res.succeeded {
                self.refreshGitStatus()
                self.showTransientStatus("Deleted branch \(branch.displayTitle)")
            } else {
                self.branchManagerErrorMessage = res.displayMessage
            }
        }
    }

    public func openReviewCount(forRelativePath relPath: String) -> Int {
        openReviewCountsByRelativePath[relPath] ?? 0
    }

    public var totalOpenWorkspaceReviews: Int {
        totalOpenReviewsCached
    }

    // MARK: - Branch Diff Review Mode (PR-style multi-file review vs base)

    public func startBranchDiffReview() {
        guard isGitRepository, let repoRoot = gitSnapshot.repoRootURL else {
            showTransientStatus("Open a Git workspace to review branch changes", isWarning: true)
            return
        }
        let base = gitSnapshot.baseBranchName
        let files: [GitCommitFileChange]
        if isOnBaseBranch {
            files = gitSnapshot.changes.compactMap { ch in
                guard FileManager.default.fileExists(atPath: ch.fullURL.path) else { return nil }
                return GitCommitFileChange(
                    status: ch.effectiveStatus,
                    relativePath: ch.relativePath,
                    originalRelativePath: ch.originalRelativePath,
                    fullURL: ch.fullURL,
                    isPlantUMLFile: ch.isPlantUMLFile,
                    isBPMNFile: ch.isBPMNFile
                )
            }
        } else {
            files = GitService.changedFilesAgainstBase(baseBranch: base, repoRootURL: repoRoot)
                .filter { FileManager.default.fileExists(atPath: $0.fullURL.path) }
        }
        guard !files.isEmpty else {
            showTransientStatus("No changed files vs \(base)")
            return
        }
        branchReviewFiles = files
        isBranchReviewModeActive = true
        branchReviewNavigate(to: 0)
    }

    public func branchReviewNavigate(to index: Int) {
        guard !branchReviewFiles.isEmpty else { return }
        let clamped = max(0, min(branchReviewFiles.count - 1, index))
        branchReviewIndex = clamped
        let file = branchReviewFiles[clamped]
        if !confirmDiscardIfDirty() { return }
        openFile(at: file.fullURL, historyBehavior: .preserve, asPreview: true)
        if !isOnBaseBranch && documentMode.supportsCompareMode {
            compareActiveFileWithBaseBranch()
        } else if isOnBaseBranch && canCompareActiveWithGitHead {
            compareActiveWithGitHead()
        } else if isCompareModeActive {
            exitCompareMode()
        }
    }

    public func branchReviewNext() {
        guard !branchReviewFiles.isEmpty else { return }
        branchReviewNavigate(to: (branchReviewIndex + 1) % branchReviewFiles.count)
    }

    public func branchReviewPrevious() {
        guard !branchReviewFiles.isEmpty else { return }
        branchReviewNavigate(to: (branchReviewIndex - 1 + branchReviewFiles.count) % branchReviewFiles.count)
    }

    public func exitBranchDiffReview() {
        isBranchReviewModeActive = false
        branchReviewFiles = []
        branchReviewIndex = 0
        if isCompareModeActive {
            exitCompareMode()
        }
    }

    public func sendBranchReviewToChat() {
        let base = gitSnapshot.baseBranchName
        let fileList = branchReviewFiles.map(\.relativePath).joined(separator: ", ")
        let openCount = totalOpenWorkspaceReviews
        var prompt = "Review all \(branchReviewFiles.count) changed file(s) on this branch relative to `\(base)`: \(fileList). Summarize architectural changes, risks, drift, and concrete improvements."
        if openCount > 0 {
            prompt += " Also incorporate the \(openCount) open review comment(s)."
        }
        if !isBranchChatVisible {
            isBranchChatVisible = true
            loadBranchChatsForCurrentBranch()
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            self?.sendBranchChatPrompt(prompt)
        }
    }

    // MARK: - Live Branch-Scoped AI Chat (1 Branch = 1 Primary Chat)

    public func toggleBranchChat() {
        isBranchChatVisible.toggle()
        if !isBranchChatVisible {
            isBranchChatFullScreen = false
        } else {
            loadBranchChatsForCurrentBranch()
        }
    }

    public func toggleBranchChatFullScreen() {
        if !isBranchChatVisible {
            isBranchChatVisible = true
            isBranchChatFullScreen = true
            loadBranchChatsForCurrentBranch()
        } else {
            isBranchChatFullScreen.toggle()
        }
    }

    public func openBranchChat(fullScreen: Bool) {
        isBranchChatVisible = true
        isBranchChatFullScreen = fullScreen
        if activeBranchChat == nil {
            loadBranchChatsForCurrentBranch()
        }
    }

    public func attachFileToBranchChat(_ relPath: String) {
        let trimmed = relPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !branchChatAttachedFiles.contains(trimmed) else { return }
        branchChatAttachedFiles.append(trimmed)
    }

    public func removeAttachedFileFromBranchChat(_ relPath: String) {
        branchChatAttachedFiles.removeAll { $0 == relPath }
    }

    public func openWorkspaceFileFromChat(_ rawPath: String, inSplit: Bool = false) {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let fm = FileManager.default
        let resolvedURL: URL?
        if trimmed.hasPrefix("/"), fm.fileExists(atPath: trimmed) {
            resolvedURL = URL(fileURLWithPath: trimmed).standardizedFileURL
        } else if let wsURL = workspaceFolderURL,
                  fm.fileExists(atPath: wsURL.appendingPathComponent(trimmed).path) {
            resolvedURL = wsURL.appendingPathComponent(trimmed).standardizedFileURL
        } else if let repoRoot = gitSnapshot.repoRootURL,
                  fm.fileExists(atPath: repoRoot.appendingPathComponent(trimmed).path) {
            resolvedURL = repoRoot.appendingPathComponent(trimmed).standardizedFileURL
        } else {
            resolvedURL = nil
        }

        guard let targetURL = resolvedURL else {
            showTransientStatus("File not found: \(trimmed)", isWarning: true)
            return
        }

        if isBranchChatFullScreen {
            isBranchChatFullScreen = false
        }
        if inSplit {
            openInSecondarySplit(targetURL)
        } else {
            openFile(at: targetURL, historyBehavior: .preserve, asPreview: true)
        }
    }

    public func clearActiveBranchChatMessages() {
        guard !isBranchChatStreaming, var chat = activeBranchChat else { return }
        AgentTraceStore.shared.clearMessages(forChatID: chat.chatID)
        chat.externalSessionID = nil
        activeBranchChat = chat
        branchChatMessages = []
        branchChatLastError = nil
        if let idx = branchChats.firstIndex(where: { $0.chatID == chat.chatID }) {
            branchChats[idx] = chat
        }
        showTransientStatus("Cleared chat conversation")
    }

    public func deleteSecondaryBranchChat(_ chat: BranchChatThread) {
        guard !chat.isPrimary, !isBranchChatStreaming else { return }
        AgentTraceStore.shared.deleteChat(chatID: chat.chatID)
        branchChats.removeAll { $0.chatID == chat.chatID }
        if activeBranchChat?.chatID == chat.chatID {
            if let primary = branchChats.first(where: \.isPrimary) ?? branchChats.first {
                selectBranchChat(primary)
            } else {
                activeBranchChat = nil
                branchChatMessages = []
            }
        }
    }

    public func retryBranchChatTurn(assistantMessageID: String) {
        guard !isBranchChatStreaming,
              let aIdx = branchChatMessages.firstIndex(where: { $0.messageID == assistantMessageID }),
              let uMsg = branchChatMessages[..<aIdx].last(where: { $0.role == "user" }) else {
            return
        }
        sendBranchChatPrompt(uMsg.text, clearComposer: false)
    }

    public var activeAgentModelOptions: [AgentModelOption] {
        availableModelsByAgent[branchChatSelectedAgent] ?? BranchChatEngine.defaultModelOptions(for: branchChatSelectedAgent)
    }

    public var activeModelDisplayName: String {
        if branchChatSelectedModel.isEmpty {
            return "Default"
        }
        return activeAgentModelOptions.first(where: { $0.id == branchChatSelectedModel })?.displayName ?? branchChatSelectedModel
    }

    public func refreshAvailableChatModels(force: Bool = false) {
        guard !isLoadingBranchChatModels else { return }
        if !force && hasLoadedLiveAgyModels { return }
        isLoadingBranchChatModels = true
        Task { [weak self] in
            let models = await Task.detached(priority: .utility) {
                BranchChatEngine.fetchAvailableModels(for: .antigravity)
            }.value
            guard let self else { return }
            self.availableModelsByAgent[.antigravity] = models
            self.hasLoadedLiveAgyModels = true
            self.isLoadingBranchChatModels = false
        }
    }

    public func loadBranchChatsForCurrentBranch(defaultAgent: AgentKind? = nil) {
        guard let repoRoot = gitSnapshot.repoRootURL ?? workspaceFolderURL else {
            branchChats = []
            activeBranchChat = nil
            branchChatMessages = []
            return
        }
        let branch = isGitRepository ? gitSnapshot.branchName : "workspace"
        let display = isGitRepository ? currentBranchDisplayTitle : repoRoot.lastPathComponent
        let preferredAgent = defaultAgent ?? branchChatSelectedAgent
        let preferredModel = branchChatSelectedModel.isEmpty ? nil : branchChatSelectedModel

        branchChatLoadTask?.cancel()
        let repoPath = repoRoot.path
        branchChatLoadTask = Task { [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) { () -> ([BranchChatThread], BranchChatThread, [BranchChatMessage]) in
                let store = AgentTraceStore.shared
                let primary = store.primaryOrCreateChat(
                    repoPath: repoPath,
                    branchName: branch,
                    defaultAgent: preferredAgent,
                    defaultModel: preferredModel,
                    title: display
                )
                let all = store.chats(repoPath: repoPath, branchName: branch)
                let msgs = store.messages(forChatID: primary.chatID)
                return (all, primary, msgs)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.branchChats = loaded.0
            self.activeBranchChat = loaded.1
            self.branchChatSelectedAgent = loaded.1.agent
            self.branchChatSelectedModel = loaded.1.model ?? ""
            self.branchChatSelectedMode = loaded.1.mode
            self.branchChatMessages = loaded.2
            if loaded.1.agent == .antigravity {
                self.refreshAvailableChatModels(force: false)
            }
        }
    }

    public func selectBranchChat(_ chat: BranchChatThread) {
        activeBranchChat = chat
        branchChatSelectedAgent = chat.agent
        branchChatSelectedModel = chat.model ?? ""
        branchChatSelectedMode = chat.mode
        if chat.agent == .antigravity {
            refreshAvailableChatModels(force: false)
        }
        branchChatLoadTask?.cancel()
        let chatID = chat.chatID
        branchChatLoadTask = Task { [weak self] in
            let msgs = await Task.detached(priority: .userInitiated) {
                AgentTraceStore.shared.messages(forChatID: chatID)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.branchChatMessages = msgs
        }
    }

    public func createNewSecondaryBranchChat() {
        guard let repoRoot = gitSnapshot.repoRootURL ?? workspaceFolderURL else { return }
        let branch = isGitRepository ? gitSnapshot.branchName : "workspace"
        let count = branchChats.count + 1
        let agent = branchChatSelectedAgent
        let model = branchChatSelectedModel.isEmpty ? nil : branchChatSelectedModel
        let chat = AgentTraceStore.shared.createSecondaryChat(
            repoPath: repoRoot.path,
            branchName: branch,
            agent: agent,
            model: model,
            title: "Chat #\(count)"
        )
        branchChats.append(chat)
        selectBranchChat(chat)
    }

    public func updateActiveChatAgent(_ agent: AgentKind) {
        branchChatSelectedAgent = agent
        let validOptions = availableModelsByAgent[agent] ?? BranchChatEngine.defaultModelOptions(for: agent)
        let shouldResetModel = !branchChatSelectedModel.isEmpty && !validOptions.contains(where: { $0.id == branchChatSelectedModel })
        if shouldResetModel {
            branchChatSelectedModel = ""
        }
        if agent == .antigravity {
            refreshAvailableChatModels(force: false)
        }
        guard var chat = activeBranchChat else { return }
        if chat.agent != agent || shouldResetModel {
            chat.agent = agent
            if shouldResetModel {
                chat.model = nil
            }
            chat.externalSessionID = nil
            activeBranchChat = chat
            AgentTraceStore.shared.updateChatMetadata(
                chatID: chat.chatID,
                agent: agent,
                model: shouldResetModel ? "" : nil,
                mode: chat.mode,
                externalSessionID: ""
            )
            if let idx = branchChats.firstIndex(where: { $0.chatID == chat.chatID }) {
                branchChats[idx] = chat
            }
        }
    }

    public func updateActiveChatModel(_ modelID: String) {
        let trimmed = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        branchChatSelectedModel = trimmed
        guard var chat = activeBranchChat else { return }
        chat.model = trimmed.isEmpty ? nil : trimmed
        activeBranchChat = chat
        if let idx = branchChats.firstIndex(where: { $0.chatID == chat.chatID }) {
            branchChats[idx] = chat
        }
        AgentTraceStore.shared.updateChatMetadata(chatID: chat.chatID, model: trimmed)
    }

    public func updateActiveChatMode(_ mode: BranchChatMode) {
        branchChatSelectedMode = mode
        guard var chat = activeBranchChat else { return }
        chat.mode = mode
        activeBranchChat = chat
        AgentTraceStore.shared.updateChatMetadata(chatID: chat.chatID, mode: mode)
    }

    public func cancelActiveBranchChatTurn() {
        branchChatEngine.cancelActiveRun()
        isBranchChatStreaming = false
    }

    public func sendBranchChatPrompt(
        _ rawPrompt: String,
        includeActiveFile: Bool? = nil,
        displayText: String? = nil,
        attachedContextOverride: String? = nil,
        clearComposer: Bool = true
    ) {
        let prompt = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isBranchChatStreaming else { return }
        guard let wsURL = workspaceFolderURL ?? gitSnapshot.repoRootURL else {
            branchChatLastError = "Open a workspace folder before starting a branch chat."
            return
        }

        // Ensure we have an active chat thread for this branch
        let repoRoot = gitSnapshot.repoRootURL ?? wsURL
        let branch = isGitRepository ? gitSnapshot.branchName : "workspace"
        let display = isGitRepository ? currentBranchDisplayTitle : wsURL.lastPathComponent
        let store = AgentTraceStore.shared
        let chat: BranchChatThread
        if let existing = activeBranchChat, existing.branchName == branch {
            chat = existing
        } else {
            chat = store.primaryOrCreateChat(repoPath: repoRoot.path, branchName: branch, defaultAgent: branchChatSelectedAgent, title: display)
            activeBranchChat = chat
            branchChats = store.chats(repoPath: repoRoot.path, branchName: branch)
        }

        let extraAttached = branchChatAttachedFiles
        branchChatLastError = nil
        if clearComposer {
            branchChatComposerText = ""
            branchChatAttachedFiles = []
        }

        let useActiveFile = includeActiveFile ?? branchChatIncludeActiveFile
        let activeRel: String?
        if useActiveFile, let fileURL = currentFileURL {
            activeRel = GitService.relativePath(for: fileURL, repoRootURL: repoRoot) ?? fileURL.lastPathComponent
        } else {
            activeRel = nil
        }

        var contextParts: [String] = []
        if let activeRel { contextParts.append(activeRel) }
        for f in extraAttached where f != activeRel { contextParts.append(f) }
        if let override = attachedContextOverride, !override.isEmpty {
            contextParts.append(override)
        }
        let bubbleContext: String? = contextParts.isEmpty ? nil : contextParts.joined(separator: " · ")

        let effectivePrompt: String
        if !extraAttached.isEmpty {
            effectivePrompt = "Attached files: \(extraAttached.joined(separator: ", "))\n\n\(prompt)"
        } else {
            effectivePrompt = prompt
        }

        let userMsg = BranchChatMessage(
            chatID: chat.chatID,
            role: "user",
            text: displayText ?? prompt,
            attachedContext: bubbleContext,
            status: "done"
        )
        let assistantMsgID = UUID().uuidString
        let assistantMsg = BranchChatMessage(
            messageID: assistantMsgID,
            chatID: chat.chatID,
            role: "assistant",
            text: "",
            status: "streaming"
        )

        branchChatMessages.append(userMsg)
        branchChatMessages.append(assistantMsg)
        store.upsertMessage(userMsg)
        store.upsertMessage(assistantMsg)
        isBranchChatStreaming = true

        // Build branch context preamble
        let changedFiles = isGitRepository && !isOnBaseBranch
            ? GitService.changedFilesAgainstBase(baseBranch: gitSnapshot.baseBranchName, repoRootURL: repoRoot).map(\.relativePath)
            : gitSnapshot.changes.map(\.relativePath)
        let openReviews = ReviewAnnotationStore(workspaceURL: wsURL)
            .threads(status: .open, includeGhosts: false)
            .map { "[\($0.id)] \($0.filePath) (\($0.targetAnchor)): \($0.messages.first?.body ?? "")" }
        let onboardingActive = isProjectOnboardingActive
        let preamble = BranchChatEngine.buildContextPreamble(
            branchName: branch,
            branchDisplayTitle: display,
            baseBranch: gitSnapshot.baseBranchName,
            changedFiles: changedFiles,
            activeFile: activeRel,
            linkedRepos: workspaceLintConfig.linkedRepos,
            openReviewSummary: openReviews,
            projectOnboardingMode: onboardingActive
        )
        if onboardingActive {
            isProjectOnboardingActive = false
        }
        let linkedPaths = LinkedRepoResolver.resolveRepos(workspaceURL: wsURL, config: workspaceLintConfig, inspectGit: false)
            .filter(\.exists)
            .map(\.resolvedPath)

        let engine = branchChatEngine
        let agent = branchChatSelectedAgent
        let model = branchChatSelectedModel.isEmpty ? nil : branchChatSelectedModel
        let mode = branchChatSelectedMode
        let extSession = (chat.externalSessionID?.isEmpty == false) ? chat.externalSessionID : nil
        let chatID = chat.chatID

        let onEvent: @Sendable (BranchChatStreamEvent) -> Void = { [weak self] event in
            Task { @MainActor in
                self?.handleBranchChatStreamEvent(event, chatID: chatID, messageID: assistantMsgID)
            }
        }

        Task {
            await engine.sendTurn(
                agent: agent,
                mode: mode,
                prompt: effectivePrompt,
                contextPreamble: preamble,
                externalSessionID: extSession,
                workspaceURL: wsURL,
                linkedRepoPaths: linkedPaths,
                model: model,
                onEvent: onEvent
            )
        }
    }

    private func handleBranchChatStreamEvent(_ event: BranchChatStreamEvent, chatID: String, messageID: String) {
        if let idx = branchChatMessages.firstIndex(where: { $0.messageID == messageID }) {
            switch event {
            case .sessionIdentified(let sid):
                if var chat = activeBranchChat, chat.chatID == chatID, chat.externalSessionID != sid {
                    chat.externalSessionID = sid
                    activeBranchChat = chat
                    AgentTraceStore.shared.updateChatMetadata(chatID: chatID, externalSessionID: sid)
                }
            case .textDelta(let delta):
                branchChatMessages[idx].text += delta
            case .toolEvent(let te):
                branchChatMessages[idx].toolEvents.append(te)
                reloadActiveFileFromDiskIfClean()
            case .completed(let finalText, let durationMs, let errorMessage):
                if branchChatMessages[idx].text.isEmpty, let ft = finalText, !ft.isEmpty {
                    branchChatMessages[idx].text = ft
                }
                branchChatMessages[idx].durationMs = durationMs
                branchChatMessages[idx].status = (errorMessage == nil) ? "done" : "error"
                if let errorMessage {
                    branchChatLastError = errorMessage
                    if branchChatMessages[idx].text.isEmpty {
                        branchChatMessages[idx].text = errorMessage
                    }
                }
                isBranchChatStreaming = false
                AgentTraceStore.shared.upsertMessage(branchChatMessages[idx])
                refreshGitStatus()
                refreshReviewThreads()
                reloadActiveFileFromDiskIfClean()
            }
            return
        }

        // User switched chat/branch while a turn was streaming — keep metadata & streaming flag consistent.
        switch event {
        case .sessionIdentified(let sid):
            AgentTraceStore.shared.updateChatMetadata(chatID: chatID, externalSessionID: sid)
        case .completed(let finalText, let durationMs, let errorMessage):
            isBranchChatStreaming = false
            let store = AgentTraceStore.shared
            if var persisted = store.messages(forChatID: chatID).first(where: { $0.messageID == messageID }) {
                if persisted.text.isEmpty, let ft = finalText, !ft.isEmpty {
                    persisted.text = ft
                } else if persisted.text.isEmpty, let errorMessage {
                    persisted.text = errorMessage
                }
                persisted.durationMs = durationMs
                persisted.status = (errorMessage == nil) ? "done" : "error"
                store.upsertMessage(persisted)
            }
            if let errorMessage {
                branchChatLastError = errorMessage
            }
            refreshGitStatus()
            refreshReviewThreads()
            reloadActiveFileFromDiskIfClean()
        case .textDelta, .toolEvent:
            break
        }
    }

    public func askBranchChatAbout(prompt: String) {
        if !isBranchChatVisible {
            isBranchChatVisible = true
            loadBranchChatsForCurrentBranch()
        }
        Task { @MainActor [weak self] in
            // Allow chat thread load if freshly opened
            try? await Task.sleep(nanoseconds: 120_000_000)
            self?.sendBranchChatPrompt(prompt)
        }
    }

    // MARK: - Unified Inline Commenting (Pending Queue + Send Now + Batch Send)

    public var pendingUnsentCommentCount: Int {
        workspacePendingComments.filter { !sentPendingCommentIDs.contains($0.id) }.count
    }

    public var sentAwaitingCommentCount: Int {
        workspacePendingComments.filter { sentPendingCommentIDs.contains($0.id) }.count
    }

    public var resolvedCommentCount: Int {
        workspaceAllComments.filter { $0.status == .resolved || $0.status == .dismissed }.count
    }

    public var filteredDrawerComments: [ReviewAnnotationThread] {
        switch commentTrayFilter {
        case .open:
            return workspaceAllComments.filter { $0.status == .open && !$0.isGhostSuggestion }
        case .resolved:
            return workspaceAllComments.filter { $0.status == .resolved || $0.status == .dismissed }
        case .all:
            return workspaceAllComments.filter { !$0.isGhostSuggestion }
        }
    }

    public var activeFileCommentsJSON: String {
        guard let fileURL = currentFileURL else { return "[]" }
        let threads: [ReviewAnnotationThread]
        if let wsURL = workspaceFolderURL {
            let rel = ReviewAnnotationStore(workspaceURL: wsURL).relativePath(for: fileURL)
            threads = workspaceAllComments.filter { $0.filePath == rel && !$0.isGhostSuggestion }
        } else {
            let name = fileURL.lastPathComponent
            threads = ephemeralPendingComments.filter { $0.filePath == name || $0.filePath == "active diagram" }
        }
        let payload: [[String: Any]] = threads.map { t in
            let state: String
            if t.status == .resolved || t.status == .dismissed {
                state = "resolved"
            } else if sentPendingCommentIDs.contains(t.id) {
                state = "sent"
            } else {
                state = "pending"
            }
            return [
                "id": t.id,
                "kind": t.targetKind.rawValue,
                "kindLabel": t.targetKind == .file ? "Document" : t.targetKind.displayName,
                "targetAnchor": t.targetAnchor,
                "status": t.status.rawValue,
                "state": state,
                "messages": t.messages.map { [
                    "author": $0.author,
                    "body": $0.body,
                    "createdAt": $0.createdAt
                ] }
            ]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.withoutEscapingSlashes]),
              let str = String(data: data, encoding: .utf8) else { return "[]" }
        return str
    }

    public func beginWholeFileComment() {
        let name = currentFileURL?.lastPathComponent ?? defaultUntitledFilename
        beginInlineComment(kind: .file, anchor: name, sourceLine: nil)
    }

    public func handleMarkdownCommentAction(action: String, threadID: String) {
        guard let thread = workspaceAllComments.first(where: { $0.id == threadID }) else { return }
        switch action {
        case "send":
            sendSinglePendingCommentNow(thread)
        case "resolve":
            resolveReviewThread(threadID: threadID)
        case "reopen":
            reopenReviewThread(threadID: threadID)
        case "delete":
            deleteCommentThread(threadID)
        default:
            break
        }
    }

    public func deleteCommentThread(_ threadID: String) {
        if let wsURL = workspaceFolderURL {
            let store = ReviewAnnotationStore(workspaceURL: wsURL)
            _ = try? store.deleteThread(threadID: threadID)
            fileWatcher.acknowledgeReviewsOnDisk(workspaceURL: wsURL)
            refreshReviewThreads()
            refreshGitStatus()
        } else {
            ephemeralPendingComments.removeAll { $0.id == threadID }
            refreshReviewThreads()
        }
        excludedPendingCommentIDs.remove(threadID)
        sentPendingCommentIDs.remove(threadID)
    }

    public func cleanResolvedCommentsFromGit() {
        guard let wsURL = workspaceFolderURL else { return }
        let store = ReviewAnnotationStore(workspaceURL: wsURL)
        let removed = (try? store.pruneResolvedThreads()) ?? 0
        fileWatcher.acknowledgeReviewsOnDisk(workspaceURL: wsURL)
        refreshReviewThreads()
        refreshGitStatus()
        if removed > 0 {
            showTransientStatus("Removed \(removed) resolved comment\(removed == 1 ? "" : "s") from .topograph/reviews.json")
        } else {
            showTransientStatus("No resolved comments to clean")
        }
    }

    public var selectedPendingComments: [ReviewAnnotationThread] {
        workspacePendingComments.filter { !excludedPendingCommentIDs.contains($0.id) }
    }

    public func beginInlineComment(kind: ReviewTargetKind, anchor: String, sourceLine: Int? = nil) {
        let relPath: String
        if let wsURL = workspaceFolderURL, let fileURL = currentFileURL {
            relPath = ReviewAnnotationStore(workspaceURL: wsURL).relativePath(for: fileURL)
        } else {
            relPath = currentFileURL?.lastPathComponent ?? "active diagram"
        }
        inlineCommentDraft = InlineCommentDraft(
            filePath: relPath,
            targetKind: kind,
            targetAnchor: anchor,
            sourceLine: sourceLine,
            body: ""
        )
        isBranchChatVisible = true
        if activeBranchChat == nil {
            loadBranchChatsForCurrentBranch()
        }
    }

    public func cancelInlineCommentDraft() {
        inlineCommentDraft = nil
    }

    public func submitInlineCommentDraft(sendImmediately: Bool) {
        guard let draft = inlineCommentDraft else { return }
        let trimmed = draft.body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let thread: ReviewAnnotationThread
        if let wsURL = workspaceFolderURL {
            let store = ReviewAnnotationStore(workspaceURL: wsURL)
            do {
                thread = try store.addThread(
                    filePath: draft.filePath,
                    targetKind: draft.targetKind,
                    targetAnchor: draft.targetAnchor,
                    body: trimmed,
                    author: currentCommentAuthorName,
                    isGhost: false
                )
                fileWatcher.acknowledgeReviewsOnDisk(workspaceURL: wsURL)
                refreshReviewThreads()
                refreshGitStatus()
            } catch {
                showTransientStatus("Failed to save comment: \(error.localizedDescription)", isWarning: true)
                return
            }
        } else {
            let msg = ReviewAnnotationMessage(author: currentCommentAuthorName, body: trimmed)
            thread = ReviewAnnotationThread(
                filePath: draft.filePath,
                targetKind: draft.targetKind,
                targetAnchor: draft.targetAnchor,
                title: draft.targetAnchor.isEmpty ? "Comment" : draft.targetAnchor,
                status: .open,
                isGhostSuggestion: false,
                messages: [msg]
            )
            ephemeralPendingComments.insert(thread, at: 0)
            workspacePendingComments = ephemeralPendingComments
            workspaceAllComments = ephemeralPendingComments
            markdownFileCommentsRevision &+= 1
        }

        inlineCommentDraft = nil

        if sendImmediately {
            excludedPendingCommentIDs.insert(thread.id)
            sentPendingCommentIDs.insert(thread.id)
            if workspaceFolderURL == nil {
                ephemeralPendingComments.removeAll { $0.id == thread.id }
                workspacePendingComments = ephemeralPendingComments
            }
            sendPendingCommentsToBranchChat(comments: [thread], userNote: "")
        } else {
            excludedPendingCommentIDs.remove(thread.id)
            attachPendingCommentsOnSend = true
            isPendingCommentsExpanded = true
            showTransientStatus("Added pending comment on \(draft.targetAnchor)")
        }
    }

    public func addInspectorComment(body: String, sendImmediately: Bool) {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let relPath: String
        if let wsURL = workspaceFolderURL, let fileURL = currentFileURL {
            relPath = ReviewAnnotationStore(workspaceURL: wsURL).relativePath(for: fileURL)
        } else {
            relPath = currentFileURL?.lastPathComponent ?? "untitled"
        }
        inlineCommentDraft = InlineCommentDraft(
            filePath: relPath,
            targetKind: draftReviewTargetKind,
            targetAnchor: draftReviewTargetAnchor,
            sourceLine: nil,
            body: trimmed
        )
        draftReviewBody = ""
        isBranchChatVisible = true
        submitInlineCommentDraft(sendImmediately: sendImmediately)
    }

    public func togglePendingCommentSelection(_ threadID: String) {
        if excludedPendingCommentIDs.contains(threadID) {
            excludedPendingCommentIDs.remove(threadID)
        } else {
            excludedPendingCommentIDs.insert(threadID)
        }
    }

    public func dismissPendingComment(_ thread: ReviewAnnotationThread) {
        if workspaceFolderURL != nil {
            resolveReviewThread(threadID: thread.id)
        } else {
            ephemeralPendingComments.removeAll { $0.id == thread.id }
            workspacePendingComments = ephemeralPendingComments
        }
        excludedPendingCommentIDs.remove(thread.id)
        sentPendingCommentIDs.remove(thread.id)
    }

    public func jumpToPendingComment(_ thread: ReviewAnnotationThread) {
        if let wsURL = workspaceFolderURL, !thread.filePath.isEmpty {
            let targetURL = wsURL.appendingPathComponent(thread.filePath).standardizedFileURL
            if FileManager.default.fileExists(atPath: targetURL.path),
               currentFileURL?.standardizedFileURL.path != targetURL.path {
                openFile(at: targetURL, historyBehavior: .preserve, asPreview: true)
            }
        }
        if let regex = try? NSRegularExpression(pattern: #"\(Line\s+(\d+)\)"#) {
            let ns = thread.targetAnchor as NSString
            if let match = regex.firstMatch(in: thread.targetAnchor, range: NSRange(location: 0, length: ns.length)),
               let line = Int(ns.substring(with: match.range(at: 1))), line > 0 {
                navigateToSourceLine(line, label: thread.targetAnchor)
                syncStepFromDiagramClick(sourceLine: line, bpmnElementID: nil)
                return
            }
        }
        if documentMode == .markdown && !thread.targetAnchor.isEmpty {
            if !isDiagramVisible {
                isDiagramVisible = true
            }
            markdownScrollTarget = MarkdownScrollTarget(kind: .commentQuote(anchor: thread.targetAnchor, threadID: thread.id))
        }
    }

    public func sendBranchChatComposer() {
        guard !isBranchChatStreaming else { return }
        let userText = branchChatComposerText.trimmingCharacters(in: .whitespacesAndNewlines)
        let attached = attachPendingCommentsOnSend ? selectedPendingComments : []
        guard !userText.isEmpty || !attached.isEmpty else { return }

        if attached.isEmpty {
            sendBranchChatPrompt(userText)
        } else {
            markCommentsDispatched(attached)
            sendPendingCommentsToBranchChat(comments: attached, userNote: userText)
        }
    }

    public func sendSinglePendingCommentNow(_ thread: ReviewAnnotationThread) {
        guard !isBranchChatStreaming else { return }
        markCommentsDispatched([thread])
        sendPendingCommentsToBranchChat(comments: [thread], userNote: "")
    }

    public func sendAllSelectedPendingCommentsNow() {
        guard !isBranchChatStreaming else { return }
        let selected = selectedPendingComments
        guard !selected.isEmpty else {
            showTransientStatus("No pending comments selected", isWarning: true)
            return
        }
        markCommentsDispatched(selected)
        sendPendingCommentsToBranchChat(comments: selected, userNote: "")
    }

    private func markCommentsDispatched(_ comments: [ReviewAnnotationThread]) {
        for c in comments {
            excludedPendingCommentIDs.insert(c.id)
            sentPendingCommentIDs.insert(c.id)
        }
        if workspaceFolderURL == nil {
            let ids = Set(comments.map(\.id))
            ephemeralPendingComments.removeAll { ids.contains($0.id) }
            workspacePendingComments = ephemeralPendingComments
        }
    }

    private func sendPendingCommentsToBranchChat(comments: [ReviewAnnotationThread], userNote: String) {
        let batch = BranchChatEngine.formatCommentBatch(
            userText: userNote,
            comments: comments,
            hasWorkspace: workspaceFolderURL != nil
        )
        let clearComposer = !userNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if !isBranchChatVisible {
            isBranchChatVisible = true
            loadBranchChatsForCurrentBranch()
        }
        if activeBranchChat == nil {
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 120_000_000)
                self?.sendBranchChatPrompt(
                    batch.wirePrompt,
                    displayText: batch.displayText,
                    attachedContextOverride: batch.contextBadge,
                    clearComposer: clearComposer
                )
            }
        } else {
            sendBranchChatPrompt(
                batch.wirePrompt,
                displayText: batch.displayText,
                attachedContextOverride: batch.contextBadge,
                clearComposer: clearComposer
            )
        }
    }

    public func resolveAllOpenReviewsInBranchChat() {
        let openThreads = workspacePendingComments
        guard !openThreads.isEmpty else {
            showTransientStatus("No open comments to send", isWarning: true)
            return
        }
        markCommentsDispatched(openThreads)
        sendPendingCommentsToBranchChat(comments: openThreads, userNote: "")
    }

    public func askBranchChatAboutThread(_ thread: ReviewAnnotationThread) {
        sendSinglePendingCommentNow(thread)
    }

    public func askBranchChatAboutElement(anchor: String) {
        beginInlineComment(kind: .diagramElement, anchor: anchor, sourceLine: nil)
    }

    // MARK: - Git Author, Comment Highlights & Reading Position Resume

    public var currentCommentAuthorName: String {
        if let cached = cachedGitAuthorName, !cached.isEmpty {
            return cached
        }
        let resolved = GitService.currentUserName(repoRootURL: gitSnapshot.repoRootURL)
        cachedGitAuthorName = resolved
        return resolved
    }

    public func toggleDocumentCommentHighlights() {
        showDocumentCommentHighlights.toggle()
        if shouldPersistPreferences {
            userDefaults.set(showDocumentCommentHighlights, forKey: Self.showDocumentCommentHighlightsKey)
        }
    }

    public func recordMarkdownReadingPosition(scrollY: Double, scrollRatio: Double) {
        guard let url = currentFileURL, documentMode == .markdown else { return }
        let canon = WorkspaceScanner.canonicalPath(for: url)
        ReadingPositionStore.shared.savePosition(forCanonicalPath: canon, scrollY: scrollY, scrollRatio: scrollRatio)
    }

    public func recordCodeReadingLine(_ line: Int) {
        guard let url = currentFileURL, line > 0 else { return }
        let canon = WorkspaceScanner.canonicalPath(for: url)
        ReadingPositionStore.shared.savePosition(forCanonicalPath: canon, codeLine: line)
    }

    public func showResumedReadingBanner(_ text: String) {
        resumedReadingBannerText = text
        resumedReadingDismissTask?.cancel()
        resumedReadingDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            self?.resumedReadingBannerText = nil
        }
    }

    public func dismissResumedReadingBanner() {
        resumedReadingDismissTask?.cancel()
        resumedReadingBannerText = nil
    }

    public func scrollResumedReadingToTop() {
        dismissResumedReadingBanner()
        markdownScrollToTopNonce = UUID()
        if let url = currentFileURL {
            ReadingPositionStore.shared.savePosition(
                forCanonicalPath: WorkspaceScanner.canonicalPath(for: url),
                scrollY: 0,
                scrollRatio: 0,
                codeLine: 1
            )
        }
    }

    // MARK: - Interactive Rebase Wizard

    public func openRebaseWizard(forBranch branch: GitBranchInfo? = nil) {
        guard isGitRepository, let repoRoot = gitSnapshot.repoRootURL else {
            showTransientStatus("Open a Git workspace to rebase branches", isWarning: true)
            return
        }
        if isBranchChatStreaming {
            showTransientStatus("Stop the active Branch Chat turn before rebasing", isWarning: true)
            return
        }
        let targetBranchName = branch?.name ?? gitSnapshot.branchName
        let baseBranch = gitSnapshot.baseBranchName
        guard targetBranchName != baseBranch else {
            showTransientStatus("Switch to a feature branch to rebase onto \(baseBranch)", isWarning: true)
            return
        }

        rebaseErrorMessage = nil
        rebaseDropFiles = []
        rebaseAutoStash = false
        isRunningRebaseAction = true
        isRebaseWizardPresented = true

        Task { [weak self] in
            if let branch, !branch.isCurrent {
                let sw = await Task.detached(priority: .userInitiated) {
                    GitService.checkoutBranch(branch.name, repoRootURL: repoRoot)
                }.value
                guard let self else { return }
                if !sw.succeeded {
                    self.isRunningRebaseAction = false
                    self.rebaseErrorMessage = sw.displayMessage
                    return
                }
            }
            let info = await Task.detached(priority: .userInitiated) {
                GitService.rebasePreflight(baseBranch: baseBranch, repoRootURL: repoRoot)
            }.value
            guard let self else { return }
            self.isRunningRebaseAction = false
            self.rebasePreflightInfo = info
            self.isGitRebaseInProgress = info.isRebaseInProgress
            self.rebaseConflictedFiles = info.conflictedFiles
            self.rebaseAutoStash = info.uncommittedCount > 0
            self.rebaseWizardStep = info.isRebaseInProgress ? .conflicts : .preflight
        }
    }

    public func toggleRebaseDropFile(_ relativePath: String) {
        if rebaseDropFiles.contains(relativePath) {
            rebaseDropFiles.remove(relativePath)
        } else {
            rebaseDropFiles.insert(relativePath)
        }
    }

    public func startRebaseFromWizard() {
        guard let repoRoot = gitSnapshot.repoRootURL else { return }
        let base = rebasePreflightInfo?.baseBranch ?? gitSnapshot.baseBranchName
        let drops = Array(rebaseDropFiles)
        let autoStash = rebaseAutoStash
        rebaseErrorMessage = nil
        isRunningRebaseAction = true

        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                GitService.startRebaseOnBase(
                    baseBranch: base,
                    dropBranchFiles: drops,
                    autoStash: autoStash,
                    repoRootURL: repoRoot
                )
            }.value
            guard let self else { return }
            self.isRunningRebaseAction = false
            self.applyRebaseStepResult(res)
        }
    }

    public func resolveRebaseConflictFromWizard(path: String, choice: GitConflictResolutionChoice) {
        guard let repoRoot = gitSnapshot.repoRootURL else { return }
        rebaseErrorMessage = nil
        isRunningRebaseAction = true

        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                GitService.resolveRebaseConflict(relativePath: path, choice: choice, repoRootURL: repoRoot)
            }.value
            let remaining = await Task.detached(priority: .userInitiated) {
                GitService.conflictedFiles(repoRootURL: repoRoot)
            }.value
            guard let self else { return }
            self.isRunningRebaseAction = false
            if res.succeeded {
                self.rebaseConflictedFiles = remaining
                self.reloadActiveFileFromDiskIfClean()
                self.refreshGitStatus()
            } else {
                self.rebaseErrorMessage = res.displayMessage
            }
        }
    }

    public func continueRebaseFromWizard() {
        guard let repoRoot = gitSnapshot.repoRootURL else { return }
        let base = rebasePreflightInfo?.baseBranch ?? gitSnapshot.baseBranchName
        let drops = Array(rebaseDropFiles)
        let popStash = rebaseDidStash
        rebaseErrorMessage = nil
        isRunningRebaseAction = true

        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                GitService.continueRebase(
                    baseBranch: base,
                    dropBranchFiles: drops,
                    popStashIfNeeded: popStash,
                    repoRootURL: repoRoot
                )
            }.value
            guard let self else { return }
            self.isRunningRebaseAction = false
            self.applyRebaseStepResult(res)
        }
    }

    public func skipRebaseCommitFromWizard() {
        guard let repoRoot = gitSnapshot.repoRootURL else { return }
        let base = rebasePreflightInfo?.baseBranch ?? gitSnapshot.baseBranchName
        let drops = Array(rebaseDropFiles)
        let popStash = rebaseDidStash
        rebaseErrorMessage = nil
        isRunningRebaseAction = true

        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                GitService.skipRebaseCommit(
                    baseBranch: base,
                    dropBranchFiles: drops,
                    popStashIfNeeded: popStash,
                    repoRootURL: repoRoot
                )
            }.value
            guard let self else { return }
            self.isRunningRebaseAction = false
            self.applyRebaseStepResult(res)
        }
    }

    public func abortRebaseFromWizard() {
        guard let repoRoot = gitSnapshot.repoRootURL else { return }
        let popStash = rebaseDidStash
        rebaseErrorMessage = nil
        isRunningRebaseAction = true

        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                GitService.abortRebase(popStashIfNeeded: popStash, repoRootURL: repoRoot)
            }.value
            guard let self else { return }
            self.isRunningRebaseAction = false
            if res.succeeded {
                self.rebaseDidStash = false
                self.isGitRebaseInProgress = false
                self.rebaseConflictedFiles = []
                self.isRebaseWizardPresented = false
                self.reloadActiveFileFromDiskIfClean()
                self.refreshWorkspaceTree(silent: true, runLint: false)
                self.refreshGitStatus()
                self.showTransientStatus("Rebase aborted — branch restored")
            } else {
                self.rebaseErrorMessage = res.displayMessage
            }
        }
    }

    private func applyRebaseStepResult(_ res: GitRebaseStepResult) {
        rebaseDidStash = res.didStash
        rebaseConflictedFiles = res.conflictedFiles
        switch res.status {
        case .completed:
            isGitRebaseInProgress = false
            rebaseWizardStep = .complete(res.message)
            reloadActiveFileFromDiskIfClean()
            refreshWorkspaceTree(silent: true, runLint: false)
            refreshGitStatus()
            showTransientStatus(res.message)
        case .conflicts:
            isGitRebaseInProgress = true
            rebaseWizardStep = .conflicts
            rebaseErrorMessage = res.message
            reloadActiveFileFromDiskIfClean()
            refreshGitStatus()
        case .failed:
            rebaseErrorMessage = res.message
            refreshGitStatus()
        }
    }
}
