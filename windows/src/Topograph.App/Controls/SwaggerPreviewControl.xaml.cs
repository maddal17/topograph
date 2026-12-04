using System.IO;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Web.WebView2.Core;
using Topograph.App.ViewModels;

namespace Topograph.App.Controls;

public partial class SwaggerPreviewControl : UserControl
{
    private const string VirtualHost = "topograph-swagger.local";
    private bool _isInitialized;
    private bool _isLoaded;
    private ulong _lastRevision = ulong.MaxValue;
    private string _lastDocIdentity = string.Empty;
    private int _lastZoom = 100;
    private CanvasBackdrop _lastBackdrop = CanvasBackdrop.Light;
    private Guid _lastReloadNonce;

    private string _pendingSpecText = string.Empty;
    private string? _pendingDocumentPath;
    private string _pendingDocIdentity = string.Empty;
    private ulong _pendingRevision;
    private int _pendingZoom = 100;
    private CanvasBackdrop _pendingBackdrop = CanvasBackdrop.Light;

    public event Action<int, int, string?>? Rendered;
    public event Action<int, string>? ErrorOccurred;
    public event Action<int>? ZoomChangedFromViewport;

    public SwaggerPreviewControl()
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

            WebView.CoreWebView2.Settings.AreDefaultContextMenusEnabled = true;
            WebView.CoreWebView2.Settings.AreDevToolsEnabled = true;
            WebView.CoreWebView2.WebMessageReceived += OnWebMessageReceived;
            WebView.NavigationCompleted += OnNavigationCompleted;

