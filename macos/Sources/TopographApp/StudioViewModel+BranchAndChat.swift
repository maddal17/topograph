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

public struct AIEditReviewSnapshot: Sendable, Equatable {
    public let canonicalPath: String
    public let fileURL: URL
    public let beforeSource: String
    public let afterSource: String
    public let addedLines: Int
    public let removedLines: Int
    public let timestamp: Date
}

public struct ChatQuoteAttachment: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let sourceMessageID: String
    public let excerpt: String

    public init(id: UUID = UUID(), sourceMessageID: String = "", excerpt: String) {
        self.id = id
        self.sourceMessageID = sourceMessageID
        self.excerpt = excerpt
    }
}

public struct ChatContextStats: Sendable, Equatable {
    public let messageCount: Int
    public let estimatedChars: Int
    public let attachedItemsCount: Int
    public let storageMode: ChatContextStorageMode
    public let isHighUsage: Bool
}

public struct InlineCommentDraft: Sendable, Equatable {
    public let filePath: String
    public let targetKind: ReviewTargetKind
    public let targetAnchor: String
    public let sourceLine: Int?
    public let quoteText: String?
    public let quotePrefix: String?
    public let quoteSuffix: String?
    public var body: String

    public init(
        filePath: String,
        targetKind: ReviewTargetKind,
        targetAnchor: String,
        sourceLine: Int? = nil,
        quoteText: String? = nil,
        quotePrefix: String? = nil,
        quoteSuffix: String? = nil,
        body: String = ""
    ) {
        self.filePath = filePath
        self.targetKind = targetKind
        self.targetAnchor = targetAnchor
        self.sourceLine = sourceLine
        self.quoteText = quoteText
        self.quotePrefix = quotePrefix
        self.quoteSuffix = quoteSuffix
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

    public func mergeFeatureBranch(source: GitBranchInfo, squash: Bool, deleteSource: Bool, pruneResolvedComments: Bool = false) {
        if isBranchChatStreaming {
            branchManagerErrorMessage = "Stop the active Branch Chat turn before merging branches."
            return
        }
        guard let repoRoot = gitSnapshot.repoRootURL else { return }
        branchManagerErrorMessage = nil
        if pruneResolvedComments {
            _ = try? ReviewAnnotationStore(workspaceURL: repoRoot).pruneResolvedThreads()
            fileWatcher.acknowledgeReviewsOnDisk(workspaceURL: repoRoot)
        }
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
        ChatAttachmentStore.shared.deleteAttachments(forChatID: chat.chatID)
        chat.externalSessionID = nil
        activeBranchChat = chat
        branchChatMessages = []
        branchChatLastError = nil
        if let idx = branchChats.firstIndex(where: { $0.chatID == chat.chatID }) {
            branchChats[idx] = chat
        }
        if let idx = detachedChats.firstIndex(where: { $0.chatID == chat.chatID }) {
            detachedChats[idx] = chat
        }
        showTransientStatus("Cleared chat conversation")
    }

    public func deleteSecondaryBranchChat(_ chat: BranchChatThread) {
        guard !chat.isPrimary else { return }
        deleteChat(chat)
    }

    public func deleteChat(_ chat: BranchChatThread) {
        if streamingChatIDs.contains(chat.chatID) {
            branchChatEngine.cancelRun(forChatID: chat.chatID)
            streamingChatIDs.remove(chat.chatID)
            inFlightAssistantBuffers.removeValue(forKey: chat.chatID)
        }
        queuedMessagesByChatID.removeValue(forKey: chat.chatID)
        AgentTraceStore.shared.deleteChat(chatID: chat.chatID)
        ChatAttachmentStore.shared.deleteAttachments(forChatID: chat.chatID)
        branchChats.removeAll { $0.chatID == chat.chatID }
        detachedChats.removeAll { $0.chatID == chat.chatID }
        if activeBranchChat?.chatID == chat.chatID {
            if let next = detachedChats.first ?? branchChats.first(where: \.isPrimary) ?? branchChats.first {
                selectBranchChat(next)
            } else {
                activeBranchChat = nil
                branchChatMessages = []
            }
        }
    }

    public func renameChat(_ chat: BranchChatThread, newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        AgentTraceStore.shared.updateChatMetadata(chatID: chat.chatID, title: trimmed)
        if activeBranchChat?.chatID == chat.chatID {
            activeBranchChat?.title = trimmed
        }
        if let idx = detachedChats.firstIndex(where: { $0.chatID == chat.chatID }) {
            detachedChats[idx].title = trimmed
        }
        if let idx = branchChats.firstIndex(where: { $0.chatID == chat.chatID }) {
            branchChats[idx].title = trimmed
        }
    }

    public var detachedChatRepoKey: String {
        (gitSnapshot.repoRootURL ?? workspaceFolderURL)?.path ?? "__global__"
    }

    public func loadDetachedChats() {
        let repoKey = detachedChatRepoKey
        Task { [weak self] in
            let list = await Task.detached(priority: .userInitiated) {
                AgentTraceStore.shared.detachedChats(repoPath: repoKey)
            }.value
            guard let self else { return }
            self.detachedChats = list
        }
    }

    @discardableResult
    public func createNewDetachedChat(openFullScreen: Bool = false) -> BranchChatThread {
        let repoKey = detachedChatRepoKey
        let agent = branchChatSelectedAgent
        let model = branchChatSelectedModel.isEmpty ? nil : branchChatSelectedModel
        let chat = AgentTraceStore.shared.createDetachedChat(
            repoPath: repoKey,
            agent: agent,
            model: model,
            title: "New Chat"
        )
        detachedChats.insert(chat, at: 0)
        isBranchChatVisible = true
        if openFullScreen {
            isBranchChatFullScreen = true
        }
        selectBranchChat(chat)
        return chat
    }

    public func selectChat(_ chat: BranchChatThread) {
        selectBranchChat(chat)
    }

    public var activeQueuedMessages: [QueuedChatPrompt] {
        guard let chatID = activeBranchChat?.chatID else { return [] }
        return queuedMessagesByChatID[chatID] ?? []
    }

    public func removeQueuedMessage(id: UUID, chatID: String) {
        queuedMessagesByChatID[chatID]?.removeAll { $0.id == id }
        if queuedMessagesByChatID[chatID]?.isEmpty == true {
            queuedMessagesByChatID.removeValue(forKey: chatID)
        }
    }

    public func editQueuedMessage(id: UUID, chatID: String) {
        guard let idx = queuedMessagesByChatID[chatID]?.firstIndex(where: { $0.id == id }),
              let item = queuedMessagesByChatID[chatID]?.remove(at: idx) else { return }
        if queuedMessagesByChatID[chatID]?.isEmpty == true {
            queuedMessagesByChatID.removeValue(forKey: chatID)
        }
        if branchChatComposerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            branchChatComposerText = item.displayText
        } else {
            branchChatComposerText += "\n" + item.displayText
        }
        for f in item.attachedFiles where !branchChatAttachedFiles.contains(f) {
            branchChatAttachedFiles.append(f)
        }
        for img in item.imagePaths where !branchChatAttachedImages.contains(img) {
            branchChatAttachedImages.append(img)
        }
    }

