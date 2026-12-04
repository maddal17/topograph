using System.IO;
using System.Text;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using Microsoft.Web.WebView2.Core;
using Topograph.App.ViewModels;
using Topograph.Core;

namespace Topograph.App.Controls;

public partial class MarkdownPreviewControl : UserControl
{
    private const string VirtualHost = "topograph-markdown.local";
    private bool _isInitialized;
    private bool _isLoaded;
    private ulong _lastRevision = ulong.MaxValue;
    private string _lastDocIdentity = string.Empty;
    private int _lastZoom = 100;
    private CanvasBackdrop _lastBackdrop = CanvasBackdrop.Light;
    private Guid _lastReloadNonce;

    private string _pendingMarkdown = string.Empty;
    private string? _pendingDocumentPath;
    private string _pendingDocIdentity = string.Empty;
    private ulong _pendingRevision;
    private int _pendingZoom = 100;
    private CanvasBackdrop _pendingBackdrop = CanvasBackdrop.Light;

    public event Action<int, int>? Rendered;
    public event Action<int>? ZoomChangedFromViewport;

    public MarkdownPreviewControl()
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

            var mdDir = ResolveMarkdownResourceDir();
            if (mdDir is not null)
            {
                WebView.CoreWebView2.SetVirtualHostNameToFolderMapping(
                    VirtualHost,
                    mdDir,
                    CoreWebView2HostResourceAccessKind.Allow);
                WebView.CoreWebView2.AddWebResourceRequestedFilter($"https://{VirtualHost}/doc.md*", CoreWebView2WebResourceContext.All);
                WebView.CoreWebView2.AddWebResourceRequestedFilter($"https://{VirtualHost}/doc-asset/*", CoreWebView2WebResourceContext.All);
                WebView.CoreWebView2.WebResourceRequested += OnWebResourceRequested;
                WebView.Source = new Uri($"https://{VirtualHost}/markdown.html");
            }
            else
            {
                FallbackBanner.Visibility = Visibility.Visible;
                FallbackMessage.Text = "Bundled Markdown preview resources were not found.";
            }
        }
        catch (Exception ex)
        {
            FallbackBanner.Visibility = Visibility.Visible;
            FallbackMessage.Text = $"WebView2 initialization failed: {ex.Message}";
        }
    }

    public void UpdateState(
        string markdown,
        string? documentPath,
        string docIdentity,
        ulong revision,
        int zoomPercent,
        CanvasBackdrop backdrop,
        Guid reloadNonce)
    {
        bool switchedDoc = _lastDocIdentity != docIdentity;
        bool revChanged = _lastRevision != revision;

        _pendingMarkdown = markdown ?? string.Empty;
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
            LoadDocument(preserveScroll: !switchedDoc);
        }
    }

    private void OnNavigationCompleted(object? sender, CoreWebView2NavigationCompletedEventArgs e)
    {
        _isLoaded = true;
        ApplyBackdrop(_pendingBackdrop);
        ApplyZoom(_pendingZoom);
        if (!string.IsNullOrEmpty(_pendingDocIdentity))
        {
            LoadDocument(preserveScroll: false);
        }
    }

    private void LoadDocument(bool preserveScroll)
    {
        if (!_isLoaded) return;
        var url = $"https://{VirtualHost}/doc.md?rev={_pendingRevision}";
        var preserve = preserveScroll ? "true" : "false";
        _ = WebView.ExecuteScriptAsync($"window.loadMarkdownFromURL('{url}', {preserve});");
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

        var path = uri.AbsolutePath;
        if (path.StartsWith("/doc.md", StringComparison.OrdinalIgnoreCase))
        {
            var ms = new MemoryStream(Encoding.UTF8.GetBytes(_pendingMarkdown ?? string.Empty));
            e.Response = WebView.CoreWebView2.Environment.CreateWebResourceResponse(
                ms,
                200,
                "OK",
                "Content-Type: text/markdown; charset=utf-8\r\nCache-Control: no-store");
            return;
        }

        if (path.StartsWith("/doc-asset/", StringComparison.OrdinalIgnoreCase) && !string.IsNullOrEmpty(_pendingDocumentPath))
        {
            var rel = Uri.UnescapeDataString(path["/doc-asset/".Length..]).TrimStart('/');
            if (rel.Length == 0) return;

            var baseDir = Path.GetDirectoryName(Path.GetFullPath(_pendingDocumentPath));
            if (string.IsNullOrEmpty(baseDir)) return;

            var resolved = Path.GetFullPath(Path.Combine(baseDir, rel.Replace('/', Path.DirectorySeparatorChar)));
            var canonBase = WorkspaceScanner.CanonicalPath(baseDir);
            var canonTarget = WorkspaceScanner.CanonicalPath(resolved);
            var sep = canonBase.EndsWith(Path.DirectorySeparatorChar) ? string.Empty : Path.DirectorySeparatorChar.ToString();
            if (!canonTarget.StartsWith(canonBase + sep, StringComparison.OrdinalIgnoreCase) || !File.Exists(resolved))
            {
                return;
            }

            try
            {
                var bytes = File.ReadAllBytes(resolved);
                var mime = MimeTypeForExtension(Path.GetExtension(resolved));
                e.Response = WebView.CoreWebView2.Environment.CreateWebResourceResponse(
                    new MemoryStream(bytes),
                    200,
                    "OK",
                    $"Content-Type: {mime}\r\nCache-Control: no-store");
            }
            catch { }
        }
    }

    private void OnWebMessageReceived(object? sender, CoreWebView2WebMessageReceivedEventArgs e)
    {
        try
        {
            using var doc = JsonDocument.Parse(e.WebMessageAsJson);
            var root = doc.RootElement;
            var type = root.GetProperty("type").GetString();
            if (type == "markdownRendered" && root.TryGetProperty("payload", out var payload))
            {
                int ms = payload.TryGetProperty("durationMs", out var msEl) ? msEl.GetInt32() : 1;
                int words = payload.TryGetProperty("wordCount", out var wEl) ? wEl.GetInt32() : 0;
                Rendered?.Invoke(ms, words);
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

    private static string MimeTypeForExtension(string ext) => ext.TrimStart('.').ToLowerInvariant() switch
    {
        "png" => "image/png",
        "jpg" or "jpeg" => "image/jpeg",
        "gif" => "image/gif",
        "webp" => "image/webp",
        "svg" => "image/svg+xml",
        "bmp" => "image/bmp",
        _ => "application/octet-stream"
    };

    private static string? ResolveMarkdownResourceDir()
    {
        var baseDir = AppContext.BaseDirectory;
        string[] candidates =
        [
            Path.Combine(baseDir, "Resources", "markdown"),
            Path.GetFullPath(Path.Combine(baseDir, "..", "..", "..", "..", "..", "shared", "markdown"))
        ];
        return candidates.FirstOrDefault(d => File.Exists(Path.Combine(d, "markdown.html")));
    }
}
