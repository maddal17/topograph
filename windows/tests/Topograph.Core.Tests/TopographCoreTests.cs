using System.Text;
using SixLabors.ImageSharp;
using SixLabors.ImageSharp.PixelFormats;
using Topograph.Core;
using Xunit;

namespace Topograph.Core.Tests;

public class TopographCoreTests
{
    [Fact]
    public void Transcoder_EncodesAsciiAndUnicodeWithTrimOffset()
    {
        var ascii = "@startuml\nAlice -> Bob : Hello\n@enduml";
        var res1 = PlantUmlTranscoder.PrepareAndEncode(ascii);
        Assert.False(string.IsNullOrEmpty(res1.Encoded));
        Assert.Equal(0, res1.LeadingTrimmedLines);

        var unicode = """
        ' Leading comment 1

        @startuml
        Alice -> Bob : Привет #F8FAFC
        @enduml
        """;
        var res2 = PlantUmlTranscoder.PrepareAndEncode(unicode);
        Assert.False(string.IsNullOrEmpty(res2.Encoded));
        Assert.Equal(2, res2.LeadingTrimmedLines);
    }

    [Fact]
    public void TemplateStore_LoadsBuiltInsAndPersistsCustomAndOverrides()
    {
        var tempDir = Path.Combine(Path.GetTempPath(), $"TopographTemplateTests-{Guid.NewGuid()}");
        Directory.CreateDirectory(tempDir);
        try
        {
            var store = new TemplateStore(Path.Combine(tempDir, "templates.json"));
            var loaded = store.LoadTemplates();
            Assert.True(loaded.Count >= 12);
            Assert.Contains(loaded, t => t.Id == "er" && t.Name == "ER Diagram");
            Assert.Contains(loaded, t => t.Id == "bpmn-process" && t.Kind == DiagramKind.Bpmn);

            var custom = store.CreateCustomTemplate("Kafka Saga", DiagramKind.Sequence, "@startuml\nA -> B\n@enduml");
            var reloaded = store.LoadTemplates();
            Assert.Contains(reloaded, t => t.Id == custom.Id && t.Name == "Kafka Saga" && !t.IsBuiltIn);

            var er = reloaded.First(t => t.Id == "er");
            er.Name = "Custom ER";
            store.SaveTemplate(er);
            Assert.True(store.IsBuiltInCustomized("er"));

            store.ResetBuiltInTemplate("er");
            Assert.False(store.IsBuiltInCustomized("er"));

            store.DeleteCustomTemplate(custom.Id);
            Assert.DoesNotContain(store.LoadTemplates(), t => t.Id == custom.Id);
        }
        finally
        {
            Directory.Delete(tempDir, recursive: true);
        }
    }

    [Fact]
    public void ParamsSync_RoundTripsDirectivesAndMigratesLegacyMarkers()
    {
        var baseSource = "@startuml\nAlice -> Bob : Hello\n@enduml";
        var p = new DiagramParameters
        {
            Direction = LayoutDirection.LeftToRight,
            LineType = LineRoutingType.Orthogonal,
            NodeSpacing = 45,
            Theme = "blueprint",
            Shadowing = false,
            CanvasBackgroundColor = "#f8fafc",
            ElementBackgroundColor = "#eff6ff",
            FontName = "Segoe UI",
            FontSize = 14,
            Autonumber = true,
            HideFootbox = true,
            SequenceMessageAlign = SequenceMessageAlignment.Center,
            PackageStyle = PackageVisualStyle.Folder
        };

        var applied = DiagramParamsSyncEngine.Apply(p, baseSource);
        Assert.Contains(DiagramParamsSyncEngine.StartMarker, applied);
        Assert.Contains("left to right direction", applied);
        Assert.Contains("skinparam linetype ortho", applied);
        Assert.Contains("!theme blueprint", applied);
        Assert.Contains("BackgroundColor #F8FAFC", applied);
        Assert.Contains("autonumber", applied);

        var parsed = DiagramParamsSyncEngine.Parse(applied);
        Assert.Equal(LayoutDirection.LeftToRight, parsed.Direction);
        Assert.Equal(LineRoutingType.Orthogonal, parsed.LineType);
        Assert.Equal(45, parsed.NodeSpacing);
        Assert.Equal("blueprint", parsed.Theme);
        Assert.False(parsed.Shadowing);
        Assert.Equal("#F8FAFC", parsed.CanvasBackgroundColor);
        Assert.Equal("#EFF6FF", parsed.ElementBackgroundColor);
        Assert.Equal("Segoe UI", parsed.FontName);
        Assert.Equal(14, parsed.FontSize);
        Assert.True(parsed.Autonumber);
        Assert.True(parsed.HideFootbox);
        Assert.Equal(SequenceMessageAlignment.Center, parsed.SequenceMessageAlign);
        Assert.Equal(PackageVisualStyle.Folder, parsed.PackageStyle);

        var legacySource = """
        @startuml
        ' === PlantUML Studio Parameters ===
        skinparam linetype ortho
        ' === End PlantUML Studio Parameters ===
        Alice -> Bob
        @enduml
        """;
        var legacyParsed = DiagramParamsSyncEngine.Parse(legacySource);
        Assert.Equal(LineRoutingType.Orthogonal, legacyParsed.LineType);
        var migrated = DiagramParamsSyncEngine.Apply(legacyParsed, legacySource);
        Assert.DoesNotContain("PlantUML Studio Parameters", migrated);
        Assert.Contains(DiagramParamsSyncEngine.StartMarker, migrated);
    }

