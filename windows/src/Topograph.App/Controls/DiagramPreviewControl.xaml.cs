using System.Diagnostics;
using System.IO;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Web.WebView2.Core;
using Topograph.App.ViewModels;
using Topograph.Core;

namespace Topograph.App.Controls;

public partial class DiagramPreviewControl : UserControl
{
    private const string VirtualHost = "topograph-plantuml.local";
    private bool _isInitialized;
    private bool _isLoaded;
    private string _lastSvg = string.Empty;
    private int _lastZoom = 100;
    private CanvasBackdrop _lastBackdrop = CanvasBackdrop.Light;
    private Guid _lastZoomFitNonce;
    private Guid _lastReloadNonce;

    private string _pendingSvg = string.Empty;
    private int _pendingZoom = 100;
    private CanvasBackdrop _pendingBackdrop = CanvasBackdrop.Light;

    public Func<DiagramHitContext, DiagramSourceLocation?>? ResolveHit { get; set; }
    public event Action<DiagramSourceLocation>? NavigateToLocationRequested;
    public event Action? ReloadRequested;
    public event Action? ZoomToFitRequested;
    public event Action? ResetZoomRequested;
    public event Action? CopyJpegRequested;
    public event Action? ExportJpegRequested;
    public event Action<int>? ZoomChangedFromViewport;

