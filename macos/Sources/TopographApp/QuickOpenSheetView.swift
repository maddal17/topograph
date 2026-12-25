import AppKit
import TopographCore
import SwiftUI

struct QuickOpenSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var query: String = ""
    @State private var selectedIndex: Int = 0
    @FocusState private var isSearchFieldFocused: Bool

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var candidates: [QuickOpenCandidate] {
        guard let scan = viewModel.workspaceScanResult else { return [] }
        return WorkspaceScanner.quickOpenMatches(root: scan.rootNode, query: query, limit: 40)
    }

    var body: some View {
        VStack(spacing: 0) {
            searchHeader
            Rectangle().fill(theme.hairline).frame(height: 1)

            if viewModel.workspaceFolderURL == nil {
                noWorkspaceView
            } else if candidates.isEmpty {
                emptyMatchesView
            } else {
                resultsList
            }

            Rectangle().fill(theme.hairline).frame(height: 1)
            footerBar
        }
        .frame(width: 620, height: 420)
        .background(theme.windowBackground)
        .preferredColorScheme(viewModel.appearanceTheme.preferredColorScheme)
        .tint(theme.accent)
        .onAppear {
            selectedIndex = 0
            DispatchQueue.main.async {
                isSearchFieldFocused = true
            }
        }
        .onChange(of: query) { _, _ in
            selectedIndex = 0
        }
        .onKeyPress(.downArrow) {
            moveSelection(delta: 1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            moveSelection(delta: -1)
            return .handled
        }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
        .onKeyPress(.return) {
            openSelectedCandidate()
            return .handled
        }
    }

    private var searchHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.accent)

            TextField("Jump to file by name or path…", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, design: theme.isBlueprint ? .monospaced : .default))
                .foregroundStyle(theme.primaryText)
                .focused($isSearchFieldFocused)
                .onSubmit {
                    openSelectedCandidate()
                }

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(theme.secondaryText)
                }
                .buttonStyle(.plain)
                .help("Clear query")
            }

            Text("⌘P")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(theme.controlBackground)
                .foregroundStyle(theme.secondaryText)
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.cornerRadius)
                        .stroke(theme.hairline, lineWidth: 1)
                )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(theme.toolbarBackground)
    }

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(candidates.enumerated()), id: \.element.id) { idx, candidate in
                        QuickOpenRow(
                            candidate: candidate,
                            theme: theme,
                            isSelected: idx == selectedIndex,
                            isDirty: viewModel.hasUnsavedChanges(forCanonicalPath: candidate.id)
                        )
                        .id(candidate.id)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            selectedIndex = idx
                            openCandidate(candidate)
                        }
                    }
                }
                .padding(8)
            }
            .onChange(of: selectedIndex) { _, newIdx in
                let list = candidates
                if newIdx >= 0 && newIdx < list.count {
                    proxy.scrollTo(list[newIdx].id, anchor: .center)
                }
            }
        }
    }

    private var noWorkspaceView: some View {
        VStack(spacing: 12) {
            Image(systemName: "folder.badge.questionmark")
                .font(.largeTitle)
                .foregroundStyle(theme.secondaryText)
            Text("No Workspace Folder Open")
                .font(.headline)
                .foregroundStyle(theme.primaryText)
            Text("Open a project folder to use Quick Open across diagrams and text files.")
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
            Button("Open Folder…") {
                dismiss()
                viewModel.openFolderPanel()
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyMatchesView: some View {
        VStack(spacing: 8) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.title2)
                .foregroundStyle(theme.tertiaryText)
            Text("No files matching “\(query)”")
                .font(.subheadline)
                .foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footerBar: some View {
        HStack(spacing: 12) {
            Text("\(candidates.count) match\(candidates.count == 1 ? "" : "es")")
                .font(.system(size: 10.5, design: .monospaced).monospacedDigit())
                .foregroundStyle(theme.secondaryText)
            Spacer()
            Text("↑↓ Navigate  •  ↩ Open  •  Esc Dismiss")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(theme.tertiaryText)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(theme.statusBarBackground)
    }

    private func moveSelection(delta: Int) {
        let count = candidates.count
        guard count > 0 else { return }
        selectedIndex = max(0, min(count - 1, selectedIndex + delta))
    }

    private func openSelectedCandidate() {
        let list = candidates
        guard !list.isEmpty else { return }
        let idx = max(0, min(list.count - 1, selectedIndex))
        openCandidate(list[idx])
    }

    private func openCandidate(_ candidate: QuickOpenCandidate) {
        viewModel.selectTreeNode(candidate.node)
        viewModel.focusedTreeEntryID = candidate.id
        viewModel.sidebarScrollToEntryRequest = (candidate.id, UUID())
        dismiss()
    }
}

private struct QuickOpenRow: View {
    let candidate: QuickOpenCandidate
    let theme: StudioThemeColors
    let isSelected: Bool
    let isDirty: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: iconName)
                .font(.system(size: 12))
                .foregroundStyle(iconColor)
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(candidate.node.name)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium, design: theme.isBlueprint ? .monospaced : .default))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)

                    if isDirty {
                        Circle()
                            .fill(theme.accentAmber)
                            .frame(width: 6, height: 6)
                    }
                }

                Text(candidate.relativePath)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.head)
            }

            Spacer(minLength: 8)

            Text(typeBadge)
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(badgeColor.opacity(0.14))
                .foregroundStyle(badgeColor)
                .clipShape(RoundedRectangle(cornerRadius: 3))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isSelected ? theme.accent.opacity(0.18) : Color.clear)
        .overlay(alignment: .leading) {
            if isSelected {
                Rectangle()
                    .fill(theme.accent)
                    .frame(width: 2)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
    }

    private var iconName: String {
        switch candidate.node.kind {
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

    private var iconColor: Color {
        switch candidate.node.kind {
        case .plantUML: return theme.accent
        case .bpmn: return theme.isDark ? theme.accentAmber : .teal
        case .mermaid: return Color.pink
        case .likeC4: return Color.indigo
        case .whiteboard: return theme.isDark ? Color.orange : Color.indigo
        case .sqlDDL: return theme.isDark ? Color.cyan : Color.blue
        case .markdown: return theme.isDark ? Color.indigo : Color.purple
        case .swagger: return theme.isDark ? Color.mint : Color.green
        case .jsonData: return theme.isDark ? Color.teal : Color.cyan
        default: return theme.secondaryText
        }
    }

    private var typeBadge: String {
        switch candidate.node.kind {
        case .plantUML: return "PUML"
        case .bpmn: return "BPMN"
        case .whiteboard: return "DRAW"
        case .sqlDDL:
            return candidate.node.url.pathExtension.lowercased() == "dbml" ? "DBML" : "SQL"
        case .markdown: return "MD"
        case .swagger: return "API"
        case .jsonData:
            let ext = candidate.node.url.pathExtension.uppercased()
            return ext.isEmpty ? "JSON" : ext
        default:
            let ext = candidate.node.url.pathExtension.uppercased()
            return ext.isEmpty ? "FILE" : ext
        }
    }

    private var badgeColor: Color {
        switch candidate.node.kind {
        case .plantUML: return theme.accent
        case .bpmn: return theme.isDark ? theme.accentAmber : .teal
        case .mermaid: return Color.pink
        case .likeC4: return Color.indigo
        case .whiteboard: return theme.isDark ? Color.orange : Color.indigo
        case .sqlDDL: return theme.isDark ? Color.cyan : Color.blue
        case .markdown: return theme.isDark ? Color.indigo : Color.purple
        case .swagger: return theme.isDark ? Color.mint : Color.green
        case .jsonData: return theme.isDark ? Color.teal : Color.cyan
        default: return theme.secondaryText
        }
    }
}
