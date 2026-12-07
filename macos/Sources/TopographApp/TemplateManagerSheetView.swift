import AppKit
import TopographCore
import SwiftUI

struct TemplateManagerSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTemplateID: String = ""
    @State private var draftName: String = ""
    @State private var draftKind: DiagramKind = .custom
    @State private var draftCode: String = ""

    private var selectedTemplate: DiagramTemplate? {
        viewModel.templates.first(where: { $0.id == selectedTemplateID })
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            HStack(spacing: 0) {
                templateListSidebar
                    .frame(width: 230)

                Divider()

                templateEditorPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(width: 820, height: 560)
        .onAppear {
            selectInitialTemplate()
        }
        .onChange(of: selectedTemplateID) { _, newID in
            loadDraft(for: newID)
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Templates")
                    .font(.headline)
                Text("Edit built-in samples or create custom PlantUML, BPMN 2.0, Whiteboard, and Markdown templates.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Done") {
                commitDraftIfValid()
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Left List

    private var templateListSidebar: some View {
        VStack(spacing: 0) {
            List(selection: Binding<String?>(
                get: { selectedTemplateID.isEmpty ? nil : selectedTemplateID },
                set: { newValue in
                    if let newValue {
                        commitDraftIfValid()
                        selectedTemplateID = newValue
                    }
                }
            )) {
                Section("Basic Diagram Types") {
                    ForEach(viewModel.builtInTemplates) { template in
                        TemplateSidebarRow(
                            template: template,
                            isCustomized: viewModel.isTemplateCustomized(template)
                        )
                        .tag(template.id)
                    }
                }

                if !viewModel.customTemplates.isEmpty {
                    Section("Custom Templates") {
                        ForEach(viewModel.customTemplates) { template in
                            TemplateSidebarRow(
                                template: template,
                                isCustomized: false
                            )
                            .tag(template.id)
                        }
                    }
                }
            }
            .listStyle(.sidebar)

            Divider()

            HStack(spacing: 6) {
                Button {
                    createCustom(fromCurrentEditor: false)
                } label: {
                    Label("New", systemImage: "plus")
                        .font(.caption)
                }
                .controlSize(.small)
                .help("Create a new empty custom template")

                Button {
                    createCustom(fromCurrentEditor: true)
                } label: {
                    Label("From Editor", systemImage: "doc.on.doc")
                        .font(.caption)
                }
                .controlSize(.small)
                .help("Create a new custom template from current editor diagram")

                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(nsColor: .controlBackgroundColor))
        }
    }

    // MARK: - Right Detail Editor

    @ViewBuilder
    private var templateEditorPane: some View {
        if let template = selectedTemplate {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Template Name")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("Template Name", text: $draftName)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: draftName) { _, _ in
                                    commitDraftIfValid()
                                }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Diagram Type")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Picker("Diagram Type", selection: $draftKind) {
                                ForEach(DiagramKind.allCases) { kind in
                                    Text(kind.rawValue).tag(kind)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 150)
                            .onChange(of: draftKind) { _, _ in
                                commitDraftIfValid()
                            }
                        }
                    }

                    Text(draftKind == .bpmn ? "Sample BPMN 2.0 XML" : "Sample PlantUML Code")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(14)

                Divider()

                PlainTemplateCodeEditor(
                    text: draftCode,
                    templateID: template.id,
                    onTextEdited: { updated in
                        draftCode = updated
                        commitDraftIfValid()
                    }
                )

                Divider()

                HStack(spacing: 10) {
                    if template.isBuiltIn {
                        Button("Reset to Default") {
                            if let restored = viewModel.resetBuiltInTemplate(id: template.id) {
                                draftName = restored.name
                                draftKind = restored.kind
                                draftCode = restored.code
                            }
                        }
                        .disabled(!viewModel.isTemplateCustomized(template))
                        .help("Restore factory diagram type name and sample code")
                    } else {
                        Button("Delete Template", role: .destructive) {
                            let deletedID = template.id
                            viewModel.deleteCustomTemplate(id: deletedID)
                            selectedTemplateID = viewModel.templates.first?.id ?? ""
                        }
                    }

                    Spacer()

                    Button("Use Template") {
                        commitDraftIfValid()
                        if let latest = viewModel.templates.first(where: { $0.id == template.id }) {
                            viewModel.createFromTemplate(latest)
                        }
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(nsColor: .windowBackgroundColor))
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "rectangle.3.group")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("Select or create a template")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Helpers

    private func selectInitialTemplate() {
        let preferred = viewModel.templateManagerInitialSelectionID
        if let preferred, viewModel.templates.contains(where: { $0.id == preferred }) {
            selectedTemplateID = preferred
        } else {
            selectedTemplateID = viewModel.templates.first?.id ?? ""
        }
        loadDraft(for: selectedTemplateID)
    }

    private func loadDraft(for id: String) {
        guard let tpl = viewModel.templates.first(where: { $0.id == id }) else { return }
        draftName = tpl.name
        draftKind = tpl.kind
        draftCode = tpl.code
    }

    private func commitDraftIfValid() {
        guard let current = selectedTemplate else { return }
        let updated = DiagramTemplate(
            id: current.id,
            name: draftName,
            kind: draftKind,
            code: draftCode,
            isBuiltIn: current.isBuiltIn
        )
        if updated != current {
            viewModel.updateTemplate(updated)
        }
    }

    private func createCustom(fromCurrentEditor: Bool) {
        commitDraftIfValid()
        let baseName = fromCurrentEditor ? "\(viewModel.documentBaseName) Template" : "Custom Template"
        let code = fromCurrentEditor ? viewModel.sourceCode : TemplateStore.blankTemplateCode
        let kind: DiagramKind = (fromCurrentEditor && viewModel.documentMode == .bpmn) ? .bpmn : .custom
        let created = viewModel.templateStore.createCustomTemplate(name: baseName, kind: kind, code: code)
        viewModel.reloadTemplates()
        selectedTemplateID = created.id
        loadDraft(for: created.id)
    }
}

private struct TemplateSidebarRow: View {
    let template: DiagramTemplate
    let isCustomized: Bool

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: template.kind.systemImage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 14)

            Text(template.name)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            if isCustomized {
                Text("Edited")
                    .font(.system(size: 9, weight: .medium))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.orange.opacity(0.18))
                    .foregroundColor(.orange)
                    .clipShape(Capsule())
            }
        }
    }
}

