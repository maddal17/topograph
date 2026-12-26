import SwiftUI
import TopographCore

struct ReviewAnnotationsPanelView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var replyDrafts: [String: String] = [:]
    @State private var composerHeight: CGFloat = 58
    @State private var statusFilter: String = "all"
    @State private var authorFilter: String = "all"
    @State private var searchText: String = ""

    private var distinctAuthors: [String] {
        var set = Set<String>()
        for t in viewModel.reviewThreads {
            if let a = t.messages.first?.author, !a.isEmpty {
                set.insert(a)
            }
        }
        return set.sorted()
    }

    private var filteredReviewThreads: [ReviewAnnotationThread] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return viewModel.reviewThreads.filter { thread in
            switch statusFilter {
            case "pending":
                guard thread.status == .open && !viewModel.sentPendingCommentIDs.contains(thread.id) else { return false }
            case "sent":
                guard thread.status == .open && viewModel.sentPendingCommentIDs.contains(thread.id) else { return false }
            case "resolved":
                guard thread.status == .resolved || thread.status == .dismissed else { return false }
            default:
                break
            }
            if authorFilter != "all" {
                guard thread.messages.first?.author == authorFilter else { return false }
            }
            if !q.isEmpty {
                let hay = (thread.targetAnchor + " " + thread.filePath + " " + thread.messages.map(\.body).joined(separator: " ")).lowercased()
                guard hay.contains(q) else { return false }
            }
            return true
        }
    }

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var availableTargetKinds: [ReviewTargetKind] {
        switch viewModel.documentMode {
        case .markdown:
            return [.file, .markdownSection, .diffLine]
        case .plantUML, .mermaid, .bpmn, .whiteboard, .likeC4:
            return [.diagramElement, .diagramStep, .diffLine, .file]
        case .swagger, .sqlDDL, .jsonData:
            return [.file, .diffLine]
        }
    }

    private var openNonGhostCount: Int {
        viewModel.reviewThreads.filter { $0.status == .open && !$0.isGhostSuggestion }.count
    }

    private func label(for kind: ReviewTargetKind) -> String {
        switch kind {
        case .file: return "Whole File"
        case .markdownSection: return "Section"
        case .diagramElement: return "Element"
        case .diagramStep: return "Step"
        case .diffLine: return "Line"
        case .codePeek: return "Code Ref"
        }
    }

    private func placeholder(for kind: ReviewTargetKind) -> String {
        switch kind {
        case .markdownSection: return "Heading or quoted text…"
        case .diagramElement: return "Node, table, or label…"
        case .diagramStep: return "Step number or title…"
        case .diffLine: return "Line number or snippet…"
        case .codePeek: return "File path or symbol…"
        case .file: return ""
        }
    }

    private var canSubmitDraft: Bool {
        !viewModel.draftReviewBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            // Clean scope header + batch actions (never wraps or truncates in narrow sidebars)
            VStack(spacing: 6) {
                Picker("Scope", selection: $viewModel.reviewShowAllWorkspace) {
                    Text("This File").tag(false)
                    Text("All Files").tag(true)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .controlSize(.small)
                .onChange(of: viewModel.reviewShowAllWorkspace) { _, _ in
                    viewModel.refreshReviewThreads()
                }

                if openNonGhostCount > 0 {
                    HStack(spacing: 6) {
                        Button {
                            viewModel.resolveAllOpenReviewsInBranchChat()
                        } label: {
                            Label("Send Pending (\(openNonGhostCount))", systemImage: "paperplane.fill")
                                .font(.system(size: 10.5, weight: .medium))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Send all open comments in this view to Branch Chat at once")

                        Button {
                            viewModel.copyAgentResolvePrompt()
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Copy open comments as a prompt")
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            Rectangle().fill(theme.hairline).frame(height: 1)

            // Composer
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Text("TARGET")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.tertiaryText)

                    Picker("Target", selection: $viewModel.draftReviewTargetKind) {
                        ForEach(availableTargetKinds, id: \.self) { kind in
                            Text(label(for: kind)).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if viewModel.draftReviewTargetKind == .file {
                    Text("Applies to the entire open file.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.tertiaryText)
                        .padding(.horizontal, 2)
                } else {
                    TextField(placeholder(for: viewModel.draftReviewTargetKind), text: $viewModel.draftReviewTargetAnchor)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11))
                        .controlSize(.small)
                }

                ChatComposerTextView(
                    text: $viewModel.draftReviewBody,
                    dynamicHeight: $composerHeight,
                    placeholder: "Write a note or ask AI to change something…",
                    isDisabled: false,
                    minHeight: 54,
                    maxHeight: 140,
                    fontSize: 11.5,
                    onSubmit: {
                        guard canSubmitDraft else { return }
                        if viewModel.draftReviewTargetKind == .file {
                            viewModel.draftReviewTargetAnchor = ""
                        }
                        viewModel.addInspectorComment(body: viewModel.draftReviewBody, sendImmediately: false)
                    },
                    onCmdSubmit: {
                        guard canSubmitDraft else { return }
                        if viewModel.draftReviewTargetKind == .file {
                            viewModel.draftReviewTargetAnchor = ""
                        }
                        viewModel.addInspectorComment(body: viewModel.draftReviewBody, sendImmediately: true)
                    }
                )
                .frame(height: composerHeight)
                .padding(.horizontal, 4)
                .background(theme.controlBackground)
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.cornerRadius)
                        .stroke(theme.hairline, lineWidth: 1)
                )

                Text("↵ Save pending · ⇧↵ New line · ⌘↵ Send now")
                    .font(.system(size: 9.5))
                    .foregroundStyle(theme.tertiaryText)

                HStack(spacing: 6) {
                    Button("Save Pending") {
                        if viewModel.draftReviewTargetKind == .file {
                            viewModel.draftReviewTargetAnchor = ""
                        }
                        viewModel.addInspectorComment(body: viewModel.draftReviewBody, sendImmediately: false)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                    .disabled(!canSubmitDraft)
                    .help("Save to pending comments (tracked in Git) so you can batch-send them later from Branch Chat")

                    Button("Send to Chat") {
                        if viewModel.draftReviewTargetKind == .file {
                            viewModel.draftReviewTargetAnchor = ""
                        }
                        viewModel.addInspectorComment(body: viewModel.draftReviewBody, sendImmediately: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                    .disabled(!canSubmitDraft)
                    .help(viewModel.isBranchChatStreaming ? "Save comment and queue for Branch Chat" : "Save comment and immediately send it to Branch Chat")
                }
            }
            .padding(10)

            Rectangle().fill(theme.hairline).frame(height: 1)

            // Unified Comment Filter Bar
            VStack(spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(["all", "pending", "sent", "resolved"], id: \.self) { key in
                        let active = statusFilter == key
                        Button {
                            statusFilter = key
                        } label: {
                            Text(key.capitalized)
                                .font(.system(size: 9.5, weight: active ? .bold : .medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(active ? theme.accent.opacity(0.18) : theme.controlBackground)
                                .foregroundStyle(active ? theme.accent : theme.secondaryText)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                    if distinctAuthors.count > 1 {
                        Picker("Author", selection: $authorFilter) {
                            Text("All").tag("all")
                            ForEach(distinctAuthors, id: \.self) { author in
                                Text(author).tag(author)
                            }
                        }
                        .labelsHidden()
                        .controlSize(.mini)
                        .frame(maxWidth: 92)
                    }
                }
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 9.5))
                        .foregroundStyle(theme.tertiaryText)
                    TextField("Search comments…", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 10.5))
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(theme.tertiaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3.5)
                .background(theme.controlBackground)
                .clipShape(RoundedRectangle(cornerRadius: 5))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if viewModel.workspaceFolderURL == nil {
                        Text("Open a workspace folder to save review comments in `.topograph/reviews.json` (synced with Git).")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                            .padding(.vertical, 12)
                    } else if filteredReviewThreads.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(viewModel.reviewThreads.isEmpty ? "No comments yet" : "No matching comments")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.primaryText)
                            Text(viewModel.reviewThreads.isEmpty ? "Comment on the whole file, a heading, or a diagram element. Queued comments stay in Branch Chat until you send and resolve them." : "Try clearing the filter or search query.")
                                .font(.caption)
                                .foregroundStyle(theme.secondaryText)
                        }
                        .padding(.vertical, 12)
                    } else {
                        ForEach(filteredReviewThreads) { thread in
                            threadCard(thread)
                        }
                    }
                }
                .padding(10)
            }
        }
        .onAppear {
            normalizeDraftKindForActiveMode()
            viewModel.refreshReviewThreads()
        }
        .onChange(of: viewModel.documentMode) { _, _ in
            normalizeDraftKindForActiveMode()
        }
    }

    private func normalizeDraftKindForActiveMode() {
        if !availableTargetKinds.contains(viewModel.draftReviewTargetKind) {
            viewModel.draftReviewTargetKind = availableTargetKinds.first ?? .file
        }
    }

    private func threadCard(_ thread: ReviewAnnotationThread) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text(label(for: thread.targetKind).uppercased())
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(0.14))
                    .foregroundStyle(theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 3))

                if thread.isGhostSuggestion {
                    Text("AI SUGGESTION")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(theme.accentAmber.opacity(0.2))
                        .foregroundStyle(theme.accentAmber)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                        .help("Proposed review note created by an AI agent — accept to keep it or dismiss to ignore")
                }

                Spacer()

                Text(thread.status.rawValue.uppercased())
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(thread.status == .resolved ? theme.accentNominal : (thread.status == .dismissed ? theme.tertiaryText : theme.accentAmber))
            }

            if !thread.targetAnchor.isEmpty || viewModel.reviewShowAllWorkspace {
                Button {
                    viewModel.jumpToPendingComment(thread)
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        if !thread.targetAnchor.isEmpty {
                            Text(thread.targetAnchor)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(theme.primaryText)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        if viewModel.reviewShowAllWorkspace {
                            Text(thread.filePath)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(theme.accent)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Jump to this location")
            }

            ForEach(thread.messages) { msg in
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(msg.author)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(theme.primaryText.opacity(0.85))
                        let ts = ReviewDateFormatter.format(msg.createdAt)
                        if !ts.isEmpty {
                            Text(ts)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundStyle(theme.tertiaryText)
                        }
                    }
                    Text(msg.body)
                        .font(.system(size: 11.5))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }

            HStack(spacing: 6) {
                if thread.isGhostSuggestion && thread.status == .open {
                    Button("Accept") {
                        viewModel.acceptGhostReview(threadID: thread.id)
                    }
                    .controlSize(.mini)
                    Button("Dismiss") {
                        viewModel.dismissGhostReview(threadID: thread.id)
                    }
                    .controlSize(.mini)
                } else if thread.status == .open {
                    Button("Ask AI") {
                        viewModel.askBranchChatAboutThread(thread)
                    }
                    .controlSize(.mini)
                    Button("Resolve") {
                        viewModel.resolveReviewThread(threadID: thread.id)
                    }
                    .controlSize(.mini)
                } else if thread.status == .resolved {
                    Button("Reopen") {
                        viewModel.reopenReviewThread(threadID: thread.id)
                    }
                    .controlSize(.mini)
                }
                Spacer()
            }

            if thread.status == .open && !thread.isGhostSuggestion {
                HStack(spacing: 4) {
                    TextField("Reply…", text: Binding(
                        get: { replyDrafts[thread.id] ?? "" },
                        set: { replyDrafts[thread.id] = $0 }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                    .controlSize(.mini)
                    .onSubmit {
                        let text = replyDrafts[thread.id] ?? ""
                        viewModel.replyToReviewThread(threadID: thread.id, body: text)
                        replyDrafts[thread.id] = ""
                    }
                    Button("Send") {
                        let text = replyDrafts[thread.id] ?? ""
                        viewModel.replyToReviewThread(threadID: thread.id, body: text)
                        replyDrafts[thread.id] = ""
                    }
                    .controlSize(.mini)
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.cardBackground.opacity(thread.isGhostSuggestion ? 0.65 : 1.0))
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(thread.isGhostSuggestion ? theme.accentAmber.opacity(0.4) : theme.hairline, style: StrokeStyle(lineWidth: 1, dash: thread.isGhostSuggestion ? [4, 3] : []))
        )
    }
}
