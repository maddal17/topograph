import SwiftUI
import TopographCore

struct BranchChatPanelView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isCommentDraftFocused: Bool

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            chatHeader
            Rectangle().fill(theme.hairline).frame(height: 1)

            if viewModel.isProjectOnboardingActive {
                onboardingCard
                Rectangle().fill(theme.hairline).frame(height: 1)
            }

            conversationStream
            Rectangle().fill(theme.hairline).frame(height: 1)

            if viewModel.inlineCommentDraft != nil {
                inlineCommentDraftCard
                Rectangle().fill(theme.hairline).frame(height: 1)
            }

            if !viewModel.workspaceAllComments.isEmpty {
                pendingCommentsTray
                Rectangle().fill(theme.hairline).frame(height: 1)
            }

            quickActionChips
            composerSection
        }
        .background(theme.sidebarBackground)
        .onAppear {
            if viewModel.activeBranchChat == nil {
                viewModel.loadBranchChatsForCurrentBranch()
            }
            if viewModel.branchChatSelectedAgent == .antigravity {
                viewModel.refreshAvailableChatModels(force: false)
            }
            if viewModel.inlineCommentDraft != nil {
                DispatchQueue.main.async { isCommentDraftFocused = true }
            }
        }
        .onChange(of: viewModel.inlineCommentDraft?.targetAnchor) { _, newValue in
            if newValue != nil {
                DispatchQueue.main.async { isCommentDraftFocused = true }
            }
        }
    }

    private var chatHeader: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.accent)
                Text("BRANCH CHAT")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
                Spacer()
                Button {
                    viewModel.createNewSecondaryBranchChat()
                } label: {
                    Label("New", systemImage: "plus")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Start an extra chat thread on this branch")

                Button {
                    viewModel.isBranchChatVisible = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.secondaryText)
                }
                .buttonStyle(.plain)
                .help("Hide Branch Chat (⌘L)")
            }

            HStack(spacing: 6) {
                if viewModel.branchChats.count > 1 {
                    Picker("Thread", selection: Binding(
                        get: { viewModel.activeBranchChat?.chatID ?? "" },
                        set: { id in
                            if let match = viewModel.branchChats.first(where: { $0.chatID == id }) {
                                viewModel.selectBranchChat(match)
                            }
                        }
                    )) {
                        ForEach(viewModel.branchChats) { chat in
                            Text(chat.isPrimary ? "Primary Chat" : chat.title).tag(chat.chatID)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.mini)
                    .frame(maxWidth: 130)
                } else {
                    Text(viewModel.isGitRepository ? viewModel.currentBranchDisplayTitle : "Workspace Chat")
                        .font(.system(size: 11, weight: .semibold))
                        .lineLimit(1)
                }

                Spacer()

                Picker("Agent", selection: Binding(
                    get: { viewModel.branchChatSelectedAgent },
                    set: { viewModel.updateActiveChatAgent($0) }
                )) {
                    Text("AGY").tag(AgentKind.antigravity)
                    Text("Claude").tag(AgentKind.claude)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.mini)
                .frame(width: 96)

                Picker("Mode", selection: Binding(
                    get: { viewModel.branchChatSelectedMode },
                    set: { viewModel.updateActiveChatMode($0) }
                )) {
                    Text("Edit").tag(BranchChatMode.edit)
                    Text("Plan").tag(BranchChatMode.plan)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.mini)
                .frame(width: 78)
            }

            HStack(spacing: 6) {
                Menu {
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
                    if viewModel.branchChatSelectedAgent == .antigravity {
                        Divider()
                        Button {
                            viewModel.refreshAvailableChatModels(force: true)
                        } label: {
                            Label("Refresh Models", systemImage: "arrow.clockwise")
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if viewModel.isLoadingBranchChatModels && viewModel.branchChatSelectedAgent == .antigravity {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "cpu")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(theme.accent)
                        }
                        Text(viewModel.activeModelDisplayName)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(theme.tertiaryText)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(theme.controlBackground)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: theme.cornerRadius)
                            .stroke(theme.hairline, lineWidth: 1)
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize(horizontal: true, vertical: false)
                .help("Select model for \(viewModel.branchChatSelectedAgent.displayName)")

                Spacer()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(theme.toolbarBackground)
    }

    private var conversationStream: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if viewModel.branchChatMessages.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 24))
                                .foregroundStyle(theme.accent.opacity(0.75))
                            Text("Control this entire branch in one chat")
                                .font(.system(size: 12.5, weight: .semibold))
                            Text("Ask \(viewModel.branchChatSelectedAgent.displayName) to edit diagrams, resolve inline comments, generate walkthroughs, diff vs `\(viewModel.gitSnapshot.baseBranchName)`, or prepare a commit.")
                                .font(.caption)
                                .foregroundStyle(theme.secondaryText)
                                .multilineTextAlignment(.center)
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity)
                    } else {
                        ForEach(viewModel.branchChatMessages) { msg in
                            messageBubble(msg)
                                .id(msg.messageID)
                        }
                    }

                    if let err = viewModel.branchChatLastError,
                       err.localizedCaseInsensitiveContains("not logged in") || err.localizedCaseInsensitiveContains("/login") {
                        HStack(spacing: 8) {
                            Image(systemName: "person.crop.circle.badge.exclamationmark")
                                .foregroundStyle(theme.accentAmber)
                            Text("Claude CLI isn't logged in. Run `claude` → `/login` or switch to AGY.")
                                .font(.caption2)
                            Spacer()
                            Button("Use AGY") {
                                viewModel.updateActiveChatAgent(.antigravity)
                                viewModel.branchChatLastError = nil
                            }
                            .controlSize(.mini)
                        }
                        .padding(8)
                        .background(theme.accentAmber.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                    }
                }
                .padding(10)
            }
            .onChange(of: viewModel.branchChatMessages.count) { _, _ in
                if let last = viewModel.branchChatMessages.last {
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(last.messageID, anchor: .bottom)
                    }
                }
            }
        }
    }

    private func messageBubble(_ msg: BranchChatMessage) -> some View {
        let isUser = msg.role == "user"
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(isUser ? "YOU" : viewModel.branchChatSelectedAgent.displayName.uppercased())
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(isUser ? theme.accent : (msg.status == "error" ? .red : theme.accentNominal))
                if let ctx = msg.attachedContext, !ctx.isEmpty {
                    Text("@\(ctx)")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer()
                if msg.status == "streaming" {
                    ProgressView().controlSize(.mini)
                } else if let ms = msg.durationMs, ms > 0 {
                    Text("\(String(format: "%.1f", Double(ms) / 1000.0))s")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(theme.tertiaryText)
                }
            }

            if !msg.toolEvents.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(msg.toolEvents) { te in
                        HStack(spacing: 5) {
                            Image(systemName: te.isError ? "xmark.circle.fill" : "wrench.and.screwdriver.fill")
                                .font(.system(size: 8.5))
                                .foregroundStyle(te.isError ? .red : theme.secondaryText)
                            Text(te.toolName)
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            if !te.summary.isEmpty {
                                Text(te.summary)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(theme.secondaryText)
                                    .lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(theme.controlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
            }

            if !msg.text.isEmpty {
                Text(msg.text)
                    .font(.system(size: 12))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            } else if msg.status == "streaming" {
                Text("Thinking…")
                    .font(.system(size: 11.5).italic())
                    .foregroundStyle(theme.tertiaryText)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isUser ? theme.accent.opacity(0.09) : theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(isUser ? theme.accent.opacity(0.28) : theme.hairline, lineWidth: 1)
        )
    }

    private var onboardingCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.accent)
                Text("Set up your workspace with AI")
                    .font(.system(size: 11.5, weight: .bold))
                Spacer()
                Button("Dismiss") {
                    viewModel.isProjectOnboardingActive = false
                }
                .buttonStyle(.plain)
                .font(.caption2)
                .foregroundStyle(theme.secondaryText)
            }
            Text("Describe what you're building, your domains/services, any code repos, and how you work. The AI will read `README.md` (or load Topograph's built-in blueprint if `README.md` was edited) and scaffold your folders, `.topograph.json`, and starter diagrams.")
                .font(.caption2)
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
        .padding(10)
        .background(theme.accent.opacity(0.08))
    }

    private func onboardingStarterButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 9.5, weight: .semibold))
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
                .help("Cancel comment")
            }

            if let filePath = draft?.filePath, !filePath.isEmpty {
                Text(filePath)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            TextEditor(text: Binding(
                get: { viewModel.inlineCommentDraft?.body ?? "" },
                set: { newVal in
                    viewModel.inlineCommentDraft?.body = newVal
                }
            ))
            .font(.system(size: 11.5))
            .frame(height: 54)
            .padding(3)
            .background(theme.controlBackground)
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius)
                    .stroke(theme.accent.opacity(0.45), lineWidth: 1)
            )
            .focused($isCommentDraftFocused)

            HStack(spacing: 8) {
                Text("Queue multiple comments or send right away")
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
                    Label("Send Now", systemImage: "paperplane.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.mini)
                .disabled(isEmpty || viewModel.isBranchChatStreaming)
            }
        }
        .padding(10)
        .background(theme.accent.opacity(0.06))
    }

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
                        if pendingCount > 0 {
                            commentCounterPill("\(pendingCount) pending", color: theme.accentAmber)
                        }
                        if sentCount > 0 {
                            commentCounterPill("\(sentCount) sent", color: theme.accent)
                        }
                        if resolvedCount > 0 {
                            commentCounterPill("\(resolvedCount) resolved", color: theme.accentNominal)
                        }
                    }

                    Spacer(minLength: 4)

                    if resolvedCount > 0 && viewModel.workspaceFolderURL != nil {
                        Button("Clean") {
                            viewModel.cleanResolvedCommentsFromGit()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help("Remove resolved comments from .topograph/reviews.json (keeps Git clean)")
                    }

                    if selectedCount > 0 {
                        Button("Send All") {
                            viewModel.sendAllSelectedPendingCommentsNow()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .disabled(viewModel.isBranchChatStreaming)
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
            .background(theme.accentAmber.opacity(pendingCount > 0 ? 0.09 : 0.04))

            if viewModel.isPendingCommentsExpanded {
                if filtered.isEmpty {
                    Text("No \(viewModel.commentTrayFilter.rawValue.lowercased()) comments.")
                        .font(.system(size: 10.5).italic())
                        .foregroundStyle(theme.tertiaryText)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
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
                    .frame(maxHeight: 185)
                }
            }
        }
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
                        viewModel.jumpToPendingComment(thread)
                    } label: {
                        Text(thread.targetAnchor.isEmpty ? thread.filePath : thread.targetAnchor)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.accent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.plain)
                    .help("Jump to \(thread.filePath)")

                    if isResolved {
                        commentCounterPill("RESOLVED", color: theme.accentNominal)
                    } else if isSent {
                        commentCounterPill("SENT", color: theme.accent)
                    } else {
                        commentCounterPill("PENDING", color: theme.accentAmber)
                    }
                    Spacer(minLength: 2)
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
                    .disabled(viewModel.isBranchChatStreaming)
                    .help("Send this comment now")

                    Button {
                        viewModel.dismissPendingComment(thread)
                    } label: {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("Mark resolved")
                } else {
                    Button {
                        viewModel.reopenReviewThread(threadID: thread.id)
                    } label: {
                        Image(systemName: "arrow.uturn.backward.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("Reopen comment")
                }

                Button {
                    viewModel.deleteCommentThread(thread.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 9.5))
                        .foregroundStyle(theme.tertiaryText)
                }
                .buttonStyle(.plain)
                .help("Delete comment")
            }
            .padding(.top, 1)
        }
        .padding(6)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(isSelected ? theme.accent.opacity(0.32) : theme.hairline, lineWidth: 1)
        )
    }

    private var quickActionChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chipButton("Set up project") {
                    viewModel.activateProjectOnboardingInChat()
                }

                chipButton("Review vs \(viewModel.gitSnapshot.baseBranchName)") {
                    viewModel.sendBranchChatPrompt("Review all changes on this branch relative to `\(viewModel.gitSnapshot.baseBranchName)` using `topograph_branch_diff` and summarize risks, drift, and open questions.")
                }
                chipButton("Validate branch") {
                    viewModel.sendBranchChatPrompt("Validate all changed diagrams and specs in this workspace using `topograph_validate` and fix any errors.")
                }
                chipButton("Walkthrough") {
                    viewModel.sendBranchChatPrompt("Create or update a concise Walkthrough Board Markdown RFC summarizing this branch's changes with embedded PlantUML and `code_peek` cards.")
                }
                chipButton("Commit changes") {
                    viewModel.sendBranchChatPrompt("Summarize the changes on this branch and commit them locally with a concise commit message (do NOT push).")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .background(theme.toolbarBackground.opacity(0.7))
    }

    private func chipButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.system(size: 10, weight: .medium))
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(viewModel.isBranchChatStreaming)
    }

    private var composerSection: some View {
        let selectedCount = viewModel.selectedPendingComments.count
        let attachedCount = viewModel.attachPendingCommentsOnSend ? selectedCount : 0
        let hasText = !viewModel.branchChatComposerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let sendLabel: String = {
            if attachedCount > 0 && hasText { return "Send +\(attachedCount)" }
            if attachedCount > 0 { return "Send (\(attachedCount))" }
            return "Send"
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let f = viewModel.currentFileURL?.lastPathComponent {
                    Toggle("@\(f)", isOn: $viewModel.branchChatIncludeActiveFile)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 10, design: .monospaced))
                        .lineLimit(1)
                }
                if selectedCount > 0 {
                    Toggle("Attach \(selectedCount) pending", isOn: $viewModel.attachPendingCommentsOnSend)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.accentAmber)
                        .lineLimit(1)
                }
                Spacer()
                Text(viewModel.branchChatSelectedMode == .edit ? "Can edit branch files" : "Read-only plan mode")
                    .font(.system(size: 9.5))
                    .foregroundStyle(theme.tertiaryText)
            }

            TextEditor(text: $viewModel.branchChatComposerText)
                .font(.system(size: 12))
                .frame(height: 62)
                .padding(4)
                .background(theme.controlBackground)
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.cornerRadius)
                        .stroke(theme.hairline, lineWidth: 1)
                )

            HStack {
                Text("⌘↩ to send")
                    .font(.system(size: 9.5))
                    .foregroundStyle(theme.tertiaryText)
                Spacer()
                if viewModel.isBranchChatStreaming {
                    Button {
                        viewModel.cancelActiveBranchChatTurn()
                    } label: {
                        Label("Stop", systemImage: "stop.circle.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.small)
                } else {
                    Button {
                        viewModel.sendBranchChatComposer()
                    } label: {
                        Label(sendLabel, systemImage: "paperplane.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!hasText && attachedCount == 0)
                }
            }
        }
        .padding(10)
        .background(theme.toolbarBackground)
    }
}
