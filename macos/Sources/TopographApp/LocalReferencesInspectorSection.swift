import SwiftUI
import TopographCore

struct LocalReferencesInspectorSection: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var isExpanded: Bool = true

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        let upstream = viewModel.activeFileUpstreamReferences
        let downstream = viewModel.activeFileDownstreamReferences
        let total = upstream.count + downstream.count

        if viewModel.workspaceFolderURL != nil && viewModel.currentFileURL != nil {
            VStack(spacing: 0) {
                Rectangle().fill(theme.hairline).frame(height: 1)

                Button {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(theme.tertiaryText)
                            .frame(width: 10)
                        Text("LOCAL REFERENCES")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .tracking(0.5)
                            .foregroundStyle(theme.tertiaryText)
                        if total > 0 {
                            Text("\(total)")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(theme.accent.opacity(0.14))
                                .foregroundStyle(theme.accent)
                                .clipShape(Capsule())
                        }
                        Spacer()
                        Button {
                            viewModel.refreshLocalReferencesGraph()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 9.5))
                                .foregroundStyle(theme.tertiaryText)
                        }
                        .buttonStyle(.plain)
                        .help("Refresh local file references")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(theme.cardHeaderBackground)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    if total == 0 {
                        Text("No cross-file links detected for this file.")
                            .font(.system(size: 10.5))
                            .foregroundStyle(theme.tertiaryText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 8) {
                                if !upstream.isEmpty {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("REFERENCED BY (\(upstream.count))")
                                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(theme.tertiaryText)
                                        ForEach(Array(upstream.enumerated()), id: \.offset) { _, edge in
                                            referenceRow(targetPath: edge.from, kind: edge.kind, detail: edge.detail, isUpstream: true)
                                        }
                                    }
                                }
                                if !downstream.isEmpty {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("REFERENCES (\(downstream.count))")
                                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(theme.tertiaryText)
                                        ForEach(Array(downstream.enumerated()), id: \.offset) { _, edge in
                                            referenceRow(targetPath: edge.to, kind: edge.kind, detail: edge.detail, isUpstream: false)
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                        }
                        .frame(maxHeight: 165)
                    }
                }
            }
            .background(theme.inspectorBackground)
        }
    }

    private func referenceRow(targetPath: String, kind: WorkspaceImpactEdgeKind, detail: String?, isUpstream: Bool) -> some View {
        let name = (targetPath as NSString).lastPathComponent
        return HStack(spacing: 6) {
            Button {
                openReference(targetPath: targetPath, kind: kind, inSplit: false)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isUpstream ? "arrow.down.left" : (kind == .codeLensTarget ? "curlybraces" : "arrow.up.right"))
                        .font(.system(size: 9))
                        .foregroundStyle(kind == .codeLensTarget ? theme.accentAmber : theme.accent)
                    VStack(alignment: .leading, spacing: 0.5) {
                        Text(name)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(detail.map { "\(kind.displayName) · \($0)" } ?? kind.displayName)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(theme.tertiaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(targetPath)

            if kind != .codeLensTarget {
                Button {
                    openReference(targetPath: targetPath, kind: kind, inSplit: true)
                } label: {
                    Image(systemName: "rectangle.split.2x1")
                        .font(.system(size: 9.5))
                        .foregroundStyle(theme.tertiaryText)
                }
                .buttonStyle(.plain)
                .help("Open in Split View")
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }

    private func openReference(targetPath: String, kind: WorkspaceImpactEdgeKind, inSplit: Bool) {
        if kind == .codeLensTarget {
            let parts = targetPath.split(separator: ":", maxSplits: 1).map(String.init)
            if parts.count == 2 {
                viewModel.openCodePeekTarget(repoAlias: parts[0], relativePath: parts[1], line: nil)
            } else {
                viewModel.openCodePeekTarget(repoAlias: nil, relativePath: targetPath, line: nil)
            }
            return
        }
        viewModel.openWorkspaceFileFromChat(targetPath, inSplit: inSplit)
    }
}
