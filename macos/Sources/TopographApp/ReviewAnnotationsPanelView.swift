import SwiftUI
import TopographCore

struct ReviewAnnotationsPanelView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var replyDrafts: [String: String] = [:]

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Toggle("All Workspace", isOn: $viewModel.reviewShowAllWorkspace)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .onChange(of: viewModel.reviewShowAllWorkspace) { _, _ in
                        viewModel.refreshReviewThreads()
                    }
                Spacer()
                Button("Send Pending to Chat") {
                    viewModel.resolveAllOpenReviewsInBranchChat()
                }
                .controlSize(.mini)
                .help("Send all pending comments to Branch Chat")
                Button("Copy Prompt") {
                    viewModel.copyAgentResolvePrompt()
                }
                .controlSize(.mini)
                .help("Copy open review threads as an agent prompt")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            Rectangle().fill(theme.hairline).frame(height: 1)

            // Composer
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Picker("", selection: $viewModel.draftReviewTargetKind) {
                        ForEach(ReviewTargetKind.allCases, id: \.self) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.mini)
                    .frame(width: 96)

                    TextField("Anchor (node / step / line)", text: $viewModel.draftReviewTargetAnchor)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))
                        .controlSize(.small)
                }

                TextEditor(text: $viewModel.draftReviewBody)
                    .font(.system(size: 11.5))
                    .frame(height: 54)
                    .padding(3)
                    .background(theme.controlBackground)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: theme.cornerRadius)
                            .stroke(theme.hairline, lineWidth: 1)
                    )

                HStack(spacing: 6) {
                    Button("Ghost") {
                        viewModel.addReviewThread(body: viewModel.draftReviewBody, asGhost: true)
                    }
                    .controlSize(.mini)
                    .disabled(viewModel.draftReviewBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.workspaceFolderURL == nil)

                    Spacer()

                    Button("Add to Pending") {
                        viewModel.addInspectorComment(body: viewModel.draftReviewBody, sendImmediately: false)
                    }
                    .controlSize(.mini)
                    .disabled(viewModel.draftReviewBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    Button("Send Now") {
                        viewModel.addInspectorComment(body: viewModel.draftReviewBody, sendImmediately: true)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                    .disabled(viewModel.draftReviewBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isBranchChatStreaming)
                }
            }
            .padding(10)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if viewModel.workspaceFolderURL == nil {
                        Text("Open a workspace folder to store review annotations in `.topograph/reviews.json`.")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                            .padding(.vertical, 12)
                    } else if viewModel.reviewThreads.isEmpty {
                        Text("No review comments yet. Pin a comment to a diagram element, step, or diff line so Antigravity or Claude can resolve it.")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                            .padding(.vertical, 12)
                    } else {
                        ForEach(viewModel.reviewThreads) { thread in
                            threadCard(thread)
                        }
                    }
                }
                .padding(10)
            }
        }
        .onAppear {
            viewModel.refreshReviewThreads()
        }
    }

    private func threadCard(_ thread: ReviewAnnotationThread) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text(thread.targetKind.displayName.uppercased())
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(theme.accent.opacity(0.14))
                    .foregroundStyle(theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 3))

                if thread.isGhostSuggestion {
                    Text("GHOST")
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(theme.accentAmber.opacity(0.2))
                        .foregroundStyle(theme.accentAmber)
                        .clipShape(RoundedRectangle(cornerRadius: 3))
                }

                Spacer()

                Text(thread.status.rawValue.uppercased())
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(thread.status == .resolved ? theme.accentNominal : (thread.status == .dismissed ? theme.tertiaryText : theme.accentAmber))
            }

            if !thread.targetAnchor.isEmpty {
                Text(thread.targetAnchor)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.primaryText)
            }
            if viewModel.reviewShowAllWorkspace {
                Text(thread.filePath)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(theme.tertiaryText)
            }

            ForEach(thread.messages) { msg in
                VStack(alignment: .leading, spacing: 1) {
                    Text(msg.author)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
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
                    Button("Ask Chat") {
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
