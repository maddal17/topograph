import SwiftUI
import TopographCore

struct PlantUMLToolbarView: View {
    @ObservedObject var viewModel: StudioViewModel
    let theme: StudioThemeColors

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                Menu {
                    Button("Actor") { insert("actor \"User\" as user\n") }
                    Button("Participant") { insert("participant \"Service\" as svc\n") }
                    Button("Boundary") { insert("boundary \"Gateway\" as gw\n") }
                    Button("Database") { insert("database \"PostgreSQL\" as db\n") }
                    Button("Queue") { insert("queue \"Kafka\" as kafka\n") }
                } label: {
                    pillLabel("Actor", icon: "person.2")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Insert PlantUML participant")

                Menu {
                    Button("alt / else / end") {
                        insert("alt Success\n  A -> B : Ok\nelse Error\n  A -> B : Retry\nend\n")
                    }
                    Button("opt / end") {
                        insert("opt Optional\n  A -> B : Check\nend\n")
                    }
                    Button("loop / end") {
                        insert("loop Retry\n  A -> B : Call\nend\n")
                    }
                    Button("group / end") {
                        insert("group Phase\n  A -> B : Step\nend\n")
                    }
                    Divider()
                    Button("== Section ==") {
                        insert("== Section ==\n")
                    }
                } label: {
                    pillLabel("Flow", icon: "arrow.branch")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Insert sequence control block")

                Menu {
                    Button("Note Right") { insert("note right: Details\n") }
                    Button("Note Left") { insert("note left: Details\n") }
                    Button("Note Over") { insert("note over A, B\n  Notes\nend note\n") }
                } label: {
                    pillLabel("Note", icon: "note.text")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Insert PlantUML note")

                Menu {
                    Button("Person") { insert("Person(user, \"User\", \"Role description\")\n") }
                    Button("System") { insert("System(sys, \"System\", \"Core system\")\n") }
                    Button("Container") { insert("Container(api, \"API\", \"Service\", \"Handles requests\")\n") }
                    Button("Database") { insert("ContainerDb(db, \"Database\", \"PostgreSQL\", \"Stores data\")\n") }
                    Button("Rel") { insert("Rel(user, api, \"Calls\", \"HTTPS\")\n") }
                } label: {
                    pillLabel("C4", icon: "square.stack.3d.up")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Insert C4 macro snippet")

                toolbarButton("Smetana", icon: "cpu", help: "Insert !pragma layout smetana (Graphviz-free rendering)") {
                    insert("!pragma layout smetana\n")
                }

                Divider()
                    .frame(height: 14)
                    .padding(.horizontal, 2)

                toolbarButton("Design Code", icon: "paintbrush", help: "Apply workspace design code template without modifying diagram body") {
                    viewModel.applyWorkspaceDesignCodeToActive()
                }

                toolbarButton("Copy Standalone", icon: "doc.on.doc", help: "Validate standalone portability and copy PlantUML source to clipboard") {
                    viewModel.copyStandalonePlantUML()
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
        }
        .background(theme.toolbarBackground)
    }

    private func insert(_ snippet: String) {
        viewModel.insertSnippetIntoEditor(snippet)
    }

    private func pillLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 10))
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(theme.controlBackground)
        .foregroundStyle(theme.primaryText)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }

    private func toolbarButton(_ title: String, icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            pillLabel(title, icon: icon)
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
