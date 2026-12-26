import SwiftUI
import TopographCore

struct LintDiagnosticsSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var severityFilter: WorkspaceLintSeverity? = nil
    @State private var driftOnlyFilter: Bool = false
    @State private var searchQuery: String = ""

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var report: WorkspaceLintReport? {
        viewModel.workspaceLintReport
    }

    private var filteredIssues: [WorkspaceLintIssue] {
        guard let report else { return [] }
        let needle = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return report.issues.filter { issue in
            if driftOnlyFilter && !issue.ruleID.hasPrefix("drift.") {
                return false
            }
            if let filter = severityFilter, issue.severity != filter {
                return false
            }
            if !needle.isEmpty {
                return issue.message.lowercased().contains(needle)
                    || issue.relativePath.lowercased().contains(needle)
                    || issue.ruleID.lowercased().contains(needle)
            }
            return true
        }
    }

    private var hasConfigFile: Bool {
        guard let root = viewModel.workspaceFolderURL else { return false }
        return FileManager.default.fileExists(atPath: root.appendingPathComponent(TopographLintConfig.configFilename).path)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Rectangle().fill(theme.hairline).frame(height: 1)

            filterBar
            Rectangle().fill(theme.hairline).frame(height: 1)

            if viewModel.isLintingWorkspace && report == nil {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Scanning workspace for diagnostics…")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredIssues.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: (report?.issues.isEmpty ?? true) ? "checkmark.seal.fill" : "line.3.horizontal.decrease.circle")
                        .font(.system(size: 30))
                        .foregroundStyle((report?.issues.isEmpty ?? true) ? theme.accentNominal : theme.secondaryText)
                    Text((report?.issues.isEmpty ?? true) ? "No issues found" : "No diagnostics match filter")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                    if let report {
                        Text("Checked \(report.scannedFileCount) file(s) in \(report.durationMs) ms")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(filteredIssues) { issue in
                            issueRow(issue)
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(width: 720, height: 500)
        .background(theme.windowBackground)
        .preferredColorScheme(viewModel.appearanceTheme.preferredColorScheme)
        .onAppear {
            if viewModel.workspaceLintReport == nil && viewModel.workspaceFolderURL != nil {
                viewModel.runWorkspaceLint()
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "checklist.checked")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.accent)

            VStack(alignment: .leading, spacing: 1) {
                Text("Workspace Lint Diagnostics")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                if let report {
                    Text("\(report.scannedFileCount) files checked • \(report.errorCount) errors • \(report.warningCount) warnings")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
            }

            Spacer()

            Button {
                viewModel.createOrOpenTopographConfig()
                dismiss()
            } label: {
                Text(hasConfigFile ? "Edit .topograph.json" : "Create .topograph.json")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(viewModel.workspaceFolderURL == nil)

            Button {
                viewModel.runWorkspaceLint()
            } label: {
                Label("Re-run", systemImage: "arrow.clockwise")
                    .font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(viewModel.isLintingWorkspace || viewModel.workspaceFolderURL == nil)

            Button("Done") {
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(theme.toolbarBackground)
    }

    private var filterBar: some View {
        let driftCount = report?.issues.filter { $0.ruleID.hasPrefix("drift.") }.count ?? 0
        return HStack(spacing: 8) {
            severityChip(title: "All", count: report?.issues.count ?? 0, target: nil, color: theme.accent)
            severityChip(title: "Errors", count: report?.errorCount ?? 0, target: .error, color: .red)
            severityChip(title: "Warnings", count: report?.warningCount ?? 0, target: .warning, color: theme.accentAmber)
            severityChip(title: "Info", count: report?.infoCount ?? 0, target: .info, color: .cyan)

            Button {
                driftOnlyFilter.toggle()
            } label: {
                HStack(spacing: 4) {
                    Text("Drift")
                    Text("\(driftCount)")
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                }
                .font(.system(size: 11, weight: driftOnlyFilter ? .semibold : .medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 3.5)
                .background(driftOnlyFilter ? Color.purple.opacity(0.18) : theme.controlBackground)
                .foregroundStyle(driftOnlyFilter ? Color.purple : theme.secondaryText)
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.cornerRadius)
                        .stroke(driftOnlyFilter ? Color.purple.opacity(0.45) : theme.hairline, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            if driftCount > 0 {
                Button {
                    viewModel.createGhostCommentsFromDriftIssues()
                } label: {
                    Label("Ghost Comments", systemImage: "bubble.left.and.exclamationmark.bubble.right")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Create AI ghost review comments from drift warnings")
            }

            Spacer(minLength: 8)

            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.tertiaryText)
                TextField("Filter file, rule, or message…", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(maxWidth: 230)
            .background(theme.isDark ? theme.cardBackground : Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius)
                    .stroke(theme.hairline, lineWidth: 1)
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(theme.cardHeaderBackground)
    }

    private func severityChip(title: String, count: Int, target: WorkspaceLintSeverity?, color: Color) -> some View {
        let isOn = severityFilter == target
        return Button {
            severityFilter = target
        } label: {
            HStack(spacing: 4) {
                Text(title)
                Text("\(count)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
            }
            .font(.system(size: 11, weight: isOn ? .semibold : .medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(isOn ? color.opacity(0.18) : theme.controlBackground)
            .foregroundStyle(isOn ? color : theme.secondaryText)
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius)
                    .stroke(isOn ? color.opacity(0.42) : theme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func issueRow(_ issue: WorkspaceLintIssue) -> some View {
        let sevColor: Color = {
            switch issue.severity {
            case .error: return .red
            case .warning: return theme.accentAmber
            case .info: return .cyan
            }
        }()

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Image(systemName: issue.severity == .error ? "xmark.octagon.fill" : (issue.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle.fill"))
                    .font(.system(size: 11))
                    .foregroundStyle(sevColor)

                Text("\(issue.relativePath):\(issue.line)")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)

                Text(issue.ruleID)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(theme.controlBackground)
                    .foregroundStyle(theme.secondaryText)
                    .clipShape(RoundedRectangle(cornerRadius: 3))

                Spacer()
            }

            Text(issue.message)
                .font(.system(size: 11.5))
                .foregroundStyle(theme.primaryText)

            if let suggestion = issue.suggestion {
                Text(suggestion)
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.tertiaryText)
            }
        }
        .padding(10)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(theme.hairline, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            viewModel.openLintIssue(issue)
            dismiss()
        }
    }
}
