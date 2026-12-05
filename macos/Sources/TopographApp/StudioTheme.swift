import AppKit
import SwiftUI

public enum StudioAppearanceTheme: String, CaseIterable, Identifiable, Sendable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    public var id: String { rawValue }

    public var next: StudioAppearanceTheme {
        switch self {
        case .system: return .light
        case .light: return .dark
        case .dark: return .system
        }
    }

    public var iconName: String {
        switch self {
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        case .system: return "circle.lefthalf.filled"
        }
    }

    public var statusBadgeLabel: String {
        switch self {
        case .light: return "UI:LIGHT"
        case .dark: return "UI:DARK"
        case .system: return "UI:SYSTEM"
        }
    }

    public var preferredColorScheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }

    public func isEffectivelyDark(colorScheme: ColorScheme) -> Bool {
        switch self {
        case .dark: return true
        case .light: return false
        case .system: return colorScheme == .dark
        }
    }

    public static func fromPersistedRawValue(_ raw: String) -> StudioAppearanceTheme? {
        switch raw {
        case Self.system.rawValue, "Native":
            return .system
        case Self.light.rawValue:
            return .light
        case Self.dark.rawValue, "Blueprint":
            return .dark
        default:
            return nil
        }
    }
}

struct StudioThemeColors: Sendable {
    let isDark: Bool
    var isBlueprint: Bool { isDark }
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

    static func palette(for theme: StudioAppearanceTheme, colorScheme: ColorScheme) -> StudioThemeColors {
        let dark = theme.isEffectivelyDark(colorScheme: colorScheme)
        if dark {
            return StudioThemeColors(
                isDark: true,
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
                cornerRadius: 5.0
            )
        }
        return StudioThemeColors(
            isDark: false,
            windowBackground: Color(nsColor: .windowBackgroundColor),
            toolbarBackground: Color(nsColor: .windowBackgroundColor),
            sidebarBackground: Color(red: 0.957, green: 0.965, blue: 0.976),
            inspectorBackground: Color(nsColor: .controlBackgroundColor),
            cardBackground: Color(nsColor: .controlBackgroundColor),
            cardHeaderBackground: Color(red: 0.933, green: 0.945, blue: 0.965),
            controlBackground: Color(red: 0.937, green: 0.945, blue: 0.961),
            statusBarBackground: Color(red: 0.945, green: 0.953, blue: 0.969),
            hairline: Color(nsColor: .separatorColor),
            accent: .accentColor,
            accentAmber: .orange,
            accentNominal: .green,
            primaryText: .primary,
            secondaryText: .secondary,
            tertiaryText: Color.secondary.opacity(0.68),
            cornerRadius: 6.0
        )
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
    let selectionBackground: NSColor

    static func palette(isDark: Bool) -> EditorThemePalette {
        if isDark {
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
                caret: NSColor(calibratedRed: 0.133, green: 0.827, blue: 0.933, alpha: 1.0),
                selectionBackground: NSColor.selectedTextBackgroundColor.withAlphaComponent(0.35)
            )
        }
        return EditorThemePalette(
            background: NSColor(calibratedRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
            gutterBackground: NSColor(calibratedRed: 0.961, green: 0.969, blue: 0.980, alpha: 1.0),
            gutterHairline: NSColor(calibratedRed: 0.886, green: 0.910, blue: 0.941, alpha: 1.0),
            gutterText: NSColor(calibratedRed: 0.580, green: 0.639, blue: 0.722, alpha: 1.0),
            activeGutterText: NSColor(calibratedRed: 0.008, green: 0.518, blue: 0.780, alpha: 1.0),
            foreground: NSColor(calibratedRed: 0.118, green: 0.161, blue: 0.231, alpha: 1.0),
            directive: NSColor(calibratedRed: 0.761, green: 0.255, blue: 0.047, alpha: 1.0),
            preprocessor: NSColor(calibratedRed: 0.486, green: 0.227, blue: 0.929, alpha: 1.0),
            typeKeyword: NSColor(calibratedRed: 0.059, green: 0.463, blue: 0.431, alpha: 1.0),
            keyword: NSColor(calibratedRed: 0.114, green: 0.306, blue: 0.847, alpha: 1.0),
            skinparam: NSColor(calibratedRed: 0.706, green: 0.325, blue: 0.035, alpha: 1.0),
            arrow: NSColor(calibratedRed: 0.016, green: 0.471, blue: 0.341, alpha: 1.0),
            string: NSColor(calibratedRed: 0.082, green: 0.502, blue: 0.239, alpha: 1.0),
            comment: NSColor(calibratedRed: 0.392, green: 0.455, blue: 0.545, alpha: 1.0),
            colorHex: NSColor(calibratedRed: 0.745, green: 0.071, blue: 0.235, alpha: 1.0),
            caret: NSColor.systemBlue,
            selectionBackground: NSColor.systemBlue.withAlphaComponent(0.20)
        )
    }
}
