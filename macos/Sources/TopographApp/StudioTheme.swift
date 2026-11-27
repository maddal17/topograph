import AppKit
import SwiftUI

public enum StudioAppearanceTheme: String, CaseIterable, Identifiable, Sendable {
    case blueprint = "Blueprint"
    case native = "Native"

    public var id: String { rawValue }
    public var isBlueprint: Bool { self == .blueprint }
}

struct StudioThemeColors: Sendable {
    let isBlueprint: Bool
    let windowBackground: Color
    let toolbarBackground: Color
    let sidebarBackground: Color
    let inspectorBackground: Color
    let cardBackground: Color
    let cardHeaderBackground: Color
    let controlBackground: Color
    let statusBarBackground: Color
    let hairline: Color
    let accent: Color
    let accentAmber: Color
    let accentNominal: Color
    let primaryText: Color
    let secondaryText: Color
    let tertiaryText: Color
    let cornerRadius: CGFloat

    static func palette(for theme: StudioAppearanceTheme) -> StudioThemeColors {
        switch theme {
        case .blueprint:
            return StudioThemeColors(
                isBlueprint: true,
                windowBackground: Color(red: 0.043, green: 0.063, blue: 0.094),
                toolbarBackground: Color(red: 0.043, green: 0.063, blue: 0.094),
                sidebarBackground: Color(red: 0.055, green: 0.078, blue: 0.122),
                inspectorBackground: Color(red: 0.055, green: 0.078, blue: 0.122),
                cardBackground: Color(red: 0.075, green: 0.106, blue: 0.161),
                cardHeaderBackground: Color(red: 0.086, green: 0.125, blue: 0.196),
                controlBackground: Color(red: 0.082, green: 0.122, blue: 0.188),
                statusBarBackground: Color(red: 0.031, green: 0.047, blue: 0.075),
                hairline: Color(red: 0.122, green: 0.180, blue: 0.275),
                accent: Color(red: 0.133, green: 0.827, blue: 0.933),
                accentAmber: Color(red: 0.961, green: 0.620, blue: 0.043),
                accentNominal: Color(red: 0.204, green: 0.827, blue: 0.600),
                primaryText: Color(red: 0.886, green: 0.910, blue: 0.941),
                secondaryText: Color(red: 0.561, green: 0.639, blue: 0.749),
                tertiaryText: Color(red: 0.353, green: 0.431, blue: 0.541),
                cornerRadius: 4.0
            )
        case .native:
            return StudioThemeColors(
                isBlueprint: false,
                windowBackground: Color(nsColor: .windowBackgroundColor),
                toolbarBackground: Color(nsColor: .windowBackgroundColor),
                sidebarBackground: Color(nsColor: .controlBackgroundColor).opacity(0.65),
                inspectorBackground: Color(nsColor: .controlBackgroundColor),
                cardBackground: Color(nsColor: .windowBackgroundColor).opacity(0.65),
                cardHeaderBackground: Color(nsColor: .windowBackgroundColor).opacity(0.85),
                controlBackground: Color(nsColor: .controlBackgroundColor),
                statusBarBackground: Color(nsColor: .windowBackgroundColor),
                hairline: Color(nsColor: .separatorColor),
                accent: .accentColor,
                accentAmber: .orange,
                accentNominal: .green,
                primaryText: .primary,
                secondaryText: .secondary,
                tertiaryText: Color.secondary.opacity(0.65),
                cornerRadius: 6.0
            )
        }
    }
}

@MainActor
struct EditorThemePalette {
    let background: NSColor
    let gutterBackground: NSColor
    let gutterHairline: NSColor
    let gutterText: NSColor
    let activeGutterText: NSColor
    let foreground: NSColor
    let directive: NSColor
    let preprocessor: NSColor
    let typeKeyword: NSColor
    let keyword: NSColor
    let skinparam: NSColor
    let arrow: NSColor
    let string: NSColor
    let comment: NSColor
    let colorHex: NSColor
    let caret: NSColor

