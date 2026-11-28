using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using Topograph.App.ViewModels;
using Topograph.Core;

namespace Topograph.App.Controls;

public partial class FolderSidebarControl : UserControl
{
    private StudioViewModel? _vm;
    private bool _isUpdatingSelection;

    public FolderSidebarControl()
    {
        InitializeComponent();
    }

    public void Bind(StudioViewModel viewModel)
    {
        _vm = viewModel;
        GitSidebar.Bind(viewModel);
        _vm.VisibleWorkspaceEntries.CollectionChanged += (_, _) => RebuildRows();
        _vm.GitStateChanged += RefreshHeaderAndRows;
        _vm.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName is nameof(StudioViewModel.WorkspaceFolderPath)
                or nameof(StudioViewModel.WorkspaceScanResult)
                or nameof(StudioViewModel.HasAnyUnsavedChanges)
                or nameof(StudioViewModel.UnsavedBufferCount)
                or nameof(StudioViewModel.FocusedTreeEntryId)
                or nameof(StudioViewModel.FilterPlantUmlOnly)
                or nameof(StudioViewModel.IsCompareModeActive)
                or nameof(StudioViewModel.CompareBaseDescriptor)
                or nameof(StudioViewModel.SidebarTab)
                or nameof(StudioViewModel.IsGitRepository)
                or nameof(StudioViewModel.GitWorkingChangesCount))
            {
                RefreshHeaderAndRows();
            }
        };
        RefreshHeaderAndRows();
    }

    private void RefreshHeaderAndRows()
    {
        if (_vm is null) return;

        bool hasFolder = _vm.WorkspaceFolderPath is not null;
        WorkspacePanel.Visibility = hasFolder ? Visibility.Visible : Visibility.Collapsed;
        EmptyStatePanel.Visibility = hasFolder ? Visibility.Collapsed : Visibility.Visible;

        bool isGitTab = _vm.SidebarTab == SidebarTab.Git;
        FilesTabContentGrid.Visibility = isGitTab ? Visibility.Collapsed : Visibility.Visible;
        GitSidebar.Visibility = isGitTab ? Visibility.Visible : Visibility.Collapsed;

        FilesTabBtn.SetResourceReference(Control.ForegroundProperty, !isGitTab ? "AccentBrush" : "SecondaryTextBrush");
        FilesTabBtn.FontWeight = !isGitTab ? FontWeights.Bold : FontWeights.Normal;
        GitTabText.SetResourceReference(TextBlock.ForegroundProperty, isGitTab ? "AccentBrush" : "SecondaryTextBrush");
        GitTabText.FontWeight = isGitTab ? FontWeights.Bold : FontWeights.Normal;

        int gitChanges = _vm.IsGitRepository ? _vm.GitWorkingChangesCount : 0;
        GitTabBadge.Visibility = gitChanges > 0 ? Visibility.Visible : Visibility.Collapsed;
        GitTabBadgeText.Text = gitChanges.ToString();

        SaveButton.IsEnabled = _vm.HasAnyUnsavedChanges;
        SaveButtonLabel.Text = _vm.UnsavedBufferCount > 1 ? $"Save All ({_vm.UnsavedBufferCount})" : "Save";

        if (hasFolder && _vm.WorkspaceFolderPath is { } wsPath)
        {
            WorkspaceNameText.Text = Path.GetFileName(wsPath);
            if (_vm.WorkspaceScanResult is { } scan)
            {
                FooterStatsText.Text = $"{scan.PlantUmlFiles} diagrams • {scan.TotalFiles} files";
            }
        }
        FilterDiagramsToggle.IsChecked = _vm.FilterPlantUmlOnly;
        RebuildRows();
    }

    private void RebuildRows()
    {
        if (_vm is null) return;
        _isUpdatingSelection = true;
        TreeListBox.Items.Clear();

        var collidingPaths = CollidingStemPaths(_vm.WorkspaceScanResult?.RootNode);
        foreach (var entry in _vm.VisibleWorkspaceEntries)
        {
            var item = CreateRowItem(entry, collidingPaths);
            TreeListBox.Items.Add(item);
            if (_vm.FocusedTreeEntryId == entry.Id)
            {
                TreeListBox.SelectedItem = item;
                TreeListBox.ScrollIntoView(item);
            }
        }
        _isUpdatingSelection = false;
    }

    private static HashSet<string> CollidingStemPaths(FileTreeNode? root)
    {
        var collisions = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        if (root is null) return collisions;

        void Visit(FileTreeNode dir)
        {
            var groups = new Dictionary<string, List<string>>(StringComparer.OrdinalIgnoreCase);
            foreach (var child in dir.Children)
            {
                if (child.IsDirectory)
                {
                    Visit(child);
                }
                else if (child.IsDiagramFile)
                {
                    var stem = Path.GetFileNameWithoutExtension(child.Name);
                    if (!groups.TryGetValue(stem, out var list))
                    {
                        list = [];
                        groups[stem] = list;
                    }
                    list.Add(child.Id);
                }
            }

            foreach (var ids in groups.Values)
            {
                if (ids.Count > 1)
                {
                    foreach (var id in ids) collisions.Add(id);
                }
            }
        }

        Visit(root);
        return collisions;
    }

    private ListBoxItem CreateRowItem(FlatTreeEntry entry, HashSet<string> collidingPaths)
    {
        var panel = new DockPanel
        {
            Margin = new Thickness(5 + entry.Depth * 10, 2, 4, 2)
        };

        var node = entry.Node;
        bool isDirty = _vm is not null && (node.IsDirectory
            ? (!entry.IsExpanded && _vm.DirectoryHasUnsavedChanges(node))
            : _vm.HasUnsavedChanges(node.Id));

        if (node.IsDirectory && !entry.IsExpanded && node.PlantUmlDescendantCount > 0)
        {
            var countText = new TextBlock
            {
                Text = node.PlantUmlDescendantCount.ToString(),
                FontFamily = new FontFamily("Cascadia Mono, Consolas"),
                FontSize = 10,
                Margin = new Thickness(4, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center
            };
            countText.SetResourceReference(TextBlock.ForegroundProperty, "TertiaryTextBrush");
            DockPanel.SetDock(countText, Dock.Right);
            panel.Children.Add(countText);
        }

        bool isCompareBase = _vm is not null && _vm.IsCompareModeActive && _vm.CompareBaseDescriptor?.CanonicalPath == node.Id;
        if (isCompareBase)
        {
            var baseBadge = new Border
            {
                CornerRadius = new CornerRadius(3),
                Padding = new Thickness(4, 1, 4, 1),
                Margin = new Thickness(4, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center
            };
            baseBadge.SetResourceReference(Border.BorderBrushProperty, "AccentDangerBrush");
            baseBadge.BorderThickness = new Thickness(1);
            var baseTxt = new TextBlock
            {
                Text = "BASE",
                FontFamily = new FontFamily("Cascadia Mono, Consolas"),
                FontSize = 8.5,
                FontWeight = FontWeights.Bold
            };
            baseTxt.SetResourceReference(TextBlock.ForegroundProperty, "AccentDangerBrush");
            baseBadge.Child = baseTxt;
            DockPanel.SetDock(baseBadge, Dock.Right);
            panel.Children.Add(baseBadge);
        }

        if (isDirty)
        {
            var dot = new Border
            {
                Width = 7,
                Height = 7,
                CornerRadius = new CornerRadius(4),
                Margin = new Thickness(4, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center
            };
            dot.SetResourceReference(Border.BackgroundProperty, "AccentAmberBrush");
            DockPanel.SetDock(dot, Dock.Right);
            panel.Children.Add(dot);
        }

        if (!node.IsDirectory && _vm?.GitStatusForCanonicalPath(node.Id) is { } gitStatus)
        {
            var gitText = new TextBlock
            {
                Text = gitStatus.BadgeLetter(),
                FontFamily = new FontFamily("Cascadia Mono, Consolas"),
                FontWeight = FontWeights.Bold,
                FontSize = 10,
                Margin = new Thickness(4, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center,
                ToolTip = $"Git: {gitStatus.DisplayName()}"
            };
            gitText.SetResourceReference(TextBlock.ForegroundProperty, gitStatus switch
            {
                GitChangeStatus.Modified => "AccentAmberBrush",
                GitChangeStatus.Added or GitChangeStatus.Untracked => "AccentNominalBrush",
                GitChangeStatus.Deleted => "AccentDangerBrush",
                GitChangeStatus.Renamed => "AccentBrush",
                _ => "AccentAmberBrush"
            });
            DockPanel.SetDock(gitText, Dock.Right);
            panel.Children.Add(gitText);
        }
        else if (node.IsDirectory && !entry.IsExpanded && !isDirty && _vm is not null && _vm.DirectoryHasGitChanges(node))
        {
            var gitDot = new Border
            {
                Width = 5,
                Height = 5,
                CornerRadius = new CornerRadius(3),
                Margin = new Thickness(4, 0, 0, 0),
                VerticalAlignment = VerticalAlignment.Center,
                ToolTip = "Contains Git working-tree changes"
            };
            gitDot.SetResourceReference(Border.BackgroundProperty, "AccentNominalBrush");
            DockPanel.SetDock(gitDot, Dock.Right);
            panel.Children.Add(gitDot);
        }

        string badge = node.Kind switch
        {
            WorkspaceFileKind.Directory => entry.IsExpanded ? "▾ 📁" : "▸ 📁",
            WorkspaceFileKind.PlantUML => "◈",
            WorkspaceFileKind.Bpmn => "⬡",
            WorkspaceFileKind.TextDocument => "▤",
            _ => "·"
        };

        var iconText = new TextBlock
        {
            Text = badge,
            FontFamily = new FontFamily("Segoe UI Symbol, Cascadia Mono"),
            FontSize = 11.5,
            Margin = new Thickness(0, 0, 4, 0),
            VerticalAlignment = VerticalAlignment.Center
        };
        iconText.SetResourceReference(TextBlock.ForegroundProperty, node.IsPlantUmlFile
            ? "AccentBrush"
            : (node.IsBpmnFile ? "AccentAmberBrush" : "SecondaryTextBrush"));
        DockPanel.SetDock(iconText, Dock.Left);
        panel.Children.Add(iconText);

        bool showExtension = node.IsDirectory || !node.IsDiagramFile || collidingPaths.Contains(node.Id);
        var displayName = showExtension ? node.Name : Path.GetFileNameWithoutExtension(node.Name);

        var nameText = new TextBlock
        {
            Text = displayName,
            FontFamily = new FontFamily("Segoe UI, Sans-Serif"),
            FontWeight = node.IsDirectory ? FontWeights.SemiBold : FontWeights.Normal,
            FontSize = 12,
            TextTrimming = TextTrimming.CharacterEllipsis,
            VerticalAlignment = VerticalAlignment.Center
        };
        nameText.SetResourceReference(TextBlock.ForegroundProperty, node.IsEditableText || node.IsDirectory
            ? "PrimaryTextBrush"
            : "TertiaryTextBrush");
        panel.Children.Add(nameText);

        var lbi = new ListBoxItem
        {
            Content = panel,
            Tag = entry,
            ToolTip = node.Name,
            ContextMenu = BuildContextMenu(node)
        };
        return lbi;
    }

    private ContextMenu BuildContextMenu(FileTreeNode node)
    {
        var menu = new ContextMenu();
        if (node.IsDirectory)
        {
            var newHere = new MenuItem { Header = "New Diagram Here…" };
            newHere.Click += (_, _) => _vm?.CreateNewDiagramInFolder(targetDirectory: node.FullPath);
            menu.Items.Add(newHere);
        }
        else
        {
            if (_vm is not null && node.IsDiagramFile
                && _vm.ActiveDocumentIdentity != node.Id
                && ((node.IsBpmnFile && _vm.DocumentMode == DiagramDocumentMode.Bpmn)
                    || (node.IsPlantUmlFile && _vm.DocumentMode == DiagramDocumentMode.PlantUML)))
            {
                var compareItem = new MenuItem { Header = "Compare with Active Diagram" };
                compareItem.Click += (_, _) => _vm?.StartCompareWithFile(node.FullPath);
                menu.Items.Add(compareItem);
                menu.Items.Add(new Separator());
            }
            if (_vm is not null && _vm.IsGitRepository && node.IsDiagramFile
                && _vm.GitSnapshot.RepoRootPath is { } repoRoot
                && GitService.RelativePath(node.FullPath, repoRoot) is not null)
            {
                var headItem = new MenuItem { Header = "Compare with Git HEAD" };
                headItem.Click += (_, _) => _vm?.CompareFileWithGitHead(node.FullPath);
                menu.Items.Add(headItem);
                menu.Items.Add(new Separator());
            }
            if (node.IsPlantUmlFile)
            {
                var copyInc = new MenuItem { Header = "Copy !include Directive" };
                copyInc.Click += (_, _) =>
                {
                    if (_vm is null) return;
                    var inc = _vm.BuildIncludeDirective(node.FullPath);
                    Clipboard.SetText(inc);
                    _vm.ShowTransientStatus($"Copied: {inc}");
                };
                menu.Items.Add(copyInc);
            }
        }

        var reveal = new MenuItem { Header = "Reveal in Explorer" };
        reveal.Click += (_, _) => _vm?.OpenInExplorer(node.FullPath);
        menu.Items.Add(reveal);
        return menu;
    }

    private void OnNewMenuButtonClick(object sender, RoutedEventArgs e)
    {
        if (_vm is null) return;
        var menu = new ContextMenu();

        foreach (var tpl in _vm.BuiltInTemplates)
        {
            var item = new MenuItem { Header = tpl.Name };
            item.Click += (_, _) => _vm.CreateFromTemplate(tpl);
            menu.Items.Add(item);
        }

        var customs = _vm.CustomTemplates.ToList();
        if (customs.Count > 0)
        {
            menu.Items.Add(new Separator());
            foreach (var tpl in customs)
            {
                var item = new MenuItem { Header = tpl.Name };
                item.Click += (_, _) => _vm.CreateFromTemplate(tpl);
                menu.Items.Add(item);
            }
        }

        menu.Items.Add(new Separator());
        var blankPuml = new MenuItem { Header = "Blank PlantUML Diagram" };
        blankPuml.Click += (_, _) => _vm.CreateBlankDiagram();
        menu.Items.Add(blankPuml);

        var blankBpmn = new MenuItem { Header = "Blank BPMN 2.0 Diagram" };
        blankBpmn.Click += (_, _) => _vm.CreateBlankBpmnDiagram();
        menu.Items.Add(blankBpmn);

        if (_vm.WorkspaceFolderPath is not null)
        {
            var inFolder = new MenuItem { Header = "New Diagram in Folder…" };
            inFolder.Click += (_, _) => _vm.CreateNewDiagramInFolder();
            menu.Items.Add(inFolder);
        }

        menu.Items.Add(new Separator());
        var saveCurTpl = new MenuItem { Header = "Save Current as Template…" };
        saveCurTpl.Click += (_, _) => _vm.CreateNewTemplateInManager(fromCurrentEditor: true);
        menu.Items.Add(saveCurTpl);

        var manage = new MenuItem { Header = "Manage Templates…" };
        manage.Click += (_, _) => _vm.OpenTemplateManager();
        menu.Items.Add(manage);

        menu.PlacementTarget = NewMenuButton;
        menu.IsOpen = true;
    }

    private void OnOpenFolderClick(object sender, RoutedEventArgs e) => _vm?.OpenFolderPanel();

    private void OnSaveClick(object sender, RoutedEventArgs e)
    {
        if (_vm is null) return;
        if (_vm.UnsavedBufferCount > 1) _vm.SaveAllDocuments();
        else _vm.SaveDocument();
    }

    private void OnWorkspaceMenuClick(object sender, RoutedEventArgs e)
    {
        if (_vm is null) return;
        var menu = new ContextMenu();

        var expandAll = new MenuItem { Header = "Expand All Folders" };
        expandAll.Click += (_, _) => _vm.ExpandAllFolders();
        menu.Items.Add(expandAll);

        var collapseAll = new MenuItem { Header = "Collapse All Folders" };
        collapseAll.Click += (_, _) => _vm.CollapseAllFolders();
        menu.Items.Add(collapseAll);

        var refresh = new MenuItem { Header = "Refresh Workspace" };
        refresh.Click += (_, _) => _vm.RefreshWorkspaceTree(silent: false);
        menu.Items.Add(refresh);

        if (_vm.WorkspaceFolderPath is { } wsPath)
        {
            menu.Items.Add(new Separator());
            var reveal = new MenuItem { Header = "Reveal Folder in Explorer" };
            reveal.Click += (_, _) => _vm.OpenInExplorer(wsPath);
            menu.Items.Add(reveal);
        }

        menu.Items.Add(new Separator());
        var closeFolder = new MenuItem { Header = "Close Folder" };
        closeFolder.Click += (_, _) => _vm.CloseWorkspaceFolder();
        menu.Items.Add(closeFolder);

        menu.PlacementTarget = WorkspaceMenuButton;
        menu.IsOpen = true;
    }

    private void OnFilterDiagramsToggleClick(object sender, RoutedEventArgs e)
    {
        if (_vm is null) return;
        _vm.FilterPlantUmlOnly = FilterDiagramsToggle.IsChecked == true;
    }

    private void OnSearchTextChanged(object sender, TextChangedEventArgs e)
    {
        if (_vm is not null) _vm.SidebarSearchQuery = SearchBox.Text;
    }

    private void OnTreeSelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_isUpdatingSelection || _vm is null) return;
        if (TreeListBox.SelectedItem is ListBoxItem lbi && lbi.Tag is FlatTreeEntry entry)
        {
            if (!entry.Node.IsDirectory && entry.Node.IsEditableText)
            {
                _vm.SelectTreeNode(entry.Node);
            }
            else
            {
                _vm.FocusedTreeEntryId = entry.Id;
            }
        }
    }

    private void OnFilesTabClick(object sender, RoutedEventArgs e)
    {
        if (_vm is not null) _vm.SidebarTab = SidebarTab.Files;
    }

    private void OnGitTabClick(object sender, RoutedEventArgs e)
    {
        if (_vm is not null) _vm.SidebarTab = SidebarTab.Git;
    }

    private void OnTreeDoubleClick(object sender, MouseButtonEventArgs e)
    {
        if (_vm is null) return;
        if (TreeListBox.SelectedItem is ListBoxItem lbi && lbi.Tag is FlatTreeEntry entry)
        {
            _vm.SelectTreeNode(entry.Node);
        }
    }
}
