import AppKit
import PlantUMLStudioCore
import SwiftUI

struct InspectorPanelView: View {
    @ObservedObject var viewModel: StudioViewModel

    private func paramsBinding<Value>(
        get: @escaping (DiagramParameters) -> Value,
        set: @escaping (inout DiagramParameters, Value) -> Void
    ) -> Binding<Value> {
        Binding<Value>(
            get: { get(viewModel.params) },
            set: { newValue in
                var copy = viewModel.params
                set(&copy, newValue)
                viewModel.updateParamsFromInspector(copy)
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Diagram Parameters", systemImage: "slider.horizontal.3")
                    .font(.headline)
                Spacer()
                if viewModel.params.hasAnyCustomValue {
                    Button("Reset") {
                        viewModel.resetAllParameters()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundColor(.accentColor)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    dimensionsSection
                    Divider()
                    layoutSection
                    Divider()
                    themeSection
                    Divider()
                    colorsSection
                    Divider()
                    typographySection
                }
                .padding(14)
            }
        }
        .frame(minWidth: 260, maxWidth: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    // MARK: - Sections

    private var dimensionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Dimensions & Scale")

            OptionalIntSliderRow(
                title: "Target Width",
                unit: "px",
                value: paramsBinding(get: { $0.targetWidth }, set: { $0.targetWidth = $1; if $1 != nil { $0.scaleFactor = nil } }),
                defaultValue: 1000,
                range: 300...3000,
                step: 50
            )

            OptionalIntSliderRow(
                title: "Target Height",
                unit: "px",
                value: paramsBinding(get: { $0.targetHeight }, set: { $0.targetHeight = $1; if $1 != nil { $0.scaleFactor = nil } }),
                defaultValue: 800,
                range: 300...3000,
                step: 50
            )

            OptionalDoubleSliderRow(
                title: "Scale Factor",
                unit: "×",
                value: paramsBinding(get: { $0.scaleFactor }, set: {
                    $0.scaleFactor = $1
                    if $1 != nil {
                        $0.targetWidth = nil
                        $0.targetHeight = nil
                    }
                }),
                defaultValue: 1.5,
                range: 0.5...4.0,
                step: 0.1
            )
        }
    }

    private var layoutSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Layout & Routing")

            VStack(alignment: .leading, spacing: 4) {
                Text("Flow Direction")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Direction", selection: paramsBinding(get: { $0.direction }, set: { $0.direction = $1 })) {
                    ForEach(LayoutDirection.allCases) { dir in
                        Text(dir.rawValue).tag(dir)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Connector Line Type")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Line Type", selection: paramsBinding(get: { $0.lineType }, set: { $0.lineType = $1 })) {
                    ForEach(LineRoutingType.allCases) { lt in
                        Text(lt.rawValue).tag(lt)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            OptionalIntSliderRow(
                title: "Node Spacing",
                unit: "px",
                value: paramsBinding(get: { $0.nodeSpacing }, set: { $0.nodeSpacing = $1 }),
                defaultValue: 40,
                range: 10...150,
                step: 5
            )

            OptionalIntSliderRow(
                title: "Rank Spacing",
                unit: "px",
                value: paramsBinding(get: { $0.rankSpacing }, set: { $0.rankSpacing = $1 }),
                defaultValue: 50,
                range: 10...150,
                step: 5
            )

            OptionalIntSliderRow(
                title: "Padding",
                unit: "px",
                value: paramsBinding(get: { $0.padding }, set: { $0.padding = $1 }),
                defaultValue: 8,
                range: 0...32,
                step: 2
            )
        }
    }

    private var themeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Theme & Effects")

            HStack {
                Text("Theme")
                    .font(.subheadline)
                Spacer()
                Picker("Theme", selection: paramsBinding(
                    get: { $0.theme ?? "" },
                    set: { $0.theme = $1.isEmpty ? nil : $1 }
                )) {
                    Text("Default (None)").tag("")
                    Divider()
                    ForEach(PlantUMLCatalog.availableThemes, id: \.self) { t in
                        Text(t).tag(t)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
            }

            TriStateBoolRow(
                title: "Drop Shadows",
                value: paramsBinding(get: { $0.shadowing }, set: { $0.shadowing = $1 })
            )

            TriStateBoolRow(
                title: "Monochrome",
                value: paramsBinding(get: { $0.monochrome }, set: { $0.monochrome = $1 })
            )

            TriStateBoolRow(
                title: "Sketch / Handwritten",
                value: paramsBinding(get: { $0.handwritten }, set: { $0.handwritten = $1 })
            )
        }
    }

    private var colorsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Colors")

            OptionalColorRow(
                title: "Canvas Background",
                defaultHex: "#FFFFFF",
                hexValue: paramsBinding(get: { $0.canvasBackgroundColor }, set: { $0.canvasBackgroundColor = $1 })
            )

            OptionalColorRow(
                title: "Element Fill",
                defaultHex: "#EFF6FF",
                hexValue: paramsBinding(get: { $0.elementBackgroundColor }, set: { $0.elementBackgroundColor = $1 })
            )

            OptionalColorRow(
                title: "Element Border",
                defaultHex: "#2563EB",
                hexValue: paramsBinding(get: { $0.elementBorderColor }, set: { $0.elementBorderColor = $1 })
            )

            OptionalColorRow(
                title: "Font / Text Color",
                defaultHex: "#0F172A",
                hexValue: paramsBinding(get: { $0.fontColor }, set: { $0.fontColor = $1 })
            )

            OptionalColorRow(
                title: "Arrow Color",
                defaultHex: "#334155",
                hexValue: paramsBinding(get: { $0.arrowColor }, set: { $0.arrowColor = $1 })
            )
        }
    }

