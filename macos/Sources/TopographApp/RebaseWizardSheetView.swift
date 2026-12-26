import SwiftUI
import TopographCore

struct RebaseWizardSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var preflight: GitRebasePreflightInfo? {
        viewModel.rebasePreflightInfo
    }

    private var baseName: String {
        preflight?.baseBranch ?? viewModel.gitSnapshot.baseBranchName
    }

    private var branchName: String {
        preflight?.branchName ?? viewModel.gitSnapshot.branchName
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: "arrow.triangle.pull")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(theme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Rebase onto \(baseName)")
                        .font(.headline)
                    Text("Replay \(branchName) on top of \(baseName), keeping only the file changes you want.")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer()
                Button("Close") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(theme.toolbarBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            // Body by step
            Group {
                switch viewModel.rebaseWizardStep {
                case .preflight:
                    preflightView
                case .conflicts:
                    conflictsView
                case .complete(let summary):
                    completeView(summary: summary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 680, height: 560)
        .background(theme.windowBackground)
        .preferredColorScheme(viewModel.appearanceTheme.preferredColorScheme)
    }

    // MARK: - Step 1: Preflight & Selective Keep/Drop

    private var preflightView: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if viewModel.isRunningRebaseAction && preflight == nil {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Inspecting branch differences against \(baseName)…")
                                .font(.caption)
                                .foregroundStyle(theme.secondaryText)
                        }
                        .padding(.vertical, 24)
                    } else if let info = preflight {
                        // Summary card
                        HStack(spacing: 12) {
                            summaryPill("+\(info.aheadCount) ahead", color: theme.accent)
                            summaryPill("-\(info.behindCount) behind \(info.baseBranch)", color: info.behindCount > 0 ? theme.accentAmber : theme.accentNominal)
                            if !info.overlappingFiles.isEmpty {
                                summaryPill("\(info.overlappingFiles.count) may conflict", color: theme.accentAmber)
                            }
                            Spacer()
                        }
                        .padding(10)
                        .background(theme.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                        .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).stroke(theme.hairline, lineWidth: 1))

                        if info.uncommittedCount > 0 {
                            VStack(alignment: .leading, spacing: 6) {
                                Label("\(info.uncommittedCount) uncommitted change(s) in working tree", systemImage: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(theme.accentAmber)
                                Toggle("Auto-stash uncommitted changes during rebase and restore afterward", isOn: $viewModel.rebaseAutoStash)
                                    .toggleStyle(.checkbox)
                                    .font(.system(size: 11.5))
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(theme.accentAmber.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                            .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).stroke(theme.accentAmber.opacity(0.35), lineWidth: 1))
                        }

                        if info.branchChangedFiles.isEmpty {
                            Text("No committed differences between \(info.branchName) and \(info.baseBranch). You can still run rebase to sync commit history.")
                                .font(.caption)
                                .foregroundStyle(theme.secondaryText)
                                .padding(.vertical, 8)
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("BRANCH FILES — UNCHECK TO DROP CHANGES & USE \(info.baseBranch.uppercased())")
                                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(theme.tertiaryText)
                                    Spacer()
                                    Button("Keep All") {
                                        viewModel.rebaseDropFiles.removeAll()
                                    }
                                    .controlSize(.mini)
                                    if !info.overlappingFiles.isEmpty {
                                        Button("Drop Conflicting") {
                                            viewModel.rebaseDropFiles = info.overlappingFiles
                                        }
                                        .controlSize(.mini)
                                    }
                                }

                                ForEach(info.branchChangedFiles, id: \.self) { rel in
                                    let isDropped = viewModel.rebaseDropFiles.contains(rel)
                                    let isOverlap = info.overlappingFiles.contains(rel)
                                    HStack(spacing: 10) {
                                        Toggle(isOn: Binding(
                                            get: { !isDropped },
                                            set: { keep in
                                                if keep {
                                                    viewModel.rebaseDropFiles.remove(rel)
                                                } else {
                                                    viewModel.rebaseDropFiles.insert(rel)
                                                }
                                            }
                                        )) {
                                            HStack(spacing: 6) {
                                                Text(rel)
                                                    .font(.system(size: 11.5, design: .monospaced))
                                                    .foregroundStyle(isDropped ? theme.tertiaryText : theme.primaryText)
                                                    .strikethrough(isDropped)
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)
                                                if isOverlap && !isDropped {
                                                    Text("MAY CONFLICT")
                                                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1)
                                                        .background(theme.accentAmber.opacity(0.2))
                                                        .foregroundStyle(theme.accentAmber)
                                                        .clipShape(Capsule())
                                                }
                                            }
                                        }
                                        .toggleStyle(.checkbox)

                                        Spacer()

                                        Text(isDropped ? "Use \(info.baseBranch)" : "Keep Branch")
                                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(isDropped ? theme.secondaryText : theme.accentNominal)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(theme.cardBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                                    .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).stroke(isOverlap && !isDropped ? theme.accentAmber.opacity(0.45) : theme.hairline, lineWidth: 1))
                                }
                            }
                        }
                    }

                    if let err = viewModel.rebaseErrorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                    }
                }
                .padding(16)
            }

            Rectangle().fill(theme.hairline).frame(height: 1)

            HStack {
                if !viewModel.rebaseDropFiles.isEmpty {
                    Text("\(viewModel.rebaseDropFiles.count) file(s) will revert to \(baseName)")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .controlSize(.small)
                Button {
                    viewModel.startRebaseFromWizard()
                } label: {
                    if viewModel.isRunningRebaseAction {
                        ProgressView().controlSize(.mini)
                    } else {
                        Label("Start Rebase onto \(baseName)", systemImage: "arrow.triangle.pull")
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(viewModel.isRunningRebaseAction || preflight == nil || (preflight!.uncommittedCount > 0 && !viewModel.rebaseAutoStash))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(theme.toolbarBackground)
        }
    }

    // MARK: - Step 2: Live Conflict Resolver

    private var conflictsView: some View {
        let conflicts = viewModel.rebaseConflictedFiles
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: conflicts.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(conflicts.isEmpty ? theme.accentNominal : theme.accentAmber)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(conflicts.isEmpty ? "All conflicts resolved" : "\(conflicts.count) conflict(s) need resolution")
                                .font(.system(size: 13, weight: .semibold))
                            Text(conflicts.isEmpty ? "Click Continue Rebase to replay the next commit." : "Choose which version to keep for each file, or open it to merge manually.")
                                .font(.caption)
                                .foregroundStyle(theme.secondaryText)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background((conflicts.isEmpty ? theme.accentNominal : theme.accentAmber).opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))

                    ForEach(conflicts, id: \.self) { rel in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(rel)
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)

                            HStack(spacing: 8) {
                                Button("Keep Branch") {
                                    viewModel.resolveRebaseConflictFromWizard(path: rel, choice: .keepBranch)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(viewModel.isRunningRebaseAction)
                                .help("Keep your branch's version (--theirs during git rebase)")

                                Button("Use \(baseName)") {
                                    viewModel.resolveRebaseConflictFromWizard(path: rel, choice: .useBase)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(viewModel.isRunningRebaseAction)
                                .help("Take \(baseName)'s version (--ours during git rebase)")

                                Spacer()

                                Button("Open File") {
                                    if let root = viewModel.gitSnapshot.repoRootURL {
                                        let url = root.appendingPathComponent(rel)
                                        if FileManager.default.fileExists(atPath: url.path) {
                                            viewModel.openFile(at: url, historyBehavior: .preserve, asPreview: false)
                                        }
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button("Mark Resolved") {
                                    viewModel.resolveRebaseConflictFromWizard(path: rel, choice: .markResolved)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(viewModel.isRunningRebaseAction)
                            }
                        }
                        .padding(10)
                        .background(theme.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                        .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).stroke(theme.accentAmber.opacity(0.4), lineWidth: 1))
                    }

                    if let err = viewModel.rebaseErrorMessage, !conflicts.isEmpty {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                    }
                }
                .padding(16)
            }

            Rectangle().fill(theme.hairline).frame(height: 1)

            HStack(spacing: 8) {
                Button("Abort Rebase", role: .destructive) {
                    viewModel.abortRebaseFromWizard()
                }
                .controlSize(.small)
                .disabled(viewModel.isRunningRebaseAction)

                Button("Skip Commit") {
                    viewModel.skipRebaseCommitFromWizard()
                }
                .controlSize(.small)
                .disabled(viewModel.isRunningRebaseAction)

                Spacer()

                Button {
                    viewModel.continueRebaseFromWizard()
                } label: {
                    if viewModel.isRunningRebaseAction {
                        ProgressView().controlSize(.mini)
                    } else {
                        Label("Continue Rebase", systemImage: "play.fill")
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(viewModel.isRunningRebaseAction || !conflicts.isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(theme.toolbarBackground)
        }
    }

    // MARK: - Step 3: Complete

    private func completeView(summary: String) -> some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 40))
                .foregroundStyle(theme.accentNominal)
            Text("Rebase Complete")
                .font(.title3.weight(.semibold))
            Text(summary)
                .font(.callout)
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button("Done") {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .padding(.top, 6)
            Spacer()
        }
        .padding(24)
    }

    private func summaryPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}
