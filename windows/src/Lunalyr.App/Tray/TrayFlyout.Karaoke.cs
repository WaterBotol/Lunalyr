using Lunalyr.Shell.Flyout;
using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Settings;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using KaraokeRows = Lunalyr.Shell.Flyout.KaraokePanel;

namespace Lunalyr.App.Tray;

// The tray panel's karaoke rows (the Mac's MenuBarKaraokeRows, MenuBarKaraoke.swift, Test Builds 180–191), shown under
// the switches while Karaoke is on: each submenu row a name and a drop-down with its value (as the Lyrics › Source row),
// Scoring a switch, notes in grey, Karaoke Controls… a link. The rows and their choices are Shell's KaraokePanel; the
// Microphones and Full screen rows come from AppHost's IKaraokeMicrophones and IKaraokeFullScreen, and Karaoke
// Controls… from AppHost.ShowKaraokeControls (AppHost.Karaoke.cs). While Karaoke is on the usual Layout list, Search
// YouTube… and the Discord and lyric card tiles are hidden, as the Mac panel hides them.
public sealed partial class TrayFlyout
{
    /// <summary>A karaoke row as drawn: its root, and the parts that change.</summary>
    private sealed record KaraokeRowView(FrameworkElement Root, TextBlock? Value, ToggleSwitch? Switch);

    private readonly Dictionary<string, KaraokeRowView> _karaokeRows = [];
    private readonly List<string> _karaokeOrder = [];
    private IKaraokeMicrophones? _karaokeMics;
    private IKaraokeFullScreen? _karaokeScreen;

    private KaraokePanelSources KaraokeSources() => new()
    {
        Screen = _host.KaraokeFullScreen,
        Microphones = _host.KaraokeMicrophones,
        HasControls = _host.HasKaraokeControls,
    };

