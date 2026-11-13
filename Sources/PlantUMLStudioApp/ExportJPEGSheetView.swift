import PlantUMLStudioCore
import SwiftUI

struct ExportJPEGSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    @State private var presetSelection: Int = 2 // 0=1x, 1=2x, 2=3x, 3=4x, 4=custom
    @State private var customWidth: Int = 2400

    private var estimatedOutput: (width: Int, height: Int, dpi: Int) {
        let baseW = max(100, Int(viewModel.diagramPixelSize.width))
        let baseH = max(100, Int(viewModel.diagramPixelSize.height))

        switch viewModel.exportOptions.sizingMode {
        case .scaleMultiplier(let mult):
            let dpi = max(72, min(1200, Int((96.0 * mult).rounded())))
            return (Int((Double(baseW) * mult).rounded()), Int((Double(baseH) * mult).rounded()), dpi)
        case .customPixelWidth(let targetW):
            let clamped = max(200, min(10000, targetW))
            let ratio = Double(clamped) / Double(baseW)
            let dpi = max(72, min(1440, Int((96.0 * ratio).rounded())))
            return (clamped, Int((Double(baseH) * ratio).rounded()), dpi)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Image(systemName: "photo.badge.arrow.down")
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Export High-Resolution JPEG")
                        .font(.headline)
                    Text("Vector-rasterized with solid background compositing and DPI metadata")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Resolution Mode")
                    .font(.subheadline.weight(.medium))

                Picker("Resolution", selection: $presetSelection) {
                    Text("1× Standard (96 DPI)").tag(0)
                    Text("2× Retina (192 DPI)").tag(1)
                    Text("3× Print / HD (288 DPI — Recommended)").tag(2)
                    Text("4× Ultra 4K (384 DPI)").tag(3)
                    Text("Custom Target Pixel Width").tag(4)
                }
                .labelsHidden()
                .onChange(of: presetSelection) { _, newValue in
                    switch newValue {
                    case 0: viewModel.exportOptions.sizingMode = .scaleMultiplier(1.0)
                    case 1: viewModel.exportOptions.sizingMode = .scaleMultiplier(2.0)
                    case 2: viewModel.exportOptions.sizingMode = .scaleMultiplier(3.0)
                    case 3: viewModel.exportOptions.sizingMode = .scaleMultiplier(4.0)
                    default: viewModel.exportOptions.sizingMode = .customPixelWidth(customWidth)
                    }
                }

                if presetSelection == 4 {
                    HStack {
                        Text("Target Width (px):")
                            .font(.subheadline)
                        TextField("2400", value: $customWidth, format: .number)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 96)
                            .onChange(of: customWidth) { _, newVal in
                                let clamped = max(200, min(10000, newVal))
                                viewModel.exportOptions.sizingMode = .customPixelWidth(clamped)
                            }
                        Stepper("", value: $customWidth, in: 400...8000, step: 200)
                            .labelsHidden()
                        Spacer()
                    }
                    .padding(.top, 4)
                }
            }

            HStack {
                Label("Estimated Output", systemImage: "viewfinder")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                let est = estimatedOutput
                Text("\(est.width) × \(est.height) px  •  \(est.dpi) DPI")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("JPEG Quality")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    Text("\(Int((viewModel.exportOptions.quality * 100).rounded()))%")
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: $viewModel.exportOptions.quality, in: 0.70...1.00, step: 0.01)
            }

            HStack {
                Text("Opaque Background Fill")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text(viewModel.exportOptions.backgroundColorHex)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                ColorPicker("", selection: Binding(
                    get: { ColorHelpers.color(fromHex: viewModel.exportOptions.backgroundColorHex) },
                    set: { viewModel.exportOptions.backgroundColorHex = ColorHelpers.hexString(from: $0) }
                ), supportsOpacity: false)
                .labelsHidden()
            }

            Divider()

            HStack {
                Spacer()
                Button("Cancel") {
                    viewModel.isExportSheetPresented = false
                }
                .keyboardShortcut(.cancelAction)

                Button {
                    viewModel.performJPEGExport()
                } label: {
                    if viewModel.isExporting {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Export JPEG…")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isExporting || viewModel.syntaxError != nil)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear {
            switch viewModel.exportOptions.sizingMode {
            case .scaleMultiplier(let m):
                if abs(m - 1.0) < 0.05 { presetSelection = 0 }
                else if abs(m - 2.0) < 0.05 { presetSelection = 1 }
                else if abs(m - 4.0) < 0.05 { presetSelection = 3 }
                else { presetSelection = 2 }
            case .customPixelWidth(let w):
                customWidth = w
                presetSelection = 4
            }
        }
    }
}
