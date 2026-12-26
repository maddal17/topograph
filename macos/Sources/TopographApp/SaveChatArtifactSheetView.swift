import SwiftUI
import TopographCore

public struct SaveChatArtifactRequest: Identifiable, Sendable, Equatable {
    public let id = UUID()
    public let language: String
    public let code: String
    public let suggestedFilename: String

    public init(language: String, code: String, suggestedFilename: String) {
        self.language = language
        self.code = code
        self.suggestedFilename = suggestedFilename
    }
}

struct SaveChatArtifactSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    let request: SaveChatArtifactRequest
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var relativePath: String = ""
    @State private var targetBranch: String = ""
    @State private var appendMode: Bool = false
    @State private var commitMessage: String = ""
    @State private var errorMessage: String? = nil
    @State private var isSaving: Bool = false

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var isDifferentBranch: Bool {
        viewModel.isGitRepository && !targetBranch.isEmpty && targetBranch != viewModel.gitSnapshot.branchName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "square.and.arrow.down.fill")
                    .foregroundStyle(theme.accent)
                Text("Save Artifact to Branch")
                    .font(.headline)
                Spacer()
                Text(request.language.isEmpty ? "CODE" : request.language.uppercased())
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.controlBackground)
                    .clipShape(Capsule())
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Workspace Path")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.secondaryText)
                TextField("docs/diagram.puml", text: $relativePath)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
            }

            if viewModel.isGitRepository {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Target Branch")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.secondaryText)
                    Picker("Target Branch", selection: $targetBranch) {
                        ForEach(viewModel.gitSnapshot.branchInfoList) { b in
                            Text(b.isCurrent ? "\(b.displayTitle) (Current)" : b.displayTitle).tag(b.name)
                        }
                    }
                    .labelsHidden()
                    if isDifferentBranch {
                        Text("Uses a temporary isolated Git worktree and commits directly to '\(targetBranch)' without disturbing your open branch.")
                            .font(.caption2)
                            .foregroundStyle(theme.accentAmber)
                    }
                }
            }

            Toggle("Append to existing file instead of overwriting", isOn: $appendMode)
                .font(.system(size: 12))

            if isDifferentBranch {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Commit Message")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(theme.secondaryText)
                    TextField("docs: add generated artifact", text: $commitMessage)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(isSaving ? "Saving…" : (isDifferentBranch ? "Save & Commit to Branch" : "Save File")) {
                    performSave()
                }
                .buttonStyle(.borderedProminent)
                .disabled(isSaving || relativePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 480)
        .background(theme.windowBackground)
        .onAppear {
            let folderPrefix: String
            if let cur = viewModel.currentFileURL, let ws = viewModel.workspaceFolderURL {
                let rel = GitService.relativePath(for: cur.deletingLastPathComponent(), repoRootURL: ws) ?? ""
                folderPrefix = (rel.isEmpty || rel == ".") ? "" : (rel + "/")
            } else {
                folderPrefix = ""
            }
            relativePath = folderPrefix + request.suggestedFilename
            targetBranch = viewModel.gitSnapshot.branchName
            commitMessage = "docs: add \(request.suggestedFilename)"
        }
    }

    private func performSave() {
        isSaving = true
        errorMessage = nil
        let rel = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let branch = targetBranch
        let append = appendMode
        let msg = commitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        viewModel.saveChatArtifact(
            relativePath: rel,
            content: request.code,
            targetBranch: isDifferentBranch ? branch : nil,
            append: append,
            commitMessage: msg.isEmpty ? "docs: save \(rel)" : msg
        ) { result in
            isSaving = false
            switch result {
            case .success:
                dismiss()
            case .failure(let err):
                errorMessage = err.localizedDescription
            }
        }
    }
}
