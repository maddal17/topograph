import SwiftUI
import TopographCore

struct SessionsSidebarView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

    @State private var showExternalLogs: Bool = false
    @State private var renamingChat: BranchChatThread? = nil
    @State private var renameDraft: String = ""

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var filteredDetachedChats: [BranchChatThread] {
        let q = viewModel.sessionSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return viewModel.detachedChats }
        return viewModel.detachedChats.filter {
            $0.title.localizedCaseInsensitiveContains(q) || $0.agent.displayName.localizedCaseInsensitiveContains(q)
        }
    }

    private var filteredBranchChats: [BranchChatThread] {
        let q = viewModel.sessionSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return viewModel.branchChats }
        return viewModel.branchChats.filter {
            let label = $0.isPrimary ? viewModel.currentBranchDisplayTitle : $0.title
            return label.localizedCaseInsensitiveContains(q) || $0.agent.displayName.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar: Search + New Local Chat button
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.tertiaryText)
                    TextField("Search chats…", text: $viewModel.sessionSearchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .onSubmit {
                            if showExternalLogs {
                                viewModel.refreshAgentSessions(scanLocal: false)
                            }
                        }
                    if !viewModel.sessionSearchQuery.isEmpty {
                        Button {
                            viewModel.sessionSearchQuery = ""
                            if showExternalLogs {
                                viewModel.refreshAgentSessions(scanLocal: false)
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.tertiaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(theme.controlBackground)
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))

                Button {
                    viewModel.createNewDetachedChat(openFullScreen: true)
                } label: {
                    Label("New Chat", systemImage: "plus.bubble.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help("Start a new local chat detached from any branch (supports images, tags from any branch, never stored in Git)")
            }
            .padding(10)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Section 1: Detached Local Chats
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("CHATS")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(theme.tertiaryText)
                            Text("LOCAL")
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(theme.accentNominal.opacity(0.14))
                                .foregroundStyle(theme.accentNominal)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                            Spacer()
                            Button {
                                viewModel.createNewDetachedChat(openFullScreen: false)
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .help("New local chat (docked on right)")
                        }

                        if filteredDetachedChats.isEmpty {
                            Button {
                                viewModel.createNewDetachedChat(openFullScreen: true)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "bubble.left.and.text.bubble.right.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(theme.accent)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Start a local chat")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundStyle(theme.primaryText)
                                        Text("Attach images, tag & edit files across any branch. Kept only on this Mac.")
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(theme.secondaryText)
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer()
                                }
                                .padding(9)
                                .background(theme.cardBackground)
                                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                                .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).stroke(theme.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        } else {
                            ForEach(filteredDetachedChats) { chat in
                                chatRow(chat, displayTitle: chat.title)
                            }
                        }
                    }

                    Rectangle().fill(theme.hairline).frame(height: 1)

                    // Section 2: Current Branch Chats
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("BRANCH CHATS")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(theme.tertiaryText)
                            Spacer()
                            Button {
                                if viewModel.branchChats.isEmpty {
                                    viewModel.isBranchChatVisible = true
                                    viewModel.loadBranchChatsForCurrentBranch()
                                } else {
                                    viewModel.createNewSecondaryBranchChat()
                                    viewModel.isBranchChatVisible = true
                                }
                            } label: {
                                Image(systemName: "plus")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.secondaryText)
                            }
                            .buttonStyle(.plain)
                            .help("New chat tied to current branch")
                        }

                        if filteredBranchChats.isEmpty {
                            Button {
                                viewModel.isBranchChatVisible = true
                                viewModel.loadBranchChatsForCurrentBranch()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.triangle.branch")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(theme.secondaryText)
                                    Text(viewModel.isGitRepository ? viewModel.currentBranchDisplayTitle : "Workspace Chat")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(theme.secondaryText)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(7)
                                .background(theme.cardBackground)
                                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                                .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).stroke(theme.hairline, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        } else {
                            ForEach(filteredBranchChats) { chat in
                                let label = chat.isPrimary ? viewModel.currentBranchDisplayTitle : chat.title
                                chatRow(chat, displayTitle: label)
                            }
                        }
                    }

                    if viewModel.showExternalCLILogsSection {
                        Rectangle().fill(theme.hairline).frame(height: 1)

                        // Section 3: Collapsible External CLI Logs (collapsed by default)
                        VStack(alignment: .leading, spacing: 6) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.14)) {
                                showExternalLogs.toggle()
                            }
                            if showExternalLogs && viewModel.agentSessions.isEmpty {
                                viewModel.refreshAgentSessions(scanLocal: false)
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: showExternalLogs ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(theme.tertiaryText)
                                    .frame(width: 10)
                                Text("EXTERNAL CLI LOGS")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(theme.tertiaryText)
                                if !viewModel.agentSessions.isEmpty {
                                    Text("\(viewModel.agentSessions.count)")
                                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                        .padding(.horizontal, 4.5)
                                        .padding(.vertical, 0.5)
                                        .background(theme.controlBackground)
                                        .foregroundStyle(theme.secondaryText)
                                        .clipShape(Capsule())
                                }
                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if showExternalLogs {
                            HStack(spacing: 4) {
                                ForEach(SessionAgentFilter.allCases) { filter in
                                    Button {
                                        viewModel.sessionAgentFilter = filter
                                        viewModel.refreshAgentSessions(scanLocal: false)
                                    } label: {
                                        Text(filter.rawValue)
                                            .font(.system(size: 10, weight: viewModel.sessionAgentFilter == filter ? .semibold : .regular))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2.5)
                                            .background(viewModel.sessionAgentFilter == filter ? theme.accent.opacity(0.18) : Color.clear)
                                            .foregroundStyle(viewModel.sessionAgentFilter == filter ? theme.accent : theme.secondaryText)
                                            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                                    }
                                    .buttonStyle(.plain)
                                }
                                Spacer()
                                Button {
                                    viewModel.refreshAgentSessions(scanLocal: true)
                                } label: {
                                    Image(systemName: "arrow.clockwise")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(theme.secondaryText)
                                }
                                .buttonStyle(.plain)
                                .help("Scan local Antigravity & Claude Code transcripts")
                            }

                            if viewModel.isLoadingAgentSessions {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.mini)
                                    Text("Indexing transcripts…")
                                        .font(.caption)
                                        .foregroundStyle(theme.secondaryText)
                                }
                                .padding(.vertical, 8)
                            } else if viewModel.agentSessions.isEmpty {
                                Text("No external CLI logs indexed yet. Click refresh to scan.")
                                    .font(.caption)
                                    .foregroundStyle(theme.tertiaryText)
                                    .padding(.vertical, 6)
                            } else {
                                LazyVStack(spacing: 5) {
                                    ForEach(viewModel.agentSessions) { session in
                                        Button {
                                            viewModel.openSessionDetail(sessionID: session.sessionID)
                                        } label: {
                                            VStack(alignment: .leading, spacing: 3) {
                                                HStack(spacing: 5) {
                                                    Text(session.agent == .antigravity ? "AGY" : "CLAUDE")
                                                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                                        .padding(.horizontal, 4.5)
                                                        .padding(.vertical, 1)
                                                        .background((session.agent == .antigravity ? theme.accent : theme.accentAmber).opacity(0.16))
                                                        .foregroundStyle(session.agent == .antigravity ? theme.accent : theme.accentAmber)
                                                        .clipShape(RoundedRectangle(cornerRadius: 3))
                                                    Spacer()
                                                    Text(relativeDateString(from: session.updatedAt))
                                                        .font(.system(size: 9))
                                                        .foregroundStyle(theme.tertiaryText)
                                                }
                                                Text(session.title)
                                                    .font(.system(size: 11, weight: .medium))
                                                    .foregroundStyle(theme.primaryText)
                                                    .lineLimit(2)
                                                    .multilineTextAlignment(.leading)
                                            }
                                            .padding(7)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .background(theme.cardBackground)
                                            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                                            .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).stroke(theme.hairline, lineWidth: 1))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                    }
                }
                .padding(10)
            }
        }
        .onAppear {
            viewModel.loadDetachedChats()
            if viewModel.branchChats.isEmpty {
                viewModel.loadBranchChatsForCurrentBranch()
            }
        }
        .alert("Rename Chat", isPresented: Binding(
            get: { renamingChat != nil },
            set: { if !$0 { renamingChat = nil } }
        )) {
            TextField("Chat title", text: $renameDraft)
            Button("Save") {
                if let chat = renamingChat {
                    viewModel.renameChat(chat, newTitle: renameDraft)
                }
                renamingChat = nil
            }
            Button("Cancel", role: .cancel) {
                renamingChat = nil
            }
        }
    }

    private func chatRow(_ chat: BranchChatThread, displayTitle: String) -> some View {
        let isActive = viewModel.activeBranchChat?.chatID == chat.chatID && viewModel.isBranchChatVisible
        let isStreaming = viewModel.streamingChatIDs.contains(chat.chatID)
        let queuedCount = viewModel.queuedMessagesByChatID[chat.chatID]?.count ?? 0
        let modelLabel: String = {
            guard let m = chat.model, !m.isEmpty else { return "" }
            let opts = viewModel.availableModelsByAgent[chat.agent] ?? BranchChatEngine.defaultModelOptions(for: chat.agent)
            let name = opts.first(where: { $0.id == m })?.displayName ?? m
            return " · \(name)"
        }()

        return HStack(spacing: 5) {
            Button {
                viewModel.isBranchChatVisible = true
                viewModel.selectChat(chat)
            } label: {
                HStack(spacing: 6) {
                    if isStreaming {
                        ProgressView()
                            .controlSize(.mini)
                            .frame(width: 10, height: 10)
                    } else {
                        Circle()
                            .fill(isActive ? theme.accent : (chat.isDetached ? theme.accentNominal.opacity(0.65) : theme.tertiaryText.opacity(0.5)))
                            .frame(width: 6, height: 6)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(displayTitle)
                                .font(.system(size: 11, weight: isActive ? .semibold : .medium))
                                .foregroundStyle(theme.primaryText)
                                .lineLimit(1)
                            if queuedCount > 0 {
                                Text("\(queuedCount)q")
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 0.5)
                                    .background(theme.accentAmber.opacity(0.18))
                                    .foregroundStyle(theme.accentAmber)
                                    .clipShape(Capsule())
                            }
                        }
                        Text("\(chat.agent.displayName)\(modelLabel) · \(relativeDateString(from: chat.updatedAt))")
                            .font(.system(size: 9.5))
                            .foregroundStyle(theme.tertiaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    Spacer()
                }
            }
            .buttonStyle(.plain)

            Button {
                viewModel.selectChat(chat)
                viewModel.openBranchChat(fullScreen: true)
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(theme.tertiaryText)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.plain)
            .help("Open chat full-screen (with sidebar)")
        }
        .padding(7)
        .background(isActive ? theme.accent.opacity(0.14) : theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(isActive ? theme.accent.opacity(0.45) : theme.hairline, lineWidth: 1)
        )
        .contextMenu {
            Button("Open Full-Screen (with Sidebar)") {
                viewModel.selectChat(chat)
                viewModel.openBranchChat(fullScreen: true)
            }
            Button("Open Docked on Right") {
                viewModel.selectChat(chat)
                viewModel.openBranchChat(fullScreen: false)
            }
            Button("Rename…") {
                renameDraft = displayTitle
                renamingChat = chat
            }
            if !chat.isPrimary {
                Divider()
                Button("Delete Chat", role: .destructive) {
                    viewModel.deleteChat(chat)
                }
            }
        }
    }

    private func relativeDateString(from ts: Double) -> String {
        guard ts > 0 else { return "" }
        let fmt = RelativeDateTimeFormatter()
        fmt.unitsStyle = .abbreviated
        return fmt.localizedString(for: Date(timeIntervalSince1970: ts), relativeTo: Date())
    }
}