            var swaggerDir = ResolveSwaggerResourceDir();
            if (swaggerDir is not null)
            {
                WebView.CoreWebView2.SetVirtualHostNameToFolderMapping(
                    VirtualHost,
                    swaggerDir,
                    CoreWebView2HostResourceAccessKind.Allow);
                WebView.CoreWebView2.AddWebResourceRequestedFilter($"https://{VirtualHost}/spec*", CoreWebView2WebResourceContext.All);
                WebView.CoreWebView2.WebResourceRequested += OnWebResourceRequested;
                WebView.Source = new Uri($"https://{VirtualHost}/swagger.html");
            }
            else
            {
                FallbackBanner.Visibility = Visibility.Visible;
                FallbackMessage.Text = "Bundled Swagger / OpenAPI preview resources were not found.";
            }
        }
        catch (Exception ex)
        {
            FallbackBanner.Visibility = Visibility.Visible;
            FallbackMessage.Text = $"WebView2 initialization failed: {ex.Message}";
        }
    }

    public void UpdateState(
        string specText,
        string? documentPath,
        string docIdentity,
        ulong revision,
        int zoomPercent,
        CanvasBackdrop backdrop,
        Guid reloadNonce)
    {
        bool switchedDoc = _lastDocIdentity != docIdentity;
        bool revChanged = _lastRevision != revision;

        _pendingSpecText = specText ?? string.Empty;
        _pendingDocumentPath = documentPath;
        _pendingDocIdentity = docIdentity;
        _pendingRevision = revision;

        if (_lastBackdrop != backdrop)
        {
            _lastBackdrop = backdrop;
            _pendingBackdrop = backdrop;
            ApplyBackdrop(backdrop);
        }

        if (_lastZoom != zoomPercent)
        {
            _lastZoom = zoomPercent;
            _pendingZoom = zoomPercent;
            ApplyZoom(zoomPercent);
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

        if (switchedDoc || revChanged)
        {
            _lastDocIdentity = docIdentity;
            _lastRevision = revision;
            LoadSpec();
        }
    }

    private void OnNavigationCompleted(object? sender, CoreWebView2NavigationCompletedEventArgs e)
    {
        _isLoaded = true;
        ApplyBackdrop(_pendingBackdrop);
        ApplyZoom(_pendingZoom);
        if (!string.IsNullOrEmpty(_pendingDocIdentity))
        {
            LoadSpec();
        }
    }

    private void LoadSpec()
    {
        if (!_isLoaded) return;
        var isYaml = IsYamlSpec(_pendingDocumentPath, _pendingSpecText);
        var url = isYaml
            ? $"https://{VirtualHost}/spec.yaml?rev={_pendingRevision}"
            : $"https://{VirtualHost}/spec.json?rev={_pendingRevision}";
        _ = WebView.ExecuteScriptAsync($"window.loadSpecFromURL('{url}');");
    }

    private void ApplyBackdrop(CanvasBackdrop backdrop)
    {
        if (!_isLoaded) return;
        _ = WebView.ExecuteScriptAsync($"window.setBackdrop('{backdrop.ToString().ToLowerInvariant()}');");
    }

    private void ApplyZoom(int zoom)
    {
        int clamped = Math.Clamp(zoom, 25, 250);
        if (_isLoaded)
        {
            WebView.ZoomFactor = clamped / 100.0;
            _ = WebView.ExecuteScriptAsync($"window.syncZoomState({clamped});");
        }
    }

    private void OnWebResourceRequested(object? sender, CoreWebView2WebResourceRequestedEventArgs e)
    {
        if (WebView.CoreWebView2 is null) return;
        if (!Uri.TryCreate(e.Request.Uri, UriKind.Absolute, out var uri)) return;
        if (!uri.AbsolutePath.StartsWith("/spec", StringComparison.OrdinalIgnoreCase)) return;

        var mime = uri.AbsolutePath.EndsWith(".yaml", StringComparison.OrdinalIgnoreCase)
            ? "text/yaml; charset=utf-8"
            : "application/json; charset=utf-8";
        var ms = new MemoryStream(Encoding.UTF8.GetBytes(_pendingSpecText ?? string.Empty));
        e.Response = WebView.CoreWebView2.Environment.CreateWebResourceResponse(
            ms,
            200,
            "OK",
            $"Content-Type: {mime}\r\nCache-Control: no-store");
    }

    private void OnWebMessageReceived(object? sender, CoreWebView2WebMessageReceivedEventArgs e)
    {
        try
        {
            using var doc = JsonDocument.Parse(e.WebMessageAsJson);
            var root = doc.RootElement;
            var type = root.GetProperty("type").GetString();
            if (type == "swaggerRendered" && root.TryGetProperty("payload", out var payload))
            {
                int ms = payload.TryGetProperty("durationMs", out var msEl) ? msEl.GetInt32() : 1;
                int endpoints = payload.TryGetProperty("endpointCount", out var epEl) ? epEl.GetInt32() : 0;
                string? title = payload.TryGetProperty("title", out var tEl) && tEl.ValueKind == JsonValueKind.String
                    ? tEl.GetString()
                    : null;
                Rendered?.Invoke(ms, endpoints, title);
            }
            else if (type == "swaggerError" && root.TryGetProperty("payload", out var errPayload))
            {
                int line = errPayload.TryGetProperty("line", out var lineEl) ? lineEl.GetInt32() : 1;
                string msg = errPayload.TryGetProperty("message", out var msgEl) ? (msgEl.GetString() ?? "Parse error") : "Parse error";
                ErrorOccurred?.Invoke(line, msg);
            }
            else if (type == "zoomChanged" && root.TryGetProperty("payload", out var zEl))
            {
                int val = zEl.GetInt32();
                _lastZoom = val;
                ApplyZoom(val);
                ZoomChangedFromViewport?.Invoke(val);
            }
        }
        catch { }
    }

    private static bool IsYamlSpec(string? path, string content)
    {
        var ext = Path.GetExtension(path ?? string.Empty).TrimStart('.').ToLowerInvariant();
        if (ext is "yaml" or "yml") return true;
        var trimmed = (content ?? string.Empty).TrimStart();
        return !trimmed.StartsWith('{') && !trimmed.StartsWith('[');
    }

    private static string? ResolveSwaggerResourceDir()
    {
        var baseDir = AppContext.BaseDirectory;
        string[] candidates =
        [
            Path.Combine(baseDir, "Resources", "swagger"),
            Path.GetFullPath(Path.Combine(baseDir, "..", "..", "..", "..", "..", "shared", "swagger"))
        ];
        return candidates.FirstOrDefault(d => File.Exists(Path.Combine(d, "swagger.html")));
    }
}
