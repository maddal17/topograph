using System.Text.RegularExpressions;
using System.Xml;

namespace Topograph.Core;

public static class BpmnSupport
{
    public static readonly HashSet<string> BpmnExtensions = new(StringComparer.OrdinalIgnoreCase)
    {
        "bpmn", "bpmn2"
    };

    public static DiagramDocumentMode DetectMode(string? filePath, string content)
    {
        if (!string.IsNullOrEmpty(filePath))
        {
            var ext = Path.GetExtension(filePath).TrimStart('.').ToLowerInvariant();
            if (!string.IsNullOrEmpty(ext))
            {
                if (BpmnExtensions.Contains(ext)) return DiagramDocumentMode.Bpmn;
                if (WorkspaceScanner.PlantUmlExtensions.Contains(ext)) return DiagramDocumentMode.PlantUML;
            }
        }

        var trimmed = (content ?? string.Empty).Trim();
        if (trimmed.Length == 0) return DiagramDocumentMode.PlantUML;

        var sample = trimmed.Length > 2048 ? trimmed[..2048].ToLowerInvariant() : trimmed.ToLowerInvariant();
        if (sample.Contains("http://www.omg.org/spec/bpmn/20100524/model", StringComparison.Ordinal)
            || sample.Contains("<bpmn:definitions", StringComparison.Ordinal)
            || sample.Contains("<bpmn2:definitions", StringComparison.Ordinal)
            || (sample.Contains("<definitions", StringComparison.Ordinal) && sample.Contains("bpmndi", StringComparison.Ordinal)))
        {
            return DiagramDocumentMode.Bpmn;
        }

        return DiagramDocumentMode.PlantUML;
    }
}

public static class BpmnXmlValidator
{
    public static DiagramSyntaxError? Validate(string xml)
    {
        var trimmed = (xml ?? string.Empty).Trim();
        if (trimmed.Length == 0)
        {
            return new DiagramSyntaxError(1, "BPMN XML document is empty.");
        }

        string? rootName = null;
        int rootLine = 1;

        var settings = new XmlReaderSettings
        {
            DtdProcessing = DtdProcessing.Prohibit,
            IgnoreComments = true,
            IgnoreWhitespace = true,
            XmlResolver = null
        };

        try
        {
            using var sr = new StringReader(trimmed);
            using var reader = XmlReader.Create(sr, settings);
            while (reader.Read())
            {
                if (reader.NodeType == XmlNodeType.Element && rootName is null)
                {
                    rootName = reader.Name;
                    if (reader is IXmlLineInfo lineInfo && lineInfo.HasLineInfo())
                    {
                        rootLine = Math.Max(1, lineInfo.LineNumber);
                    }
                }
            }
        }
        catch (XmlException ex)
        {
            return new DiagramSyntaxError(Math.Max(1, ex.LineNumber), ex.Message);
        }
        catch (Exception ex)
        {
            return new DiagramSyntaxError(1, ex.Message);
        }

        if (string.IsNullOrEmpty(rootName))
        {
            return new DiagramSyntaxError(1, "No root XML element found.");
        }

        int colonIdx = rootName.LastIndexOf(':');
        var localName = colonIdx >= 0 ? rootName[(colonIdx + 1)..] : rootName;
        if (!string.Equals(localName, "definitions", StringComparison.OrdinalIgnoreCase))
        {
            return new DiagramSyntaxError(rootLine, $"Root element must be BPMN <definitions> (found <{rootName}>).");
        }

        return null;
    }
}

public static partial class XmlSyntaxHighlighter
{
    public static List<HighlightToken> Tokenize(string text)
    {
        if (string.IsNullOrEmpty(text)) return [];

        var occupied = new bool[text.Length];
        var tokens = new List<HighlightToken>();

        void ClaimMatches(Regex regex, PlantUmlTokenKind kind)
        {
            foreach (Match m in regex.Matches(text))
            {
                if (!m.Success || m.Length <= 0) continue;
                int start = m.Index;
                int end = start + m.Length;
                bool overlap = false;
                for (int i = start; i < end; i++)
                {
                    if (occupied[i])
                    {
                        overlap = true;
                        break;
                    }
                }
                if (overlap) continue;
                for (int i = start; i < end; i++) occupied[i] = true;
                tokens.Add(new HighlightToken(start, m.Length, kind));
            }
        }

        ClaimMatches(CommentRegex(), PlantUmlTokenKind.Comment);
        ClaimMatches(CDataRegex(), PlantUmlTokenKind.ColorHex);
        ClaimMatches(ProcessingInstructionRegex(), PlantUmlTokenKind.Preprocessor);
        ClaimMatches(DoubleQuotedStringRegex(), PlantUmlTokenKind.String);
        ClaimMatches(SingleQuotedStringRegex(), PlantUmlTokenKind.String);
        ClaimMatches(TagNameRegex(), PlantUmlTokenKind.Directive);
        ClaimMatches(AttrNameRegex(), PlantUmlTokenKind.Keyword);
        ClaimMatches(EntityRegex(), PlantUmlTokenKind.TypeKeyword);

        return tokens;
    }

    [GeneratedRegex(@"<!--[\s\S]*?-->")]
    private static partial Regex CommentRegex();

    [GeneratedRegex(@"<!\[CDATA\[[\s\S]*?\]\]>")]
    private static partial Regex CDataRegex();

    [GeneratedRegex(@"<\?[\s\S]*?\?>")]
    private static partial Regex ProcessingInstructionRegex();

    [GeneratedRegex("\"[^\"\\r\\n]*\"")]
    private static partial Regex DoubleQuotedStringRegex();

    [GeneratedRegex(@"'[^'\r\n]*'")]
    private static partial Regex SingleQuotedStringRegex();

    [GeneratedRegex(@"</?[A-Za-z_][A-Za-z0-9_.:-]*|/?>")]
    private static partial Regex TagNameRegex();

    [GeneratedRegex(@"\b[A-Za-z_][A-Za-z0-9_.:-]*(?=\s*=)")]
    private static partial Regex AttrNameRegex();

    [GeneratedRegex(@"&(?:#\d+|#x[0-9A-Fa-f]+|[A-Za-z][A-Za-z0-9]+);")]
    private static partial Regex EntityRegex();
}

public static class BpmnSourceNavigator
{
    public static int? ResolveLine(string elementId, string xml)
    {
        var trimmed = (elementId ?? string.Empty).Trim();
        if (trimmed.Length == 0 || string.IsNullOrEmpty(xml)) return null;

        var doubleQuoted = $"id=\"{trimmed}\"";
        var singleQuoted = $"id='{trimmed}'";
        var lines = xml.Replace("\r\n", "\n").Replace("\r", "\n").Split('\n');

        int? fallbackLine = null;
        for (int idx = 0; idx < lines.Length; idx++)
        {
            var line = lines[idx];
            if (line.Contains(doubleQuoted, StringComparison.Ordinal) || line.Contains(singleQuoted, StringComparison.Ordinal))
            {
                int oneBased = idx + 1;
                if (!line.Contains("bpmndi:", StringComparison.Ordinal) && !line.Contains("bpmnElement=", StringComparison.Ordinal))
                {
                    return oneBased;
                }
                fallbackLine ??= oneBased;
            }
        }
        return fallbackLine;
    }
}
