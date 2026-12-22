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
            return "Paste or type a \(viewModel.documentMode.displayName) snippet to use as Base (A)."
        }
        if !viewModel.documentMode.isStructuredCompareMode {
            let detected = BPMNSupport.detectMode(for: nil, content: trimmedSource)
            if detected != viewModel.documentMode {
                return "Format mismatch: active diagram is \(viewModel.documentMode.displayName), but pasted snippet looks like \(detected.displayName)."
            }
            if viewModel.documentMode == .bpmn, let err = BPMNXMLValidator.validate(sourceText) {
                return "BPMN XML error at line \(err.line): \(err.message)"
            }
        }
        return nil
    }

    private var validationWarning: String? {
        guard !trimmedSource.isEmpty else { return nil }
        switch viewModel.documentMode {
        case .swagger:
            if let err = SwaggerValidator.validate(sourceText) {
                return "Note: Base spec reported warning (line \(err.line)): \(err.message)"
            }
        case .jsonData:
            let flavor = JSONDataSupport.detectFlavor(for: nil, content: sourceText)
            if flavor == .json, let err = JSONDataValidator.validate(sourceText, url: nil, flavor: flavor) {
                return "Note: Base JSON syntax issue (line \(err.line)): \(err.message)"
            }
        default:
            break
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(theme.isBlueprint ? "COMPARE // PASTED BASE SNAPSHOT" : "Compare with Pasted \(viewModel.documentMode.displayName)")
                        .font(theme.isBlueprint ? .system(size: 13, weight: .bold, design: .monospaced) : .headline)
                        .foregroundStyle(theme.primaryText)
                    Text("Base (A) will be compared against your active \(viewModel.documentMode.displayName) document as Target (B).")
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
                } else if let warn = validationWarning {
                    Label(warn, systemImage: "info.circle.fill")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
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
                if !trimmed.isEmpty {
                    let detected = BPMNSupport.detectMode(for: nil, content: trimmed)
                    if viewModel.documentMode.isStructuredCompareMode || detected == viewModel.documentMode {
                        sourceText = clip
                    }
                }
            }
        }
    }
}