    [Fact]
    public void SyntaxHighlighter_And_Autocomplete_WorkAsExpected()
    {
        var code = "@startuml\n' comment\nparticipant \"Gateway\" as GW\nGW -> Auth : \"login\" #22D3EE\n@enduml";
        var tokens = PlantUmlSyntaxHighlighter.Tokenize(code);
        Assert.Contains(tokens, t => t.Kind == PlantUmlTokenKind.Directive);
        Assert.Contains(tokens, t => t.Kind == PlantUmlTokenKind.Comment);
        Assert.Contains(tokens, t => t.Kind == PlantUmlTokenKind.TypeKeyword);
        Assert.Contains(tokens, t => t.Kind == PlantUmlTokenKind.Arrow);
        Assert.Contains(tokens, t => t.Kind == PlantUmlTokenKind.String);
        Assert.Contains(tokens, t => t.Kind == PlantUmlTokenKind.ColorHex);

        var (_, _, themeItems) = PlantUmlAutocompleteEngine.Complete("@startuml\n!theme blue", "@startuml\n!theme blue".Length);
        Assert.Contains(themeItems, i => i.Label == "blueprint");

        var doc = "@startuml\nparticipant \"Order Service\" as OrderSvc\nOrder\n@enduml";
        int offset = doc.IndexOf("Order\n", StringComparison.Ordinal) + "Order".Length;
        var (_, _, symItems) = PlantUmlAutocompleteEngine.Complete(doc, offset);
        Assert.Contains(symItems, i => i.Label == "OrderSvc" && i.Category == CompletionCategory.Symbol);
    }

    [Fact]
    public void WorkspaceScanner_ScansFiltersAndRanksQuickOpen()
    {
        var root = Path.Combine(Path.GetTempPath(), $"TopographScanTest-{Guid.NewGuid()}");
        var sub = Path.Combine(root, "orders");
        var git = Path.Combine(root, ".git");
        Directory.CreateDirectory(sub);
        Directory.CreateDirectory(git);
        try
        {
            File.WriteAllText(Path.Combine(root, "arch.puml"), "@startuml\nA -> B\n@enduml");
            File.WriteAllText(Path.Combine(sub, "order-approval.bpmn"), TemplateStore.BlankBpmnTemplateCode);
            File.WriteAllText(Path.Combine(root, "README.md"), "# Docs");
            File.WriteAllText(Path.Combine(git, "config"), "[core]");

            var scan = WorkspaceScanner.Scan(root);
            Assert.Equal(2, scan.PlantUmlFiles);
            var flatAll = WorkspaceScanner.FlattenVisible(scan.RootNode, new HashSet<string>(), "", plantUmlOnly: false);
            Assert.DoesNotContain(flatAll, e => e.Node.Name == ".git");

            var expanded = new HashSet<string> { WorkspaceScanner.CanonicalPath(sub) };
            var flatDiagrams = WorkspaceScanner.FlattenVisible(scan.RootNode, expanded, "", plantUmlOnly: true);
            Assert.Contains(flatDiagrams, e => e.Node.Name == "arch.puml");
            Assert.Contains(flatDiagrams, e => e.Node.Name == "order-approval.bpmn");
            Assert.DoesNotContain(flatDiagrams, e => e.Node.Name == "README.md");

            var quick = WorkspaceScanner.QuickOpenMatches(scan.RootNode, "order");
            Assert.NotEmpty(quick);
            Assert.Equal("order-approval.bpmn", quick[0].Node.Name);
        }
        finally
        {
            Directory.Delete(root, recursive: true);
        }
    }

