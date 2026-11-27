using System.Windows;

namespace Topograph.App;

public partial class App : Application
{
    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        var initialPath = e.Args.Length > 0 ? e.Args[0] : null;
        var window = new MainWindow(initialPath);
        MainWindow = window;
        window.Show();
    }
}
