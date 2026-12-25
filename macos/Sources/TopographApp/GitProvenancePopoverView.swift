import AppKit
import SwiftUI
import TopographCore

struct GitProvenancePopoverView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                    .foregroundStyle(theme.accent)
                Text("File Git Provenance")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
            }

            Divider()

            if viewModel.isLoadingFileProvenance {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Loading commit provenance…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 8)
            } else if let prov = viewModel.activeFileProvenance {
                if let latest = prov.latestCommit {
                    commitCard(title: "Latest Commit", commit: latest, highlight: false)
                } else {
                    Text("This file has not been committed yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !prov.recentCommits.isEmpty {
                    Divider()
                    Text("RECENT COMMITS")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(.secondary)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(prov.recentCommits.prefix(8), id: \.hash) { c in
                                HStack(spacing: 6) {
                                    Button {
                                        copySHA(c.hash)
                                    } label: {
                                        Text(c.shortHash)
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                            .padding(.horizontal, 4)
                                            .padding(.vertical, 1)
                                            .background(theme.accent.opacity(0.14))
                                            .foregroundStyle(theme.accent)
                                            .clipShape(RoundedRectangle(cornerRadius: 3))
                                    }
                                    .buttonStyle(.plain)
                                    .help("Click to copy full SHA: \(c.hash)")

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(c.subject)
                                            .font(.system(size: 11))
                                            .lineLimit(1)
                                        Text("\(c.authorName) · \(c.relativeDate)")
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer(minLength: 4)

                                    if viewModel.documentMode.supportsCompareMode {
                                        Button("Diff") {
                                            let entry = GitCommitEntry(
                                                hash: c.hash,
                                                shortHash: c.shortHash,
                                                authorName: c.authorName,
                                                timestamp: c.timestamp,
                                                relativeDate: c.relativeDate,
                                                subject: c.subject,
                                                refs: []
                                            )
                                            viewModel.isProvenancePopoverPresented = false
                                            viewModel.compareActiveFileCommitDiff(entry)
                                        }
                                        .font(.system(size: 10))
                                        .controlSize(.mini)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                    .frame(maxHeight: 170)
                }
            } else {
                Text("No Git provenance available for this file.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !viewModel.activeFileLinkedSessions.isEmpty {
                Divider()
                Text("AGENT SESSIONS (WHY)")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(viewModel.activeFileLinkedSessions.prefix(4)) { s in
                        Button {
                            viewModel.isProvenancePopoverPresented = false
                            viewModel.openSessionDetail(sessionID: s.sessionID)
                        } label: {
                            HStack(spacing: 6) {
                                Text(s.agent == .antigravity ? "AGY" : "CLAUDE")
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background((s.agent == .antigravity ? theme.accent : theme.accentAmber).opacity(0.16))
                                    .foregroundStyle(s.agent == .antigravity ? theme.accent : theme.accentAmber)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                                Text(s.title)
                                    .font(.system(size: 11))
                                    .foregroundStyle(theme.primaryText)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 3)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 400)
    }

    private func commitCard(title: String, commit: GitDetailedCommit, highlight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title.uppercased())
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(highlight ? theme.accentNominal : .secondary)
                Spacer()
                Button {
                    copySHA(commit.hash)
                } label: {
                    HStack(spacing: 3) {
                        Text(commit.shortHash)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 9))
                    }
                    .foregroundStyle(highlight ? theme.accentNominal : theme.accent)
                }
                .buttonStyle(.plain)
                .help("Copy full SHA: \(commit.hash)")
            }

            Text(commit.subject)
                .font(.system(size: 11.5, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)

            Text("\(commit.authorName) · \(commit.relativeDate) (\(commit.isoDate))")
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
        }
        .padding(8)
        .background((highlight ? theme.accentNominal : theme.controlBackground).opacity(highlight ? 0.10 : 1.0))
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
    }

    private func copySHA(_ hash: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hash, forType: .string)
        viewModel.showTransientStatus("Copied commit SHA \(String(hash.prefix(7)))")
    }
}
