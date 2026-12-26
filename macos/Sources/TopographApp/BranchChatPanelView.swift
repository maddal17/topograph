import SwiftUI
import TopographCore
import UniformTypeIdentifiers

struct BranchChatPanelView: View {
    @ObservedObject var viewModel: StudioViewModel
    var isFullWorkspace: Bool = false
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isCommentDraftFocused: Bool
    @State private var composerHeight: CGFloat = 34
    @State private var composerFocusNonce: UUID? = nil
    @State private var commentDraftHeight: CGFloat = 54
    @State private var commentDraftFocusNonce: UUID? = nil

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var contentMaxWidth: CGFloat {
        isFullWorkspace ? 1240 : .infinity
    }

    var body: some View {
        VStack(spacing: 0) {
            chatHeader
            Rectangle().fill(theme.hairline).frame(height: 1)

            if viewModel.isProjectOnboardingActive {
                onboardingCard
                    .frame(maxWidth: contentMaxWidth)
                    .padding(.horizontal, isFullWorkspace ? 24 : 10)
                    .padding(.top, 8)
            }

            conversationStream

            bottomDockArea
        }
        .background(theme.windowBackground)
        .onAppear {
            if viewModel.activeBranchChat == nil {
                viewModel.loadBranchChatsForCurrentBranch()
            }
            if viewModel.branchChatSelectedAgent == .antigravity {
                viewModel.refreshAvailableChatModels(force: false)
            }
            if viewModel.inlineCommentDraft != nil {
                DispatchQueue.main.async { isCommentDraftFocused = true }
            } else {
                composerFocusNonce = UUID()
            }
        }
        .onChange(of: viewModel.inlineCommentDraft?.targetAnchor) { _, newValue in
            if newValue != nil {
                DispatchQueue.main.async { isCommentDraftFocused = true }
            }
        }
    }

    // MARK: - Single Clean Header Bar

