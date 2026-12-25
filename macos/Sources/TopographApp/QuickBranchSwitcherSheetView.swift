import SwiftUI
import TopographCore

struct QuickBranchSwitcherSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isSearchFocused: Bool

    @State private var query: String = ""
    @State private var selectedIndex: Int = 0

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var matches: [GitBranchInfo] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return viewModel.gitSnapshot.branchInfoList
        }
        return viewModel.gitSnapshot.branchInfoList.filter { branch in
            branch.displayTitle.localizedCaseInsensitiveContains(trimmed)
                || branch.name.localizedCaseInsensitiveContains(trimmed)
                || (branch.issueID?.localizedCaseInsensitiveContains(trimmed) ?? false)
                || branch.lastCommitSubject.localizedCaseInsensitiveContains(trimmed)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.accent)

                TextField("Switch branch… (title, issue ID, or ref)", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .focused($isSearchFocused)
                    .onKeyPress(.downArrow) {
                        if !matches.isEmpty {
                            selectedIndex = min(matches.count - 1, selectedIndex + 1)
                        }
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        if !matches.isEmpty {
                            selectedIndex = max(0, selectedIndex - 1)
                        }
                        return .handled
                    }
                    .onSubmit {
                        switchSelected()
                    }

                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(theme.tertiaryText)
                    }
                    .buttonStyle(.plain)
                }

                Button("Esc") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            .padding(12)
            .background(theme.toolbarBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            if viewModel.isBranchChatStreaming {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(theme.accentAmber)
                    Text("Stop the active Branch Chat turn before switching branches.")
                        .font(.caption)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(theme.accentAmber.opacity(0.14))
            }

            if matches.isEmpty {
                VStack(spacing: 6) {
                    Text("No matching branches")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(theme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(matches.enumerated()), id: \.element.id) { idx, branch in
                                row(branch: branch, isSelected: idx == selectedIndex)
                                    .id(branch.id)
                                    .onTapGesture {
                                        selectedIndex = idx
                                        switchTo(branch)
                                    }
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: selectedIndex) { _, newIdx in
                        if newIdx >= 0 && newIdx < matches.count {
                            proxy.scrollTo(matches[newIdx].id, anchor: .center)
                        }
                    }
                }
            }

            Rectangle().fill(theme.hairline).frame(height: 1)

            HStack {
                Text("↑↓ Navigate  ·  ↵ Switch  ·  Esc Close")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(theme.tertiaryText)
                Spacer()
                Button {
                    dismiss()
                    viewModel.openBranchManager(focusCreate: true)
                } label: {
                    Label("New Feature Branch…", systemImage: "plus.circle")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(theme.toolbarBackground)
        }
        .frame(width: 540, height: 390)
        .background(theme.windowBackground)
        .preferredColorScheme(viewModel.appearanceTheme.preferredColorScheme)
        .onAppear {
            if let curIdx = viewModel.gitSnapshot.branchInfoList.firstIndex(where: \.isCurrent) {
                selectedIndex = curIdx
            }
            DispatchQueue.main.async { isSearchFocused = true }
        }
        .onChange(of: query) { _, _ in
            selectedIndex = 0
        }
    }

    private func row(branch: GitBranchInfo, isSelected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: branch.isBaseBranch ? "checkmark.seal.fill" : (branch.isCurrent ? "circle.fill" : "arrow.triangle.branch"))
                .font(.system(size: 11))
                .foregroundStyle(branch.isBaseBranch ? theme.accentNominal : (branch.isCurrent ? theme.accent : theme.secondaryText))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(branch.isBaseBranch ? "\(branch.name) (Base)" : branch.displayTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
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
                HStack(spacing: 6) {
                    if !branch.isBaseBranch {
                        Text("+\(branch.aheadOfBase) / -\(branch.behindBase)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(branch.aheadOfBase > 0 ? theme.accentAmber : theme.tertiaryText)
                    }
                    if !branch.lastCommitRelativeDate.isEmpty {
                        Text(branch.lastCommitRelativeDate)
                            .font(.system(size: 10))
                            .foregroundStyle(theme.tertiaryText)
                    }
                    if !branch.lastCommitSubject.isEmpty {
                        Text("· \(branch.lastCommitSubject)")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.tertiaryText)
                            .lineLimit(1)
                    }
                }
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(isSelected ? theme.accent.opacity(0.18) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .contentShape(Rectangle())
    }

    private func switchSelected() {
        guard selectedIndex >= 0 && selectedIndex < matches.count else { return }
        switchTo(matches[selectedIndex])
    }

    private func switchTo(_ branch: GitBranchInfo) {
        if branch.isCurrent {
            dismiss()
            return
        }
        if viewModel.isBranchChatStreaming {
            return
        }
        dismiss()
        viewModel.gitSwitchBranch(branch.name)
    }
}
