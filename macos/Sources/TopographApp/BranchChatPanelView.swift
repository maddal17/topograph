import SwiftUI
import TopographCore

struct BranchChatPanelView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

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

            quickActionChips
            composerSection
        }
        .background(theme.sidebarBackground)
        .onAppear {
            if viewModel.activeBranchChat == nil {
                viewModel.loadBranchChatsForCurrentBranch()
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

    private var quickActionChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                chipButton("Set up project") {
                    viewModel.activateProjectOnboardingInChat()
                }
                let openRevCount = viewModel.totalOpenWorkspaceReviews
                if openRevCount > 0 {
                    Button {
                        viewModel.resolveAllOpenReviewsInBranchChat()
                    } label: {
                        Label("Resolve comments (\(openRevCount))", systemImage: "bubble.left.and.exclamationmark.bubble.right.fill")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.accentAmber)
                    .controlSize(.mini)
                    .disabled(viewModel.isBranchChatStreaming)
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
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let f = viewModel.currentFileURL?.lastPathComponent {
                    Toggle("@\(f)", isOn: $viewModel.branchChatIncludeActiveFile)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 10, design: .monospaced))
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
                        viewModel.sendBranchChatPrompt(viewModel.branchChatComposerText)
                    } label: {
                        Label("Send", systemImage: "paperplane.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(viewModel.branchChatComposerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(10)
        .background(theme.toolbarBackground)
    }
}
