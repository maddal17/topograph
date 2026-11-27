using System.Windows;
using System.Windows.Media;
using Topograph.Core;

namespace Topograph.App.Theme;

public enum StudioAppearanceTheme
{
    Blueprint,
    Native
}

public sealed record StudioThemePalette(
    bool IsBlueprint,
    Color WindowBackground,
    Color ToolbarBackground,
    Color SidebarBackground,
    Color InspectorBackground,
    Color CardBackground,
    Color CardHeaderBackground,
    Color ControlBackground,
    Color StatusBarBackground,
    Color Hairline,
    Color Accent,
    Color AccentAmber,
    Color AccentNominal,
    Color AccentDanger,
    Color PrimaryText,
    Color SecondaryText,
    Color TertiaryText,
    Color EditorBackground,
    Color EditorGutterBackground,
    Color EditorGutterText,
    Color EditorActiveGutterText,
    Color TokenDirective,
    Color TokenPreprocessor,
    Color TokenTypeKeyword,
    Color TokenKeyword,
    Color TokenSkinparam,
    Color TokenArrow,
    Color TokenString,
    Color TokenComment,
    Color TokenColorHex,
    Color EditorCaret)
{
    public static StudioThemePalette Blueprint { get; } = new(
        IsBlueprint: true,
        WindowBackground: Color.FromRgb(11, 16, 24),
        ToolbarBackground: Color.FromRgb(11, 16, 24),
        SidebarBackground: Color.FromRgb(14, 20, 31),
        InspectorBackground: Color.FromRgb(14, 20, 31),
        CardBackground: Color.FromRgb(19, 27, 41),
        CardHeaderBackground: Color.FromRgb(22, 32, 50),
        ControlBackground: Color.FromRgb(21, 31, 48),
        StatusBarBackground: Color.FromRgb(8, 12, 19),
        Hairline: Color.FromRgb(31, 46, 70),
        Accent: Color.FromRgb(34, 211, 238),
        AccentAmber: Color.FromRgb(245, 158, 11),
        AccentNominal: Color.FromRgb(52, 211, 153),
        AccentDanger: Color.FromRgb(248, 113, 113),
        PrimaryText: Color.FromRgb(226, 232, 240),
        SecondaryText: Color.FromRgb(143, 163, 191),
        TertiaryText: Color.FromRgb(90, 110, 138),
        EditorBackground: Color.FromRgb(10, 15, 23),
        EditorGutterBackground: Color.FromRgb(7, 11, 17),
        EditorGutterText: Color.FromRgb(86, 107, 138),
        EditorActiveGutterText: Color.FromRgb(34, 211, 238),
        TokenDirective: Color.FromRgb(56, 189, 248),
        TokenPreprocessor: Color.FromRgb(167, 139, 250),
        TokenTypeKeyword: Color.FromRgb(34, 211, 238),
        TokenKeyword: Color.FromRgb(96, 165, 250),
        TokenSkinparam: Color.FromRgb(251, 191, 36),
        TokenArrow: Color.FromRgb(45, 212, 191),
        TokenString: Color.FromRgb(74, 222, 128),
        TokenComment: Color.FromRgb(91, 110, 138),
        TokenColorHex: Color.FromRgb(251, 113, 133),
        EditorCaret: Color.FromRgb(34, 211, 238));

    public static StudioThemePalette Native { get; } = new(
        IsBlueprint: false,
        WindowBackground: Color.FromRgb(243, 244, 246),
        ToolbarBackground: Color.FromRgb(249, 250, 251),
        SidebarBackground: Color.FromRgb(241, 245, 249),
        InspectorBackground: Color.FromRgb(248, 250, 252),
        CardBackground: Color.FromRgb(255, 255, 255),
        CardHeaderBackground: Color.FromRgb(241, 245, 249),
        ControlBackground: Color.FromRgb(226, 232, 240),
        StatusBarBackground: Color.FromRgb(241, 245, 249),
        Hairline: Color.FromRgb(203, 213, 225),
        Accent: Color.FromRgb(0, 103, 192),
        AccentAmber: Color.FromRgb(217, 119, 6),
        AccentNominal: Color.FromRgb(22, 163, 74),
        AccentDanger: Color.FromRgb(220, 38, 38),
        PrimaryText: Color.FromRgb(15, 23, 42),
        SecondaryText: Color.FromRgb(71, 85, 105),
        TertiaryText: Color.FromRgb(148, 163, 184),
        EditorBackground: Color.FromRgb(26, 28, 36),
        EditorGutterBackground: Color.FromRgb(20, 23, 31),
        EditorGutterText: Color.FromRgb(115, 125, 148),
        EditorActiveGutterText: Color.FromRgb(199, 212, 230),
        TokenDirective: Color.FromRgb(245, 158, 89),
        TokenPreprocessor: Color.FromRgb(204, 138, 250),
        TokenTypeKeyword: Color.FromRgb(97, 199, 250),
        TokenKeyword: Color.FromRgb(133, 173, 252),
        TokenSkinparam: Color.FromRgb(242, 199, 97),
        TokenArrow: Color.FromRgb(102, 230, 184),
        TokenString: Color.FromRgb(158, 219, 140),
        TokenComment: Color.FromRgb(120, 135, 158),
        TokenColorHex: Color.FromRgb(250, 140, 173),
        EditorCaret: Color.FromRgb(59, 130, 246));

    public static StudioThemePalette For(StudioAppearanceTheme theme) =>
        theme == StudioAppearanceTheme.Blueprint ? Blueprint : Native;

    public Color TokenColorFor(PlantUmlTokenKind kind) => kind switch
    {
        PlantUmlTokenKind.Directive => TokenDirective,
        PlantUmlTokenKind.Preprocessor => TokenPreprocessor,
        PlantUmlTokenKind.TypeKeyword => TokenTypeKeyword,
        PlantUmlTokenKind.Keyword => TokenKeyword,
        PlantUmlTokenKind.Skinparam => TokenSkinparam,
        PlantUmlTokenKind.Arrow => TokenArrow,
        PlantUmlTokenKind.String => TokenString,
        PlantUmlTokenKind.Comment => TokenComment,
        PlantUmlTokenKind.ColorHex => TokenColorHex,
        _ => Color.FromRgb(226, 232, 240)
    };

    public static void ApplyToResources(ResourceDictionary resources, StudioAppearanceTheme theme)
    {
        var p = For(theme);
        SetBrush(resources, "WindowBgBrush", p.WindowBackground);
        SetBrush(resources, "ToolbarBgBrush", p.ToolbarBackground);
        SetBrush(resources, "SidebarBgBrush", p.SidebarBackground);
        SetBrush(resources, "InspectorBgBrush", p.InspectorBackground);
        SetBrush(resources, "CardBgBrush", p.CardBackground);
        SetBrush(resources, "CardHeaderBgBrush", p.CardHeaderBackground);
        SetBrush(resources, "ControlBgBrush", p.ControlBackground);
        SetBrush(resources, "StatusBarBgBrush", p.StatusBarBackground);
        SetBrush(resources, "HairlineBrush", p.Hairline);
        SetBrush(resources, "AccentBrush", p.Accent);
        SetBrush(resources, "AccentTintBrush", Color.FromArgb(46, p.Accent.R, p.Accent.G, p.Accent.B));
        SetBrush(resources, "AccentAmberBrush", p.AccentAmber);
        SetBrush(resources, "AccentNominalBrush", p.AccentNominal);
        SetBrush(resources, "AccentDangerBrush", p.AccentDanger);
        SetBrush(resources, "PrimaryTextBrush", p.PrimaryText);
        SetBrush(resources, "SecondaryTextBrush", p.SecondaryText);
        SetBrush(resources, "TertiaryTextBrush", p.TertiaryText);
        SetBrush(resources, "EditorBgBrush", p.EditorBackground);
        SetBrush(resources, "EditorGutterBgBrush", p.EditorGutterBackground);
    }

    private static void SetBrush(ResourceDictionary resources, string key, Color color)
    {
        var brush = new SolidColorBrush(color);
        brush.Freeze();
        resources[key] = brush;
    }
}