    static func palette(for theme: StudioAppearanceTheme) -> EditorThemePalette {
        switch theme {
        case .blueprint:
            return EditorThemePalette(
                background: NSColor(calibratedRed: 0.039, green: 0.059, blue: 0.090, alpha: 1.0),
                gutterBackground: NSColor(calibratedRed: 0.027, green: 0.043, blue: 0.067, alpha: 1.0),
                gutterHairline: NSColor(calibratedRed: 0.118, green: 0.176, blue: 0.271, alpha: 1.0),
                gutterText: NSColor(calibratedRed: 0.337, green: 0.420, blue: 0.541, alpha: 1.0),
                activeGutterText: NSColor(calibratedRed: 0.133, green: 0.827, blue: 0.933, alpha: 1.0),
                foreground: NSColor(calibratedRed: 0.886, green: 0.910, blue: 0.941, alpha: 1.0),
                directive: NSColor(calibratedRed: 0.220, green: 0.741, blue: 0.973, alpha: 1.0),
                preprocessor: NSColor(calibratedRed: 0.655, green: 0.545, blue: 0.980, alpha: 1.0),
                typeKeyword: NSColor(calibratedRed: 0.133, green: 0.827, blue: 0.933, alpha: 1.0),
                keyword: NSColor(calibratedRed: 0.376, green: 0.647, blue: 0.980, alpha: 1.0),
                skinparam: NSColor(calibratedRed: 0.984, green: 0.749, blue: 0.141, alpha: 1.0),
                arrow: NSColor(calibratedRed: 0.176, green: 0.831, blue: 0.749, alpha: 1.0),
                string: NSColor(calibratedRed: 0.290, green: 0.871, blue: 0.502, alpha: 1.0),
                comment: NSColor(calibratedRed: 0.357, green: 0.431, blue: 0.541, alpha: 1.0),
                colorHex: NSColor(calibratedRed: 0.984, green: 0.443, blue: 0.522, alpha: 1.0),
                caret: NSColor(calibratedRed: 0.133, green: 0.827, blue: 0.933, alpha: 1.0)
            )
        case .native:
            return EditorThemePalette(
                background: NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.14, alpha: 1.0),
                gutterBackground: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.12, alpha: 1.0),
                gutterHairline: NSColor.white.withAlphaComponent(0.08),
                gutterText: NSColor(calibratedRed: 0.45, green: 0.49, blue: 0.58, alpha: 1.0),
                activeGutterText: NSColor(calibratedRed: 0.78, green: 0.83, blue: 0.90, alpha: 1.0),
                foreground: NSColor(calibratedRed: 0.90, green: 0.92, blue: 0.96, alpha: 1.0),
                directive: NSColor(calibratedRed: 0.96, green: 0.62, blue: 0.35, alpha: 1.0),
                preprocessor: NSColor(calibratedRed: 0.80, green: 0.54, blue: 0.98, alpha: 1.0),
                typeKeyword: NSColor(calibratedRed: 0.38, green: 0.78, blue: 0.98, alpha: 1.0),
                keyword: NSColor(calibratedRed: 0.52, green: 0.68, blue: 0.99, alpha: 1.0),
                skinparam: NSColor(calibratedRed: 0.95, green: 0.78, blue: 0.38, alpha: 1.0),
                arrow: NSColor(calibratedRed: 0.40, green: 0.90, blue: 0.72, alpha: 1.0),
                string: NSColor(calibratedRed: 0.62, green: 0.86, blue: 0.55, alpha: 1.0),
                comment: NSColor(calibratedRed: 0.47, green: 0.53, blue: 0.62, alpha: 1.0),
                colorHex: NSColor(calibratedRed: 0.98, green: 0.55, blue: 0.68, alpha: 1.0),
                caret: NSColor.systemBlue
            )
        }
    }
}
