import SwiftUI
import TopographCore

struct NewProjectSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var isWizardExpanded: Bool = false

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var effectiveFolderSlug: String {
        let raw = viewModel.newProjectFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        return WorkspaceProjectBlueprint.slugifyFolderName(raw.isEmpty ? viewModel.newProjectName : raw)
    }

    private var targetPathPreview: String {
        let parent = viewModel.newProjectParentPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let slug = effectiveFolderSlug.isEmpty ? "project-folder" : effectiveFolderSlug
        let base = parent.isEmpty ? WorkspaceProjectBlueprint.defaultParentDirectoryURL().path : parent
        return URL(fileURLWithPath: base, isDirectory: true).appendingPathComponent(slug).path
    }

    private var issuePrefixPreview: String {
        WorkspaceProjectBlueprint.sanitizeIssuePrefix(viewModel.newProjectIssuePrefix)
    }

    private var canCreate: Bool {
        !viewModel.newProjectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !effectiveFolderSlug.isEmpty
            && !viewModel.isCreatingProject
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    quickCreateCard
                    optionalWizardCard

                    if let err = viewModel.newProjectErrorMessage, !err.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.09))
                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                    }
                }
                .padding(16)
            }

            Rectangle().fill(theme.hairline).frame(height: 1)
            footerBar
        }
        .frame(width: 620, height: isWizardExpanded ? 640 : 420)
        .animation(.easeInOut(duration: 0.18), value: isWizardExpanded)
        .background(theme.windowBackground)
        .preferredColorScheme(viewModel.appearanceTheme.preferredColorScheme)
    }

    private var headerBar: some View {
        HStack {
            HStack(spacing: 9) {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(theme.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text("New Git Project")
                        .font(.headline)
                    Text("Creates a Git repo with a Topograph-tailored README, `.topograph.json`, `common/`, and single root `sandbox/`.")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
            }
            Spacer()
            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(theme.toolbarBackground)
    }

    private var quickCreateCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("PROJECT DEFAULTS")
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.tertiaryText)

            VStack(alignment: .leading, spacing: 4) {
                Text("Project Name")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(theme.secondaryText)
                HStack(spacing: 8) {
                    TextField("Atlas Architecture", text: $viewModel.newProjectName)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                        .onChange(of: viewModel.newProjectName) { _, newValue in
                            viewModel.newProjectFolderName = WorkspaceProjectBlueprint.slugifyFolderName(newValue)
                        }
                    Button {
                        viewModel.randomizeNewProjectDefaults()
                    } label: {
                        Label("Randomize", systemImage: "die.face.5")
                    }
                    .controlSize(.small)
                    .help("Fill random default project name and issue prefix")
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Location")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(theme.secondaryText)
                HStack(spacing: 8) {
                    TextField("~/Projects", text: $viewModel.newProjectParentPath)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                    Button("Choose…") {
                        viewModel.chooseNewProjectParentDirectory()
                    }
                    .controlSize(.small)
                }
                Text("Will create: \(targetPathPreview)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            HStack(spacing: 10) {
                Toggle("Open Branch Chat to describe your project & let AI set up folders", isOn: $viewModel.newProjectOpenAIChat)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11.5))
                Spacer()
                Picker("Agent", selection: $viewModel.branchChatSelectedAgent) {
                    ForEach(AgentKind.allCases, id: \.self) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 118)
                .disabled(!viewModel.newProjectOpenAIChat)
            }
        }
        .padding(12)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 1))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius + 1)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }

    private var optionalWizardCard: some View {
        DisclosureGroup(isExpanded: $isWizardExpanded) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Issue ID Prefix")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(theme.secondaryText)
                        TextField("MAD", text: $viewModel.newProjectIssuePrefix)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 120)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Default Base Branch")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(theme.secondaryText)
                        TextField("main", text: $viewModel.newProjectBaseBranch)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12, design: .monospaced))
                            .frame(width: 140)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Branch Naming Preview")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(theme.secondaryText)
                        Text("\(issuePrefixPreview)-544: OAuth token refresh flow")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(theme.accentNominal)
                            .lineLimit(1)
                    }
                    Spacer()
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("What will you work on? (optional — passed to AI onboarding)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.secondaryText)
                    TextEditor(text: $viewModel.newProjectGoal)
                        .font(.system(size: 12))
                        .frame(height: 58)
                        .padding(4)
                        .background(theme.controlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                        .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).stroke(theme.hairline, lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Initial Modules (optional, comma-separated)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(theme.secondaryText)
                    TextField("auth, billing, notifications — or leave blank for AI setup", text: $viewModel.newProjectModulesText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Linked Code Repositories (optional)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(theme.secondaryText)
                        Spacer()
                        Button {
                            viewModel.addNewProjectLinkedRepo()
                        } label: {
                            Label("Add Repo", systemImage: "plus")
                                .font(.caption2)
                        }
                        .controlSize(.mini)
                    }

                    ForEach($viewModel.newProjectLinkedRepos) { $item in
                        HStack(spacing: 6) {
                            TextField("alias", text: $item.alias)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                                .frame(width: 110)
                            TextField("/path/to/repo", text: $item.path)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11, design: .monospaced))
                            Button("Browse…") {
                                viewModel.pickNewProjectLinkedRepoFolder(id: item.id)
                            }
                            .controlSize(.mini)
                            Button {
                                viewModel.newProjectLinkedRepos.removeAll { $0.id == item.id }
                            } label: {
                                Image(systemName: "minus.circle")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Toggle("Enable PlantUML design-code lint rules in `.topograph.json`", isOn: $viewModel.newProjectEnableDesignCode)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))
                    Toggle("Include starter `common/system-context.puml` diagram", isOn: $viewModel.newProjectIncludeStarterDiagram)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))
                }
            }
            .padding(.top, 10)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.accent)
                Text("Customize in Setup Wizard (optional)")
                    .font(.system(size: 12, weight: .semibold))
            }
        }
        .padding(12)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 1))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius + 1)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }

    private var footerBar: some View {
        HStack {
            Text("AI can always read Topograph's built-in blueprint even if `README.md` is edited.")
                .font(.caption2)
                .foregroundStyle(theme.tertiaryText)
            Spacer()
            Button("Cancel") { dismiss() }
                .controlSize(.regular)
            Button {
                viewModel.createGitProjectFromSheet()
            } label: {
                if viewModel.isCreatingProject {
                    ProgressView().controlSize(.small)
                } else {
                    Label("Create Git Project", systemImage: "plus.circle.fill")
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .disabled(!canCreate)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(theme.toolbarBackground)
    }
}
