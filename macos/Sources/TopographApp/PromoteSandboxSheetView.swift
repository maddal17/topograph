import SwiftUI
import TopographCore

struct PromoteSandboxSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "arrow.up.forward.square.fill")
                    .font(.system(size: 22))
                    .foregroundStyle(theme.accentNominal)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Promote Sandbox to Module")
                        .font(.headline)
                    Text("Move drafted artifact(s) into the module root as the canonical truth (ahead of code if not yet merged).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("FILES TO PROMOTE")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.secondary)

                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(viewModel.pendingPromotionItems, id: \.sourceCanonical) { item in
                            HStack(spacing: 8) {
                                Image(systemName: item.replacesExisting ? "arrow.triangle.2.circlepath" : "plus.circle.fill")
                                    .foregroundStyle(item.replacesExisting ? theme.accentAmber : theme.accentNominal)
                                    .font(.system(size: 12))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.sourceRelative)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    Text("→ \(item.destinationRelative)")
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                }

                                Spacer()

                                Text(item.replacesExisting ? "Replaces Baseline" : "New Canonical")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background((item.replacesExisting ? theme.accentAmber : theme.accentNominal).opacity(0.16))
                                    .foregroundStyle(item.replacesExisting ? theme.accentAmber : theme.accentNominal)
                                    .clipShape(Capsule())
                            }
                            .padding(8)
                            .background(theme.controlBackground)
                            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                        }
                    }
                }
                .frame(maxHeight: 160)
            }

            if viewModel.isGitRepository {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Create atomic Git promotion commit (recommended)", isOn: $viewModel.promoteCreateGitCommit)
                        .font(.system(size: 12, weight: .medium))

                    if viewModel.promoteCreateGitCommit {
                        TextField("Summary (e.g. update payment flow)", text: $viewModel.promoteCommitSummary)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                        Text("Recorded with a Promoted-From trailer so Topograph and AI agents can trace the exact commit SHA.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let err = viewModel.promoteErrorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button {
                    viewModel.executePendingPromotion()
                } label: {
                    Label("Promote", systemImage: "arrow.up.forward.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accentNominal)
                .disabled(viewModel.pendingPromotionItems.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 540)
    }
}
