import SwiftUI
import TopographCore

struct StructuredCompareView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

    @State private var searchQuery: String = ""
    @State private var breakingOnly: Bool = false

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var report: DiagramDiffReport? {
        viewModel.compareReport
    }

    private var formatBadgeTitle: String {
        switch viewModel.compareDocumentMode {
        case .sqlDDL: return "SQL / DBML Schema"
        case .mermaid: return "Mermaid Diagram"
        case .likeC4: return "LikeC4 Architecture"
        case .swagger: return "OpenAPI Contract"
        case .jsonData: return "Structured Data"
        default: return viewModel.compareDocumentMode.displayName
        }
    }

    private var breakingCount: Int {
        report?.items.filter { $0.elementType.hasPrefix("BREAKING") }.count ?? 0
    }

    private var displayedItems: [DiagramDiffItem] {
        let base = viewModel.filteredCompareDiffItems
        let needle = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return base.filter { item in
            if viewModel.compareDocumentMode == .swagger && breakingOnly && !item.elementType.hasPrefix("BREAKING") {
                return false
            }
            if !needle.isEmpty {
                return item.label.lowercased().contains(needle)
                    || item.elementType.lowercased().contains(needle)
                    || item.summary.lowercased().contains(needle)
            }
            return true
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            summaryBanner
            Rectangle().fill(theme.hairline).frame(height: 1)

            filterToolbar
            Rectangle().fill(theme.hairline).frame(height: 1)

            if let err = viewModel.compareErrorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(theme.accentAmber)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(theme.primaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(theme.accentAmber.opacity(0.14))
                Rectangle().fill(theme.hairline).frame(height: 1)
            }

            if viewModel.isCompareComputing && report == nil {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Computing structured diff…")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let report {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if !report.warnings.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(report.warnings, id: \.self) { warning in
                                    HStack(spacing: 6) {
                                        Image(systemName: warning.contains("BREAKING") ? "exclamationmark.octagon.fill" : "info.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(warning.contains("BREAKING") ? .red : theme.accentAmber)
                                        Text(warning)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(theme.primaryText)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                            .background((report.warnings.contains(where: { $0.contains("BREAKING") }) ? Color.red : theme.accentAmber).opacity(0.10))
                            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                            .overlay(
                                RoundedRectangle(cornerRadius: theme.cornerRadius)
                                    .stroke((report.warnings.contains(where: { $0.contains("BREAKING") }) ? Color.red : theme.accentAmber).opacity(0.32), lineWidth: 1)
                            )
                        }

                        if displayedItems.isEmpty {
                            emptyState(totalChanges: report.counts.totalChanges)
                        } else {
                            LazyVStack(alignment: .leading, spacing: 8) {
                                ForEach(displayedItems) { item in
                                    StructuredDiffCard(
                                        item: item,
                                        theme: theme,
                                        isSelected: viewModel.selectedDiffItemID == item.id,
                                        onSelect: {
                                            viewModel.selectDiffItem(item.id)
                                        },
                                        onJumpToCode: (item.targetLine ?? item.baseLine) != nil ? {
                                            viewModel.jumpToDiffItemCode(item)
                                        } : nil
                                    )
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            } else {
                emptyState(totalChanges: 0)
            }
        }
        .background(theme.windowBackground)
        .onChange(of: viewModel.compareDocumentMode) { _, mode in
            if mode != .swagger {
                breakingOnly = false
            }
        }
    }

    private var summaryBanner: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: iconForMode)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.accent)
                Text(formatBadgeTitle)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(theme.accent.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))

            if let counts = report?.counts {
                HStack(spacing: 6) {
                    countBadge("+\(counts.added)", color: .green)
                    countBadge("−\(counts.removed)", color: .red)
                    countBadge("~\(counts.modified)", color: .orange)
                }
            }

            if viewModel.compareDocumentMode == .swagger && breakingCount > 0 {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9.5))
                    Text("\(breakingCount) Breaking")
                        .font(.system(size: 10.5, weight: .bold))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.red.opacity(0.16))
                .foregroundStyle(.red)
                .clipShape(Capsule())
            }

            Spacer(minLength: 8)

            Menu {
                Button("Export as Markdown…") {
                    viewModel.exportCompareReportPanel(asHTML: false)
                }
                Button("Export as HTML…") {
                    viewModel.exportCompareReportPanel(asHTML: true)
                }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
                    .font(.caption.weight(.medium))
            }
            .menuStyle(.borderedButton)
            .controlSize(.small)
            .fixedSize()
            .help("Export Compare Report as Markdown or HTML")

            if viewModel.compareDocumentMode == .sqlDDL,
               let migrationSQL = viewModel.compareGeneratedMigrationSQL,
               !migrationSQL.isEmpty {
                Button {
                    viewModel.copyTextWithStatus(migrationSQL, label: "ALTER migration SQL")
                } label: {
                    Label("Copy SQL", systemImage: "doc.on.doc")
                        .font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .pointingHandCursor()
                .help("Copy generated PostgreSQL migration script to clipboard")

                Button {
                    viewModel.openCompareMigrationSQL()
                } label: {
                    Label("Open ALTER Migration SQL", systemImage: "arrow.up.right.square")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .pointingHandCursor()
                .help("Open the generated ALTER TABLE / CREATE TABLE migration script in a new SQL buffer")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(theme.cardHeaderBackground)
    }

    private var filterToolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryText)
                TextField("Filter changes by name, type, or summary…", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background(theme.isDark ? theme.cardBackground : Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius)
                    .stroke(theme.hairline, lineWidth: 1)
            )

            if viewModel.compareDocumentMode == .swagger {
                Toggle(isOn: $breakingOnly) {
                    Text("Breaking Only")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(breakingOnly ? .red : theme.secondaryText)
                }
                .toggleStyle(.checkbox)
                .fixedSize()
            }

            Text("\(displayedItems.count) shown")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(theme.tertiaryText)
                .fixedSize()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(theme.toolbarBackground.opacity(0.65))
    }

    private var iconForMode: String {
        switch viewModel.compareDocumentMode {
        case .sqlDDL: return "tablecells.badge.ellipsis"
        case .mermaid: return "waveform.path.ecg"
        case .likeC4: return "cube.transparent"
        case .swagger: return "arrow.left.arrow.right.square"
        case .jsonData: return "curlybraces"
        default: return "square.on.square.dashed"
        }
    }

    private func countBadge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(color.opacity(0.14))
            .foregroundStyle(color)
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func emptyState(totalChanges: Int) -> some View {
        VStack(spacing: 8) {
            Image(systemName: totalChanges == 0 ? "checkmark.seal.fill" : "line.3.horizontal.decrease.circle")
                .font(.system(size: 28))
                .foregroundStyle(totalChanges == 0 ? theme.accentNominal : theme.secondaryText)
            Text(totalChanges == 0 ? "No differences detected" : "No changes match the current filter")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.primaryText)
            Text(totalChanges == 0 ? "Base and Target are structurally identical." : "Clear the search box or enable more change filters.")
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(32)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 2))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius + 2)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }
}