    private var chatHeader: some View {
        HStack(spacing: 8) {
            Menu {
                if !viewModel.detachedChats.isEmpty {
                    Section("Local Chats (Any Branch)") {
                        ForEach(viewModel.detachedChats) { chat in
                            Button {
                                viewModel.selectChat(chat)
                            } label: {
                                if viewModel.activeBranchChat?.chatID == chat.chatID {
                                    Label(chat.title, systemImage: "checkmark")
                                } else {
                                    Text(chat.title)
                                }
                            }
                        }
                    }
                }
                if !viewModel.branchChats.isEmpty {
                    Section("Branch Chats") {
                        ForEach(viewModel.branchChats) { chat in
                            Button {
                                viewModel.selectBranchChat(chat)
                            } label: {
                                let label = chat.isPrimary ? "Primary (\(viewModel.currentBranchDisplayTitle))" : chat.title
                                if viewModel.activeBranchChat?.chatID == chat.chatID {
                                    Label(label, systemImage: "checkmark")
                                } else {
                                    Text(label)
                                }
                            }
                        }
                    }
                }
                Divider()
                Button {
                    viewModel.createNewDetachedChat(openFullScreen: isFullWorkspace)
                } label: {
                    Label("New Local Chat (Any Branch)", systemImage: "plus.bubble.fill")
                }
                Button {
                    viewModel.createNewSecondaryBranchChat()
                } label: {
                    Label("New Thread on Current Branch", systemImage: "plus.bubble")
                }
            } label: {
                HStack(spacing: 6) {
                    Circle()
                        .fill(viewModel.isBranchChatStreaming ? theme.accent : theme.accentNominal)
                        .frame(width: 7, height: 7)
                    Text(headerTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(theme.tertiaryText)
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: isFullWorkspace ? 380 : 210, alignment: .leading)

            if viewModel.activeBranchChat?.isDetached == true {
                if viewModel.isGitRepository {
                    let currentRef = viewModel.gitSnapshot.branchName
                    let selected = viewModel.detachedChatTargetBranch
                    let isIsolated = selected != nil && selected != currentRef
                    Menu {
                        Button {
                            viewModel.detachedChatTargetBranch = nil
                        } label: {
                            if selected == nil {
                                Label("Current / Read Any", systemImage: "checkmark")
                            } else {
                                Text("Current / Read Any")
                            }
                        }
                        Divider()
                        ForEach(viewModel.gitSnapshot.branchInfoList) { b in
                            Button {
                                viewModel.detachedChatTargetBranch = (b.name == currentRef) ? nil : b.name
                            } label: {
                                let label = b.name == currentRef ? "\(b.displayTitle) (Active)" : "\(b.displayTitle) (Worktree)"
                                if selected == b.name {
                                    Label(label, systemImage: "checkmark")
                                } else {
                                    Text(label)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: isIsolated ? "lock.shield.fill" : "arrow.triangle.branch")
                                .font(.system(size: 8.5, weight: .bold))
                            Text(isIsolated ? "WORKTREE: \(selected ?? "")" : "LOCAL · ANY BRANCH")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((isIsolated ? theme.accentAmber : theme.accentNominal).opacity(0.16))
                        .foregroundStyle(isIsolated ? theme.accentAmber : theme.accentNominal)
                        .clipShape(Capsule())
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help(isIsolated ? "Edits run inside a temporary isolated Git worktree for \(selected ?? "") without disturbing your open branch." : "Select a target branch to isolate cross-branch edits in a temporary Git worktree.")
                } else {
                    Text("LOCAL · ANY BRANCH")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(theme.accentNominal.opacity(0.16))
                        .foregroundStyle(theme.accentNominal)
                        .clipShape(Capsule())
                        .help("Stored locally on this Mac (not in Git)")
                }
            } else if isFullWorkspace && viewModel.isGitRepository && !viewModel.isOnBaseBranch {
                let changed = viewModel.gitSnapshot.changedFilesVsBaseCount
                if changed > 0 {
                    Button {
                        viewModel.isBranchChatFullScreen = false
                        viewModel.startBranchDiffReview()
                    } label: {
                        Text("\(changed) changed vs \(viewModel.gitSnapshot.baseBranchName)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(theme.accentAmber.opacity(0.16))
                            .foregroundStyle(theme.accentAmber)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("Open Branch Diff Review mode")
                }
            }

            Spacer(minLength: 8)

            // Context Health Pill
            let ctxStats = viewModel.activeChatContextStats
            if ctxStats.messageCount > 0 || ctxStats.isHighUsage {
                let kChars = String(format: "%.1fk", Double(ctxStats.estimatedChars) / 1000.0)
                HStack(spacing: 3) {
                    Text(ctxStats.storageMode == .topographLocal ? "LOCAL" : "NATIVE")
                        .font(.system(size: 8, weight: .bold, design: .monospaced))
                    Text("· \(kChars)")
                        .font(.system(size: 8.5, design: .monospaced))
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background((ctxStats.isHighUsage ? theme.accentAmber : theme.controlBackground).opacity(ctxStats.isHighUsage ? 0.2 : 1))
                .foregroundStyle(ctxStats.isHighUsage ? theme.accentAmber : theme.tertiaryText)
                .clipShape(Capsule())
                .help("\(ctxStats.messageCount) message(s), ~\(ctxStats.estimatedChars) chars (\(ctxStats.storageMode.displayName)). Use ••• → Compact & Continue when long.")
            }

            Button {
                viewModel.toggleBranchChatFullScreen()
            } label: {
                Image(systemName: isFullWorkspace ? "sidebar.right" : "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                    .frame(width: 24, height: 24)
                    .background(theme.controlBackground.opacity(0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .help(isFullWorkspace ? "Dock Chat to Right & Show Editor" : "Expand Chat Full-Screen (with Sidebar)")

            Button {
                if viewModel.activeBranchChat?.isDetached == true {
                    viewModel.createNewDetachedChat(openFullScreen: isFullWorkspace)
                } else {
                    viewModel.createNewSecondaryBranchChat()
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.secondaryText)
                    .frame(width: 24, height: 24)
                    .background(theme.controlBackground.opacity(0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .buttonStyle(.plain)
            .help(viewModel.activeBranchChat?.isDetached == true ? "New local detached chat" : "New chat thread on this branch")

            Menu {
                Button {
                    viewModel.compactActiveBranchChat()
                } label: {
                    Label("Compact & Continue in Fresh Thread", systemImage: "arrow.down.right.and.arrow.up.left")
                }
                .disabled(viewModel.isBranchChatStreaming || viewModel.branchChatMessages.isEmpty)

                Button {
                    viewModel.clearActiveBranchChatMessages()
                } label: {
                    Label("Clear Conversation", systemImage: "eraser")
                }
                .disabled(viewModel.isBranchChatStreaming || viewModel.branchChatMessages.isEmpty)

                if let active = viewModel.activeBranchChat, !active.isPrimary {
                    Button(role: .destructive) {
                        viewModel.deleteSecondaryBranchChat(active)
                    } label: {
                        Label("Delete This Thread", systemImage: "trash")
                    }
                    .disabled(viewModel.isBranchChatStreaming)
                }

                Divider()

                Button {
                    viewModel.activateProjectOnboardingInChat()
                } label: {
                    Label("Set Up Project with AI", systemImage: "wand.and.stars")
                }

                if viewModel.isGitRepository {
                    Button {
                        viewModel.openBranchManager(focusCreate: false)
                    } label: {
                        Label("Open Branch Workbench…", systemImage: "arrow.triangle.branch")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.secondaryText)
                    .frame(width: 24, height: 24)
                    .background(theme.controlBackground.opacity(0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Chat options")

            Button {
                viewModel.isBranchChatFullScreen = false
                viewModel.isBranchChatVisible = false
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.secondaryText)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Close Branch Chat (⌘L)")
        }
        .padding(.horizontal, isFullWorkspace ? 18 : 10)
        .frame(height: 40)
        .background(theme.toolbarBackground)
    }

    private var headerTitle: String {
        if let active = viewModel.activeBranchChat, !active.isPrimary {
            return active.title
        }
        return viewModel.isGitRepository ? viewModel.currentBranchDisplayTitle : "Workspace Chat"
    }

    // MARK: - Conversation Stream & Whiteboard Empty State

    private var conversationStream: some View {
        let validPaths = viewModel.workspaceRelativeFilePathSet
        let streamTailLen = viewModel.branchChatMessages.last?.text.count ?? 0
        let streamToolCount = viewModel.branchChatMessages.last?.toolEvents.count ?? 0

        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if viewModel.branchChatMessages.isEmpty {
                        whiteboardEmptyState
                    } else {
                        ForEach(viewModel.branchChatMessages) { msg in
                            ChatMarkdownMessageView(
                                message: msg,
                                agentDisplayName: viewModel.branchChatSelectedAgent.displayName,
                                theme: theme,
                                isStreamingAny: viewModel.isBranchChatStreaming,
                                validWorkspacePaths: validPaths,
                                onOpenFile: { rel, inSplit in
                                    viewModel.openWorkspaceFileFromChat(rel, inSplit: inSplit)
                                },
                                onInspectDiagram: { item in
                                    viewModel.openInlineMediaLightbox(item)
                                },
                                onCopyText: { text, label in
                                    viewModel.copyTextWithStatus(text, label: label)
                                },
                                onSaveCodeBlock: { language, code, suggestedFilename in
                                    viewModel.pendingSaveChatArtifact = SaveChatArtifactRequest(
                                        language: language,
                                        code: code,
                                        suggestedFilename: suggestedFilename
                                    )
                                },
                                onOpenLink: { url in
                                    viewModel.openChatLink(url)
                                },
                                onQuoteText: { text, msgID, msgText in
                                    viewModel.quoteSelectionOrFallback(text, sourceMessageID: msgID, sourceMessageText: msgText)
                                    composerFocusNonce = UUID()
                                },
                                onRetry: msg.role == "assistant" ? {
                                    viewModel.retryBranchChatTurn(assistantMessageID: msg.messageID)
                                } : nil
                            )
                            .id(msg.messageID)
                        }
                    }

                    if let err = viewModel.branchChatLastError,
                       err.localizedCaseInsensitiveContains("not logged in") || err.localizedCaseInsensitiveContains("/login") {
                        HStack(spacing: 8) {
                            Image(systemName: "person.crop.circle.badge.exclamationmark")
                                .foregroundStyle(theme.accentAmber)
                            Text("Claude CLI isn't logged in. Run `claude` → `/login` or switch to AGY.")
                                .font(.caption)
                            Spacer()
                            Button("Switch to AGY") {
                                viewModel.updateActiveChatAgent(.antigravity)
                                viewModel.branchChatLastError = nil
                            }
                            .controlSize(.small)
                        }
                        .padding(10)
                        .background(theme.accentAmber.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("chat-bottom-anchor")
                }
                .padding(.horizontal, isFullWorkspace ? 28 : 14)
                .padding(.vertical, isFullWorkspace ? 24 : 12)
                .frame(maxWidth: contentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .onChange(of: viewModel.branchChatMessages.count) { _, _ in
                proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
            }
            .onChange(of: streamTailLen) { _, _ in
                if viewModel.isBranchChatStreaming {
                    proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
                }
            }
            .onChange(of: streamToolCount) { _, _ in
                if viewModel.isBranchChatStreaming {
                    proxy.scrollTo("chat-bottom-anchor", anchor: .bottom)
                }
            }
        }
    }

    private var whiteboardEmptyState: some View {
        VStack(spacing: isFullWorkspace ? 20 : 14) {
            Spacer().frame(height: isFullWorkspace ? 36 : 10)

            VStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: isFullWorkspace ? 32 : 24, weight: .medium))
                    .foregroundStyle(theme.accent)

                Text(viewModel.isGitRepository ? viewModel.currentBranchDisplayTitle : "Workspace Branch Chat")
                    .font(.system(size: isFullWorkspace ? 21 : 15, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                    .multilineTextAlignment(.center)

                Text("Ask \(viewModel.branchChatSelectedAgent.displayName) to design diagrams, explain diffs, resolve inline comments, or generate Walkthrough Boards — every referenced file is clickable.")
                    .font(.system(size: isFullWorkspace ? 13 : 11.5))
                    .foregroundStyle(theme.secondaryText)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)

                HStack(spacing: 8) {
                    if viewModel.isGitRepository && !viewModel.isOnBaseBranch && viewModel.gitSnapshot.changedFilesVsBaseCount > 0 {
                        Button {
                            viewModel.isBranchChatFullScreen = false
                            viewModel.startBranchDiffReview()
                        } label: {
                            Label("\(viewModel.gitSnapshot.changedFilesVsBaseCount) changed vs \(viewModel.gitSnapshot.baseBranchName)", systemImage: "square.on.square.dashed")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    if viewModel.totalOpenWorkspaceReviews > 0 {
                        Button {
                            viewModel.isPendingCommentsExpanded = true
                        } label: {
                            Label("\(viewModel.totalOpenWorkspaceReviews) open comment\(viewModel.totalOpenWorkspaceReviews == 1 ? "" : "s")", systemImage: "bubble.left.fill")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
                .padding(.top, 2)
            }

            let columns = isFullWorkspace
                ? [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                : [GridItem(.flexible())]

            LazyVGrid(columns: columns, spacing: 10) {
                starterCard(
                    title: "Review vs \(viewModel.gitSnapshot.baseBranchName)",
                    subtitle: "Summarize risks, architectural drift, and open questions",
                    systemImage: "square.on.square.dashed"
                ) {
                    viewModel.sendBranchChatPrompt("Review all changes on this branch relative to `\(viewModel.gitSnapshot.baseBranchName)` using `topograph_branch_diff` and summarize risks, drift, and open questions.")
                }

                starterCard(
                    title: "Validate workspace",
                    subtitle: "Run Topograph lint across changed diagrams and specs",
                    systemImage: "checkmark.shield"
                ) {
                    viewModel.sendBranchChatPrompt("Validate all changed diagrams and specs in this workspace using `topograph_validate` and fix any errors.")
                }

                starterCard(
                    title: "Generate Walkthrough",
                    subtitle: "Create an RFC board with PlantUML & code_peek cards",
                    systemImage: "doc.richtext"
                ) {
                    viewModel.sendBranchChatPrompt("Create or update a concise Walkthrough Board Markdown RFC summarizing this branch's changes with embedded PlantUML and `code_peek` cards.")
                }

                starterCard(
                    title: "Set up project",
                    subtitle: "Scaffold module folders, READMEs, and starter diagrams",
                    systemImage: "wand.and.stars"
                ) {
                    viewModel.activateProjectOnboardingInChat()
                }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity)
    }

    private func starterCard(
        title: String,
        subtitle: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .frame(width: 24, height: 24)
                    .background(theme.accent.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 6))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(theme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isBranchChatStreaming)
    }

    // MARK: - Onboarding & Inline Comment Draft Cards

    private var onboardingCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.accent)
                Text("Set up your workspace with AI")
                    .font(.system(size: 12, weight: .bold))
                Spacer()
                Button("Dismiss") {
                    viewModel.isProjectOnboardingActive = false
                }
                .buttonStyle(.plain)
                .font(.caption2)
                .foregroundStyle(theme.secondaryText)
            }
            Text("Describe what you're building, your domains/services, any code repos, and how you work. The AI reads `README.md` (or Topograph's built-in blueprint) and scaffolds your folders and starter diagrams.")
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                onboardingStarterButton("Microservices") {
                    viewModel.branchChatComposerText = "We are building a microservices system with services: [list services]. Linked code repos: [paths or none]. Please set up module folders, README frontmatter, .topograph.json, and a system context diagram."
                }
                onboardingStarterButton("Modular Monolith") {
                    viewModel.branchChatComposerText = "We are designing a modular monolith with domains: [list domains]. Database: [PostgreSQL/etc.]. Please scaffold the module folders, READMEs, and starter architecture diagrams."
                }
                onboardingStarterButton("Event-Driven") {
                    viewModel.branchChatComposerText = "We are building an event-driven platform with producers/consumers: [describe flows & topics]. Please set up the Topograph workspace folders, contracts, and starter sequence/context diagrams."
                }
            }
        }
        .padding(11)
        .background(theme.accent.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(theme.accent.opacity(0.28), lineWidth: 1)
        )
    }

    private func onboardingStarterButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 10, weight: .semibold))
            .buttonStyle(.bordered)
            .controlSize(.mini)
    }

    private var inlineCommentDraftCard: some View {
        let draft = viewModel.inlineCommentDraft
        let isEmpty = (draft?.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("COMMENT ON")
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(theme.accent.opacity(0.18))
                    .foregroundStyle(theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                Text(draft?.targetAnchor ?? "")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button {
                    viewModel.cancelInlineCommentDraft()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.secondaryText)
                }
                .buttonStyle(.plain)
            }

            if let filePath = draft?.filePath, !filePath.isEmpty {
                Text(filePath)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            ChatComposerTextView(
                text: Binding(
                    get: { viewModel.inlineCommentDraft?.body ?? "" },
                    set: { viewModel.inlineCommentDraft?.body = $0 }
                ),
                dynamicHeight: $commentDraftHeight,
                placeholder: "Write a review comment…",
                isDisabled: false,
                focusNonce: commentDraftFocusNonce,
                minHeight: 48,
                maxHeight: 132,
                fontSize: 12,
                onSubmit: {
                    guard !isEmpty else { return }
                    viewModel.submitInlineCommentDraft(sendImmediately: false)
                },
                onCmdSubmit: {
                    guard !isEmpty else { return }
                    viewModel.submitInlineCommentDraft(sendImmediately: true)
                },
                onEscape: {
                    viewModel.cancelInlineCommentDraft()
                }
            )
            .frame(height: commentDraftHeight)
            .padding(.horizontal, 4)
            .background(theme.controlBackground)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(theme.accent.opacity(0.45), lineWidth: 1)
            )
            .onAppear {
                commentDraftFocusNonce = UUID()
            }

            HStack(spacing: 8) {
                Text("↵ Pending · ⇧↵ New line · ⌘↵ Send now · Esc Cancel")
                    .font(.system(size: 9.5))
                    .foregroundStyle(theme.tertiaryText)
                    .lineLimit(1)
                Spacer()
                Button("Add to Pending") {
                    viewModel.submitInlineCommentDraft(sendImmediately: false)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(isEmpty)

                Button {
                    viewModel.submitInlineCommentDraft(sendImmediately: true)
                } label: {
                    Label(viewModel.isBranchChatStreaming ? "Queue Now" : "Send Now", systemImage: "paperplane.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
                .disabled(isEmpty)
            }
        }
        .padding(10)
        .background(theme.accent.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.accent.opacity(0.25), lineWidth: 1))
    }

    // MARK: - Comments Drawer

    private var pendingCommentsTray: some View {
        let pendingCount = viewModel.pendingUnsentCommentCount
        let sentCount = viewModel.sentAwaitingCommentCount
        let resolvedCount = viewModel.resolvedCommentCount
        let filtered = viewModel.filteredDrawerComments
        let selectedCount = viewModel.selectedPendingComments.count

        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.14)) {
                            viewModel.isPendingCommentsExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: viewModel.isPendingCommentsExpanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(theme.secondaryText)
                                .frame(width: 10)
                            Image(systemName: "bubble.left.and.text.bubble.right.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(pendingCount > 0 ? theme.accentAmber : theme.accent)
                            Text("Comments")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(theme.primaryText)
                        }
                    }
                    .buttonStyle(.plain)

                    HStack(spacing: 4) {
                        if pendingCount > 0 { commentCounterPill("\(pendingCount) pending", color: theme.accentAmber) }
                        if sentCount > 0 { commentCounterPill("\(sentCount) sent", color: theme.accent) }
                        if resolvedCount > 0 { commentCounterPill("\(resolvedCount) resolved", color: theme.accentNominal) }
                    }

                    Spacer(minLength: 4)

                    if resolvedCount > 0 && viewModel.workspaceFolderURL != nil {
                        Button("Clean") {
                            viewModel.cleanResolvedCommentsFromGit()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }

                    if selectedCount > 0 {
                        Button("Send All") {
                            viewModel.sendAllSelectedPendingCommentsNow()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }

                if viewModel.isPendingCommentsExpanded {
                    Picker("Filter", selection: $viewModel.commentTrayFilter) {
                        ForEach(CommentTrayFilter.allCases) { f in
                            Text(f.rawValue).tag(f)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.mini)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.accentAmber.opacity(pendingCount > 0 ? 0.08 : 0.03))

            if viewModel.isPendingCommentsExpanded {
                if filtered.isEmpty {
                    Text("No \(viewModel.commentTrayFilter.rawValue.lowercased()) comments.")
                        .font(.system(size: 10.5).italic())
                        .foregroundStyle(theme.tertiaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(filtered) { thread in
                                pendingCommentRow(thread)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                    }
                    .frame(maxHeight: 165)
                }
            }
        }
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.hairline, lineWidth: 1))
    }

    private func commentCounterPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(color.opacity(0.16))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    private func pendingCommentRow(_ thread: ReviewAnnotationThread) -> some View {
        let isResolved = thread.status == .resolved || thread.status == .dismissed
        let isSent = !isResolved && viewModel.sentPendingCommentIDs.contains(thread.id)
        let isSelected = !isResolved && !viewModel.excludedPendingCommentIDs.contains(thread.id)
        let body = thread.messages.first?.body ?? ""
        return HStack(alignment: .top, spacing: 6) {
            if !isResolved {
                Button {
                    viewModel.togglePendingCommentSelection(thread.id)
                } label: {
                    Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                        .font(.system(size: 12))
                        .foregroundStyle(isSelected ? theme.accent : theme.tertiaryText)
                }
                .buttonStyle(.plain)
                .padding(.top, 1)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.accentNominal)
                    .padding(.top, 1.5)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Button {
                        if viewModel.isBranchChatFullScreen { viewModel.isBranchChatFullScreen = false }
                        viewModel.jumpToPendingComment(thread)
                    } label: {
                        Text(thread.targetAnchor.isEmpty ? thread.filePath : thread.targetAnchor)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.accent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.plain)

                    if isResolved {
                        commentCounterPill("RESOLVED", color: theme.accentNominal)
                    } else if isSent {
                        commentCounterPill("SENT", color: theme.accent)
                    } else {
                        commentCounterPill("PENDING", color: theme.accentAmber)
                    }
                    Spacer(minLength: 2)
                }

                if let firstMsg = thread.messages.first {
                    let ts = ReviewDateFormatter.format(firstMsg.createdAt)
                    Text(ts.isEmpty ? firstMsg.author : "\(firstMsg.author) · \(ts)")
                        .font(.system(size: 9))
                        .foregroundStyle(theme.tertiaryText)
                        .lineLimit(1)
                }

                Text(body)
                    .font(.system(size: 10.5))
                    .foregroundStyle(isResolved ? theme.tertiaryText : (isSelected ? theme.primaryText : theme.secondaryText))
                    .lineLimit(2)
            }

            HStack(spacing: 4) {
                if !isResolved {
                    Button {
                        viewModel.sendSinglePendingCommentNow(thread)
                    } label: {
                        Image(systemName: "paperplane")
                            .font(.system(size: 9.5))
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                    .help(viewModel.isBranchChatStreaming ? "Queue comment for next turn" : "Send comment now")

                    Button {
                        viewModel.dismissPendingComment(thread)
                    } label: {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        viewModel.reopenReviewThread(threadID: thread.id)
                    } label: {
                        Image(systemName: "arrow.uturn.backward.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    viewModel.deleteCommentThread(thread.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 9.5))
                        .foregroundStyle(theme.tertiaryText)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 1)
        }
        .padding(6)
        .background(theme.controlBackground.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - Slash Commands & @ File Mentions

    private struct SlashCommandOption: Identifiable {
        let id: String
        let command: String
        let description: String
        let systemImage: String
    }

    private var slashCommandOptions: [SlashCommandOption] {
        [
            SlashCommandOption(id: "diff", command: "/diff", description: "Review all branch changes vs \(viewModel.gitSnapshot.baseBranchName)", systemImage: "square.on.square.dashed"),
            SlashCommandOption(id: "validate", command: "/validate", description: "Validate all diagrams & specs in workspace", systemImage: "checkmark.shield"),
            SlashCommandOption(id: "comments", command: "/comments", description: "Resolve all open review comments", systemImage: "bubble.left.and.text.bubble.right"),
            SlashCommandOption(id: "walkthrough", command: "/walkthrough", description: "Create/update Walkthrough Board RFC", systemImage: "doc.richtext"),
            SlashCommandOption(id: "commit", command: "/commit", description: "Summarize & commit changes locally", systemImage: "point.3.connected.trianglepath.dotted"),
            SlashCommandOption(id: "setup", command: "/setup", description: "Run AI project setup onboarding", systemImage: "wand.and.stars"),
            SlashCommandOption(id: "clear", command: "/clear", description: "Clear current chat conversation", systemImage: "eraser")
        ]
    }

    private var matchingSlashCommands: [SlashCommandOption] {
        let raw = viewModel.branchChatComposerText
        guard raw.hasPrefix("/"), !raw.contains("\n") else { return [] }
        let q = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if q == "/" { return slashCommandOptions }
        return slashCommandOptions.filter { $0.command.hasPrefix(q) || $0.description.localizedCaseInsensitiveContains(String(q.dropFirst())) }
    }

    private var activeAtMentionQuery: String? {
        let text = viewModel.branchChatComposerText
        guard let atIdx = text.lastIndex(of: "@") else { return nil }
        if atIdx > text.startIndex {
            let prev = text[text.index(before: atIdx)]
            if !prev.isWhitespace && !prev.isNewline { return nil }
        }
        let after = String(text[text.index(after: atIdx)...])
        if after.contains(" ") || after.contains("\n") { return nil }
        return after
    }

    private var matchingMentionFiles: [String] {
        guard let q = activeAtMentionQuery else { return [] }
        let selectedBranch = viewModel.branchMentionSelectedBranch
        let sourceList: [String]
        if selectedBranch.isEmpty {
            sourceList = viewModel.workspaceRelativeFilePaths
        } else {
            sourceList = viewModel.branchFilesCache[selectedBranch] ?? []
        }
        let filtered = sourceList.filter { rel in
            let tag = selectedBranch.isEmpty ? rel : "\(selectedBranch):\(rel)"
            return !viewModel.branchChatAttachedFiles.contains(tag)
        }
        if q.isEmpty { return Array(filtered.prefix(10)) }
        return Array(filtered.filter { $0.localizedCaseInsensitiveContains(q) }.prefix(10))
    }

    private func selectMentionFile(_ relPath: String) {
        let branch = viewModel.branchMentionSelectedBranch.isEmpty ? nil : viewModel.branchMentionSelectedBranch
        viewModel.attachBranchFileToChat(branch: branch, relativePath: relPath)
        if let atIdx = viewModel.branchChatComposerText.lastIndex(of: "@") {
            viewModel.branchChatComposerText = String(viewModel.branchChatComposerText[..<atIdx])
        }
        composerFocusNonce = UUID()
    }

    private func runSlashCommand(_ cmd: SlashCommandOption) {
        viewModel.branchChatComposerText = ""
        switch cmd.id {
        case "diff":
            viewModel.sendBranchChatPrompt("Review all changes on this branch relative to `\(viewModel.gitSnapshot.baseBranchName)` using `topograph_branch_diff` and summarize risks, drift, and open questions.")
        case "validate":
            viewModel.sendBranchChatPrompt("Validate all changed diagrams and specs in this workspace using `topograph_validate` and fix any errors.")
        case "comments":
            viewModel.resolveAllOpenReviewsInBranchChat()
        case "walkthrough":
            viewModel.sendBranchChatPrompt("Create or update a concise Walkthrough Board Markdown RFC summarizing this branch's changes with embedded PlantUML and `code_peek` cards.")
        case "commit":
            viewModel.sendBranchChatPrompt("Summarize the changes on this branch and commit them locally with a concise commit message (do NOT push).")
        case "setup":
            viewModel.activateProjectOnboardingInChat()
        case "clear":
            viewModel.clearActiveBranchChatMessages()
        default:
            break
        }
    }

    private func submitComposer() {
        let raw = viewModel.branchChatComposerText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = slashCommandOptions.first(where: { $0.command == raw }) {
            if !viewModel.isBranchChatStreaming {
                runSlashCommand(exact)
            }
        } else {
            viewModel.sendBranchChatComposer()
        }
    }

    // MARK: - Floating Composer Dock

    private var bottomDockArea: some View {
        let selectedCount = viewModel.selectedPendingComments.count
        let attachedCount = viewModel.attachPendingCommentsOnSend ? selectedCount : 0
        let hasText = !viewModel.branchChatComposerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let canSend = hasText || attachedCount > 0 || !viewModel.branchChatAttachedFiles.isEmpty || !viewModel.branchChatAttachedImages.isEmpty || !viewModel.branchChatQuotedSnippetsByID.isEmpty
        let slashMatches = matchingSlashCommands
        let showMentionPopup = activeAtMentionQuery != nil
        let mentionMatches = matchingMentionFiles
        let queued = viewModel.activeQueuedMessages

        return VStack(spacing: 8) {
            if viewModel.inlineCommentDraft != nil {
                inlineCommentDraftCard
            }

            if !viewModel.workspaceAllComments.isEmpty {
                pendingCommentsTray
            }

            if !queued.isEmpty {
                queuedMessagesBar(queued)
            }

            if !slashMatches.isEmpty {
                slashCommandPopup(slashMatches)
            } else if showMentionPopup {
                mentionFilePopup(mentionMatches)
            }

            floatingComposerCard(canSend: canSend, selectedPendingCount: selectedCount)
        }
        .padding(.horizontal, isFullWorkspace ? 28 : 10)
        .padding(.bottom, isFullWorkspace ? 16 : 10)
        .padding(.top, 4)
        .frame(maxWidth: contentMaxWidth)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    private func queuedMessagesBar(_ items: [QueuedChatPrompt]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(theme.accent)
                Text("QUEUED (\(items.count)) — sends automatically when current reply finishes")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
                Spacer()
            }
            ForEach(items) { item in
                HStack(spacing: 6) {
                    Text(item.displayText)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !item.imagePaths.isEmpty {
                        Text("\(item.imagePaths.count) img")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(theme.accent)
                    }
                    if !item.attachedFiles.isEmpty {
                        Text("\(item.attachedFiles.count) file")
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundStyle(theme.secondaryText)
                    }
                    Spacer()
                    if !viewModel.isBranchChatStreaming {
                        Button("Send") {
                            viewModel.sendQueuedMessageNow(id: item.id, chatID: item.chatID)
                        }
                        .controlSize(.mini)
                    }
                    Button {
                        viewModel.editQueuedMessage(id: item.id, chatID: item.chatID)
                        composerFocusNonce = UUID()
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("Move back to composer to edit")
                    Button {
                        viewModel.removeQueuedMessage(id: item.id, chatID: item.chatID)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(theme.tertiaryText)
                    }
                    .buttonStyle(.plain)
                    .help("Remove from queue")
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(theme.controlBackground.opacity(0.75))
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(8)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.accent.opacity(0.28), lineWidth: 1))
    }

    private func slashCommandPopup(_ items: [SlashCommandOption]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(items) { item in
                Button {
                    runSlashCommand(item)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.systemImage)
                            .font(.system(size: 10.5))
                            .foregroundStyle(theme.accent)
                            .frame(width: 16)
                        Text(item.command)
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(theme.primaryText)
                        Text(item.description)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.secondaryText)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.accent.opacity(0.35), lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
    }

    private func mentionFilePopup(_ files: [String]) -> some View {
        let selectedBranch = viewModel.branchMentionSelectedBranch
        return VStack(alignment: .leading, spacing: 4) {
            if viewModel.isGitRepository && !viewModel.gitSnapshot.branchInfoList.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        branchFilterPill(label: "Current", ref: "", isSelected: selectedBranch.isEmpty)
                        ForEach(viewModel.gitSnapshot.branchInfoList) { b in
                            branchFilterPill(label: b.isBaseBranch ? b.name : b.displayTitle, ref: b.name, isSelected: selectedBranch == b.name)
                        }
                    }
                    .padding(.horizontal, 4)
                }
                Rectangle().fill(theme.hairline).frame(height: 1)
            }

            if viewModel.isLoadingMentionBranchFiles && !selectedBranch.isEmpty {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Loading files from \(selectedBranch)…")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.secondaryText)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
            } else if files.isEmpty {
                Text("No matching files in \(selectedBranch.isEmpty ? "current workspace" : selectedBranch).")
                    .font(.system(size: 10.5).italic())
                    .foregroundStyle(theme.tertiaryText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
            } else {
                ForEach(files, id: \.self) { rel in
                    Button {
                        selectMentionFile(rel)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "doc.text")
                                .font(.system(size: 10))
                                .foregroundStyle(theme.accent)
                            if !selectedBranch.isEmpty {
                                Text(selectedBranch)
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(theme.accent.opacity(0.14))
                                    .foregroundStyle(theme.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            }
                            Text(rel)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(theme.primaryText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(5)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.accent.opacity(0.35), lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
    }

    private func branchFilterPill(label: String, ref: String, isSelected: Bool) -> some View {
        Button {
            viewModel.loadFilesForMentionBranch(ref)
        } label: {
            Text(label)
                .font(.system(size: 9.5, weight: isSelected ? .bold : .medium))
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(isSelected ? theme.accent.opacity(0.18) : theme.controlBackground)
                .foregroundStyle(isSelected ? theme.accent : theme.secondaryText)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func floatingComposerCard(canSend: Bool, selectedPendingCount: Int) -> some View {
        let hasActiveChip = viewModel.branchChatIncludeActiveFile && viewModel.currentFileURL != nil
        let showChipsRow = hasActiveChip || !viewModel.branchChatAttachedFiles.isEmpty || !viewModel.branchChatAttachedImages.isEmpty || selectedPendingCount > 0

        return VStack(alignment: .leading, spacing: 4) {
            if showChipsRow {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(viewModel.branchChatAttachedImages, id: \.self) { imgPath in
                            let imgURL = URL(fileURLWithPath: imgPath)
                            ZStack(alignment: .topTrailing) {
                                if let nsImg = NSImage(contentsOfFile: imgPath) {
                                    Button {
                                        viewModel.openInlineMediaLightbox(MarkdownMediaItem(
                                            kind: .image,
                                            title: imgURL.lastPathComponent,
                                            imageFileURL: imgURL
                                        ))
                                    } label: {
                                        Image(nsImage: nsImg)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 44, height: 44)
                                            .clipShape(RoundedRectangle(cornerRadius: 7))
                                            .overlay(RoundedRectangle(cornerRadius: 7).stroke(theme.hairline, lineWidth: 1))
                                    }
                                    .buttonStyle(.plain)
                                }
                                Button {
                                    viewModel.removeAttachedImageFromBranchChat(imgPath)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.white, Color.black.opacity(0.7))
                                }
                                .buttonStyle(.plain)
                                .offset(x: 4, y: -4)
                            }
                            .padding(.trailing, 4)
                            .padding(.top, 4)
                        }
                        if hasActiveChip, let activeName = viewModel.currentFileURL?.lastPathComponent {
                            attachmentChip(label: activeName, icon: "doc.fill", color: theme.accent) {
                                viewModel.branchChatIncludeActiveFile = false
                            }
                        }
                        ForEach(viewModel.branchChatAttachedFiles, id: \.self) { rel in
                            attachmentChip(label: rel, icon: "paperclip", color: theme.secondaryText) {
                                viewModel.removeAttachedFileFromBranchChat(rel)
                            }
                        }
                        if selectedPendingCount > 0 {
                            Button {
                                viewModel.attachPendingCommentsOnSend.toggle()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: viewModel.attachPendingCommentsOnSend ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 9.5))
                                    Text("\(selectedPendingCount) comment\(selectedPendingCount == 1 ? "" : "s")")
                                        .font(.system(size: 10, weight: .semibold))
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(viewModel.attachPendingCommentsOnSend ? theme.accentAmber.opacity(0.18) : theme.controlBackground)
                                .foregroundStyle(viewModel.attachPendingCommentsOnSend ? theme.accentAmber : theme.secondaryText)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.top, 8)
                }
            }

            ChatComposerTextView(
                text: $viewModel.branchChatComposerText,
                dynamicHeight: $composerHeight,
                placeholder: viewModel.isBranchChatStreaming
                    ? "Keep typing your next message… (Enter queues it)"
                    : (isFullWorkspace
                        ? "Ask anything across any branch… (Enter send, ⌘⇧Q quote inline, ⌘V paste image, @ files)"
                        : "Message… (⌘⇧Q quote inline, ⌘V paste image, @ files)"),
                isDisabled: false,
                focusNonce: composerFocusNonce,
                inlineQuotesByID: viewModel.branchChatQuotedSnippetsByID,
                insertQuoteRequest: viewModel.pendingInlineQuoteInsert,
                onReferencedQuoteIDsChanged: { activeIDs in
                    viewModel.syncReferencedInlineQuoteIDs(activeIDs)
                },
                onSubmit: submitComposer,
                onPasteImageData: { data, ext in
                    viewModel.attachPastedImageData(data, preferredExtension: ext)
                }
            )
            .frame(height: composerHeight)
            .padding(.horizontal, 8)
            .padding(.top, showChipsRow ? 0 : 4)

            HStack(spacing: 6) {
                // Unified Agent + Model selector pill
                Menu {
                    Section("Agent") {
                        ForEach(AgentKind.allCases, id: \.self) { kind in
                            Button {
                                viewModel.updateActiveChatAgent(kind)
                            } label: {
                                if viewModel.branchChatSelectedAgent == kind {
                                    Label(kind.displayName, systemImage: "checkmark")
                                } else {
                                    Text(kind.displayName)
                                }
                            }
                        }
                    }
                    Section("Model (\(viewModel.branchChatSelectedAgent.displayName))") {
                        ForEach(viewModel.activeAgentModelOptions) { option in
                            Button {
                                viewModel.updateActiveChatModel(option.id)
                            } label: {
                                if viewModel.branchChatSelectedModel == option.id {
                                    Label(option.displayName, systemImage: "checkmark")
                                } else {
                                    Text(option.displayName)
                                }
                            }
                        }
                    }
                    if viewModel.branchChatSelectedAgent == .antigravity {
                        Divider()
                        Button {
                            viewModel.refreshAvailableChatModels(force: true)
                        } label: {
                            Label("Refresh Models", systemImage: "arrow.clockwise")
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        if viewModel.isLoadingBranchChatModels && viewModel.branchChatSelectedAgent == .antigravity {
                            ProgressView().controlSize(.mini)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(theme.accent)
                        }
                        let shortAgent = viewModel.branchChatSelectedAgent == .antigravity ? "AGY" : "Claude"
                        Text("\(shortAgent) · \(viewModel.activeModelDisplayName)")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7.5, weight: .bold))
                            .foregroundStyle(theme.tertiaryText)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(theme.controlBackground)
                    .clipShape(Capsule())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Switch agent or model")

                // Compact Edit / Plan toggle pill
                Button {
                    viewModel.updateActiveChatMode(viewModel.branchChatSelectedMode == .edit ? .plan : .edit)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: viewModel.branchChatSelectedMode == .edit ? "pencil" : "list.bullet.clipboard")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(viewModel.branchChatSelectedMode.displayName)
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(viewModel.branchChatSelectedMode == .plan ? theme.accentAmber.opacity(0.16) : theme.controlBackground)
                    .foregroundStyle(viewModel.branchChatSelectedMode == .plan ? theme.accentAmber : theme.secondaryText)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(viewModel.branchChatSelectedMode == .edit ? "Edit mode: agent can modify branch files" : "Plan mode: read-only planning")

                // Design Prompt Presets menu
                Menu {
                    ForEach(viewModel.workspaceLintConfig.effectivePromptPresets) { preset in
                        Button {
                            viewModel.branchChatComposerText = preset.prompt
                            composerFocusNonce = UUID()
                        } label: {
                            Label(preset.title, systemImage: preset.icon)
                        }
                    }
                } label: {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .frame(width: 24, height: 22)
                        .background(theme.controlBackground)
                        .clipShape(Capsule())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Insert a Systems Design prompt preset")

                // Quote selected AI text button (⌘⇧Q)
                Button {
                    viewModel.quoteSelectionOrFallback("")
                    composerFocusNonce = UUID()
                } label: {
                    Image(systemName: "quote.opening")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 24, height: 22)
                        .background(theme.controlBackground)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut("q", modifiers: [.command, .shift])
                .help("Quote selected text from AI reply (⌘⇧Q)")

                // Attach Image button
                Button {
                    viewModel.attachImageFilesFromPanel()
                } label: {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 24, height: 22)
                        .background(theme.controlBackground)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Attach image(s) — or paste / drag-and-drop")

                // @ Attach File button
                Button {
                    if !viewModel.branchChatComposerText.hasSuffix("@") {
                        let needsSpace = !viewModel.branchChatComposerText.isEmpty && !viewModel.branchChatComposerText.hasSuffix(" ") && !viewModel.branchChatComposerText.hasSuffix("\n")
                        viewModel.branchChatComposerText += (needsSpace ? " @" : "@")
                    }
                    composerFocusNonce = UUID()
                } label: {
                    Text("@")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 24, height: 22)
                        .background(theme.controlBackground)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Tag a file from any branch")

                Spacer(minLength: 4)

                if viewModel.isBranchChatStreaming {
                    if canSend {
                        Button(action: submitComposer) {
                            Image(systemName: "text.append")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 28, height: 28)
                                .background(theme.accent)
                                .clipShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .help("Queue message to send next (Enter)")
                    }
                    Button {
                        viewModel.cancelActiveBranchChatTurn()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Color.red)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Stop generating")
                } else {
                    Button(action: submitComposer) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(canSend ? .white : theme.tertiaryText)
                            .frame(width: 28, height: 28)
                            .background(canSend ? theme.accent : theme.controlBackground)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSend)
                    .help("Send message (Enter)")
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
            .padding(.top, 2)
        }
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(theme.hairline.opacity(1.2), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.08), radius: 12, y: 3)
        .onDrop(of: [.fileURL, .image], isTargeted: nil) { providers in
            var handled = false
            for provider in providers {
                if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    handled = true
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        Task { @MainActor in
                            viewModel.attachDroppedImageURLs([url])
                        }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    handled = true
                    provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                        guard let data, !data.isEmpty else { return }
                        Task { @MainActor in
                            viewModel.attachPastedImageData(data, preferredExtension: "png")
                        }
                    }
                }
            }
            return handled
        }
    }

    private func attachmentChip(label: String, icon: String, color: Color, onRemove: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 8.5))
                .foregroundStyle(color)
            Text(label)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(theme.tertiaryText)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(theme.controlBackground)
        .clipShape(Capsule())
    }
}