    public func sendQueuedMessageNow(id: UUID, chatID: String) {
        guard !streamingChatIDs.contains(chatID),
              let idx = queuedMessagesByChatID[chatID]?.firstIndex(where: { $0.id == id }),
              let item = queuedMessagesByChatID[chatID]?.remove(at: idx) else { return }
        if queuedMessagesByChatID[chatID]?.isEmpty == true {
            queuedMessagesByChatID.removeValue(forKey: chatID)
        }
        dispatchPromptImmediately(
            rawPrompt: item.wirePrompt,
            displayText: item.displayText,
            attachedFiles: item.attachedFiles,
            attachedImages: item.imagePaths,
            attachedContextOverride: item.contextBadge,
            includeActiveFile: item.includeActiveFile
        )
    }

    private func dispatchNextQueuedMessageIfReady(forChatID chatID: String) {
        guard !streamingChatIDs.contains(chatID),
              let next = queuedMessagesByChatID[chatID]?.first else { return }
        queuedMessagesByChatID[chatID]?.removeFirst()
        if queuedMessagesByChatID[chatID]?.isEmpty == true {
            queuedMessagesByChatID.removeValue(forKey: chatID)
        }
        guard activeBranchChat?.chatID == chatID || detachedChats.contains(where: { $0.chatID == chatID }) || branchChats.contains(where: { $0.chatID == chatID }) else {
            return
        }
        let targetChat = (activeBranchChat?.chatID == chatID ? activeBranchChat : nil)
            ?? detachedChats.first(where: { $0.chatID == chatID })
            ?? branchChats.first(where: { $0.chatID == chatID })
        guard let targetChat else { return }
        dispatchPromptImmediately(
            rawPrompt: next.wirePrompt,
            displayText: next.displayText,
            attachedFiles: next.attachedFiles,
            attachedImages: next.imagePaths,
            attachedContextOverride: next.contextBadge,
            includeActiveFile: next.includeActiveFile,
            explicitChat: targetChat
        )
    }

    // MARK: - Local Image Attachments

    public func attachPastedImageData(_ data: Data, preferredExtension: String = "png") {
        let chat = activeBranchChat ?? createNewDetachedChat(openFullScreen: isBranchChatFullScreen)
        do {
            let url = try ChatAttachmentStore.shared.saveImageData(data, preferredExtension: preferredExtension, chatID: chat.chatID)
            if !branchChatAttachedImages.contains(url.path) {
                branchChatAttachedImages.append(url.path)
            }
            showTransientStatus("Attached image")
        } catch {
            showTransientStatus("Could not save pasted image: \(error.localizedDescription)", isWarning: true)
        }
    }

