using Lunalyr.Core.Karaoke.Tunes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using static Lunalyr.App.Settings.SettingsKit;

namespace Lunalyr.App.Karaoke;

// Karaoke Controls › Song Melodies (the Mac's KaraokeMelodiesSection.swift, 2388a67, tb203 end state), in the right
// column between Karaoke Settings and Top Scores: the charts kept, what the song being scored has of them, Add UltraStar
// Charts…, Add for This Song…, Find Charts on USDB and Clear…. Windows learns no tune while listening, so the Mac's
// "Learn tunes while I listen" row and its caption aren't here. Windows' pickers choose files or a folder, not both in
// one, so Add UltraStar Charts… asks which first. Every word and rule is Core's and Shell's (KaraokeMelodiesCopy,
// KaraokeMelodies), tested there.
internal sealed partial class KaraokeControlsWindow
{
    private readonly TextBlock _melodiesCount = new();
    private readonly TextBlock _melodiesStatus = Caption("");
    private readonly TextBlock _melodiesResult = Caption("");
    private readonly Button _clearMelodies = new() { Content = KaraokeMelodiesCopy.Clear };

    private StackPanel MelodiesSection()
    {
        var panel = new StackPanel { Spacing = 8 };
        panel.Children.Add(Header(KaraokeMelodiesCopy.Title, _melodiesCount));
        panel.Children.Add(Caption(KaraokeMelodiesCopy.Caption));
        panel.Children.Add(_melodiesStatus);

        var add = new Button { Content = KaraokeMelodiesCopy.Add };
        ToolTipService.SetToolTip(add, KaraokeMelodiesCopy.AddHelp);
        var files = new MenuFlyoutItem { Text = "Chart Files…" };
        files.Click += (_, _) => _ = AddChartsAsync(folder: false);
        var folder = new MenuFlyoutItem { Text = "A Folder of Charts…" };
        folder.Click += (_, _) => _ = AddChartsAsync(folder: true);
        var choose = new MenuFlyout { Placement = Microsoft.UI.Xaml.Controls.Primitives.FlyoutPlacementMode.BottomEdgeAlignedLeft };
        choose.Items.Add(files);
        choose.Items.Add(folder);
        add.Flyout = choose;
        var forSong = new Button { Content = KaraokeMelodiesCopy.AddForSong };
        ToolTipService.SetToolTip(forSong, KaraokeMelodiesCopy.AddForSongHelp);
        forSong.Click += (_, _) => _ = AddForSongAsync();
        var adds = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        adds.Children.Add(add);
        adds.Children.Add(forSong);
        panel.Children.Add(adds);

        var find = new Button { Content = KaraokeMelodiesCopy.Find };
        ToolTipService.SetToolTip(find, KaraokeMelodiesCopy.FindHelp);
        find.Click += (_, _) =>
        {
            if (_s.Melodies?.FindCharts() == false) _host.Log.App.Warn("Karaoke Controls: USDB's site couldn't be opened in the browser.");
        };
        _clearMelodies.Click += (_, _) => _ = ConfirmClearMelodiesAsync();
        var row = new Grid { ColumnSpacing = 8 };
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        row.Children.Add(find);
        Grid.SetColumn(_clearMelodies, 2);
        row.Children.Add(_clearMelodies);
        panel.Children.Add(row);
        panel.Children.Add(_melodiesResult);
        Line(_melodiesResult, null);
        return panel;
    }

    private void RefreshMelodies()
    {
        if (_s.Melodies is not { } melodies) return;
        _melodiesCount.Text = melodies.Count ?? "";
        Line(_melodiesStatus, melodies.Status);
        _clearMelodies.IsEnabled = melodies.CanClear;
    }

    private static void Line(TextBlock caption, string? text)
    {
        caption.Text = text ?? "";
        caption.Visibility = text is null ? Visibility.Collapsed : Visibility.Visible;
    }

    /// <summary>Windows' picker for UltraStar charts: .txt files, or a folder of them.</summary>
    private async Task AddChartsAsync(bool folder)
    {
        if (_s.Melodies is not { } melodies) return;
        try
        {
            List<string> paths;
            if (folder)
            {
                var picker = new Microsoft.Windows.Storage.Pickers.FolderPicker(AppWindow.Id) { CommitButtonText = "Add" };
                paths = await picker.PickSingleFolderAsync() is { Path: { Length: > 0 } path } ? [path] : [];
            }
            else
            {
                var picker = new Microsoft.Windows.Storage.Pickers.FileOpenPicker(AppWindow.Id) { CommitButtonText = "Add" };
                picker.FileTypeFilter.Add(".txt");
                paths = [.. (await picker.PickMultipleFilesAsync()).Select(file => file.Path).Where(path => path is { Length: > 0 })];
            }
            if (paths.Count == 0) return;
            Show(await melodies.AddAsync(paths));
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            _host.Log.App.Warn("Karaoke Controls: UltraStar charts couldn't be added.", ex);
        }
    }

    /// <summary>The chart for the song playing now, matched to it whatever its own title says.</summary>
    private async Task AddForSongAsync()
    {
        if (_s.Melodies is not { } melodies) return;
        if (melodies.Song() is not { } song)
        {
            Show(KaraokeMelodiesCopy.PlayFirst);
            return;
        }
        try
        {
            var picker = new Microsoft.Windows.Storage.Pickers.FileOpenPicker(AppWindow.Id) { CommitButtonText = "Add" };
            picker.FileTypeFilter.Add(".txt");
            if (await picker.PickSingleFileAsync() is not { Path: { Length: > 0 } path }) return;
            Show(await melodies.AddAsync([path], song));
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            _host.Log.App.Warn("Karaoke Controls: the song's UltraStar chart couldn't be added.", ex);
        }
    }

    private void Show(string result)
    {
        if (_closed) return;
        Line(_melodiesResult, result);
        RefreshMelodies();
    }

    private async Task ConfirmClearMelodiesAsync()
    {
        if (_s.Melodies is not { } melodies || _root.XamlRoot is null) return;
        var dialog = new ContentDialog
        {
            Title = KaraokeMelodiesCopy.ClearTitle, Content = KaraokeMelodiesCopy.ClearMessage,
            PrimaryButtonText = KaraokeMelodiesCopy.ClearButton, CloseButtonText = "Cancel", DefaultButton = ContentDialogButton.Close,
            XamlRoot = _root.XamlRoot, RequestedTheme = _root.RequestedTheme,
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        await melodies.ClearAsync();
        if (_closed) return;
        Line(_melodiesResult, null);
        RefreshMelodies();
    }
}
