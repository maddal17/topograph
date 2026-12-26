import SwiftUI
import TopographCore

struct BranchBannerBarView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var isBase: Bool { viewModel.isOnBaseBranch }

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: isBase ? "checkmark.seal.fill" : "arrow.triangle.branch")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(isBase ? theme.accentNominal : theme.accent)

                Button {
                    viewModel.isQuickBranchSwitcherPresented = true
                } label: {
                    HStack(spacing: 4) {
                        Text(isBase ? viewModel.gitSnapshot.branchName.uppercased() : viewModel.currentBranchDisplayTitle)
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(theme.tertiaryText)
                    }
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help((isBase ? "Base branch: \(viewModel.gitSnapshot.branchName)" : "Git ref: \(viewModel.gitSnapshot.branchName)") + " — Click to switch branch (⇧⌘B)")

                if isBase {
                    Text("Canonical Baseline")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                } else {
                    let changedCount = viewModel.gitSnapshot.changedFilesVsBaseCount
                    if changedCount > 0 {
                        Button {
                            viewModel.startBranchDiffReview()
                        } label: {
                            Text("\(changedCount) changed vs \(viewModel.gitSnapshot.baseBranchName)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(theme.accentAmber.opacity(0.18))
                                .foregroundStyle(theme.accentAmber)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help("Open Branch Diff Review mode across all \(changedCount) changed files")
                    }
                }
            }

            Spacer(minLength: 8)

            if isBase {
                Button {
                    viewModel.openBranchManager(focusCreate: true)
                } label: {
                    Label("New Feature Branch", systemImage: "plus.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .pointingHandCursor()
            } else {
                if viewModel.canCompareActiveFileWithBaseBranch {
                    Button {
                        viewModel.compareActiveFileWithBaseBranch()
                    } label: {
                        Label("Compare vs \(viewModel.gitSnapshot.baseBranchName)", systemImage: "square.on.square.dashed")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .pointingHandCursor()
                }

                if viewModel.isGitRebaseInProgress {
                    Button {
                        viewModel.openRebaseWizard()
                    } label: {
                        Label("Resume Rebase…", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.accentAmber)
                    .controlSize(.small)
                    .pointingHandCursor()
                    .help("Continue resolving conflicts from the active rebase")
                } else {
                    Button {
                        viewModel.openRebaseWizard()
                    } label: {
                        Label("Rebase on \(viewModel.gitSnapshot.baseBranchName)…", systemImage: "arrow.triangle.pull")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .pointingHandCursor()
                    .help("Rebase this branch onto \(viewModel.gitSnapshot.baseBranchName) with selective keep/drop wizard")
                }

                Button {
                    viewModel.openBranchReadinessSheet()
                } label: {
                    Label("Readiness", systemImage: "checkmark.shield")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .pointingHandCursor()
                .help("Inspect changed files, review comments, lint/drift warnings, and export stakeholder handoff bundle")

                Button {
                    if let curInfo = viewModel.gitSnapshot.branchInfoList.first(where: { $0.isCurrent }) {
                        viewModel.pendingMergeBranch = curInfo
                    }
                    viewModel.isBranchManagerPresented = true
                } label: {
                    Label("Merge to \(viewModel.gitSnapshot.baseBranchName)…", systemImage: "arrow.triangle.merge")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accentNominal)
                .controlSize(.small)
                .pointingHandCursor()
            }

            Button {
                viewModel.openBranchManager(focusCreate: false)
            } label: {
                Label("Branches", systemImage: "list.bullet.indent")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .pointingHandCursor()
            .help("Switch, create, merge, or delete Git branches")

            Button {
                viewModel.toggleBranchChat()
            } label: {
                HStack(spacing: 4) {
                    if viewModel.isBranchChatStreaming {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "bubble.left.and.text.bubble.right.fill")
                            .font(.system(size: 10.5))
                    }
                    Text("Branch Chat")
                        .font(.system(size: 11, weight: .semibold))
                }
            }
            .buttonStyle(.bordered)
            .tint(viewModel.isBranchChatVisible ? theme.accent : nil)
            .controlSize(.small)
            .pointingHandCursor()
            .help("Toggle persistent AI chat for this branch (⌘L)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(isBase ? theme.accentNominal.opacity(0.08) : theme.accent.opacity(0.11))
    }
}