private struct PlainTemplateCodeEditor: NSViewRepresentable {
    let text: String
    let templateID: String
    var onTextEdited: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let tv = NSTextView()
        tv.isEditable = true
        tv.isSelectable = true
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.drawsBackground = true
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainerInset = NSSize(width: 10, height: 10)
        tv.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.isGrammarCheckingEnabled = false
        tv.delegate = context.coordinator

        scroll.documentView = tv
        context.coordinator.textView = tv
        context.coordinator.lastTemplateID = templateID
        tv.string = text
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = context.coordinator.textView else { return }

        if context.coordinator.lastTemplateID != templateID {
            context.coordinator.lastTemplateID = templateID
            context.coordinator.isApplyingExternalUpdate = true
            tv.string = text
            tv.undoManager?.removeAllActions()
            tv.setSelectedRange(NSRange(location: 0, length: 0))
            context.coordinator.isApplyingExternalUpdate = false
        } else if tv.string != text {
            context.coordinator.isApplyingExternalUpdate = true
            tv.string = text
            context.coordinator.isApplyingExternalUpdate = false
            tv.setNeedsDisplay(tv.bounds)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PlainTemplateCodeEditor
        weak var textView: NSTextView?
        var lastTemplateID: String = ""
        var isApplyingExternalUpdate = false

        init(parent: PlainTemplateCodeEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingExternalUpdate, let tv = textView else { return }
            tv.setNeedsDisplay(tv.bounds)
            parent.onTextEdited(tv.string)
        }
    }
}
