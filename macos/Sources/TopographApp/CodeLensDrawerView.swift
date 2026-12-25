import SwiftUI
import TopographCore

struct CodeLensDrawerView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var collapsedFiles: Set<String> = []

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Rectangle().fill(theme.hairline).frame(height: 1)

            if !viewModel.diagramSteps.isEmpty {
                stepScrubberBar
                Rectangle().fill(theme.hairline).frame(height: 1)
            }

            if viewModel.isLoadingCodeLensDiff {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading function-context Git diff…")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let result = viewModel.codeLensDiffResult {
                if result.files.isEmpty {
                    VStack(spacing: 6) {
                        Text("No diff hunks match the current lens/scope.")
                            .font(.caption)
                            .foregroundStyle(theme.secondaryText)
                        if !result.uncategorizedPaths.isEmpty {
                            Text("\(result.uncategorizedPaths.count) uncategorized file(s) changed.")
                                .font(.caption2)
                                .foregroundStyle(theme.tertiaryText)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(result.files) { file in
                                fileDiffCard(file)
                            }
                        }
                        .padding(10)
                    }
                }
            } else {
                Text("Open a Git workspace (or configure `linkedRepos` in `.topograph.json`) to inspect code diffs paired with this diagram.")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(theme.windowBackground)
        .onAppear {
            viewModel.reloadDiagramLensManifestAndSteps()
            viewModel.refreshCodeLensDiff()
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "scope")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.accent)
            Text("CODE LENS & DIFF")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.secondaryText)

            Picker("Lens", selection: $viewModel.selectedLensID) {
                Text("All Changes").tag("")
                if let lenses = viewModel.activeLensManifest?.lenses {
                    ForEach(lenses) { lens in
                        Text(lens.title).tag(lens.id)
                    }
                }
                Text("Uncategorized").tag("__uncategorized__")
            }
            .labelsHidden()
            .controlSize(.mini)
            .frame(maxWidth: 180)
            .onChange(of: viewModel.selectedLensID) { _, _ in
                viewModel.refreshCodeLensDiff()
            }

            if !viewModel.linkedRepoAliases.isEmpty {
                Picker("Repo", selection: $viewModel.selectedCodeLensRepoAlias) {
                    Text("Workspace").tag("")
                    ForEach(viewModel.linkedRepoAliases, id: \.self) { alias in
                        Text(alias).tag(alias)
                    }
                }
                .labelsHidden()
                .controlSize(.mini)
                .frame(maxWidth: 120)
                .onChange(of: viewModel.selectedCodeLensRepoAlias) { _, _ in
                    viewModel.refreshCodeLensDiff()
                }
            }

            Picker("Scope", selection: $viewModel.selectedCodeLensDiffScope) {
                ForEach(CodeLensDiffScopeChoice.allCases) { choice in
                    Text(choice.rawValue).tag(choice)
                }
            }
            .labelsHidden()
            .controlSize(.mini)
            .frame(maxWidth: 120)
            .onChange(of: viewModel.selectedCodeLensDiffScope) { _, _ in
                viewModel.refreshCodeLensDiff()
            }

            Toggle("Follow Step", isOn: $viewModel.filterDiffByActiveStep)
                .toggleStyle(.checkbox)
                .font(.system(size: 10.5))
                .onChange(of: viewModel.filterDiffByActiveStep) { _, _ in
                    viewModel.refreshCodeLensDiff()
                }

            Spacer()

            if viewModel.codeLensDiffResult?.difftAvailable == true {
                Text("difft")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(theme.accentNominal.opacity(0.16))
                    .foregroundStyle(theme.accentNominal)
                    .clipShape(Capsule())
            }

            Button {
                viewModel.refreshCodeLensDiff()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .help("Refresh Diff")

            Button {
                viewModel.toggleCodeLensDrawer()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .help("Close Code Lens Drawer (⇧⌘L)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(theme.toolbarBackground)
    }

    private var stepScrubberBar: some View {
        HStack(spacing: 8) {
            Button {
                viewModel.stepBackward()
            } label: {
                Image(systemName: "backward.frame.fill")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .help("Previous step")

            Button {
                viewModel.toggleStepScrubPlayback()
            } label: {
                Image(systemName: viewModel.isStepScrubPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.accent)
            }
            .buttonStyle(.plain)
            .help(viewModel.isStepScrubPlaying ? "Pause step scrub" : "Play step scrub")

            Button {
                viewModel.stepForward()
            } label: {
                Image(systemName: "forward.frame.fill")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .help("Next step")

            let idx = min(max(0, viewModel.activeStepIndex), viewModel.diagramSteps.count - 1)
            let step = viewModel.diagramSteps[idx]
            Text("Step \(idx + 1)/\(viewModel.diagramSteps.count)")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.accent)
            Text(step.label)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)

            Spacer()

            Button("Comment Step") {
                viewModel.startReviewComment(kind: .diagramStep, anchor: "Step \(idx + 1): \(step.label)")
            }
            .controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(theme.cardBackground)
    }

    private func fileDiffCard(_ file: CodeDiffFile) -> some View {
        let isCollapsed = collapsedFiles.contains(file.id)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    if isCollapsed { collapsedFiles.remove(file.id) } else { collapsedFiles.insert(file.id) }
                    viewModel.syncStepFromDiffFile(file.relativePath)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                        Text(file.relativePath)
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.primaryText)
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                Text("+\(file.additions)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.accentNominal)
                Text("-\(file.deletions)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.red)

                Button("Open") {
                    viewModel.openCodePeekTarget(repoAlias: file.repoAlias, relativePath: file.relativePath, line: file.hunks.first?.newStart)
                }
                .controlSize(.mini)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(theme.toolbarBackground)

            if !isCollapsed {
                ForEach(file.hunks) { hunk in
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 6) {
                            Text(hunk.header)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(theme.secondaryText)
                            if let sym = hunk.enclosingSymbol {
                                Text(sym)
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .foregroundStyle(theme.accent)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(theme.controlBackground)

                        ForEach(hunk.lines) { line in
                            HStack(spacing: 6) {
                                Text(line.newLineNumber.map { String($0) } ?? (line.oldLineNumber.map { String($0) } ?? ""))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(theme.tertiaryText)
                                    .frame(width: 34, alignment: .trailing)
                                Text(line.kind == .addition ? "+" : (line.kind == .deletion ? "-" : " "))
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(lineColor(line.kind))
                                Text(line.content)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if line.kind != .context {
                                    Button {
                                        let ln = line.newLineNumber ?? line.oldLineNumber ?? 1
                                        viewModel.startReviewComment(kind: .diffLine, anchor: "\(file.relativePath):\(ln)")
                                    } label: {
                                        Image(systemName: "plus.bubble")
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(theme.tertiaryText)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Comment on line")
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(lineBackground(line.kind))
                        }
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }

    private func lineColor(_ kind: CodeDiffLineKind) -> Color {
        switch kind {
        case .addition: return theme.accentNominal
        case .deletion: return .red
        case .context: return theme.secondaryText
        }
    }

    private func lineBackground(_ kind: CodeDiffLineKind) -> Color {
        switch kind {
        case .addition: return theme.accentNominal.opacity(0.10)
        case .deletion: return Color.red.opacity(0.10)
        case .context: return Color.clear
        }
    }
}