private struct StructuredDiffCard: View {
    let item: DiagramDiffItem
    let theme: StudioThemeColors
    let isSelected: Bool
    let onSelect: () -> Void
    let onJumpToCode: (() -> Void)?

    private var isBreaking: Bool {
        item.elementType.hasPrefix("BREAKING")
    }

    private var badgeColor: Color {
        switch item.kind {
        case .added: return .green
        case .removed: return .red
        case .modified: return .orange
        case .moved: return .cyan
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 8) {
                Text(item.kind.badgeSymbol)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .frame(width: 22, height: 22)
                    .background(badgeColor.opacity(0.18))
                    .foregroundStyle(badgeColor)
                    .clipShape(RoundedRectangle(cornerRadius: 5))

                Text(item.elementType)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background((isBreaking ? Color.red : theme.controlBackground).opacity(isBreaking ? 0.16 : 1.0))
                    .foregroundStyle(isBreaking ? .red : theme.secondaryText)
                    .clipShape(RoundedRectangle(cornerRadius: 4))

                Text(item.label)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(2)

                Spacer(minLength: 6)

                if let onJumpToCode {
                    Button {
                        onJumpToCode()
                    } label: {
                        Text("L\(item.targetLine ?? item.baseLine ?? 1)")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2.5)
                            .background(theme.controlBackground)
                            .foregroundStyle(theme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .overlay(
                                RoundedRectangle(cornerRadius: 4)
                                    .stroke(theme.hairline, lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .help("Jump to source line")
                }
            }

            if !item.summary.isEmpty {
                Text(item.summary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.secondaryText)
            }

            if !item.propertyDiffs.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(item.propertyDiffs.enumerated()), id: \.offset) { _, pd in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(pd.field)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(theme.secondaryText)
                                .frame(minWidth: 64, alignment: .leading)

                            if let before = pd.beforeValue {
                                Text(before)
                                    .strikethrough()
                                    .foregroundStyle(.red)
                                    .font(.system(size: 11, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                            if pd.beforeValue != nil && pd.afterValue != nil {
                                Text("→")
                                    .foregroundStyle(theme.tertiaryText)
                                    .font(.system(size: 11, design: .monospaced))
                            }
                            if let after = pd.afterValue {
                                Text(after)
                                    .foregroundStyle(.green)
                                    .font(.system(size: 11, design: .monospaced))
                                    .textSelection(.enabled)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(theme.windowBackground.opacity(0.65))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                }
            }
        }
        .padding(11)
        .background(isSelected ? theme.accent.opacity(0.11) : theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 1))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius + 1)
                .stroke(isSelected ? theme.accent : (isBreaking ? Color.red.opacity(0.35) : theme.hairline), lineWidth: isSelected ? 1.5 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect()
        }
    }
}