    private var typographySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Typography & Strokes")

            HStack {
                Text("Font Family")
                    .font(.subheadline)
                Spacer()
                Picker("Font Family", selection: paramsBinding(
                    get: { $0.fontName ?? "" },
                    set: { $0.fontName = $1.isEmpty ? nil : $1 }
                )) {
                    Text("Default").tag("")
                    Divider()
                    ForEach(PlantUMLCatalog.availableFonts, id: \.self) { f in
                        Text(f).tag(f)
                    }
                }
                .labelsHidden()
                .frame(width: 170)
            }

            OptionalIntSliderRow(
                title: "Font Size",
                unit: "pt",
                value: paramsBinding(get: { $0.fontSize }, set: { $0.fontSize = $1 }),
                defaultValue: 13,
                range: 9...28,
                step: 1
            )

            OptionalIntSliderRow(
                title: "Corner Radius",
                unit: "px",
                value: paramsBinding(get: { $0.roundCorner }, set: { $0.roundCorner = $1 }),
                defaultValue: 8,
                range: 0...30,
                step: 2
            )

            OptionalDoubleSliderRow(
                title: "Border Thickness",
                unit: "px",
                value: paramsBinding(get: { $0.elementBorderThickness }, set: { $0.elementBorderThickness = $1 }),
                defaultValue: 1.5,
                range: 0.5...5.0,
                step: 0.5
            )

            OptionalDoubleSliderRow(
                title: "Arrow Thickness",
                unit: "px",
                value: paramsBinding(get: { $0.arrowThickness }, set: { $0.arrowThickness = $1 }),
                defaultValue: 1.5,
                range: 0.5...5.0,
                step: 0.5
            )
        }
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }
}

// MARK: - Reusable Inspector Controls

private struct OptionalIntSliderRow: View {
    let title: String
    let unit: String
    @Binding var value: Int?
    let defaultValue: Int
    let range: ClosedRange<Int>
    let step: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle(isOn: Binding(
                    get: { value != nil },
                    set: { enabled in value = enabled ? defaultValue : nil }
                )) {
                    Text(title).font(.subheadline)
                }
                .toggleStyle(.checkbox)

                Spacer()

                if let current = value {
                    Text("\(current) \(unit)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.primary)
                } else {
                    Text("Auto")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            if let current = value {
                Slider(
                    value: Binding(
                        get: { Double(current) },
                        set: { value = Int($0.rounded()) }
                    ),
                    in: Double(range.lowerBound)...Double(range.upperBound),
                    step: Double(step)
                )
                .controlSize(.small)
            }
        }
    }
}

private struct OptionalDoubleSliderRow: View {
    let title: String
    let unit: String
    @Binding var value: Double?
    let defaultValue: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle(isOn: Binding(
                    get: { value != nil },
                    set: { enabled in value = enabled ? defaultValue : nil }
                )) {
                    Text(title).font(.subheadline)
                }
                .toggleStyle(.checkbox)

                Spacer()

                if let current = value {
                    Text(String(format: "%.1f %@", current, unit))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.primary)
                } else {
                    Text("Auto")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            if let current = value {
                Slider(
                    value: Binding(
                        get: { current },
                        set: { value = ($0 * 10).rounded() / 10 }
                    ),
                    in: range,
                    step: step
                )
                .controlSize(.small)
            }
        }
    }
}

private struct TriStateBoolRow: View {
    let title: String
    @Binding var value: Bool?

    var body: some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            Picker(title, selection: Binding(
                get: {
                    switch value {
                    case .none: return 0
                    case .some(true): return 1
                    case .some(false): return 2
                    }
                },
                set: { idx in
                    switch idx {
                    case 1: value = true
                    case 2: value = false
                    default: value = nil
                    }
                }
            )) {
                Text("Auto").tag(0)
                Text("On").tag(1)
                Text("Off").tag(2)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 128)
        }
    }
}

private struct OptionalColorRow: View {
    let title: String
    let defaultHex: String
    @Binding var hexValue: String?

    var body: some View {
        HStack(spacing: 8) {
            Toggle(isOn: Binding(
                get: { hexValue != nil },
                set: { enabled in hexValue = enabled ? defaultHex : nil }
            )) {
                Text(title).font(.subheadline)
            }
            .toggleStyle(.checkbox)

            Spacer()

            if let currentHex = hexValue {
                Text(currentHex)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)

                ColorPicker("", selection: Binding(
                    get: { ColorHelpers.color(fromHex: currentHex) },
                    set: { hexValue = ColorHelpers.hexString(from: $0) }
                ), supportsOpacity: false)
                .labelsHidden()
            } else {
                Text("Theme")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

enum ColorHelpers {
    static func color(fromHex hex: String) -> Color {
        guard let norm = DiagramParamsSyncEngine.normalizeHex(hex),
              let val = UInt32(norm.dropFirst(), radix: 16) else {
            return .white
        }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    static func hexString(from color: Color) -> String {
        let nsColor = NSColor(color).usingColorSpace(.sRGB) ?? NSColor.white
        let r = Int((nsColor.redComponent * 255.0).rounded())
        let g = Int((nsColor.greenComponent * 255.0).rounded())
        let b = Int((nsColor.blueComponent * 255.0).rounded())
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }
}