    public DiagramPreviewControl()
    {
        InitializeComponent();
        Loaded += OnLoaded;
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        if (_isInitialized) return;
        _isInitialized = true;

        try
        {
            var userData = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "Topograph",
                "WebView2");
            Directory.CreateDirectory(userData);

            var env = await CoreWebView2Environment.CreateAsync(null, userData);
            await WebView.EnsureCoreWebView2Async(env);

            WebView.CoreWebView2.Settings.AreDefaultContextMenusEnabled = false;
            WebView.CoreWebView2.Settings.AreDevToolsEnabled = true;
            WebView.CoreWebView2.WebMessageReceived += OnWebMessageReceived;
            WebView.CoreWebView2.NavigationStarting += OnNavigationStarting;
            WebView.CoreWebView2.NewWindowRequested += OnNewWindowRequested;
            WebView.NavigationCompleted += OnNavigationCompleted;

            var plantUmlDir = ResolvePlantUmlResourceDir();
            if (plantUmlDir is not null)
            {
                WebView.CoreWebView2.SetVirtualHostNameToFolderMapping(
                    VirtualHost,
                    plantUmlDir,
                    CoreWebView2HostResourceAccessKind.Allow);
                WebView.Source = new Uri($"https://{VirtualHost}/viewport.html");
            }
            else
            {
                FallbackBanner.Visibility = Visibility.Visible;
                FallbackMessage.Text = "Bundled PlantUML viewport.html resource was not found.";
            }
        }
        catch (Exception ex)
        {
            FallbackBanner.Visibility = Visibility.Visible;
            FallbackMessage.Text = $"WebView2 initialization failed: {ex.Message}";
        }
    }

    public void UpdateState(string svg, int zoomPercent, CanvasBackdrop backdrop, Guid zoomFitNonce, Guid reloadNonce)
    {
        if (_lastSvg != svg)
        {
            _lastSvg = svg;
            _pendingSvg = svg;
            ApplySvg(svg);
        }
        if (_lastZoom != zoomPercent)
        {
            _lastZoom = zoomPercent;
            _pendingZoom = zoomPercent;
            ApplyZoom(zoomPercent);
        }
        if (_lastBackdrop != backdrop)
        {
            _lastBackdrop = backdrop;
            _pendingBackdrop = backdrop;
            ApplyBackdrop(backdrop);
        }
        if (_lastZoomFitNonce != zoomFitNonce)
        {
            _lastZoomFitNonce = zoomFitNonce;
            if (_isLoaded) _ = WebView.ExecuteScriptAsync("window.zoomToFit();");
        }
        if (_lastReloadNonce != reloadNonce)
        {
            _lastReloadNonce = reloadNonce;
            if (_isInitialized && WebView.CoreWebView2 is not null)
            {
                _isLoaded = false;
                WebView.CoreWebView2.Reload();
            }
        }
    }

    private void OnNavigationCompleted(object? sender, CoreWebView2NavigationCompletedEventArgs e)
    {
        _isLoaded = true;
        ApplyBackdrop(_pendingBackdrop);
        if (!string.IsNullOrEmpty(_pendingSvg)) ApplySvg(_pendingSvg);
        if (_pendingZoom != 100) ApplyZoom(_pendingZoom);
    }

    private void ApplySvg(string svg)
    {
        if (!_isLoaded) return;
        var b64 = Convert.ToBase64String(Encoding.UTF8.GetBytes(svg ?? string.Empty));
        _ = WebView.ExecuteScriptAsync($"window.setSVG('{b64}');");
    }

    private void ApplyZoom(int zoom)
    {
        if (!_isLoaded) return;
        _ = WebView.ExecuteScriptAsync($"window.setZoom({zoom});");
    }

    private void ApplyBackdrop(CanvasBackdrop backdrop)
    {
        if (!_isLoaded) return;
        _ = WebView.ExecuteScriptAsync($"window.setBackdrop('{backdrop.ToString().ToLowerInvariant()}');");
    }

    private void OnWebMessageReceived(object? sender, CoreWebView2WebMessageReceivedEventArgs e)
    {
        try
        {
            using var doc = JsonDocument.Parse(e.WebMessageAsJson);
            var root = doc.RootElement;
            var type = root.GetProperty("type").GetString();
            if (type == "zoomChanged")
            {
                int val = root.GetProperty("payload").GetInt32();
                _lastZoom = val;
                ZoomChangedFromViewport?.Invoke(val);
            }
            else if (type == "contextMenuRequested")
            {
                var payload = root.GetProperty("payload");
                ShowNativeContextMenu(payload);
            }
            else if (type == "openExternalURL"
                && root.TryGetProperty("payload", out var urlEl)
                && urlEl.ValueKind == JsonValueKind.String)
            {
                OpenExternalUrlIfSafe(urlEl.GetString());
            }
        }
        catch { }
    }

    private void OnNavigationStarting(object? sender, CoreWebView2NavigationStartingEventArgs e)
    {
        if (Uri.TryCreate(e.Uri, UriKind.Absolute, out var uri)
            && !string.Equals(uri.Host, VirtualHost, StringComparison.OrdinalIgnoreCase)
            && OpenExternalUrlIfSafe(e.Uri))
        {
            e.Cancel = true;
        }
    }

    private void OnNewWindowRequested(object? sender, CoreWebView2NewWindowRequestedEventArgs e)
    {
        if (OpenExternalUrlIfSafe(e.Uri))
        {
            e.Handled = true;
        }
    }

    private static bool OpenExternalUrlIfSafe(string? raw)
    {
        if (string.IsNullOrWhiteSpace(raw)) return false;
        if (!Uri.TryCreate(raw.Trim(), UriKind.Absolute, out var uri)) return false;
        if (uri.Scheme is not ("http" or "https" or "mailto")) return false;
        try
        {
            Process.Start(new ProcessStartInfo(uri.AbsoluteUri) { UseShellExecute = true });
            return true;
        }
        catch
        {
            return false;
        }
    }

    private void ShowNativeContextMenu(JsonElement payload)
    {
        var hit = new DiagramHitContext();
        if (payload.TryGetProperty("hit", out var hitEl) && hitEl.ValueKind == JsonValueKind.Object)
        {
            if (hitEl.TryGetProperty("rawSourceLine", out var rl) && rl.ValueKind == JsonValueKind.Number)
                hit.RawSourceLine = rl.GetInt32();
            if (hitEl.TryGetProperty("qualifiedName", out var qn) && qn.ValueKind == JsonValueKind.String)
                hit.QualifiedName = qn.GetString();
            if (hitEl.TryGetProperty("clickedText", out var ct) && ct.ValueKind == JsonValueKind.String)
                hit.ClickedText = ct.GetString();
            if (hitEl.TryGetProperty("elementClass", out var ec) && ec.ValueKind == JsonValueKind.String)
                hit.ElementClass = ec.GetString();
            if (hitEl.TryGetProperty("groupTexts", out var gt) && gt.ValueKind == JsonValueKind.Array)
            {
                foreach (var item in gt.EnumerateArray())
                {
                    if (item.ValueKind == JsonValueKind.String && item.GetString() is { } s)
                        hit.GroupTexts.Add(s);
                }
            }
        }

        var location = ResolveHit?.Invoke(hit);
        var menu = new ContextMenu();
        if (location is not null)
        {
            var goItem = new MenuItem { Header = $"Go to \u201C{location.DisplayLabel}\u201D (Line {location.Line})" };
            goItem.Click += (_, _) => NavigateToLocationRequested?.Invoke(location);
            menu.Items.Add(goItem);
        }
        else
        {
            menu.Items.Add(new MenuItem { Header = "Go to Code (Right-click an item)", IsEnabled = false });
        }

        menu.Items.Add(new Separator());
        var reload = new MenuItem { Header = "Reload Diagram" };
        reload.Click += (_, _) => ReloadRequested?.Invoke();
        menu.Items.Add(reload);

        var fit = new MenuItem { Header = "Zoom to Fit" };
        fit.Click += (_, _) => ZoomToFitRequested?.Invoke();
        menu.Items.Add(fit);

        var actual = new MenuItem { Header = "Actual Size (100%)" };
        actual.Click += (_, _) => ResetZoomRequested?.Invoke();
        menu.Items.Add(actual);

        menu.Items.Add(new Separator());
        var copy = new MenuItem { Header = "Copy JPEG to Clipboard" };
        copy.Click += (_, _) => CopyJpegRequested?.Invoke();
        menu.Items.Add(copy);

        var export = new MenuItem { Header = "Export High-Res JPEG\u2026" };
        export.Click += (_, _) => ExportJpegRequested?.Invoke();
        menu.Items.Add(export);

        menu.PlacementTarget = WebView;
        menu.IsOpen = true;
    }

    private static string? ResolvePlantUmlResourceDir()
    {
        var baseDir = AppContext.BaseDirectory;
        string[] candidates =
        [
            Path.Combine(baseDir, "Resources", "plantuml"),
            Path.GetFullPath(Path.Combine(baseDir, "..", "..", "..", "..", "..", "shared", "plantuml"))
        ];
        return candidates.FirstOrDefault(d => File.Exists(Path.Combine(d, "viewport.html")));
    }
}
