import AppKit
import SwiftUI
import TopographCore

struct WorkspaceSearchSidebarView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isSearchFocused: Bool
    @State private var collapsedFileIDs: Set<String> = []

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            searchControlsSection
            Rectangle().fill(theme.hairline).frame(height: 1)
            resultsSection
        }
        .background(theme.sidebarBackground)
        .onAppear {
            DispatchQueue.main.async {
                isSearchFocused = true
            }
        }
        .onChange(of: viewModel.workspaceSearchFocusNonce) { _, _ in
            DispatchQueue.main.async {
                isSearchFocused = true
            }
        }
        .onChange(of: viewModel.workspaceSearchQuery) { _, _ in
            viewModel.scheduleWorkspaceSearch()
        }
        .onChange(of: viewModel.workspaceSearchCaseSensitive) { _, _ in
            viewModel.scheduleWorkspaceSearch(debounceNs: 0)
        }
        .onChange(of: viewModel.workspaceSearchWholeWord) { _, _ in
            viewModel.scheduleWorkspaceSearch(debounceNs: 0)
        }
        .onChange(of: viewModel.workspaceSearchUseRegex) { _, _ in
            viewModel.scheduleWorkspaceSearch(debounceNs: 0)
        }
        .onChange(of: viewModel.workspaceSearchFileTypeFilter) { _, _ in
            viewModel.scheduleWorkspaceSearch(debounceNs: 0)
        }
    }

    // MARK: - Search Controls

    private var searchControlsSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.tertiaryText)

                TextField("Search in files…", text: $viewModel.workspaceSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, design: theme.isBlueprint ? .monospaced : .default))
                    .foregroundStyle(theme.primaryText)
                    .focused($isSearchFocused)
                    .onSubmit {
                        viewModel.scheduleWorkspaceSearch(debounceNs: 0)
                    }

                if viewModel.isSearchingWorkspace {
                    ProgressView()
                        .controlSize(.mini)
                }

                if !viewModel.workspaceSearchQuery.isEmpty {
                    Button {
                        viewModel.workspaceSearchQuery = ""
                        viewModel.scheduleWorkspaceSearch(debounceNs: 0)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("Clear search")
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(theme.isBlueprint ? theme.cardBackground : Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius)
                    .stroke(isSearchFocused ? theme.accent.opacity(0.65) : theme.hairline, lineWidth: 1)
            )

            HStack(spacing: 5) {
                searchOptionPill(
                    title: "Aa",
                    isOn: $viewModel.workspaceSearchCaseSensitive,
                    tooltip: "Match Case"
                )
                searchOptionPill(
                    title: "W",
                    isOn: $viewModel.workspaceSearchWholeWord,
                    tooltip: "Match Whole Word"
                )
                searchOptionPill(
                    title: ".*",
                    isOn: $viewModel.workspaceSearchUseRegex,
                    tooltip: "Use Regular Expression"
                )

                Spacer(minLength: 4)

                Menu {
                    ForEach(WorkspaceFileTypeFilter.allCases) { filter in
                        Button {
                            viewModel.workspaceSearchFileTypeFilter = filter
                        } label: {
                            if viewModel.workspaceSearchFileTypeFilter == filter {
                                Label(filter.displayName, systemImage: "checkmark")
                            } else {
                                Text(filter.displayName)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.system(size: 9.5, weight: .medium))
                        Text(viewModel.workspaceSearchFileTypeFilter == .all ? "All" : viewModel.workspaceSearchFileTypeFilter.shortLabel)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(viewModel.workspaceSearchFileTypeFilter != .all ? theme.accent.opacity(0.18) : theme.controlBackground)
                    .foregroundStyle(viewModel.workspaceSearchFileTypeFilter != .all ? theme.accent : theme.secondaryText)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: theme.cornerRadius)
                            .stroke(viewModel.workspaceSearchFileTypeFilter != .all ? theme.accent.opacity(0.45) : theme.hairline, lineWidth: 1)
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Filter search by file type")
            }

            if let regexError = viewModel.workspaceSearchResult?.regexError {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(theme.accentAmber)
                    Text(regexError)
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.accentAmber)
                        .lineLimit(2)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(theme.accentAmber.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(theme.cardHeaderBackground)
    }

    private func searchOptionPill(title: String, isOn: Binding<Bool>, tooltip: String) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(isOn.wrappedValue ? theme.accent.opacity(0.2) : theme.controlBackground)
                .foregroundStyle(isOn.wrappedValue ? theme.accent : theme.secondaryText)
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.cornerRadius)
                        .stroke(isOn.wrappedValue ? theme.accent.opacity(0.55) : theme.hairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .help(tooltip)
    }

    // MARK: - Results

    @ViewBuilder
    private var resultsSection: some View {
        let trimmedQuery = viewModel.workspaceSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmedQuery.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "text.magnifyingglass")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(theme.tertiaryText)
                Text("Search across workspace files")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                Text("Matches PlantUML, BPMN, Whiteboard, SQL / DBML, Markdown, Swagger, and JSON / HTTP files including unsaved edits.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.tertiaryText)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let result = viewModel.workspaceSearchResult, result.regexError == nil {
            if result.files.isEmpty && !viewModel.isSearchingWorkspace {
                VStack(spacing: 8) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.title2)
                        .foregroundStyle(theme.tertiaryText)
                    Text("No matches found")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(theme.secondaryText)
                    Text("Searched \(result.searchedFileCount) file\(result.searchedFileCount == 1 ? "" : "s")")
                        .font(.caption2)
                        .foregroundStyle(theme.tertiaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    summaryHeader(result)
                    Rectangle().fill(theme.hairline).frame(height: 1)

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(result.files) { fileResult in
                                fileResultSection(fileResult)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        } else {
            VStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Searching workspace…")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func summaryHeader(_ result: WorkspaceSearchResult) -> some View {
        let allCollapsed = !result.files.isEmpty && result.files.allSatisfy { collapsedFileIDs.contains($0.id) }
        return HStack(spacing: 6) {
            Text("\(result.totalMatchCount)\(result.isTruncated ? "+" : "") result\(result.totalMatchCount == 1 ? "" : "s") in \(result.files.count) file\(result.files.count == 1 ? "" : "s")")
                .font(.system(size: 10.5, weight: .medium, design: .monospaced).monospacedDigit())
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1)

            Spacer(minLength: 4)

            if !result.files.isEmpty {
                Button {
                    if allCollapsed {
                        collapsedFileIDs.removeAll()
                    } else {
                        collapsedFileIDs = Set(result.files.map(\.id))
                    }
                } label: {
                    Image(systemName: allCollapsed ? "chevron.down.square" : "chevron.up.square")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.secondaryText)
                }
                .buttonStyle(.plain)
                .help(allCollapsed ? "Expand All Results" : "Collapse All Results")
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(theme.toolbarBackground)
    }

    @ViewBuilder
    private func fileResultSection(_ fileResult: WorkspaceSearchFileResult) -> some View {
        let isExpanded = !collapsedFileIDs.contains(fileResult.id)
        let dirPath = directoryPortion(of: fileResult.relativePath)

        VStack(alignment: .leading, spacing: 1) {
            Button {
                if isExpanded {
                    collapsedFileIDs.insert(fileResult.id)
                } else {
                    collapsedFileIDs.remove(fileResult.id)
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 10)

                    Image(systemName: fileIconName(for: fileResult.node.kind))
                        .font(.system(size: 11))
                        .foregroundStyle(fileIconColor(for: fileResult.node.kind))
                        .frame(width: 12)

                    Text(fileResult.node.name)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if !dirPath.isEmpty {
                        Text(dirPath)
                            .font(.system(size: 10))
                            .foregroundStyle(theme.tertiaryText)
                            .lineLimit(1)
                            .truncationMode(.head)
                    }

                    Spacer(minLength: 4)

                    Text("\(fileResult.matches.count)\(fileResult.isTruncated ? "+" : "")")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced).monospacedDigit())
                        .foregroundStyle(theme.secondaryText)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(theme.controlBackground)
                        .clipShape(Capsule())
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                ForEach(fileResult.matches) { match in
                    WorkspaceSearchMatchRow(
                        match: match,
                        theme: theme,
                        onSelect: {
                            viewModel.openSearchMatch(fileResult: fileResult, match: match, pin: false)
                        },
                        onPin: {
                            viewModel.openSearchMatch(fileResult: fileResult, match: match, pin: true)
                        }
                    )
                }
            }
        }
    }

    private func directoryPortion(of relativePath: String) -> String {
        guard let slash = relativePath.lastIndex(of: "/") else { return "" }
        return String(relativePath[..<slash])
    }

    private func fileIconName(for kind: WorkspaceFileKind) -> String {
        switch kind {
        case .plantUML: return "point.3.connected.trianglepath.dotted"
        case .bpmn: return "rectangle.connected.to.line.below"
        case .mermaid: return "waveform.path.ecg"
        case .likeC4: return "cube.transparent"
        case .whiteboard: return "square.on.circle"
        case .sqlDDL: return "cylinder.split.1x2"
        case .markdown: return "doc.richtext"
        case .swagger: return "curlybraces.square"
        case .jsonData: return "curlybraces"
        default: return "doc.plaintext"
        }
    }

    private func fileIconColor(for kind: WorkspaceFileKind) -> Color {
        switch kind {
        case .plantUML: return theme.accent
        case .bpmn: return theme.isDark ? theme.accentAmber : .teal
        case .mermaid: return Color.pink
        case .likeC4: return Color.indigo
        case .whiteboard: return theme.isDark ? .orange : .indigo
        case .sqlDDL: return theme.isDark ? .cyan : .blue
        case .markdown: return theme.isDark ? .indigo : .purple
        case .swagger: return theme.isDark ? .mint : .green
        case .jsonData: return theme.isDark ? .teal : .cyan
        default: return theme.secondaryText
        }
    }
}

private struct WorkspaceSearchMatchRow: View {
    let match: WorkspaceSearchMatch
    let theme: StudioThemeColors
    let onSelect: () -> Void
    let onPin: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(match.lineNumber)")
                .font(.system(size: 10, design: .monospaced).monospacedDigit())
                .foregroundStyle(theme.tertiaryText)
                .frame(minWidth: 26, alignment: .trailing)

            Text(highlightedSnippet)
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 3)
        .background(isHovering ? Color.primary.opacity(0.06) : Color.clear)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
        }
        .onTapGesture(count: 2) {
            onPin()
        }
        .onTapGesture(count: 1) {
            onSelect()
        }
        .help("Line \(match.lineNumber), Col \(match.column)")
    }

    private var highlightedSnippet: AttributedString {
        let base = match.lineText
        var attributed = AttributedString(base)
        attributed.foregroundColor = theme.secondaryText

        let ns = base as NSString
        let safeLoc = max(0, min(match.matchStartUTF16, ns.length))
        let safeLen = max(0, min(match.matchLengthUTF16, ns.length - safeLoc))
        if safeLen > 0,
           let swiftRange = Range(NSRange(location: safeLoc, length: safeLen), in: base),
           let lower = AttributedString.Index(swiftRange.lowerBound, within: attributed),
           let upper = AttributedString.Index(swiftRange.upperBound, within: attributed) {
            attributed[lower..<upper].foregroundColor = theme.primaryText
            attributed[lower..<upper].backgroundColor = theme.accent.opacity(theme.isDark ? 0.34 : 0.24)
            attributed[lower..<upper].font = .system(size: 11, weight: .semibold, design: .monospaced)
        }
        return attributed
    }
}
