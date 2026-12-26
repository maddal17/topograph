import AppKit
import SwiftUI
import TopographCore

struct BranchReadinessSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Rectangle().fill(theme.hairline).frame(height: 1)

            if viewModel.isLoadingBranchReadiness && viewModel.branchReadinessReport == nil {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Checking branch readiness, lint rules, and cross-artifact drift…")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let report = viewModel.branchReadinessReport {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        gateSummaryGrid(report)
                        changedFilesSection(report)
                        if !report.lintIssues.isEmpty {
                            diagnosticsSection(report)
                        }
                    }
                    .padding(16)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.shield")
                        .font(.system(size: 28))
                        .foregroundStyle(theme.tertiaryText)
                    Text("Switch to a feature branch to inspect merge readiness.")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Rectangle().fill(theme.hairline).frame(height: 1)
            footerBar
        }
        .frame(width: 720, height: 560)
        .background(theme.windowBackground)
        .preferredColorScheme(viewModel.appearanceTheme.preferredColorScheme)
        .onAppear {
            viewModel.refreshBranchReadinessReport()
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(theme.accentNominal)
            VStack(alignment: .leading, spacing: 1) {
                Text("Branch Readiness & Handoff")
                    .font(.headline)
                    .foregroundStyle(theme.primaryText)
                if let r = viewModel.branchReadinessReport {
                    Text("\(r.displayTitle)  ·  \(r.branchName) → \(r.baseBranch)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }
            }
            Spacer()
            Button {
                viewModel.refreshBranchReadinessReport()
            } label: {
                Label("Re-check", systemImage: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(viewModel.isLoadingBranchReadiness)

            Button("Done") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(theme.toolbarBackground)
    }

    private func gateSummaryGrid(_ report: BranchReadinessReport) -> some View {
        HStack(spacing: 10) {
            gateCard(
                title: "CHANGED",
                value: "\(report.changedFiles.count)",
                subtitle: "vs \(report.baseBranch)",
                color: theme.accent,
                actionLabel: report.changedFiles.isEmpty ? nil : "Review All",
                action: {
                    dismiss()
                    viewModel.startBranchDiffReview()
                }
            )
            gateCard(
                title: "COMMENTS",
                value: "\(report.openReviewCount)",
                subtitle: "\(report.resolvedReviewCount) resolved",
                color: report.openReviewCount == 0 ? theme.accentNominal : theme.accentAmber,
                actionLabel: report.openReviewCount > 0 ? "Ask Chat" : (report.resolvedReviewCount > 0 ? "Prune" : nil),
                action: {
                    if report.openReviewCount > 0 {
                        dismiss()
                        viewModel.resolveAllOpenReviewsInBranchChat()
                    } else {
                        viewModel.cleanResolvedCommentsFromGit()
                        viewModel.refreshBranchReadinessReport()
                    }
                }
            )
            gateCard(
                title: "LINT & DRIFT",
                value: "\(report.lintErrorCount)E / \(report.driftIssueCount)D",
                subtitle: "\(report.lintWarningCount) warning(s)",
                color: report.lintErrorCount > 0 ? .red : (report.driftIssueCount > 0 ? theme.accentAmber : theme.accentNominal),
                actionLabel: report.lintIssues.isEmpty ? nil : "Open Lint",
                action: {
                    dismiss()
                    viewModel.openLintDiagnostics()
                }
            )
            gateCard(
                title: "REBASE",
                value: "+\(report.aheadCount) / -\(report.behindCount)",
                subtitle: report.behindCount == 0 ? "Up to date" : "Behind \(report.baseBranch)",
                color: report.behindCount == 0 ? theme.accentNominal : theme.accentAmber,
                actionLabel: report.behindCount > 0 ? "Rebase…" : nil,
                action: {
                    dismiss()
                    viewModel.openRebaseWizard()
                }
            )
        }
    }

    private func gateCard(title: String, value: String, subtitle: String, color: Color, actionLabel: String?, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.tertiaryText)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .lineLimit(1)
            Text(subtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1)
            Spacer(minLength: 4)
            if let actionLabel {
                Button(actionLabel, action: action)
                    .controlSize(.mini)
                    .buttonStyle(.bordered)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 102, alignment: .topLeading)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 1))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius + 1)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }

    private func changedFilesSection(_ report: BranchReadinessReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("CHANGED FILES VS \(report.baseBranch.uppercased()) (\(report.changedFiles.count))")
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.tertiaryText)

            if report.changedFiles.isEmpty {
                Text("No differences against \(report.baseBranch).")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            } else {
                ForEach(report.changedFiles) { change in
                    HStack(spacing: 8) {
                        Text(change.status.rawValue)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(theme.accent.opacity(0.14))
                            .foregroundStyle(theme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                        Text(change.relativePath)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button("Compare") {
                            dismiss()
                            if viewModel.confirmDiscardIfDirty() {
                                viewModel.openFile(at: change.fullURL, asPreview: true)
                                viewModel.compareActiveFileWithBaseBranch()
                            }
                        }
                        .controlSize(.mini)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(theme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: theme.cornerRadius)
                            .stroke(theme.hairline, lineWidth: 1)
                    )
                }
            }
        }
    }

    private func diagnosticsSection(_ report: BranchReadinessReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("DIAGNOSTICS & DRIFT (\(report.lintIssues.count))")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.tertiaryText)
                Spacer()
                if report.driftIssueCount > 0 {
                    Button("Create Ghost Comments from Drift") {
                        viewModel.createGhostCommentsFromDriftIssues()
                        viewModel.refreshBranchReadinessReport()
                    }
                    .controlSize(.mini)
                    .buttonStyle(.bordered)
                }
            }

            ForEach(report.lintIssues.prefix(12)) { issue in
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(issue.severity == .error ? .red : theme.accentAmber)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(issue.relativePath):\(issue.line)  ·  \(issue.ruleID)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.secondaryText)
                        Text(issue.message)
                            .font(.system(size: 11.5))
                            .foregroundStyle(theme.primaryText)
                    }
                    Spacer()
                }
                .padding(8)
                .background(theme.cardBackground)
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.cornerRadius)
                        .stroke(theme.hairline, lineWidth: 1)
                )
            }
        }
    }

    private var footerBar: some View {
        HStack(spacing: 8) {
            Button {
                viewModel.copyBranchPRSummary()
            } label: {
                Label("Copy PR / Jira Summary", systemImage: "doc.on.doc")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(viewModel.branchReadinessReport == nil)

            Button {
                viewModel.exportBranchHandoffHTMLPanel()
            } label: {
                Label("Export Handoff HTML…", systemImage: "square.and.arrow.up")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(viewModel.branchReadinessReport == nil)

            Spacer()

            Button {
                dismiss()
                if let curInfo = viewModel.gitSnapshot.branchInfoList.first(where: { $0.isCurrent }) {
                    viewModel.pendingMergeBranch = curInfo
                }
                viewModel.isBranchManagerPresented = true
            } label: {
                Label("Proceed to Merge…", systemImage: "arrow.triangle.merge")
                    .font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(theme.accentNominal)
            .controlSize(.small)
            .disabled(viewModel.isOnBaseBranch)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(theme.toolbarBackground)
    }
}