    public func attachImageFilesFromPanel() {
        let panel = NSOpenPanel()
        panel.title = "Attach Images to Chat"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.png, .jpeg, .webP, .gif, .tiff, .heic]
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        attachDroppedImageURLs(panel.urls)
    }

    public func attachDroppedImageURLs(_ urls: [URL]) {
        let validExts: Set<String> = ["png", "jpg", "jpeg", "webp", "gif", "heic", "heif", "tiff", "tif", "bmp"]
        let imageURLs = urls.filter { validExts.contains($0.pathExtension.lowercased()) }
        guard !imageURLs.isEmpty else { return }
        let chat = activeBranchChat ?? createNewDetachedChat(openFullScreen: isBranchChatFullScreen)
        var added = 0
        for src in imageURLs {
            if let dest = try? ChatAttachmentStore.shared.copyImageFile(from: src, chatID: chat.chatID),
               !branchChatAttachedImages.contains(dest.path) {
                branchChatAttachedImages.append(dest.path)
                added += 1
            }
        }
        if added > 0 {
            showTransientStatus("Attached \(added) image\(added == 1 ? "" : "s")")
        }
    }

    public func removeAttachedImageFromBranchChat(_ path: String) {
        branchChatAttachedImages.removeAll { $0 == path }
    }

    // MARK: - Cross-Branch @ File Mentions

    public func loadFilesForMentionBranch(_ branch: String) {
        let trimmed = branch.trimmingCharacters(in: .whitespacesAndNewlines)
        branchMentionSelectedBranch = trimmed
        guard !trimmed.isEmpty, let repoRoot = gitSnapshot.repoRootURL else { return }
        if branchFilesCache[trimmed] != nil { return }
        isLoadingMentionBranchFiles = true
        Task { [weak self] in
            let files = await Task.detached(priority: .userInitiated) {
                GitService.listFiles(atBranch: trimmed, repoRootURL: repoRoot)
            }.value
            guard let self else { return }
            self.branchFilesCache[trimmed] = files
            self.isLoadingMentionBranchFiles = false
        }
    }

    public func attachBranchFileToChat(branch: String?, relativePath: String) {
        let tag: String
        if let b = branch?.trimmingCharacters(in: .whitespacesAndNewlines), !b.isEmpty {
            tag = "\(b):\(relativePath)"
        } else {
            tag = relativePath
        }
        if !branchChatAttachedFiles.contains(tag) {
            branchChatAttachedFiles.append(tag)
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
        loadDetachedChats()
        guard let repoRoot = gitSnapshot.repoRootURL ?? workspaceFolderURL else {
            branchChats = []
            if activeBranchChat?.isDetached != true {
                activeBranchChat = nil
                branchChatMessages = []
            }
            return
        }
        let branch = isGitRepository ? gitSnapshot.branchName : "workspace"
        let display = isGitRepository ? currentBranchDisplayTitle : repoRoot.lastPathComponent
        let preferredAgent = defaultAgent ?? branchChatSelectedAgent
        let preferredModel = branchChatSelectedModel.isEmpty ? nil : branchChatSelectedModel
        let preserveDetached = (activeBranchChat?.isDetached == true)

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
            if preserveDetached, self.activeBranchChat?.isDetached == true {
                return
            }
            self.activeBranchChat = loaded.1
            self.branchChatSelectedAgent = loaded.1.agent
            self.branchChatSelectedModel = loaded.1.model ?? ""
            self.branchChatSelectedMode = loaded.1.mode
            self.branchChatMessages = self.mergeInFlightBuffer(into: loaded.2, chatID: loaded.1.chatID)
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
        branchChatLastError = nil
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
            self.branchChatMessages = self.mergeInFlightBuffer(into: msgs, chatID: chatID)
        }
    }

    private func mergeInFlightBuffer(into persisted: [BranchChatMessage], chatID: String) -> [BranchChatMessage] {
        guard let live = inFlightAssistantBuffers[chatID] else { return persisted }
        var merged = persisted
        if let idx = merged.firstIndex(where: { $0.messageID == live.messageID }) {
            merged[idx] = live
        } else {
            merged.append(live)
        }
        return merged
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
        guard let chatID = activeBranchChat?.chatID else {
            branchChatEngine.cancelAllRuns()
            streamingChatIDs.removeAll()
            return
        }
        branchChatEngine.cancelRun(forChatID: chatID)
        streamingChatIDs.remove(chatID)
    }

    public func sendBranchChatPrompt(
        _ rawPrompt: String,
        includeActiveFile: Bool? = nil,
        displayText: String? = nil,
        attachedContextOverride: String? = nil,
        clearComposer: Bool = true
    ) {
        let prompt = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let extraAttached = branchChatAttachedFiles
        let extraImages = branchChatAttachedImages
        let expandedInline = clearComposer
            ? ChatMarkdownParser.expandInlineQuotes(in: prompt, quotesByID: branchChatQuotedSnippetsByID)
            : ChatMarkdownParser.ExpandedInlineQuotes(wirePrompt: prompt, displayText: prompt, quoteCount: 0)
        guard !prompt.isEmpty || !extraImages.isEmpty || !extraAttached.isEmpty || expandedInline.quoteCount > 0 else { return }

        guard let wsURL = workspaceFolderURL ?? gitSnapshot.repoRootURL else {
            branchChatLastError = "Open a workspace folder before starting a chat."
            return
        }

        // Ensure we have an active chat thread (preserve detached chats!)
        let repoRoot = gitSnapshot.repoRootURL ?? wsURL
        let branch = isGitRepository ? gitSnapshot.branchName : "workspace"
        let display = isGitRepository ? currentBranchDisplayTitle : wsURL.lastPathComponent
        let store = AgentTraceStore.shared
        let chat: BranchChatThread
        if let existing = activeBranchChat, existing.isDetached || existing.branchName == branch {
            chat = existing
        } else {
            chat = store.primaryOrCreateChat(repoPath: repoRoot.path, branchName: branch, defaultAgent: branchChatSelectedAgent, title: display)
            activeBranchChat = chat
            branchChats = store.chats(repoPath: repoRoot.path, branchName: branch)
        }

        let effectiveRaw = expandedInline.wirePrompt.isEmpty
            ? "Please analyze the attached file(s)/image(s)."
            : expandedInline.wirePrompt
        let effectiveDisplay: String = {
            if expandedInline.quoteCount > 0 {
                return expandedInline.displayText
            }
            let d = (displayText ?? prompt)
            return d.isEmpty ? "Attached file(s)/image(s)" : d
        }()

        let quoteBadge: String? = expandedInline.quoteCount == 0
            ? nil
            : (expandedInline.quoteCount == 1 ? "1 quote" : "\(expandedInline.quoteCount) quotes")
        let combinedOverride: String? = {
            switch (quoteBadge, attachedContextOverride) {
            case (let q?, let o?) where !o.isEmpty: return "\(q) · \(o)"
            case (let q?, _): return q
            case (_, let o): return o
            }
        }()

        if clearComposer {
            branchChatComposerText = ""
            branchChatAttachedFiles = []
            branchChatAttachedImages = []
            branchChatQuotedSnippets = []
            branchChatQuotedSnippetsByID = [:]
        }

        // NON-BLOCKING QUEUE: if this chat is currently streaming, enqueue cleanly instead of blocking!
        if streamingChatIDs.contains(chat.chatID) {
            let queued = QueuedChatPrompt(
                chatID: chat.chatID,
                wirePrompt: effectiveRaw,
                displayText: effectiveDisplay,
                attachedFiles: extraAttached,
                imagePaths: extraImages,
                contextBadge: combinedOverride,
                includeActiveFile: includeActiveFile ?? branchChatIncludeActiveFile
            )
            queuedMessagesByChatID[chat.chatID, default: []].append(queued)
            showTransientStatus("Queued message — will send automatically when current reply finishes")
            return
        }

        dispatchPromptImmediately(
            rawPrompt: effectiveRaw,
            displayText: effectiveDisplay,
            attachedFiles: extraAttached,
            attachedImages: extraImages,
            attachedContextOverride: combinedOverride,
            includeActiveFile: includeActiveFile ?? branchChatIncludeActiveFile,
            explicitChat: chat
        )
    }

    private func dispatchPromptImmediately(
        rawPrompt: String,
        displayText: String,
        attachedFiles extraAttached: [String],
        attachedImages extraImages: [String],
        attachedContextOverride: String?,
        includeActiveFile useActiveFile: Bool,
        explicitChat: BranchChatThread? = nil
    ) {
        guard let wsURL = workspaceFolderURL ?? gitSnapshot.repoRootURL else {
            branchChatLastError = "Open a workspace folder before starting a chat."
            return
        }
        let repoRoot = gitSnapshot.repoRootURL ?? wsURL
        let branch = isGitRepository ? gitSnapshot.branchName : "workspace"
        let store = AgentTraceStore.shared
        guard let chat = explicitChat ?? activeBranchChat else { return }

        branchChatLastError = nil

        // Auto-title fresh detached chats from the first user message
        if chat.isDetached && (chat.title == "New Chat" || chat.title.isEmpty) {
            let cleanTitle = displayText
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanTitle.isEmpty {
                let shortTitle = cleanTitle.count > 48 ? String(cleanTitle.prefix(48)) + "…" : cleanTitle
                renameChat(chat, newTitle: shortTitle)
            }
        }

        let activeRel: String?
        if useActiveFile, let fileURL = currentFileURL {
            activeRel = GitService.relativePath(for: fileURL, repoRootURL: repoRoot) ?? fileURL.lastPathComponent
        } else {
            activeRel = nil
        }

        // Capture pre-turn file content for AI Edit Review ("Tracked Changes") banner.
        if let curURL = currentFileURL {
            let curCanon = WorkspaceScanner.canonicalPath(for: curURL)
            if aiEditReviewsByCanonicalPath[curCanon] == nil {
                preAITurnFileSnapshots[curCanon] = sourceCode
            }
        }

        let priorMessagesSnapshot = (activeBranchChat?.chatID == chat.chatID)
            ? branchChatMessages
            : store.messages(forChatID: chat.chatID)
        let chatHasPriorImages = priorMessagesSnapshot.contains { !$0.imagePaths.isEmpty }

        var contextParts: [String] = []
        if let activeRel { contextParts.append(activeRel) }
        for f in extraAttached where f != activeRel { contextParts.append(f) }
        if !extraImages.isEmpty {
            contextParts.append("\(extraImages.count) image\(extraImages.count == 1 ? "" : "s")")
        }
        if let override = attachedContextOverride, !override.isEmpty {
            contextParts.append(override)
        }
        let bubbleContext: String? = contextParts.isEmpty ? nil : contextParts.joined(separator: " · ")

        var promptPrefixes: [String] = []
        if !extraAttached.isEmpty {
            promptPrefixes.append("Tagged files: \(extraAttached.joined(separator: ", "))")
        }
        if !extraImages.isEmpty {
            promptPrefixes.append("Attached local images:\n" + extraImages.map { "- \($0)" }.joined(separator: "\n"))
        }
        let effectivePrompt = promptPrefixes.isEmpty
            ? rawPrompt
            : promptPrefixes.joined(separator: "\n") + "\n\n" + rawPrompt

        let userMsg = BranchChatMessage(
            chatID: chat.chatID,
            role: "user",
            text: displayText,
            attachedContext: bubbleContext,
            imagePaths: extraImages,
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

        if activeBranchChat?.chatID == chat.chatID {
            branchChatMessages.append(userMsg)
            branchChatMessages.append(assistantMsg)
        }
        inFlightAssistantBuffers[chat.chatID] = assistantMsg
        store.upsertMessage(userMsg)
        store.upsertMessage(assistantMsg)
        streamingChatIDs.insert(chat.chatID)

        let openReviews = ReviewAnnotationStore(workspaceURL: wsURL)
            .threads(status: .open, includeGhosts: false)
            .map { "[\($0.id)] \($0.filePath) (\($0.targetAnchor)): \($0.messages.first?.body ?? "")" }

        let requestedWorktreeBranch: String? = (chat.isDetached && chat.mode == .edit && isGitRepository)
            ? detachedChatTargetBranch.flatMap { $0.isEmpty || $0 == branch ? nil : $0 }
            : nil

        let basePreamble: String
        if chat.isDetached {
            let branches = gitSnapshot.branchInfoList.map { (ref: $0.name, title: $0.displayTitle) }
            basePreamble = BranchChatEngine.buildDetachedContextPreamble(
                workspacePath: repoRoot.path,
                currentBranch: isGitRepository ? branch : "",
                baseBranch: gitSnapshot.baseBranchName,
                allBranches: branches,
                activeFile: activeRel,
                attachedBranchFiles: extraAttached,
                attachedImagePaths: extraImages,
                linkedRepos: workspaceLintConfig.linkedRepos,
                openReviewSummary: openReviews,
                targetWorktreeBranch: requestedWorktreeBranch
            )
        } else {
            let display = isGitRepository ? currentBranchDisplayTitle : wsURL.lastPathComponent
            let changedFiles = isGitRepository && !isOnBaseBranch
                ? GitService.changedFilesAgainstBase(baseBranch: gitSnapshot.baseBranchName, repoRootURL: repoRoot).map(\.relativePath)
                : gitSnapshot.changes.map(\.relativePath)
            let onboardingActive = isProjectOnboardingActive
            basePreamble = BranchChatEngine.buildContextPreamble(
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
        }

        let useLocalIsolatedContext = (chatContextStorageMode == .topographLocal)
        let preamble: String
        if useLocalIsolatedContext,
           let rolling = BranchChatEngine.buildRollingConversationContext(
               messages: priorMessagesSnapshot,
               summary: chat.contextSummary
           ) {
            preamble = basePreamble + "\n\n" + rolling
        } else {
            preamble = basePreamble
        }

        var linkedPaths = LinkedRepoResolver.resolveRepos(workspaceURL: wsURL, config: workspaceLintConfig, inspectGit: false)
            .filter(\.exists)
            .map(\.resolvedPath)
        if !extraImages.isEmpty || chatHasPriorImages {
            let attachRoot = ChatAttachmentStore.shared.rootDirectoryURL.path
            if FileManager.default.fileExists(atPath: attachRoot) && !linkedPaths.contains(attachRoot) {
                linkedPaths.append(attachRoot)
            }
        }

        let engine = branchChatEngine
        let agent = chat.agent
        let model = (chat.model?.isEmpty == false) ? chat.model : (branchChatSelectedModel.isEmpty ? nil : branchChatSelectedModel)
        let mode = chat.mode
        let extSession = useLocalIsolatedContext ? nil : ((chat.externalSessionID?.isEmpty == false) ? chat.externalSessionID : nil)
        let chatID = chat.chatID

        let onEvent: @Sendable (BranchChatStreamEvent) -> Void = { [weak self] event in
            Task { @MainActor in
                self?.handleBranchChatStreamEvent(event, chatID: chatID, messageID: assistantMsgID)
            }
        }

        Task { [weak self] in
            var worktreeHandle: TemporaryWorktreeHandle? = nil
            var effectiveWorkspaceURL = wsURL
            if let wtBranch = requestedWorktreeBranch {
                let wtRes = await Task.detached(priority: .userInitiated) {
                    GitService.createTemporaryWorktree(branch: wtBranch, repoRootURL: repoRoot)
                }.value
                switch wtRes {
                case .success(let handle):
                    worktreeHandle = handle
                    effectiveWorkspaceURL = URL(fileURLWithPath: handle.path, isDirectory: true)
                    await MainActor.run {
                        self?.activeWorktreeHandlesByChatID[chatID] = handle
                    }
                case .failure(let err):
                    await MainActor.run {
                        self?.handleBranchChatStreamEvent(
                            .completed(finalText: nil, durationMs: 0, errorMessage: err.localizedDescription),
                            chatID: chatID,
                            messageID: assistantMsgID
                        )
                    }
                    return
                }
            }

            await engine.sendTurn(
                chatID: chatID,
                agent: agent,
                mode: mode,
                prompt: effectivePrompt,
                contextPreamble: preamble,
                externalSessionID: extSession,
                workspaceURL: effectiveWorkspaceURL,
                linkedRepoPaths: linkedPaths,
                model: model,
                onEvent: onEvent
            )

            if let handle = worktreeHandle {
                await Task.detached(priority: .utility) {
                    GitService.removeTemporaryWorktree(handle, repoRootURL: repoRoot)
                }.value
                await MainActor.run {
                    self?.activeWorktreeHandlesByChatID.removeValue(forKey: chatID)
                    self?.refreshGitStatus()
                }
            }
        }
    }

    private func handleBranchChatStreamEvent(_ event: BranchChatStreamEvent, chatID: String, messageID: String) {
        // Keep in-flight buffer up to date whether this chat is currently focused or in background.
        switch event {
        case .sessionIdentified(let sid):
            if var chat = activeBranchChat, chat.chatID == chatID, chat.externalSessionID != sid {
                chat.externalSessionID = sid
                activeBranchChat = chat
            }
            if let idx = detachedChats.firstIndex(where: { $0.chatID == chatID }) {
                detachedChats[idx].externalSessionID = sid
            }
            if let idx = branchChats.firstIndex(where: { $0.chatID == chatID }) {
                branchChats[idx].externalSessionID = sid
            }
            AgentTraceStore.shared.updateChatMetadata(chatID: chatID, externalSessionID: sid)
        case .textDelta(let delta):
            inFlightAssistantBuffers[chatID]?.text += delta
            if let idx = branchChatMessages.firstIndex(where: { $0.messageID == messageID }) {
                branchChatMessages[idx].text += delta
            }
        case .toolEvent(let te):
            inFlightAssistantBuffers[chatID]?.toolEvents.append(te)
            if let idx = branchChatMessages.firstIndex(where: { $0.messageID == messageID }) {
                branchChatMessages[idx].toolEvents.append(te)
            }
            reloadActiveFileFromDiskIfClean()
        case .completed(let finalText, let durationMs, let errorMessage):
            let wasStoppedByUser = (errorMessage == "Stopped by user.")
            var finalMsg = inFlightAssistantBuffers.removeValue(forKey: chatID)
                ?? branchChatMessages.first(where: { $0.messageID == messageID })
                ?? AgentTraceStore.shared.messages(forChatID: chatID).first(where: { $0.messageID == messageID })
                ?? BranchChatMessage(messageID: messageID, chatID: chatID, role: "assistant", text: "")

            if finalMsg.text.isEmpty, let ft = finalText, !ft.isEmpty {
                finalMsg.text = ft
            }
            finalMsg.durationMs = durationMs
            finalMsg.status = (errorMessage == nil) ? "done" : "error"
            if let errorMessage {
                if activeBranchChat?.chatID == chatID {
                    branchChatLastError = errorMessage
                }
                if finalMsg.text.isEmpty {
                    finalMsg.text = errorMessage
                }
            }
            if let idx = branchChatMessages.firstIndex(where: { $0.messageID == messageID }) {
                branchChatMessages[idx] = finalMsg
            }
            streamingChatIDs.remove(chatID)
            lastAITurnCompletedAt = Date()
            AgentTraceStore.shared.upsertMessage(finalMsg)
            refreshGitStatus()
            refreshReviewThreads()
            refreshLocalReferencesGraph()
            reloadActiveFileFromDiskIfClean()

            if !wasStoppedByUser {
                dispatchNextQueuedMessageIfReady(forChatID: chatID)
            }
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
            var dict: [String: Any] = [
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
            if let q = t.quoteText, !q.isEmpty { dict["quoteText"] = q }
            if let p = t.quotePrefix, !p.isEmpty { dict["quotePrefix"] = p }
            if let s = t.quoteSuffix, !s.isEmpty { dict["quoteSuffix"] = s }
            return dict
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

    public func beginInlineComment(
        kind: ReviewTargetKind,
        anchor: String,
        sourceLine: Int? = nil,
        quoteText: String? = nil,
        quotePrefix: String? = nil,
        quoteSuffix: String? = nil
    ) {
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
            quoteText: quoteText,
            quotePrefix: quotePrefix,
            quoteSuffix: quoteSuffix,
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
                    isGhost: false,
                    quoteText: draft.quoteText,
                    quotePrefix: draft.quotePrefix,
                    quoteSuffix: draft.quoteSuffix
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
                quoteText: draft.quoteText,
                quotePrefix: draft.quotePrefix,
                quoteSuffix: draft.quoteSuffix,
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
        let userText = branchChatComposerText.trimmingCharacters(in: .whitespacesAndNewlines)
        let attached = attachPendingCommentsOnSend ? selectedPendingComments : []
        let hasFilesOrImages = !branchChatAttachedFiles.isEmpty || !branchChatAttachedImages.isEmpty
        let hasQuotes = !branchChatQuotedSnippetsByID.isEmpty || branchChatComposerText.contains(ChatMarkdownParser.inlineQuoteTokenPrefix)
        guard !userText.isEmpty || !attached.isEmpty || hasFilesOrImages || hasQuotes else { return }

        if attached.isEmpty {
            sendBranchChatPrompt(userText)
        } else {
            markCommentsDispatched(attached)
            sendPendingCommentsToBranchChat(comments: attached, userNote: userText)
        }
    }

    // MARK: - Chat In-App Links & Quote-Reply

    public func openChatLink(_ url: URL) {
        let linkedRoots: [URL] = workspaceFolderURL.map { wsURL in
            LinkedRepoResolver.resolveRepos(workspaceURL: wsURL, config: workspaceLintConfig, inspectGit: false)
                .filter(\.exists)
                .map { URL(fileURLWithPath: $0.resolvedPath, isDirectory: true) }
        } ?? []

        let resolved = ChatMarkdownParser.resolveChatLink(
            url,
            workspaceURL: workspaceFolderURL,
            repoRootURL: gitSnapshot.repoRootURL,
            activeFileURL: currentFileURL,
            linkedRepoRoots: linkedRoots,
            validRelativePaths: workspaceRelativeFilePathSet
        )

        switch resolved.destination {
        case .externalWeb(let webURL):
            NSWorkspace.shared.open(webURL)

        case .topographDeepLink(let deepURL):
            if let link = TopographDeepLink.parse(deepURL) {
                handleDeepLink(link)
            } else {
                showTransientStatus("Invalid Topograph link: \(deepURL.absoluteString)", isWarning: true)
            }

        case .localFile(let targetURL, let line, let headingFragment):
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: targetURL.path, isDirectory: &isDir), isDir.boolValue {
                showTransientStatus("Folder: \(targetURL.lastPathComponent)")
                return
            }
            let imageExts: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "svg"]
            if imageExts.contains(targetURL.pathExtension.lowercased()) {
                let kind: MarkdownMediaKind = targetURL.pathExtension.lowercased() == "svg" ? .svg : .image
                openInlineMediaLightbox(MarkdownMediaItem(
                    kind: kind,
                    title: targetURL.lastPathComponent,
                    sourceDocumentURL: currentFileURL,
                    imageFileURL: targetURL
                ))
                return
            }

            let switchedFile = currentFileURL?.standardizedFileURL.path != targetURL.standardizedFileURL.path
            if isBranchChatFullScreen {
                isBranchChatFullScreen = false
            }
            if switchedFile {
                openFile(at: targetURL, historyBehavior: .preserve, asPreview: true)
            }

            if let line, line > 0 {
                let targetName = targetURL.lastPathComponent
                if switchedFile {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                        self?.navigateToSourceLine(line, label: "\(targetName):\(line)")
                    }
                } else {
                    navigateToSourceLine(line, label: "\(targetName):\(line)")
                }
            } else if let headingFragment, !headingFragment.isEmpty {
                let normalizedTitle = headingFragment.replacingOccurrences(of: "-", with: " ")
                if switchedFile {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                        guard let self, self.documentMode == .markdown else { return }
                        if !self.isDiagramVisible { self.isDiagramVisible = true }
                        self.markdownScrollTarget = MarkdownScrollTarget(kind: .heading(index: -1, title: normalizedTitle))
                    }
                } else if documentMode == .markdown {
                    if !isDiagramVisible { isDiagramVisible = true }
                    markdownScrollTarget = MarkdownScrollTarget(kind: .heading(index: -1, title: normalizedTitle))
                }
            }

        case .unresolved(let raw):
            showTransientStatus("File not found in workspace: \(raw)", isWarning: true)
        }
    }

    public func addChatQuote(_ rawExcerpt: String, sourceMessageID: String = "") {
        let trimmed = rawExcerpt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let capped = trimmed.count > 1_200 ? String(trimmed.prefix(1_200)) + "…" : trimmed
        let shortID = String(UUID().uuidString.prefix(8)).lowercased()
        branchChatQuotedSnippetsByID[shortID] = capped
        pendingInlineQuoteInsert = (id: shortID, excerpt: capped, nonce: UUID())
        showTransientStatus("Inserted quote chip at cursor")
    }

    public func syncReferencedInlineQuoteIDs(_ activeIDs: Set<String>) {
        // Keep only quote definitions still present in the composer text (if user backspaced a chip, drop it).
        let currentKeys = Set(branchChatQuotedSnippetsByID.keys)
        let stale = currentKeys.subtracting(activeIDs)
        for k in stale {
            branchChatQuotedSnippetsByID.removeValue(forKey: k)
        }
    }

    public func removeChatQuote(id: UUID) {
        branchChatQuotedSnippets.removeAll { $0.id == id }
    }

    public func clearChatQuotes() {
        branchChatQuotedSnippets.removeAll()
        branchChatQuotedSnippetsByID.removeAll()
    }

    public static func captureCurrentAppTextSelection() -> String? {
        if let tv = NSApp.keyWindow?.firstResponder as? NSTextView {
            let range = tv.selectedRange()
            if range.length > 0,
               let nsStr = tv.string as NSString?,
               NSMaxRange(range) <= nsStr.length {
                let picked = nsStr.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
                if !picked.isEmpty {
                    return picked
                }
            }
            return nil
        }

        // SwiftUI selectable Text uses an internal responder; briefly probe via Copy and restore clipboard.
        let pasteboard = NSPasteboard.general
        let previousString = pasteboard.string(forType: .string)
        let beforeCount = pasteboard.changeCount
        let copied = NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
        guard copied, pasteboard.changeCount != beforeCount else {
            return nil
        }
        let selected = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines)
        pasteboard.clearContents()
        if let previousString {
            pasteboard.setString(previousString, forType: .string)
        }
        return (selected?.isEmpty == false) ? selected : nil
    }

    public func quoteSelectionOrFallback(_ fallback: String, sourceMessageID: String = "", sourceMessageText: String? = nil) {
        let composerTrimmed = branchChatComposerText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let selected = Self.captureCurrentAppTextSelection(),
           !selected.isEmpty,
           selected != composerTrimmed {
            if let sourceMessageText {
                // Only hijack block-quote click if selection actually belongs to THIS message!
                let normSel = selected.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).lowercased()
                let normMsg = sourceMessageText.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).lowercased()
                if normMsg.contains(normSel) {
                    addChatQuote(selected, sourceMessageID: sourceMessageID)
                    return
                }
            } else {
                addChatQuote(selected, sourceMessageID: sourceMessageID)
                return
            }
        }
        let cleanFallback = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanFallback.isEmpty {
            addChatQuote(cleanFallback, sourceMessageID: sourceMessageID)
        } else {
            showTransientStatus("Select text in an AI reply first, or click Quote on a block", isWarning: true)
        }
    }

    public func sendSinglePendingCommentNow(_ thread: ReviewAnnotationThread) {
        markCommentsDispatched([thread])
        sendPendingCommentsToBranchChat(comments: [thread], userNote: "")
    }

    public func sendAllSelectedPendingCommentsNow() {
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

    // MARK: - Settings Toggles (Isolated Context & Workspace Modules)

    public func setChatContextStorageMode(_ mode: ChatContextStorageMode) {
        chatContextStorageMode = mode
        if shouldPersistPreferences {
            userDefaults.set(mode.rawValue, forKey: Self.chatContextStorageModeKey)
        }
    }

    public func setShowDatabaseSidebarModule(_ visible: Bool) {
        showDatabaseSidebarModule = visible
        if !visible && sidebarTab == .database {
            sidebarTab = .files
        }
        if shouldPersistPreferences {
            userDefaults.set(visible, forKey: Self.showDatabaseSidebarModuleKey)
        }
    }

    public func setShowExternalCLILogsSection(_ visible: Bool) {
        showExternalCLILogsSection = visible
        if shouldPersistPreferences {
            userDefaults.set(visible, forKey: Self.showExternalCLILogsSectionKey)
        }
    }

    // MARK: - Chat Context Hygiene & Compaction

    public var activeChatContextStats: ChatContextStats {
        let completed = branchChatMessages.filter { $0.status != "streaming" }
        let msgChars = completed.reduce(0) { $0 + $1.text.count }
        let summaryChars = activeBranchChat?.contextSummary?.count ?? 0
        let total = msgChars + summaryChars
        let attached = branchChatAttachedFiles.count + branchChatAttachedImages.count + ((branchChatIncludeActiveFile && currentFileURL != nil) ? 1 : 0)
        return ChatContextStats(
            messageCount: completed.count,
            estimatedChars: total,
            attachedItemsCount: attached,
            storageMode: chatContextStorageMode,
            isHighUsage: total > 18_000
        )
    }

    public func compactActiveBranchChat() {
        guard let chat = activeBranchChat, !branchChatMessages.isEmpty else {
            showTransientStatus("Nothing to compact yet")
            return
        }
        let summaryPrompt = BranchChatEngine.buildCompactionSummaryPrompt(
            messages: branchChatMessages,
            existingSummary: chat.contextSummary
        )
        let repoRoot = gitSnapshot.repoRootURL ?? workspaceFolderURL
        let wsURL = workspaceFolderURL ?? repoRoot
        guard let wsURL else { return }
        let agent = chat.agent
        let model = (chat.model?.isEmpty == false) ? chat.model : (branchChatSelectedModel.isEmpty ? nil : branchChatSelectedModel)
        let fallbackSummary = BranchChatEngine.buildRollingConversationContext(messages: branchChatMessages, summary: chat.contextSummary, maxChars: 2_400) ?? ""
        let targetChatID = chat.chatID
        let targetTitle = chat.title
        let targetDetached = chat.isDetached
        let targetBranch = chat.branchName

        showTransientStatus("Compacting chat context into a fresh thread…")
        let engine = BranchChatEngine()
        final class LockedSummaryBuffer: @unchecked Sendable {
            private let lock = NSLock()
            private var value = ""
            func append(_ delta: String) {
                lock.lock()
                value += delta
                lock.unlock()
            }
            func setIfEmpty(_ text: String) {
                lock.lock()
                if value.isEmpty { value = text }
                lock.unlock()
            }
            func snapshot() -> String {
                lock.lock()
                defer { lock.unlock() }
                return value
            }
        }
        Task { [weak self] in
            let collected = LockedSummaryBuffer()
            await engine.sendTurn(
                chatID: "compact-\(targetChatID)",
                agent: agent,
                mode: .plan,
                prompt: summaryPrompt,
                contextPreamble: nil,
                externalSessionID: nil,
                workspaceURL: wsURL,
                linkedRepoPaths: [],
                model: model
            ) { ev in
                switch ev {
                case .textDelta(let d):
                    collected.append(d)
                case .completed(let ft, _, _):
                    if let ft { collected.setIfEmpty(ft) }
                default:
                    break
                }
            }
            guard let self else { return }
            let rawSummary = collected.snapshot().trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanSummary = rawSummary.isEmpty ? fallbackSummary : rawSummary
            let fresh: BranchChatThread
            if targetDetached {
                fresh = AgentTraceStore.shared.createDetachedChat(
                    repoPath: self.detachedChatRepoKey,
                    agent: agent,
                    model: model,
                    title: "\(targetTitle) (Continued)"
                )
                self.detachedChats.insert(fresh, at: 0)
            } else {
                fresh = AgentTraceStore.shared.createSecondaryChat(
                    repoPath: (repoRoot ?? wsURL).path,
                    branchName: targetBranch,
                    agent: agent,
                    model: model,
                    title: "\(targetTitle) (Continued)"
                )
                self.branchChats.append(fresh)
            }
            AgentTraceStore.shared.updateChatMetadata(chatID: fresh.chatID, contextSummary: cleanSummary)
            var updated = fresh
            updated.contextSummary = cleanSummary
            self.selectChat(updated)
            self.showTransientStatus("Created fresh compacted chat with prior decisions preserved")
        }
    }

    // MARK: - AI Edit Review ("Tracked Changes" Banner)

    public var activeFileAIEditReview: AIEditReviewSnapshot? {
        guard let url = currentFileURL else { return nil }
        return aiEditReviewsByCanonicalPath[WorkspaceScanner.canonicalPath(for: url)]
    }

    func recordAIEditReview(fileURL: URL, canonicalPath: String, previousSource: String, newSource: String) {
        let baseline = preAITurnFileSnapshots[canonicalPath] ?? previousSource
        guard baseline != newSource else { return }
        let oldLines = baseline.components(separatedBy: "\n")
        let newLines = newSource.components(separatedBy: "\n")
        let diff = newLines.difference(from: oldLines)
        var added = 0
        var removed = 0
        for change in diff {
            switch change {
            case .insert: added += 1
            case .remove: removed += 1
            }
        }
        aiEditReviewsByCanonicalPath[canonicalPath] = AIEditReviewSnapshot(
            canonicalPath: canonicalPath,
            fileURL: fileURL,
            beforeSource: baseline,
            afterSource: newSource,
            addedLines: added,
            removedLines: removed,
            timestamp: Date()
        )
    }

    public func reviewActiveFileAIEditDiff() {
        guard let review = activeFileAIEditReview else { return }
        enterCompareMode(
            baseDescriptor: CompareSideDescriptor(kind: .savedOnDisk, label: "\(review.fileURL.lastPathComponent) (Before AI)", fileURL: review.fileURL, canonicalPath: review.canonicalPath),
            targetDescriptor: CompareSideDescriptor(kind: .activeDocument, label: "\(review.fileURL.lastPathComponent) (After AI)", fileURL: review.fileURL, canonicalPath: review.canonicalPath),
            baseSource: review.beforeSource,
            targetSource: sourceCode,
            baseFileURL: review.fileURL,
            targetFileURL: review.fileURL,
            documentMode: documentMode
        )
    }

    public func acceptActiveFileAIEditReview() {
        guard let url = currentFileURL else { return }
        let canon = WorkspaceScanner.canonicalPath(for: url)
        aiEditReviewsByCanonicalPath.removeValue(forKey: canon)
        preAITurnFileSnapshots.removeValue(forKey: canon)
        showTransientStatus("Accepted AI changes in \(url.lastPathComponent)")
    }

    public func revertActiveFileAIEditReview() {
        guard let review = activeFileAIEditReview else { return }
        do {
            try review.beforeSource.write(to: review.fileURL, atomically: true, encoding: .utf8)
            fileWatcher.acknowledgeActiveFileOnDisk(review.fileURL)
            let mode = BPMNSupport.detectMode(for: review.fileURL, content: review.beforeSource)
            loadFreshContent(review.beforeSource, url: review.fileURL, savedBaseline: review.beforeSource, dirty: false, preferredMode: mode)
            aiEditReviewsByCanonicalPath.removeValue(forKey: review.canonicalPath)
            preAITurnFileSnapshots.removeValue(forKey: review.canonicalPath)
            refreshGitStatus()
            showTransientStatus("Reverted AI changes in \(review.fileURL.lastPathComponent)")
        } catch {
            presentErrorAlert(title: "Could Not Revert File", message: error.localizedDescription)
        }
    }

    // MARK: - Branch Readiness & Stakeholder Handoff

    public func openBranchReadinessSheet() {
        isBranchReadinessPresented = true
        refreshBranchReadinessReport()
    }

    public func refreshBranchReadinessReport() {
        guard let repoRoot = gitSnapshot.repoRootURL else {
            branchReadinessReport = nil
            return
        }
        let branch = gitSnapshot.branchName
        let display = currentBranchDisplayTitle
        let base = gitSnapshot.baseBranchName
        let curInfo = gitSnapshot.branchInfoList.first(where: { $0.isCurrent })
        let ahead = curInfo?.aheadOfBase ?? 0
        let behind = curInfo?.behindBase ?? 0
        let config = workspaceLintConfig
        isLoadingBranchReadiness = true
        Task { [weak self] in
            let report = await Task.detached(priority: .userInitiated) {
                BranchHandoffExporter.buildReadinessReport(
                    repoRootURL: repoRoot,
                    branchName: branch,
                    displayTitle: display,
                    baseBranch: base,
                    ahead: ahead,
                    behind: behind,
                    config: config
                )
            }.value
            guard let self else { return }
            self.branchReadinessReport = report
            self.isLoadingBranchReadiness = false
        }
    }

    public func copyBranchPRSummary() {
        guard let report = branchReadinessReport else { return }
        let md = BranchHandoffExporter.generatePRSummaryMarkdown(report: report)
        copyTextWithStatus(md, label: "PR / Jira summary")
    }

    public func exportBranchHandoffHTMLPanel() {
        guard let report = branchReadinessReport, let repoRoot = gitSnapshot.repoRootURL else { return }
        let panel = NSSavePanel()
        panel.title = "Export Branch Handoff HTML"
        let safeStem = report.branchName.replacingOccurrences(of: "/", with: "-")
        panel.nameFieldStringValue = "\(safeStem)-handoff.html"
        panel.allowedContentTypes = [.html]
        guard panel.runModal() == .OK, let outURL = panel.url else { return }
        let html = BranchHandoffExporter.generateHandoffHTML(report: report, repoRootURL: repoRoot)
        do {
            try html.write(to: outURL, atomically: true, encoding: .utf8)
            showTransientStatus("Exported handoff bundle: \(outURL.lastPathComponent)")
        } catch {
            presentErrorAlert(title: "Export Failed", message: error.localizedDescription)
        }
    }

    // MARK: - One-Click Save Artifact from Chat Code Block

    public func saveChatArtifact(
        relativePath: String,
        content: String,
        targetBranch: String?,
        append: Bool,
        commitMessage: String,
        completion: @escaping @MainActor (Result<Void, Error>) -> Void
    ) {
        guard let wsURL = workspaceFolderURL ?? gitSnapshot.repoRootURL else {
            completion(.failure(NSError(domain: "TopographSave", code: 1, userInfo: [NSLocalizedDescriptionKey: "Open a workspace folder first."])))
            return
        }
        let repoRoot = gitSnapshot.repoRootURL ?? wsURL
        let cleanRel = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        if let targetBranch, !targetBranch.isEmpty, targetBranch != gitSnapshot.branchName {
            Task { [weak self] in
                let res: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
                    switch GitService.createTemporaryWorktree(branch: targetBranch, repoRootURL: repoRoot) {
                    case .failure(let err):
                        return .failure(err)
                    case .success(let handle):
                        defer { GitService.removeTemporaryWorktree(handle, repoRootURL: repoRoot) }
                        let destURL = URL(fileURLWithPath: handle.path).appendingPathComponent(cleanRel)
                        do {
                            try FileManager.default.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                            if append, let existing = try? String(contentsOf: destURL, encoding: .utf8) {
                                try (existing + "\n\n" + content).write(to: destURL, atomically: true, encoding: .utf8)
                            } else {
                                try content.write(to: destURL, atomically: true, encoding: .utf8)
                            }
                            let add = GitService.runGit(arguments: ["add", "--", cleanRel], in: URL(fileURLWithPath: handle.path))
                            guard add.succeeded else {
                                return .failure(NSError(domain: "TopographSave", code: 2, userInfo: [NSLocalizedDescriptionKey: add.displayMessage]))
                            }
                            let commit = GitService.runGit(arguments: ["commit", "-m", commitMessage], in: URL(fileURLWithPath: handle.path))
                            guard commit.succeeded else {
                                return .failure(NSError(domain: "TopographSave", code: 3, userInfo: [NSLocalizedDescriptionKey: commit.displayMessage]))
                            }
                            return .success(())
                        } catch {
                            return .failure(error)
                        }
                    }
                }.value
                guard let self else { return }
                if case .success = res {
                    self.refreshGitStatus()
                    self.showTransientStatus("Saved & committed \(cleanRel) to \(targetBranch)")
                }
                completion(res)
            }
            return
        }

        let destURL = wsURL.appendingPathComponent(cleanRel)
        do {
            try FileManager.default.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if append, let existing = try? String(contentsOf: destURL, encoding: .utf8) {
                try (existing + "\n\n" + content).write(to: destURL, atomically: true, encoding: .utf8)
            } else {
                try content.write(to: destURL, atomically: true, encoding: .utf8)
            }
            refreshWorkspaceTree(silent: true, runLint: false)
            refreshGitStatus()
            openFile(at: destURL)
            showTransientStatus("Saved \(cleanRel)")
            completion(.success(()))
        } catch {
            completion(.failure(error))
        }
    }
}
