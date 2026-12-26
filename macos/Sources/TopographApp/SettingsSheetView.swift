import TopographCore
import SwiftUI

struct SettingsSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 8) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(theme.accent)
                    Text("Settings")
                        .font(.headline)
                        .foregroundStyle(theme.primaryText)
                }
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .controlSize(.small)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 13)
            .background(theme.toolbarBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    settingsCard(title: "Appearance") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Application & Editor Theme")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(theme.secondaryText)

                            HStack(spacing: 8) {
                                ForEach(StudioAppearanceTheme.allCases) { mode in
                                    Button {
                                        viewModel.setAppearanceTheme(mode)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: mode.iconName)
                                                .font(.system(size: 12, weight: .medium))
                                            Text(mode.rawValue)
                                                .font(.system(size: 12, weight: viewModel.appearanceTheme == mode ? .semibold : .regular))
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(
                                            viewModel.appearanceTheme == mode
                                                ? theme.accent.opacity(0.18)
                                                : theme.controlBackground
                                        )
                                        .foregroundStyle(
                                            viewModel.appearanceTheme == mode
                                                ? theme.accent
                                                : theme.primaryText
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: theme.cornerRadius)
                                                .stroke(
                                                    viewModel.appearanceTheme == mode ? theme.accent.opacity(0.6) : theme.hairline,
                                                    lineWidth: 1
                                                )
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .pointingHandCursor()
                                }
                            }
                        }
                    }

                    settingsCard(title: "Diagram Viewer") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Canvas Backdrop (Default: Grid)")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(theme.secondaryText)

                            HStack(spacing: 8) {
                                ForEach(CanvasBackdrop.allCases) { backdrop in
                                    Button {
                                        viewModel.canvasBackdrop = backdrop
                                    } label: {
                                        VStack(spacing: 6) {
                                            backdropSwatch(for: backdrop)
                                                .frame(height: 30)
                                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                                .overlay(
                                                    RoundedRectangle(cornerRadius: 4)
                                                        .stroke(
                                                            viewModel.canvasBackdrop == backdrop ? theme.accent : theme.hairline,
                                                            lineWidth: viewModel.canvasBackdrop == backdrop ? 1.5 : 1
                                                        )
                                                )

                                            Text(backdrop.rawValue)
                                                .font(.system(size: 11.5, weight: viewModel.canvasBackdrop == backdrop ? .semibold : .regular))
                                                .foregroundStyle(
                                                    viewModel.canvasBackdrop == backdrop ? theme.accent : theme.primaryText
                                                )
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(6)
                                        .background(
                                            viewModel.canvasBackdrop == backdrop
                                                ? theme.accent.opacity(0.10)
                                                : Color.clear
                                        )
                                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                                    }
                                    .buttonStyle(.plain)
                                    .pointingHandCursor()
                                }
                            }

                            Text("Applies across PlantUML, BPMN 2.0, Whiteboard, Markdown, Swagger, and Compare viewers.")
                                .font(.caption2)
                                .foregroundStyle(theme.tertiaryText)
                        }
                    }

                    settingsCard(title: "Explorer") {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("File List View")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(theme.secondaryText)
                                Spacer()
                                Picker("File List View", selection: $viewModel.explorerViewMode) {
                                    Text("Compact").tag(ExplorerViewMode.compact)
                                    Text("Extended (Date & Commit)").tag(ExplorerViewMode.extended)
                                }
                                .labelsHidden()
                                .pickerStyle(.segmented)
                                .frame(width: 240)
                            }

                            HStack {
                                Text("File Type Filter")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(theme.secondaryText)
                                Spacer()
                                Picker("File Type Filter", selection: $viewModel.explorerFileTypeFilter) {
                                    ForEach(WorkspaceFileTypeFilter.allCases) { filter in
                                        Text(filter.displayName).tag(filter)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 220)
                            }
                        }
                    }

                    settingsCard(title: "Whiteboard") {
                        Toggle(isOn: $viewModel.whiteboardSnapToGrid) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Snap items to 20px grid")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(theme.primaryText)
                                Text("Aligns shapes, containers, and endpoints neatly while dragging or resizing.")
                                    .font(.caption2)
                                    .foregroundStyle(theme.tertiaryText)
                            }
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }

                    settingsCard(title: "Local PostgreSQL Docker Sandbox") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Container").font(.caption2).foregroundStyle(.secondary)
                                    TextField("pg-sandbox-db", text: $viewModel.pgDockerConfig.containerName)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Port").font(.caption2).foregroundStyle(.secondary)
                                    TextField("5439", value: $viewModel.pgDockerConfig.port, format: .number)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .frame(width: 78)
                                }
                            }
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("User").font(.caption2).foregroundStyle(.secondary)
                                    TextField("postgres", text: $viewModel.pgDockerConfig.user)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Default DB").font(.caption2).foregroundStyle(.secondary)
                                    TextField("sandbox", text: $viewModel.pgDockerConfig.database)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.system(size: 11.5, design: .monospaced))
                                }
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Sandbox Folder (docker-compose.yml)").font(.caption2).foregroundStyle(.secondary)
                                TextField("~/topograph-pg-sandbox", text: $viewModel.pgDockerConfig.sandboxDirectory)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11.5, design: .monospaced))
                            }
                            HStack {
                                Spacer()
                                Button("Save PG Settings") {
                                    viewModel.pgSelectedDatabase = viewModel.pgDockerConfig.database
                                    viewModel.persistWindowLayoutPreferences()
                                    viewModel.refreshPGDockerStatus()
                                }
                                .controlSize(.small)
                            }
                        }
                    }

                    settingsCard(title: "Workspace Modules") {
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle(isOn: Binding(
                                get: { viewModel.showDatabaseSidebarModule },
                                set: { viewModel.setShowDatabaseSidebarModule($0) }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("PostgreSQL Docker Workbench (Sidebar)")
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(theme.primaryText)
                                    Text("Shows or hides the Database Navigator tab in the left activity bar.")
                                        .font(.caption2)
                                        .foregroundStyle(theme.tertiaryText)
                                }
                            }
                            .toggleStyle(.switch)
                            .controlSize(.small)

                            Toggle(isOn: Binding(
                                get: { viewModel.showExternalCLILogsSection },
                                set: { viewModel.setShowExternalCLILogsSection($0) }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("External CLI Logs (Chats Sidebar)")
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(theme.primaryText)
                                    Text("Shows or hides the collapsible raw CLI session logs section under Chats.")
                                        .font(.caption2)
                                        .foregroundStyle(theme.tertiaryText)
                                }
                            }
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }
                    }

                    settingsCard(title: "AI Agents (Antigravity & Claude Code)") {
                        VStack(alignment: .leading, spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Chat Context Storage")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(theme.secondaryText)
                                Picker("Chat Context Storage", selection: Binding(
                                    get: { viewModel.chatContextStorageMode },
                                    set: { viewModel.setChatContextStorageMode($0) }
                                )) {
                                    ForEach(ChatContextStorageMode.allCases) { mode in
                                        Text(mode.displayName).tag(mode)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.segmented)
                                Text("Topograph Local runs `agy` with auto-update disabled, `--no-server`, and Topograph-owned SQLite history so chats stay off Antigravity app files, avoid macOS App Management prompts, and survive switching models/agents mid-thread.")
                                    .font(.caption2)
                                    .foregroundStyle(theme.tertiaryText)
                            }

                            Divider()

                            if let report = viewModel.agentDoctorReport {
                                ForEach(report.checks.filter { $0.scope == "antigravity" || $0.scope == "claude" || $0.scope == "traces" }) { check in
                                    HStack(spacing: 8) {
                                        Circle()
                                            .fill(check.status == .ok ? theme.accentNominal : (check.status == .warning ? theme.accentAmber : .red))
                                            .frame(width: 7, height: 7)
                                        Text("\(check.scope).\(check.component)")
                                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                            .frame(width: 145, alignment: .leading)
                                        Text(check.detail)
                                            .font(.caption2)
                                            .foregroundStyle(theme.secondaryText)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                }
                            } else {
                                Text("Click Run Health Check to inspect MCP, hooks, and skills.")
                                    .font(.caption)
                                    .foregroundStyle(theme.secondaryText)
                            }

                            HStack(spacing: 6) {
                                Button("Health Check") {
                                    viewModel.refreshAgentDoctorReport()
                                }
                                .controlSize(.small)
                                Spacer()
                                Button("Setup AGY") {
                                    viewModel.runAgentSetup(target: .antigravity)
                                }
                                .controlSize(.small)
                                .disabled(viewModel.isRunningAgentSetup)
                                Button("Setup Claude") {
                                    viewModel.runAgentSetup(target: .claude)
                                }
                                .controlSize(.small)
                                .disabled(viewModel.isRunningAgentSetup)
                                Button("Setup Both") {
                                    viewModel.runAgentSetup(target: .all)
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(viewModel.isRunningAgentSetup)
                            }
                        }
                    }
                }
                .padding(18)
            }
        }
        .onAppear {
            viewModel.refreshAgentDoctorReport()
        }
        .frame(width: 520, height: 620)
        .background(theme.windowBackground)
        .preferredColorScheme(viewModel.appearanceTheme.preferredColorScheme)
        .tint(theme.accent)
    }

    @ViewBuilder
    private func settingsCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(theme.tertiaryText)

            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 1))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius + 1)
                    .stroke(theme.hairline, lineWidth: 1)
            )
        }
    }

    @ViewBuilder
    private func backdropSwatch(for backdrop: CanvasBackdrop) -> some View {
        switch backdrop {
        case .light:
            Color(red: 0.96, green: 0.97, blue: 0.98)
        case .grid:
            ZStack {
                Color(red: 0.97, green: 0.98, blue: 0.99)
                Canvas { ctx, size in
                    var path = Path()
                    let step: CGFloat = 10
                    for x in stride(from: step, to: size.width, by: step) {
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    for y in stride(from: step, to: size.height, by: step) {
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: size.width, y: y))
                    }
                    ctx.stroke(path, with: .color(Color.slateGridLine), lineWidth: 0.75)
                }
            }
        case .dark:
            Color(red: 0.086, green: 0.098, blue: 0.133)
        }
    }
}

private extension Color {
    static let slateGridLine = Color(red: 0.06, green: 0.09, blue: 0.16).opacity(0.14)
}