    /// <summary>The karaoke rows follow the settings (and show only while Karaoke is on).</summary>
    private void RefreshKaraokePanel(AppSettings settings)
    {
        var on = settings.Karaoke;
        var others = on ? Visibility.Collapsed : Visibility.Visible;
        LayoutRow.Visibility = SearchRow.Visibility = ExtrasCard.Visibility = others;
        if (!on)
        {
            KaraokePanel.Visibility = Visibility.Collapsed;
            return;
        }
        var sources = KaraokeSources();
        Follow(sources);
        var rows = KaraokeRows.Rows(settings, sources);
        if (!rows.Select(r => r.Id).SequenceEqual(_karaokeOrder)) BuildKaraokeRows(rows);
        foreach (var row in rows)
        {
            var view = _karaokeRows[row.Id];
            var text = row.Kind == KaraokeRowKind.Caption ? row.Title : row.Value;
            if (view.Value is { } value && value.Text != text) value.Text = text;
            if (view.Switch is { } toggle && toggle.IsOn != row.IsOn) toggle.IsOn = row.IsOn;
            if (row.Kind == KaraokeRowKind.Submenu && view.Root is Grid { Children.Count: > 1 } grid)
                AutomationProperties.SetName(grid.Children[1], $"{row.Title}: {row.Value}");
        }
        KaraokePanel.Visibility = KaraokePanel.Children.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    /// <summary>Refreshes when the microphones or the covered display change (the parts say so from any thread).</summary>
    private void Follow(KaraokePanelSources sources)
    {
        if (!ReferenceEquals(sources.Microphones, _karaokeMics))
        {
            if (_karaokeMics is not null) _karaokeMics.Changed -= KaraokePartChanged;
            _karaokeMics = sources.Microphones;
            if (_karaokeMics is not null) _karaokeMics.Changed += KaraokePartChanged;
        }
        if (!ReferenceEquals(sources.Screen, _karaokeScreen))
        {
            if (_karaokeScreen is not null) _karaokeScreen.Changed -= KaraokePartChanged;
            _karaokeScreen = sources.Screen;
            if (_karaokeScreen is not null) _karaokeScreen.Changed += KaraokePartChanged;
        }
    }

    private void KaraokePartChanged(object? sender, EventArgs e) =>
        DispatcherQueue.TryEnqueue(() =>
        {
            if (AppWindow.IsVisible) Refresh();
        });

    /// <summary>The rows drawn again from scratch (only when which rows there are changes).</summary>
    private void BuildKaraokeRows(IReadOnlyList<KaraokeRow> rows)
    {
        KaraokePanel.Children.Clear();
        _karaokeRows.Clear();
        _karaokeOrder.Clear();
        foreach (var row in rows)
        {
            var view = row.Kind switch
            {
                KaraokeRowKind.Submenu => SubmenuRow(row),
                KaraokeRowKind.Toggle => ToggleRow(row),
                KaraokeRowKind.Caption => CaptionRow(row),
                _ => ActionRow(row),
            };
            if (row.Help is { } help)
            {
                ToolTipService.SetToolTip(view.Root, help);
                AutomationProperties.SetHelpText(view.Root, help);
            }
            KaraokePanel.Children.Add(view.Root);
            _karaokeRows[row.Id] = view;
            _karaokeOrder.Add(row.Id);
        }
    }

    /// <summary>A name and a drop-down with the value; its menu is read as it opens.</summary>
    private KaraokeRowView SubmenuRow(KaraokeRow row)
    {
        var grid = NameColumn(row.Title);
        var value = new TextBlock { Text = row.Value, TextWrapping = TextWrapping.NoWrap, TextTrimming = TextTrimming.CharacterEllipsis };
        // The menu stays inside the panel's window, so opening it never takes the focus from the panel (which would close it).
        var menu = new MenuFlyout { Placement = FlyoutPlacementMode.BottomEdgeAlignedRight, ShouldConstrainToRootBounds = true };
        var id = row.Id;
        menu.Opening += (_, _) => FillKaraokeMenu(menu, id);
        var button = new DropDownButton
        {
            Content = value, MinWidth = 190, MaxWidth = 230, HorizontalContentAlignment = HorizontalAlignment.Left, Flyout = menu,
        };
        AutomationProperties.SetName(button, $"{row.Title}: {row.Value}");
        Grid.SetColumn(button, 1);
        grid.Children.Add(button);
        return new KaraokeRowView(grid, value, null);
    }

    /// <summary>A two-column row with <paramref name="title"/> on the left.</summary>
    private static Grid NameColumn(string title)
    {
        var grid = new Grid { ColumnSpacing = 8 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var label = new TextBlock { Text = title, VerticalAlignment = VerticalAlignment.Center };
        AutomationProperties.SetAccessibilityView(label, Microsoft.UI.Xaml.Automation.Peers.AccessibilityView.Raw);
        grid.Children.Add(label);
        return grid;
    }

    /// <summary>The submenu of row <paramref name="id"/>, from the settings and parts as they are now.</summary>
    private void FillKaraokeMenu(MenuFlyout menu, string id)
    {
        menu.Items.Clear();
        var settings = _host.Settings.Current;
        var sources = KaraokeSources();
        var items = id switch
        {
            KaraokeRows.MicrophonesRow => sources.Microphones?.MenuItems() ?? [],
            KaraokeRows.FullScreenRow => sources.Screen is { } screen ? KaraokeRows.FullScreenItems(settings, screen.Displays()) : [],
            _ => KaraokeRows.Rows(settings, sources).FirstOrDefault(r => r.Id == id)?.Items ?? [],
        };
        foreach (var item in items)
        {
            MenuFlyoutItemBase entry = item.Kind switch
            {
                KaraokeMenuItemKind.Separator => new MenuFlyoutSeparator(),
                KaraokeMenuItemKind.Header => new MenuFlyoutItem { Text = item.Title, IsEnabled = false },
                // A microphone pick's badge ("Mic 2") sits at the right, and a pick whose device is away is greyed (as Controls' menu).
                _ => new ToggleMenuFlyoutItem
                {
                    Text = item.Title, IsChecked = item.Checked, IsEnabled = item.Enabled,
                    KeyboardAcceleratorTextOverride = item.Badge ?? "", Opacity = item.Greyed ? 0.5 : 1,
                },
            };
            if (item.Help is { } help)
            {
                ToolTipService.SetToolTip(entry, help);
                AutomationProperties.SetHelpText(entry, help);
            }
            if (entry is ToggleMenuFlyoutItem toggle)
            {
                var chosen = item.Id;
                toggle.Click += (_, _) => ChooseKaraokeItem(id, chosen);
            }
            menu.Items.Add(entry);
        }
    }

    /// <summary>An item chosen: the settings change, a part carries it out, or a folder is picked first.</summary>
    private void ChooseKaraokeItem(string row, string item)
    {
        var sources = KaraokeSources();
        switch (row)
        {
            case KaraokeRows.MicrophonesRow:
                sources.Microphones?.Choose(item);
                break;
            case KaraokeRows.FullScreenRow:
                sources.Screen?.Choose(item == KaraokeRows.OffItem ? null : item);
                break;
            default:
                var choice = KaraokeRows.Choose(_host.Settings.Current, row, item, sources);
                if (choice.PickFolder)
                {
                    _ = PickKaraokeFolderAsync();
                    return;
                }
                if (choice.Settings is { } next) _host.Settings.Update(_ => next);
                break;
        }
        Refresh();
    }

    /// <summary>
    /// Windows' folder picker for My Videos (the panel closes first, as it would on losing the focus); the folder chosen
    /// is kept and played.
    /// </summary>
    private async Task PickKaraokeFolderAsync()
    {
        var owner = AppWindow.Id;
        Hide();
        try
        {
            var picker = new Microsoft.Windows.Storage.Pickers.FolderPicker(owner);
            var folder = await picker.PickSingleFolderAsync();
            if (folder?.Path is { Length: > 0 } path) _host.Settings.Update(s => KaraokeRows.WithVideoFolder(s, path));
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            _host.Log.App.Warn("Windows' folder picker couldn't be shown for Karaoke's videos.", ex);
        }
    }

    /// <summary>A name and a switch.</summary>
    private KaraokeRowView ToggleRow(KaraokeRow row)
    {
        var grid = NameColumn(row.Title);
        var toggle = new ToggleSwitch { IsOn = row.IsOn, OnContent = "", OffContent = "", MinWidth = 0, HorizontalAlignment = HorizontalAlignment.Right };
        AutomationProperties.SetName(toggle, row.Title);
        var id = row.Id;
        toggle.Toggled += (_, _) =>
        {
            // Only the user's flip: the refresh setting it to the settings' value changes nothing.
            if (_updating || toggle.IsOn == (KaraokeRows.Rows(_host.Settings.Current, KaraokeSources()).FirstOrDefault(r => r.Id == id)?.IsOn ?? false)) return;
            ChooseKaraokeItem(id, toggle.IsOn ? "on" : "off");
        };
        Grid.SetColumn(toggle, 1);
        grid.Children.Add(toggle);
        return new KaraokeRowView(grid, null, toggle);
    }

    /// <summary>A grey note.</summary>
    private KaraokeRowView CaptionRow(KaraokeRow row)
    {
        var text = new TextBlock { Text = row.Title, Style = (Style)Root.Resources["Caption"] };
        return new KaraokeRowView(text, text, null);
    }

    /// <summary>A row that opens something (Karaoke Controls…).</summary>
    private KaraokeRowView ActionRow(KaraokeRow row)
    {
        var link = new HyperlinkButton { Content = row.Title, Padding = new Thickness(6, 4, 6, 4), Margin = new Thickness(-6, 0, 0, 0) };
        AutomationProperties.SetName(link, row.Title);
        var id = row.Id;
        link.Click += (_, _) =>
        {
            Hide();
            if (id == KaraokeRows.ControlsRow) _host.ShowKaraokeControls();
        };
        return new KaraokeRowView(link, null, null);
    }
}
