import TopographCore
import SwiftUI

struct CompareDiffInspectorView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var report: DiagramDiffReport? {
        viewModel.compareReport
    }

    private var filteredItems: [DiagramDiffItem] {
        viewModel.filteredCompareDiffItems
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Rectangle().fill(theme.hairline).frame(height: 1)

            if let err = viewModel.compareErrorMessage {
                errorBanner(err)
                Rectangle().fill(theme.hairline).frame(height: 1)
            }

            if let report {
                filterBar(report: report)
                Rectangle().fill(theme.hairline).frame(height: 1)

                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        strategySummaryCard(report: report)

                        if filteredItems.isEmpty {
                            emptyDiffCard(totalChanges: report.counts.totalChanges)
                        } else {
                            LazyVStack(alignment: .leading, spacing: 8) {
                                ForEach(filteredItems) { item in
                                    DiffItemCard(
                                        item: item,
                                        theme: theme,
                                        isSelected: viewModel.selectedDiffItemID == item.id,
                                        onSelect: {
                                            viewModel.selectDiffItem(item.id)
                                        },
                                        onJumpToCode: (item.targetLine ?? item.baseLine) != nil ? {
                                            viewModel.jumpToDiffItemCode(item)
                                        } : nil,
                                        onComment: {
                                            viewModel.startReviewComment(kind: .diffLine, anchor: item.label)
                                        },
                                        onAskChat: {
                                            viewModel.askBranchChatAboutElement(anchor: "\(item.kind.rawValue): \(item.label)")
                                        }
                                    )
                                }
                            }
                        }
                    }
                    .padding(12)
                }
            } else if viewModel.isCompareComputing {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Computing graph diff…")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                Text("Select a diagram to compare")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(theme.inspectorBackground)
    }

    private var headerBar: some View {
        HStack(spacing: 6) {
            Label(theme.isBlueprint ? "DIFF // CHANGES" : "Graph Changes", systemImage: "square.on.square.dashed")
                .font(theme.isBlueprint ? .system(size: 12, weight: .bold, design: .monospaced) : .headline)
                .foregroundStyle(theme.primaryText)

            if let total = report?.counts.totalChanges {
                Text("\(total)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(0.18))
                    .foregroundStyle(theme.accent)
                    .clipShape(Capsule())
            }

            Spacer()

            HStack(spacing: 2) {
                Button {
                    viewModel.stepDiffItem(delta: -1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(filteredItems.isEmpty)
                .help("Previous change")

                Button {
                    viewModel.stepDiffItem(delta: 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(filteredItems.isEmpty)
                .help("Next change")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(theme.toolbarBackground)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(theme.accentAmber)
            Text(message)
                .font(.caption)
                .foregroundStyle(theme.primaryText)
                .lineLimit(3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(theme.accentAmber.opacity(0.14))
    }

    private func filterBar(report: DiagramDiffReport) -> some View {
        HStack(spacing: 5) {
            DiffFilterChip(
                symbol: "+",
                count: report.counts.added,
                color: .green,
                isOn: $viewModel.compareShowAdded,
                theme: theme
            )
            DiffFilterChip(
                symbol: "−",
                count: report.counts.removed,
                color: .red,
                isOn: $viewModel.compareShowRemoved,
                theme: theme
            )
            DiffFilterChip(
                symbol: "~",
                count: report.counts.modified,
                color: .orange,
                isOn: $viewModel.compareShowModified,
                theme: theme
            )
            if report.format == .bpmn || report.counts.moved > 0 {
                DiffFilterChip(
                    symbol: "↔",
                    count: report.counts.moved,
                    color: .cyan,
                    isOn: $viewModel.compareShowMoved,
                    theme: theme
                )
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(theme.cardHeaderBackground)
    }

    private func strategySummaryCard(report: DiagramDiffReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("STRATEGY")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
                Spacer()
                Text(report.strategy.displayName)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.accent)
            }

            if abs(report.alignOffsetX) >= 1 || abs(report.alignOffsetY) >= 1 {
                HStack {
                    Text("Auto-Align Offset")
                        .font(.caption2)
                        .foregroundStyle(theme.secondaryText)
                    Spacer()
                    Text(String(format: "%+.0f, %+.0f px", report.alignOffsetX, report.alignOffsetY))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(theme.primaryText)
                }
            }

            HStack {
                Text("Unchanged Context")
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
                Spacer()
                Text("\(report.counts.unchanged) elements")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
            }

            if viewModel.compareLayoutDriftPx > 48 && report.strategy == .plantUmlSvgOverlay {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.swap")
                        .font(.caption2)
                        .foregroundStyle(theme.accentAmber)
                    Text("High layout drift (~\(Int(viewModel.compareLayoutDriftPx))px)")
                        .font(.caption2)
                        .foregroundStyle(theme.accentAmber)
                    Spacer()
                    Button("Split") {
                        viewModel.compareLens = .split
                    }
                    .controlSize(.mini)
                }
            }

            ForEach(report.warnings, id: \.self) { warning in
                Text(warning)
                    .font(.caption2)
                    .foregroundStyle(theme.secondaryText)
            }

            if viewModel.compareDocumentMode == .sqlDDL,
               viewModel.compareGeneratedMigrationSQL != nil {
                Button {
                    viewModel.openCompareMigrationSQL()
                } label: {
                    Label("Open Migration SQL", systemImage: "arrow.up.right.square")
                        .font(.system(size: 10.5, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .padding(.top, 2)
            }
        }
        .padding(10)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }

    private func emptyDiffCard(totalChanges: Int) -> some View {
        VStack(spacing: 6) {
            Image(systemName: totalChanges == 0 ? "checkmark.seal.fill" : "line.3.horizontal.decrease.circle")
                .font(.title3)
                .foregroundStyle(totalChanges == 0 ? theme.accentNominal : theme.secondaryText)
            Text(totalChanges == 0 ? "Graphs are semantically identical" : "No changes match active filters")
                .font(.caption.weight(.medium))
                .foregroundStyle(theme.primaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }
}

private struct DiffFilterChip: View {
    let symbol: String
    let count: Int
    let color: Color
    @Binding var isOn: Bool
    let theme: StudioThemeColors

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            HStack(spacing: 3) {
                Text(symbol)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                Text("\(count)")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(isOn ? color.opacity(0.18) : theme.controlBackground)
            .foregroundStyle(isOn ? color : theme.tertiaryText)
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius)
                    .stroke(isOn ? color.opacity(0.45) : theme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

private struct DiffItemCard: View {
    let item: DiagramDiffItem
    let theme: StudioThemeColors
    let isSelected: Bool
    let onSelect: () -> Void
    let onJumpToCode: (() -> Void)?
    var onComment: (() -> Void)? = nil
    var onAskChat: (() -> Void)? = nil

    private var badgeColor: Color {
        switch item.kind {
        case .added: return .green
        case .removed: return .red
        case .modified: return .orange
        case .moved: return .cyan
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(item.kind.badgeSymbol)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .frame(width: 18, height: 18)
                    .background(badgeColor.opacity(0.2))
                    .foregroundStyle(badgeColor)
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                VStack(alignment: .leading, spacing: 1) {
                    Text(item.label)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(2)
                    Text("\(item.elementType) • \(item.summary)")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if let onJumpToCode {
                    Button {
                        onJumpToCode()
                    } label: {
                        Text("L\(item.targetLine ?? item.baseLine ?? 1)")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(theme.controlBackground)
                            .foregroundStyle(theme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 3))
                    }
                    .buttonStyle(.plain)
                    .help("Jump to source line")
                }

                if let onComment {
                    Button {
                        onComment()
                    } label: {
                        Image(systemName: "plus.bubble")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("Add review comment on this diff item")
                }

                if let onAskChat {
                    Button {
                        onAskChat()
                    } label: {
                        Image(systemName: "sparkles")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                    .help("Ask Branch Chat about this diff item")
                }
            }

            if !item.propertyDiffs.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(item.propertyDiffs.enumerated()), id: \.offset) { _, pd in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(pd.field)
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(theme.secondaryText)
                            HStack(spacing: 4) {
                                if let before = pd.beforeValue {
                                    Text(before)
                                        .strikethrough()
                                        .foregroundStyle(.red)
                                        .lineLimit(2)
                                }
                                if pd.beforeValue != nil && pd.afterValue != nil {
                                    Text("→")
                                        .foregroundStyle(theme.tertiaryText)
                                }
                                if let after = pd.afterValue {
                                    Text(after)
                                        .foregroundStyle(.green)
                                        .lineLimit(2)
                                }
                            }
                            .font(.system(size: 10, design: .monospaced))
                        }
                        .padding(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(theme.windowBackground.opacity(0.65))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
            }
        }
        .padding(8)
        .background(isSelected ? theme.accent.opacity(0.12) : theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(isSelected ? theme.accent : theme.hairline, lineWidth: isSelected ? 1.5 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect()
        }
    }
}
