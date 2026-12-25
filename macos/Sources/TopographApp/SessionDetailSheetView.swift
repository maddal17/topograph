import SwiftUI
import TopographCore

struct SessionDetailSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            if let session = viewModel.selectedSessionRecord {
                HStack(spacing: 10) {
                    Text(session.agent.displayName.uppercased())
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background((session.agent == .antigravity ? theme.accent : theme.accentAmber).opacity(0.16))
                        .foregroundStyle(session.agent == .antigravity ? theme.accent : theme.accentAmber)
                        .clipShape(Capsule())

                    VStack(alignment: .leading, spacing: 1) {
                        Text(session.title)
                            .font(.headline)
                            .lineLimit(1)
                        Text("ID: \(session.sessionID)\(session.modelName.map { " · \($0)" } ?? "")")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(theme.secondaryText)
                    }

                    Spacer()

                    Button("Copy Redacted JSON") {
                        viewModel.copyRedactedSessionSummary(session)
                    }
                    .controlSize(.small)

                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .controlSize(.small)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(theme.toolbarBackground)

                Rectangle().fill(theme.hairline).frame(height: 1)

                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !session.commits.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("LINKED COMMITS")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(theme.tertiaryText)
                                ForEach(session.commits) { c in
                                    HStack(spacing: 8) {
                                        Text(c.shortSHA)
                                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(theme.accent)
                                        Text(c.commitSubject ?? "Commit")
                                            .font(.system(size: 12))
                                            .lineLimit(1)
                                        Spacer()
                                        Text((c.repoPath as NSString).lastPathComponent)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(theme.secondaryText)
                                    }
                                    .padding(6)
                                    .background(theme.cardBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                                }
                            }
                        }

                        if !session.files.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("TOUCHED FILES")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(theme.tertiaryText)
                                FlowWrap(items: session.files) { f in
                                    Button {
                                        let url = URL(fileURLWithPath: f.canonicalPath)
                                        if FileManager.default.fileExists(atPath: url.path) && viewModel.confirmDiscardIfDirty() {
                                            dismiss()
                                            viewModel.openFile(at: url)
                                        }
                                    } label: {
                                        Text(f.relativePath)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(theme.controlBackground)
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("REDACTED TRANSCRIPT")
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(theme.tertiaryText)
                                Spacer()
                                if let page = viewModel.selectedSessionTranscript {
                                    Text("\(page.turns.count) / \(page.totalTurns) turns · \(page.redactionCount) secret(s) masked")
                                        .font(.system(size: 10))
                                        .foregroundStyle(theme.secondaryText)
                                }
                            }

                            if let page = viewModel.selectedSessionTranscript, !page.turns.isEmpty {
                                ForEach(page.turns) { turn in
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 6) {
                                            Text(turn.role.uppercased())
                                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                                .foregroundStyle(roleColor(turn.role))
                                            if let tn = turn.toolName {
                                                Text(tn)
                                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                                    .foregroundStyle(theme.secondaryText)
                                            }
                                            Spacer()
                                            Text("#\(turn.rawLineNumber)")
                                                .font(.system(size: 9, design: .monospaced))
                                                .foregroundStyle(theme.tertiaryText)
                                        }
                                        if let summ = turn.toolSummary, !summ.isEmpty {
                                            Text(summ)
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(theme.secondaryText)
                                                .lineLimit(2)
                                        }
                                        if !turn.text.isEmpty {
                                            Text(turn.text)
                                                .font(.system(size: 12))
                                                .textSelection(.enabled)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(theme.cardBackground)
                                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: theme.cornerRadius)
                                            .stroke(theme.hairline, lineWidth: 1)
                                    )
                                }
                            } else {
                                Text("No transcript lines available locally for this session.")
                                    .font(.caption)
                                    .foregroundStyle(theme.secondaryText)
                            }
                        }
                    }
                    .padding(16)
                }
            } else {
                Text("No session selected.")
                    .padding(24)
            }
        }
        .frame(width: 720, height: 600)
        .background(theme.windowBackground)
        .preferredColorScheme(viewModel.appearanceTheme.preferredColorScheme)
    }

    private func roleColor(_ role: String) -> Color {
        switch role {
        case "user": return theme.accent
        case "assistant": return theme.accentNominal
        case "tool": return theme.accentAmber
        default: return theme.secondaryText
        }
    }
}

private struct FlowWrap<Item: Identifiable, Content: View>: View {
    let items: [Item]
    let content: (Item) -> Content

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(items) { item in
                    content(item)
                }
            }
        }
    }
}
