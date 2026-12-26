import SwiftUI
import TopographCore

struct BranchManagerSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var mergeSquash: Bool = false
    @State private var mergeDeleteSource: Bool = true
    @State private var cleanResolvedCommentsOnMerge: Bool = true
    @State private var branchSearchQuery: String = ""

    private var filteredBranches: [GitBranchInfo] {
        let query = branchSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            return viewModel.gitSnapshot.branchInfoList
        }
        return viewModel.gitSnapshot.branchInfoList.filter { branch in
            branch.displayTitle.localizedCaseInsensitiveContains(query)
                || branch.name.localizedCaseInsensitiveContains(query)
                || (branch.issueID?.localizedCaseInsensitiveContains(query) ?? false)
                || branch.lastCommitSubject.localizedCaseInsensitiveContains(query)
        }
    }

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var previewResult: Result<FormattedBranchName, BranchNamingError> {
        BranchNamingHelper.validateAndFormat(issueID: viewModel.newBranchIssueID, summary: viewModel.newBranchSummary)
    }

    private var summaryWords: Int {
        BranchNamingHelper.wordCount(viewModel.newBranchSummary)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(theme.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Branch Workbench")
                            .font(.headline)
                        Text("One Issue = one branch until merged into `\(viewModel.gitSnapshot.baseBranchName)`. Root `sandbox/` is the single common scratchpad.")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                    }
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(theme.toolbarBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            if let mergeTarget = viewModel.pendingMergeBranch {
                mergeConfirmationSection(mergeTarget)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        createBranchCard
                        branchListCard
                    }
                    .padding(16)
                }
            }
        }
        .frame(width: 660, height: 560)
        .background(theme.windowBackground)
        .preferredColorScheme(viewModel.appearanceTheme.preferredColorScheme)
    }

    private var createBranchCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("NEW FEATURE BRANCH  ·  [ISSUE ID]: [UP TO 5 WORDS ENGLISH SUMMARY]")
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.tertiaryText)

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Issue ID")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.secondaryText)
                    TextField("MAD-544", text: $viewModel.newBranchIssueID)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 140)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("English Summary (up to 5 words)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(theme.secondaryText)
                        Spacer()
                        Text("\(summaryWords)/5 words")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(summaryWords > 5 ? .red : theme.secondaryText)
                    }
                    TextField("OAuth token refresh flow", text: $viewModel.newBranchSummary)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                }
            }

            if !viewModel.newBranchIssueID.isEmpty || !viewModel.newBranchSummary.isEmpty {
                switch previewResult {
                case .success(let f):
                    HStack(spacing: 12) {
                        Label(f.displayTitle, systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.accentNominal)
                        Spacer()
                        Text(f.refName)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .padding(7)
                    .background(theme.accentNominal.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                case .failure(let err):
                    Text(err.localizedDescription)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            if let err = viewModel.branchManagerErrorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack(spacing: 10) {
                Toggle("Open dedicated Branch Chat after creating", isOn: $viewModel.newBranchAutoOpenChat)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))

                Picker("Agent", selection: $viewModel.branchChatSelectedAgent) {
                    ForEach(AgentKind.allCases, id: \.self) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 125)

                Spacer()

                Button {
                    viewModel.createFeatureBranchFromManager()
                } label: {
                    Label("Create & Switch", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled({
                    if case .success = previewResult { return viewModel.isRunningGitAction }
                    return true
                }())
            }
        }
        .padding(12)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 1))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius + 1)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }

    private var branchListCard: some View {
        let totalCount = viewModel.gitSnapshot.branchInfoList.count
        let matches = filteredBranches
        let isSearching = !branchSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(isSearching ? "LOCAL BRANCHES (\(matches.count)/\(totalCount))" : "LOCAL BRANCHES (\(totalCount))")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.tertiaryText)
                Spacer()
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.tertiaryText)
                TextField("Search branches by title, issue ID, or ref…", text: $branchSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                if !branchSearchQuery.isEmpty {
                    Button {
                        branchSearchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.tertiaryText)
                    }
                    .buttonStyle(.plain)
                    .help("Clear branch search")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(theme.controlBackground)
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius)
                    .stroke(theme.hairline, lineWidth: 1)
            )

            if matches.isEmpty && isSearching {
                VStack(spacing: 8) {
                    Text("No branches match \"\(branchSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines))\"")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                    Button("Clear Search") {
                        branchSearchQuery = ""
                    }
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(theme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.cornerRadius)
                        .stroke(theme.hairline, lineWidth: 1)
                )
            }

            ForEach(matches) { branch in
                HStack(spacing: 10) {
                    Image(systemName: branch.isBaseBranch ? "checkmark.seal.fill" : (branch.isCurrent ? "circle.fill" : "arrow.triangle.branch"))
                        .font(.system(size: 11))
                        .foregroundStyle(branch.isBaseBranch ? theme.accentNominal : (branch.isCurrent ? theme.accent : theme.secondaryText))

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(branch.isBaseBranch ? "\(branch.name) (Base)" : branch.displayTitle)
                                .font(.system(size: 12, weight: .semibold))
                            if branch.isCurrent {
                                Text("CURRENT")
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(theme.accent.opacity(0.18))
                                    .foregroundStyle(theme.accent)
                                    .clipShape(Capsule())
                            }
                        }
                        let slugDerivedTitle = BranchNamingHelper.displayTitle(forBranchName: branch.name, description: nil)
                        let isRedundantRef = branch.isBaseBranch || slugDerivedTitle.caseInsensitiveCompare(branch.displayTitle) == .orderedSame
                        HStack(spacing: 8) {
                            if !isRedundantRef {
                                Text(branch.name)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(theme.secondaryText)
                            }
                            if !branch.isBaseBranch {
                                Text("+\(branch.aheadOfBase) / -\(branch.behindBase)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(branch.aheadOfBase > 0 ? theme.accentAmber : theme.tertiaryText)
                            }
                            if !branch.lastCommitRelativeDate.isEmpty {
                                Text(isRedundantRef && branch.isBaseBranch ? branch.lastCommitRelativeDate : "· \(branch.lastCommitRelativeDate)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(theme.tertiaryText)
                            }
                            if !branch.lastCommitShortHash.isEmpty {
                                Text("· \(branch.lastCommitShortHash)")
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(theme.tertiaryText)
                            }
                            Button {
                                viewModel.copyTextWithStatus(branch.name, label: "Git branch ref")
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.system(size: 9))
                                    .foregroundStyle(theme.tertiaryText)
                            }
                            .buttonStyle(.plain)
                            .help("Copy Git ref: \(branch.name)")
                        }
                    }
                    .help("Git ref: \(branch.name)")

                    Spacer()

                    if !branch.isCurrent {
                        Button("Switch") {
                            branchSearchQuery = ""
                            viewModel.gitSwitchBranch(branch.name)
                            dismiss()
                        }
                        .controlSize(.small)
                    }

                    if !branch.isBaseBranch {
                        Button("Rebase…") {
                            dismiss()
                            viewModel.openRebaseWizard(forBranch: branch)
                        }
                        .controlSize(.small)
                        .disabled(viewModel.isRunningGitAction)
                        .help("Rebase onto \(viewModel.gitSnapshot.baseBranchName) with selective keep/drop wizard")

                        Button("Merge…") {
                            viewModel.pendingMergeBranch = branch
                        }
                        .controlSize(.small)
                        .disabled(viewModel.isRunningGitAction)

                        if !branch.isCurrent {
                            Button {
                                viewModel.deleteFeatureBranch(branch)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                            .help("Delete branch")
                        }
                    }
                }
                .padding(10)
                .background(theme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.cornerRadius)
                        .stroke(branch.isCurrent ? theme.accent.opacity(0.5) : theme.hairline, lineWidth: 1)
                )
            }
        }
    }

    private func mergeConfirmationSection(_ branch: GitBranchInfo) -> some View {
        let openReviews = viewModel.totalOpenWorkspaceReviews
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.merge")
                    .font(.system(size: 18))
                    .foregroundStyle(theme.accentNominal)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Merge into \(viewModel.gitSnapshot.baseBranchName)")
                        .font(.headline)
                    Text("\(branch.displayTitle)  (\(branch.name))")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                }
            }

            if openReviews > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.bubble.fill")
                        .foregroundStyle(theme.accentAmber)
                    Text("\(openReviews) open review comment(s) exist in this workspace.")
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Button("Ask Chat to Resolve") {
                        dismiss()
                        viewModel.resolveAllOpenReviewsInBranchChat()
                    }
                    .controlSize(.small)
                }
                .padding(10)
                .background(theme.accentAmber.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            }

            VStack(alignment: .leading, spacing: 8) {
                Toggle("Squash into a single commit", isOn: $mergeSquash)
                    .font(.system(size: 12))
                Toggle("Delete branch '\(branch.name)' after merge", isOn: $mergeDeleteSource)
                    .font(.system(size: 12))
                if viewModel.resolvedCommentCount > 0 {
                    Toggle("Clean \(viewModel.resolvedCommentCount) resolved comment(s) from `.topograph/reviews.json` before merge", isOn: $cleanResolvedCommentsOnMerge)
                        .font(.system(size: 12))
                }
            }

            if let err = viewModel.branchManagerErrorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Spacer()

            HStack {
                Button("Back") {
                    viewModel.pendingMergeBranch = nil
                }
                Spacer()
                Button {
                    viewModel.mergeFeatureBranch(
                        source: branch,
                        squash: mergeSquash,
                        deleteSource: mergeDeleteSource,
                        pruneResolvedComments: cleanResolvedCommentsOnMerge
                    )
                } label: {
                    Label("Merge Now", systemImage: "arrow.triangle.merge")
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accentNominal)
                .disabled(viewModel.isRunningGitAction)
            }
        }
        .padding(18)
    }
}
