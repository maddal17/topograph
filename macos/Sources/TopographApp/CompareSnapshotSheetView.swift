import AppKit
import TopographCore
import SwiftUI

struct CompareSnapshotSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var labelText: String = "Pasted Snapshot"
    @State private var sourceText: String = ""

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var trimmedSource: String {
        sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var validationError: String? {
        guard !trimmedSource.isEmpty else {
            return "Paste or type a \(viewModel.documentMode == .bpmn ? "BPMN 2.0 XML" : "PlantUML") diagram to use as Base (A)."
        }
        let detected = BPMNSupport.detectMode(for: nil, content: trimmedSource)
        if detected != viewModel.documentMode {
            return "Format mismatch: active diagram is \(viewModel.documentMode == .bpmn ? "BPMN 2.0" : "PlantUML"), but pasted snippet looks like \(detected == .bpmn ? "BPMN 2.0" : "PlantUML")."
        }
        if viewModel.documentMode == .bpmn, let err = BPMNXMLValidator.validate(sourceText) {
            return "BPMN XML error at line \(err.line): \(err.message)"
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(theme.isBlueprint ? "COMPARE // PASTED BASE SNAPSHOT" : "Compare with Pasted Diagram")
                        .font(theme.isBlueprint ? .system(size: 13, weight: .bold, design: .monospaced) : .headline)
                        .foregroundStyle(theme.primaryText)
                    Text("Base (A) will be overlaid against your active \(viewModel.documentMode == .bpmn ? "BPMN 2.0" : "PlantUML") diagram as Target (B).")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer()
                Button("Paste Clipboard") {
                    if let str = NSPasteboard.general.string(forType: .string) {
                        sourceText = str
                    }
                }
                .controlSize(.small)
            }
            .padding(14)
            .background(theme.toolbarBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("Base Label:")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(theme.secondaryText)
                    TextField("Pasted Snapshot", text: $labelText)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                    Spacer()
                    Button("Use Active Code as Starting Point") {
                        sourceText = viewModel.sourceCode
                    }
                    .controlSize(.small)
                }

                TextEditor(text: $sourceText)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(minHeight: 280)
                    .padding(6)
                    .background(theme.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: theme.cornerRadius)
                            .stroke(theme.hairline, lineWidth: 1)
                    )

                if let err = validationError {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(theme.accentAmber)
                }
            }
            .padding(14)

            Rectangle().fill(theme.hairline).frame(height: 1)

            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("Start Compare") {
                    viewModel.startCompareWithPastedSnapshot(source: sourceText, label: labelText)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(validationError != nil)
                .keyboardShortcut(.defaultAction)
            }
            .padding(14)
            .background(theme.toolbarBackground)
        }
        .frame(width: 680, height: 470)
        .background(theme.windowBackground)
        .preferredColorScheme(viewModel.appearanceTheme.preferredColorScheme)
        .tint(theme.accent)
        .onAppear {
            if sourceText.isEmpty, let clip = NSPasteboard.general.string(forType: .string) {
                let trimmed = clip.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty && BPMNSupport.detectMode(for: nil, content: trimmed) == viewModel.documentMode {
                    sourceText = clip
                }
            }
        }
    }
}