    [Fact]
    public void DiagramSourceNavigator_And_BpmnSupport_WorkCorrectly()
    {
        var erCode = TemplateStore.FactoryBuiltIns.First(t => t.Id == "er").Code;
        var hit = new DiagramHitContext
        {
            RawSourceLine = 5,
            ClickedText = "email : varchar(255)",
            GroupTexts = ["users", "email : varchar(255)"]
        };
        var loc = DiagramSourceNavigator.Resolve(hit, erCode);
        Assert.NotNull(loc);
        Assert.True(loc!.Line >= 8);

        Assert.Equal(DiagramDocumentMode.Bpmn, BpmnSupport.DetectMode("test.xml", TemplateStore.BlankBpmnTemplateCode));
        Assert.Null(BpmnXmlValidator.Validate(TemplateStore.BlankBpmnTemplateCode));

        var badXml = "<?xml version=\"1.0\"?>\n<bpmn:definitions xmlns:bpmn=\"http://www.omg.org/spec/BPMN/20100524/MODEL\">\n<bpmn:process id=\"P1\">\n<bpmn:startEvent id=\"S1\">\n</bpmn:process>\n</bpmn:definitions>";
        var badErr = BpmnXmlValidator.Validate(badXml);
        Assert.NotNull(badErr);
        Assert.True(badErr!.Line >= 4);

        var wrongRoot = BpmnXmlValidator.Validate("<project><name>Demo</name></project>");
        Assert.NotNull(wrongRoot);
        Assert.Contains("definitions", wrongRoot!.Message);

        var bpmnProc = TemplateStore.FactoryBuiltIns.First(t => t.Id == "bpmn-process").Code;
        var line = BpmnSourceNavigator.ResolveLine("Activity_ReviewOrder", bpmnProc);
        Assert.NotNull(line);
        Assert.True(line > 5);

        // Process indexer & cross-file resolution
        var commentXml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <bpmn:definitions xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL">
          <!-- <bpmn:process id="CommentedOut" name="Ignored" /> -->
          <bpmn:process id="Process_OrderApproval" name="Order &amp; Pay" isExecutable="false" />
        </bpmn:definitions>
        """;
        var extracted = BpmnProcessIndexer.ExtractProcesses(commentXml);
        Assert.Single(extracted);
        Assert.Equal("Process_OrderApproval", extracted[0].Id);
        Assert.Equal("Order & Pay", extracted[0].Name);

        var idxRoot = Path.Combine(Path.GetTempPath(), $"TopographBpmnIndex-{Guid.NewGuid()}");
        var subDir = Path.Combine(idxRoot, "sub");
        Directory.CreateDirectory(subDir);
        try
        {
            var parentFile = Path.Combine(idxRoot, "parent.bpmn");
            var childFile = Path.Combine(subDir, "child.bpmn");
            File.WriteAllText(parentFile, commentXml);
            File.WriteAllText(childFile, TemplateStore.BlankBpmnTemplateCode.Replace("id=\"Process_1\"", "id=\"Process_ChildSubflow\""));

            var scan = WorkspaceScanner.Scan(idxRoot);
            Assert.NotNull(scan.BpmnProcessIndex);
            var resolved = BpmnProcessIndexer.Resolve("Process_ChildSubflow", scan.BpmnProcessIndex);
            Assert.NotNull(resolved);
            Assert.Equal(WorkspaceScanner.CanonicalPath(childFile), resolved!.CanonicalPath);

            var tieBucket = new Dictionary<string, IReadOnlyList<BpmnProcessIndexEntry>>
            {
                ["Dup_Proc"] =
                [
                    new BpmnProcessIndexEntry("Dup_Proc", null, parentFile, WorkspaceScanner.CanonicalPath(parentFile)),
                    new BpmnProcessIndexEntry("Dup_Proc", null, Path.Combine(subDir, "local.bpmn"), WorkspaceScanner.CanonicalPath(Path.Combine(subDir, "local.bpmn")))
                ]
            };
            var localHit = BpmnProcessIndexer.Resolve("Dup_Proc", tieBucket, subDir);
            Assert.Equal("local.bpmn", Path.GetFileName(localHit?.FilePath));
        }
        finally
        {
            Directory.Delete(idxRoot, recursive: true);
        }
    }

    [Fact]
    public async Task LiveRender_HighResJpegExport_And_Cli_WorkEndToEnd()
    {
        await using var service = new PlantUmlRenderService();
        var seq = TemplateStore.FactoryBuiltIns.First(t => t.Id == "sequence").Code;

        var svgRes = await service.RenderSvgAsync(seq);
        Assert.Null(svgRes.SyntaxError);
        Assert.Contains("<svg", svgRes.SvgString);
        Assert.True(svgRes.DiagramWidth > 50 && svgRes.DiagramHeight > 50);

        var broken = "' Comment 1\n' Comment 2\n@startuml\nAlice -> Bob : OK\ninvalid_unknown_token_xyz ???\n@enduml";
        var errRes = await service.RenderSvgAsync(broken);
        Assert.NotNull(errRes.SyntaxError);
        Assert.Equal(5, errRes.SyntaxError!.Line);

        var jpeg = await service.ExportHighResJpegAsync(
            seq,
            svgRes.DiagramWidth,
            new JpegExportOptions
            {
                SizingMode = new JpegSizingMode.CustomPixelWidth(1400),
                Quality = 0.95,
                BackgroundColorHex = "#FFFFFF"
            });
        Assert.True(jpeg.JpegData.Length > 5_000);
        Assert.Equal(0xFF, jpeg.JpegData[0]);
        Assert.Equal(0xD8, jpeg.JpegData[1]);
        Assert.InRange(jpeg.PixelWidth, 1300, 1500);

        using var decoded = Image.Load<Rgba32>(jpeg.JpegData);
        Assert.Equal(jpeg.EffectiveDpi, (int)Math.Round(decoded.Metadata.HorizontalResolution));
        var corner = decoded[0, 0];
        Assert.True(corner.R >= 248 && corner.G >= 248 && corner.B >= 248);

        var tempDir = Path.Combine(Path.GetTempPath(), $"TopographCliTests-{Guid.NewGuid()}");
        Directory.CreateDirectory(tempDir);
        try
        {
            var pumlPath = Path.Combine(tempDir, "demo.puml");
            var pngOut = Path.Combine(tempDir, "demo.png");
            File.WriteAllText(pumlPath, "@startuml\nAlice -> Bob : Hi\n@enduml", Encoding.UTF8);

            Assert.Equal(0, await TopographCli.RunAsync(["render", "-i", pumlPath, "-o", pngOut, "--scale", "2", "--json"]));
            Assert.True(File.Exists(pngOut));
            var pngBytes = File.ReadAllBytes(pngOut);
            Assert.Equal(0x89, pngBytes[0]);

            Assert.Equal(0, await TopographCli.RunAsync(["validate", pumlPath, "--json"]));
            Assert.Equal(2, await TopographCli.RunAsync(["validate", "--code", broken, "--json"]));

            var bpmnPath = Path.Combine(tempDir, "flow.bpmn");
            File.WriteAllText(bpmnPath, TemplateStore.BlankBpmnTemplateCode, Encoding.UTF8);
            Assert.Equal(0, await TopographCli.RunAsync(["validate", bpmnPath, "--json"]));
        }
        finally
        {
            Directory.Delete(tempDir, recursive: true);
        }
    }
}
