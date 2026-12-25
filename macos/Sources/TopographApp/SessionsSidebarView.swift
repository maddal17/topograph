import SwiftUI
import TopographCore

struct SessionsSidebarView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.tertiaryText)
                    TextField("Search sessions…", text: $viewModel.sessionSearchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                        .onSubmit {
                            viewModel.refreshAgentSessions(scanLocal: false)
                        }
                    if !viewModel.sessionSearchQuery.isEmpty {
                        Button {
                            viewModel.sessionSearchQuery = ""
                            viewModel.refreshAgentSessions(scanLocal: false)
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

                HStack(spacing: 4) {
                    ForEach(SessionAgentFilter.allCases) { filter in
                        Button {
                            viewModel.sessionAgentFilter = filter
                            viewModel.refreshAgentSessions(scanLocal: false)
                        } label: {
                            Text(filter.rawValue)
                                .font(.system(size: 10.5, weight: viewModel.sessionAgentFilter == filter ? .semibold : .regular))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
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
                            .font(.system(size: 11))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("Scan local Antigravity & Claude Code transcripts")
                }
            }
            .padding(10)

            Rectangle().fill(theme.hairline).frame(height: 1)

            // Active Branch Chats section
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("BRANCH CHATS")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.tertiaryText)
                    Spacer()
                    Button {
                        if viewModel.activeBranchChat == nil {
                            viewModel.isBranchChatVisible = true
                            viewModel.loadBranchChatsForCurrentBranch()
                        } else {
                            viewModel.createNewSecondaryBranchChat()
                            viewModel.isBranchChatVisible = true
                        }
                    } label: {
                        Label("New", systemImage: "plus")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                if viewModel.branchChats.isEmpty {
                    Button {
                        viewModel.isBranchChatVisible = true
                        viewModel.loadBranchChatsForCurrentBranch()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "bubble.left.and.text.bubble.right.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.accent)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(viewModel.isGitRepository ? viewModel.currentBranchDisplayTitle : "Workspace Chat")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(theme.primaryText)
                                    .lineLimit(1)
                                Text("Open live branch chat")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(theme.secondaryText)
                            }
                            Spacer()
                        }
                        .padding(7)
                        .background(theme.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                        .overlay(
                            RoundedRectangle(cornerRadius: theme.cornerRadius)
                                .stroke(theme.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                } else {
                    ForEach(viewModel.branchChats) { chat in
                        let isActive = viewModel.activeBranchChat?.chatID == chat.chatID && viewModel.isBranchChatVisible
                        HStack(spacing: 4) {
                            Button {
                                viewModel.isBranchChatVisible = true
                                viewModel.selectBranchChat(chat)
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(isActive ? theme.accent : theme.tertiaryText.opacity(0.5))
                                        .frame(width: 6, height: 6)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(chat.isPrimary ? viewModel.currentBranchDisplayTitle : chat.title)
                                            .font(.system(size: 11, weight: isActive ? .semibold : .medium))
                                            .foregroundStyle(theme.primaryText)
                                            .lineLimit(1)
                                        let modelLabel: String = {
                                            guard let m = chat.model, !m.isEmpty else { return "" }
                                            let opts = viewModel.availableModelsByAgent[chat.agent] ?? BranchChatEngine.defaultModelOptions(for: chat.agent)
                                            let name = opts.first(where: { $0.id == m })?.displayName ?? m
                                            return " · \(name)"
                                        }()
                                        Text("\(chat.agent.displayName) · \(chat.mode.rawValue.capitalized)\(modelLabel)")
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
                                viewModel.selectBranchChat(chat)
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
                                viewModel.selectBranchChat(chat)
                                viewModel.openBranchChat(fullScreen: true)
                            }
                            Button("Open Docked on Right") {
                                viewModel.selectBranchChat(chat)
                                viewModel.openBranchChat(fullScreen: false)
                            }
                            if !chat.isPrimary {
                                Divider()
                                Button("Delete Chat", role: .destructive) {
                                    viewModel.deleteSecondaryBranchChat(chat)
                                }
                                .disabled(viewModel.isBranchChatStreaming)
                            }
                        }
                    }
                }
            }
            .padding(10)

            Rectangle().fill(theme.hairline).frame(height: 1)

            HStack {
                Text("AGENT SESSIONS")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.tertiaryText)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 2)

            if viewModel.isLoadingAgentSessions {
                VStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Indexing local agent sessions…")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if viewModel.agentSessions.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "bubble.left.and.text.bubble.right")
                        .font(.system(size: 26))
                        .foregroundStyle(theme.tertiaryText)
                    Text("No indexed sessions yet")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                    Text("Scan existing Antigravity and Claude Code transcripts, or run Agent Setup in Settings.")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                        .multilineTextAlignment(.center)
                    Button("Scan Local Transcripts") {
                        viewModel.refreshAgentSessions(scanLocal: true)
                    }
                    .controlSize(.small)
                }
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(viewModel.agentSessions) { session in
                            Button {
                                viewModel.openSessionDetail(sessionID: session.sessionID)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 5) {
                                        Text(session.agent == .antigravity ? "AGY" : "CLAUDE")
                                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 1.5)
                                            .background((session.agent == .antigravity ? theme.accent : theme.accentAmber).opacity(0.16))
                                            .foregroundStyle(session.agent == .antigravity ? theme.accent : theme.accentAmber)
                                            .clipShape(RoundedRectangle(cornerRadius: 3))
                                        Spacer()
                                        Text(relativeDateString(from: session.updatedAt))
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(theme.tertiaryText)
                                    }
                                    Text(session.title)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(theme.primaryText)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)

                                    HStack(spacing: 8) {
                                        if !session.commits.isEmpty {
                                            Label("\(session.commits.count)", systemImage: "point.3.connected.trianglepath.dotted")
                                                .font(.system(size: 9.5))
                                                .foregroundStyle(theme.secondaryText)
                                        }
                                        if !session.files.isEmpty {
                                            Label("\(session.files.count)", systemImage: "doc.text")
                                                .font(.system(size: 9.5))
                                                .foregroundStyle(theme.secondaryText)
                                        }
                                        Spacer()
                                        Text(String(session.sessionID.prefix(8)))
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(theme.tertiaryText)
                                    }
                                }
                                .padding(8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(theme.cardBackground)
                                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                                .overlay(
                                    RoundedRectangle(cornerRadius: theme.cornerRadius)
                                        .stroke(theme.hairline, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(10)
                }
            }
        }
        .onAppear {
            if viewModel.agentSessions.isEmpty {
                viewModel.refreshAgentSessions(scanLocal: false)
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
