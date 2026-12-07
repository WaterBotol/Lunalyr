using Lunalyr.Core.Karaoke.CheerPad;
using Lunalyr.Core.Karaoke.HearMics;
using Lunalyr.Core.Karaoke.ScoreScreen;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Shell.Flyout;
using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Settings;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.System;
using Windows.UI;
using static Lunalyr.App.Settings.SettingsKit;

namespace Lunalyr.App.Karaoke;

// Karaoke Controls' sections (the Mac's KaraokeControlsView body, KaraokeControlsParts.swift and KaraokeCheerSection.swift).
internal sealed partial class KaraokeControlsWindow
{
    private readonly ToggleSwitch _hearMics = new() { Header = KaraokeControlsCopy.HearMics, OnContent = "", OffContent = "" };
    private readonly TextBlock _hearMicsCaption = Caption(KaraokeControlsCopy.HearMicsCaption);
    private readonly TextBlock _monitorWarning = new() { TextWrapping = TextWrapping.Wrap };
    private readonly TextBlock _eachMic = Caption(KaraokeControlsCopy.EachMic);
    private IReadOnlyList<KaraokeInputDevice> _devices = [];
    private IReadOnlyList<KaraokeRankingRow>? _shownRows;

    // ---- Now Playing ----

    private StackPanel NowPlaying()
    {
        var panel = new StackPanel { Spacing = 12 };
        panel.Children.Add(Header("Now Playing"));
        _songArtist.Foreground = Resource<Brush>("TextFillColorSecondaryBrush");
        _elapsed.Style = _total.Style = Resource<Style>("SettingsCaption");
        _progressRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        _progressRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        _progressRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        _progressRow.Children.Add(_elapsed);
        Grid.SetColumn(_progress, 1);
        _progressRow.Children.Add(_progress);
        Grid.SetColumn(_total, 2);
        _progressRow.Children.Add(_total);
        AutomationProperties.SetName(_progress, "Song position");
        var text = new StackPanel { Spacing = 3 };
        text.Children.Add(_songTitle);
        text.Children.Add(_songArtist);
        text.Children.Add(_progressRow);
        panel.Children.Add(text);
        return panel;
    }

    /// <summary>The song, read once a second while the window shows.</summary>
    private void ShowSong()
    {
        if (_closed) return;
        KaraokeNowPlaying? player;
        try
        {
            player = _s.Song().Player;
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            _host.Log.App.Warn("Karaoke Controls couldn't read the song.", ex);
            player = null;
        }
        if (player is not { Title.Length: > 0 } song)
        {
            _songTitle.Text = KaraokeControlsCopy.NothingPlaying;
            _songArtist.Text = KaraokeControlsCopy.PlayASong;
            _progressRow.Visibility = Visibility.Collapsed;
            return;
        }
        _songTitle.Text = song.Title;
        _songArtist.Text = song.Artist;
        if (!(song.Duration > 0))
        {
            _progressRow.Visibility = Visibility.Collapsed;
            return;
        }
        var elapsed = double.IsFinite(song.Position) ? Math.Clamp(song.Position, 0, song.Duration) : 0;
        _progressRow.Visibility = Visibility.Visible;
        _progress.Value = elapsed / song.Duration;
        _elapsed.Text = Time(elapsed);
        _total.Text = Time(song.Duration);
        AutomationProperties.SetItemStatus(_progress, $"{_elapsed.Text} of {_total.Text}");
    }

    private static string Time(double seconds)
    {
        var whole = (int)Math.Max(0, Math.Floor(seconds));
        return whole >= 3600 ? $"{whole / 3600}:{whole / 60 % 60:00}:{whole % 60:00}" : $"{whole / 60}:{whole % 60:00}";
    }

    // ---- Scoring ----

    private StackPanel ScoringRow()
    {
        AutomationProperties.SetName(_scoring, "Karaoke scoring");
        _scoring.Toggled += (_, _) => Update(s => s with { KaraokeScoring = _scoring.IsOn });
        var panel = new StackPanel { Spacing = 4 };
        panel.Children.Add(_scoring);
        panel.Children.Add(_scoringCaption);
        return panel;
    }

    // ---- Microphones ----

    private StackPanel Microphones()
    {
        _hearMics.Toggled += (_, _) => Update(s => s with { KaraokeHearMics = _hearMics.IsOn });
        _monitorWarning.Foreground = Resource<Brush>("SystemFillColorCautionBrush");
        _monitorWarning.Style = Resource<Style>("SettingsCaption");
        var label = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 5 };
        label.Children.Add(new TextBlock { Text = KaraokeControlsCopy.AddMicrophone });
        label.Children.Add(new FontIcon { Glyph = "", FontSize = 9, VerticalAlignment = VerticalAlignment.Center });
        _add.Content = label;
        ToolTipService.SetToolTip(_add, KaraokeControlsCopy.AddMicrophoneHelp);
        AutomationProperties.SetName(_add, KaraokeControlsCopy.AddMicrophone);
        AutomationProperties.SetHelpText(_add, "Opens a menu of microphones");
        _add.Click += (_, _) => ShowAddMenu();
        ReadDevices();
        var panel = new StackPanel { Spacing = 10 };
        panel.Children.Add(Header("Microphones", _micsValue));
        panel.Children.Add(_mics);
        panel.Children.Add(_add);
        panel.Children.Add(_eachMic);
        return panel;
    }

    private void ReadDevices()
    {
        try
        {
            _devices = _s.Devices?.InputDevices() ?? [];
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            _host.Log.App.Warn("Karaoke Controls couldn't list the microphones.", ex);
            _devices = [];
        }
    }

    private void RefreshMicrophones(AppSettings settings, IReadOnlyList<KaraokeMicPick> picks)
    {
        _micsValue.Text = KaraokeControlsCopy.Picked(picks.Count) ?? "";
        var key = picks.Count == 0 ? "none" : string.Join("|", picks.Select(p => p.Id));
        if (key != _micsKey)
        {
            _micsKey = key;
            _mics.Children.Clear();
            _micViews.Clear();
            if (picks.Count == 0) _mics.Children.Add(NoMicrophone());
            else
            {
                var hear = new StackPanel { Spacing = 4 };
                hear.Children.Add(_hearMics);
                hear.Children.Add(_hearMicsCaption);
                hear.Children.Add(_monitorWarning);
                _mics.Children.Add(hear);
                for (var i = 0; i < picks.Count; i++)
                {
                    var view = MicRow(picks[i], i);
                    _micViews.Add(view);
                    _mics.Children.Add(view.Root);
                }
            }
        }
        _eachMic.Visibility = picks.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
        Put(_hearMics, settings.KaraokeHearMics);
        var warning = settings.KaraokeHearMics ? _s.Monitor?.Status.Caption : null;
        _monitorWarning.Text = warning ?? "";
        _monitorWarning.Visibility = warning is null ? Visibility.Collapsed : Visibility.Visible;
        var connected = KaraokeMicMenu.Connected(picks, _devices);
        for (var i = 0; i < _micViews.Count && i < picks.Count; i++)
        {
            var view = _micViews[i];
            var pick = picks[i];
            var effects = KaraokeMicEdits.EffectsFor(settings, pick.Id);
            var device = _devices.FirstOrDefault(d => d.Uid == pick.Uid)?.Name;
            view.Source.Text = KaraokeControlsCopy.Source(pick, i, device, connected.Contains(pick.Id));
            if (view.Name.FocusState == FocusState.Unfocused && view.Name.Text != (pick.Name ?? "")) view.Name.Text = pick.Name ?? "";
            Fill(view.Effects, KaraokeEffectPresets.All.Select(p => (p.Id(), p.Title())), effects.Preset.Id());
            Put(view.Volume, effects.Volume);
            Put(view.Echo, effects.Echo);
            Put(view.Reverb, effects.Reverb);
            view.Effects.IsEnabled = view.Volume.IsEnabled = view.Echo.IsEnabled = view.Reverb.IsEnabled = settings.KaraokeHearMics;
        }
    }

    private static StackPanel NoMicrophone()
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Padding = new Thickness(0, 6, 0, 6) };
        var icon = new FontIcon { Glyph = "", FontSize = 14, Foreground = Resource<Brush>("SystemFillColorCautionBrush") };
        AutomationProperties.SetAccessibilityView(icon, Microsoft.UI.Xaml.Automation.Peers.AccessibilityView.Raw);
        row.Children.Add(icon);
        row.Children.Add(new TextBlock { Text = KaraokeControlsCopy.NoMicrophone, TextWrapping = TextWrapping.Wrap });
        return row;
    }

    private MicView MicRow(KaraokeMicPick pick, int index)
    {
        var id = pick.Id;
        var name = pick.DisplayName(index);
        var swatch = KaraokeMicSwatch.Colour(index);
        var dot = new Ellipse
        {
            Width = 14, Height = 14, Margin = new Thickness(0, 6, 0, 0), VerticalAlignment = VerticalAlignment.Top,
            Fill = new SolidColorBrush(Color.FromArgb(255, Byte(swatch.Red), Byte(swatch.Green), Byte(swatch.Blue))),
            Stroke = new SolidColorBrush(Color.FromArgb(153, 255, 255, 255)), StrokeThickness = 1,
        };
        AutomationProperties.SetAccessibilityView(dot, Microsoft.UI.Xaml.Automation.Peers.AccessibilityView.Raw);
        var field = new TextBox { Width = 130, Text = pick.Name ?? "", PlaceholderText = KaraokeMicPick.DefaultName(index) };
        AutomationProperties.SetName(field, $"Name of {KaraokeMicPick.DefaultName(index)}");
        void Save() => Update(s => KaraokeMicEdits.RenameMicrophone(s, id, field.Text));
        field.LostFocus += (_, _) => Save();
        field.KeyDown += (_, e) =>
        {
            if (e.Key != VirtualKey.Enter) return;
            e.Handled = true;
            Save();
        };
        var source = new TextBlock { Style = Resource<Style>("SettingsCaption"), TextTrimming = TextTrimming.CharacterEllipsis };
        var names = new StackPanel { Spacing = 3 };
        names.Children.Add(field);
        names.Children.Add(source);

        var meter = new Grid { Height = 10, ColumnSpacing = 2, Margin = new Thickness(0, 8, 0, 0), VerticalAlignment = VerticalAlignment.Top };
        AutomationProperties.SetName(meter, $"{name} level");
        var segments = new Border[KaraokeLevelMeter.Segments];
        for (var i = 0; i < segments.Length; i++)
        {
            meter.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            segments[i] = new Border { CornerRadius = new CornerRadius(1.5), Background = Resource<Brush>("ControlStrongFillColorDisabledBrush") };
            Grid.SetColumn(segments[i], i);
            meter.Children.Add(segments[i]);
        }

        var effects = new ComboBox { VerticalAlignment = VerticalAlignment.Top };
        ToolTipService.SetToolTip(effects, $"Effects for {name}: a preset sets Echo and Reverb");
        AutomationProperties.SetName(effects, $"Effects for {name}");
        effects.SelectionChanged += (_, _) =>
        {
            if (_putting || Chosen(effects) is not { } chosen) return;
            var preset = KaraokeEffectPresets.Parse(chosen);
            // Only a new preset sets Echo and Reverb (a late selection of the one saved changes nothing).
            Update(s => KaraokeMicEdits.EffectsFor(s, id) is var now && now.Preset == preset ? s : KaraokeMicEdits.SetEffects(s, id, now.Choosing(preset)));
        };
        var remove = new Button { Content = new FontIcon { Glyph = "", FontSize = 12 }, VerticalAlignment = VerticalAlignment.Top };
        ToolTipService.SetToolTip(remove, $"Remove {name}");
        AutomationProperties.SetName(remove, $"Remove {name}");
        remove.Click += (_, _) => Update(s => KaraokeMicEdits.RemoveMicrophone(s, id));

        var top = new Grid { ColumnSpacing = 10 };
        foreach (var width in new[] { GridLength.Auto, GridLength.Auto, new GridLength(1, GridUnitType.Star), GridLength.Auto, GridLength.Auto })
            top.ColumnDefinitions.Add(new ColumnDefinition { Width = width });
        top.Children.Add(dot);
        Grid.SetColumn(names, 1);
        top.Children.Add(names);
        Grid.SetColumn(meter, 2);
        top.Children.Add(meter);
        Grid.SetColumn(effects, 3);
        top.Children.Add(effects);
        Grid.SetColumn(remove, 4);
        top.Children.Add(remove);

        KaraokeMicEffects With(AppSettings s, Func<KaraokeMicEffects, double, KaraokeMicEffects> set, double value) =>
            set(KaraokeMicEdits.EffectsFor(s, id), KaraokeMicEffects.Unit(value));
        var (volumeRoot, volume) = ValueSlider("Volume", v => Update(s => KaraokeMicEdits.SetEffects(s, id, With(s, (e, x) => new(x, e.Echo, e.Reverb, e.Preset), v))));
        AutomationProperties.SetHelpText(volume, $"How loud {name} is through this PC");
        var (echoRoot, echo) = ValueSlider("Echo", v => Update(s => KaraokeMicEdits.SetEffects(s, id, With(s, (e, x) => new(e.Volume, x, e.Reverb, e.Preset), v))));
        var (reverbRoot, reverb) = ValueSlider("Reverb", v => Update(s => KaraokeMicEdits.SetEffects(s, id, With(s, (e, x) => new(e.Volume, e.Echo, x, e.Preset), v))));
        var sliders = new Grid { ColumnSpacing = 16, Margin = new Thickness(24, 0, 0, 0) };
        var parts = new[] { volumeRoot, echoRoot, reverbRoot };
        for (var i = 0; i < parts.Length; i++)
        {
            sliders.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            Grid.SetColumn(parts[i], i);
            sliders.Children.Add(parts[i]);
        }

        var root = new StackPanel { Spacing = 8 };
        root.Children.Add(top);
        root.Children.Add(sliders);
        AutomationProperties.SetName(root, name);
        return new MicView(id, field, source, segments, effects, volume, echo, reverb, root);
    }

    private static byte Byte(double unit) => (byte)Math.Round(Math.Clamp(unit, 0, 1) * 255);

    /// <summary>Each pick's live level, 16 segments: green, amber from −12 dB, red from −3 dB.</summary>
    private void ShowLevels()
    {
        if (_closed || _s.Scoring?.Levels is not { } levels) return;
        var track = Resource<Brush>("ControlStrongFillColorDisabledBrush");
        foreach (var view in _micViews)
        {
            var rms = levels.Level(view.Id);
            var lit = KaraokeLevelMeter.Lit(rms);
            for (var i = 0; i < view.Meter.Length; i++)
            {
                var brush = i < lit ? Resource<Brush>(KaraokeLevelMeter.ColourOf(i) switch
                {
                    KaraokeLevelMeter.Colour.Green => "SystemFillColorSuccessBrush",
                    KaraokeLevelMeter.Colour.Amber => "SystemFillColorCautionBrush",
                    _ => "SystemFillColorCriticalBrush",
                }) : track;
                if (!ReferenceEquals(view.Meter[i].Background, brush)) view.Meter[i].Background = brush;
            }
            var meter = (FrameworkElement)view.Meter[0].Parent;
            AutomationProperties.SetItemStatus(meter, lit == 0 ? "silent" : $"{Math.Round(KaraokeLevelMeter.Decibels(rms))} dB");
        }
    }

    /// <summary>Add Microphone ›: every input device, and each input of an audio interface; those picked are checked.</summary>
    private void ShowAddMenu()
    {
        ReadDevices();
        var flyout = new MenuFlyout();
        foreach (var entry in KaraokeMicMenu.Entries(_devices, KaraokeMicEdits.Picks(Settings), KaraokeMicMenu.Mode.Add))
        {
            switch (entry.Kind)
            {
                case KaraokeMicMenu.EntryKind.Separator:
                    flyout.Items.Add(new MenuFlyoutSeparator());
                    break;
                case KaraokeMicMenu.EntryKind.Header:
                    flyout.Items.Add(new MenuFlyoutItem { Text = entry.Title, IsEnabled = false });
                    break;
                default:
                    var item = new ToggleMenuFlyoutItem
                    {
                        Text = entry.Title, IsChecked = entry.Checked, IsEnabled = entry.Enabled,
                        KeyboardAcceleratorTextOverride = entry.Badge ?? "", Opacity = entry.Greyed ? 0.5 : 1,
                    };
                    if (entry.Pick is { } pick) item.Click += (_, _) => Update(s => KaraokeMicEdits.AddMicrophone(s, pick));
                    flyout.Items.Add(item);
                    break;
            }
        }
        flyout.ShowAt(_add);
        Refresh();
    }

    // ---- Cheer Pad ----

    private static readonly (KaraokeCheerSound Sound, string Glyph)[] Tiles =
    [
        // Segoe Fluent Icons standing in for the Mac's SF Symbols.
        (KaraokeCheerSound.Applause, ""), (KaraokeCheerSound.Cheer, ""), (KaraokeCheerSound.Laugh, ""), (KaraokeCheerSound.Wow, ""),
    ];

    private StackPanel CheerPad()
    {
        var panel = new StackPanel { Spacing = 12 };
        panel.Children.Add(Header(KaraokeCheerCopy.Title, text: KaraokeCheerCopy.Place));
        var tiles = new Grid { ColumnSpacing = 10 };
        for (var i = 0; i < Tiles.Length; i++)
        {
            var (sound, glyph) = Tiles[i];
            var title = KaraokeCheerSounds.Title(sound);
            var content = new StackPanel { Spacing = 8, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
            content.Children.Add(new FontIcon { Glyph = glyph, FontSize = 26 });
            content.Children.Add(new TextBlock { Text = title, FontSize = 13, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Center });
            var tile = new Button
            {
                Content = content, Height = 84, HorizontalAlignment = HorizontalAlignment.Stretch, CornerRadius = new CornerRadius(14),
                Background = Resource<Brush>("ControlFillColorSecondaryBrush"),
            };
            AutomationProperties.SetName(tile, $"Play {title}");
            tile.Click += (_, _) => _s.Cheer?.Play(sound);
            tiles.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            Grid.SetColumn(tile, i);
            tiles.Children.Add(tile);
            _tiles.Add(tile);
        }
        panel.Children.Add(tiles);

        var (volumeRoot, volume) = ValueSlider(KaraokeCheerCopy.Volume, v => Update(s => s with { KaraokeCheerVolume = KaraokeMicEffects.Unit(v) }));
        AutomationProperties.SetHelpText(volume, "How loud the Cheer pad's sounds are through this PC");
        _cheerVolume = volume;
        var volumeRow = new StackPanel { Spacing = 4, Margin = new Thickness(0, 2, 0, 0) };
        volumeRow.Children.Add(volumeRoot);
        volumeRow.Children.Add(Caption(KaraokeCheerCopy.VolumeCaption));
        panel.Children.Add(volumeRow);
        panel.Children.Add(Divider());

        var floats = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10 };
        foreach (var (emoji, name) in KaraokeCheer.Emoji)
        {
            var button = new Button
            {
                Content = new TextBlock { Text = emoji, FontSize = 24, FontFamily = new FontFamily("Segoe UI Emoji") },
                Width = 44, Height = 44, Padding = new Thickness(0), CornerRadius = new CornerRadius(22),
                Background = Resource<Brush>("ControlFillColorSecondaryBrush"),
            };
            ToolTipService.SetToolTip(button, $"Float {emoji} up the TV");
            AutomationProperties.SetName(button, $"Float {name} on the TV");
            button.Click += (_, _) => _s.Cheer?.Float(emoji);
            floats.Children.Add(button);
            _emoji.Add(button);
        }
        var floatRow = new Grid();
        floatRow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        floatRow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        floatRow.Children.Add(new TextBlock { Text = KaraokeCheerCopy.Float, VerticalAlignment = VerticalAlignment.Center });
        Grid.SetColumn(floats, 1);
        floatRow.Children.Add(floats);
        panel.Children.Add(floatRow);
        panel.Children.Add(_floatCaption);
        panel.Children.Add(Divider());

        _cheerAuto.Header = KaraokeCheerCopy.Auto;
        _cheerAuto.Toggled += (_, _) => Update(s => s with { KaraokeCheerAuto = _cheerAuto.IsOn });
        var auto = new StackPanel { Spacing = 4 };
        auto.Children.Add(_cheerAuto);
        auto.Children.Add(Caption(KaraokeCheerCopy.AutoCaption));
        panel.Children.Add(auto);
        return panel;
    }

    private static Border Divider() => new()
    {
        Height = 1, Margin = new Thickness(0, 2, 0, 2), Background = Resource<Brush>("DividerStrokeColorDefaultBrush"),
    };

    private void RefreshCheer(AppSettings settings)
    {
        var silent = settings.KaraokeCheerVolume < 0.005;
        for (var i = 0; i < _tiles.Count; i++)
        {
            _tiles[i].IsEnabled = !silent && _s.Cheer is not null;
            ToolTipService.SetToolTip(_tiles[i], KaraokeCheerCopy.TileHelp(Tiles[i].Sound, silent));
        }
        if (_cheerVolume is { } volume) Put(volume, settings.KaraokeCheerVolume);
        foreach (var button in _emoji) button.IsEnabled = settings.Karaoke && _s.Cheer is not null;
        _floatCaption.Text = settings.Karaoke ? KaraokeCheerCopy.FloatCaption : KaraokeCheerCopy.FloatOff;
        Put(_cheerAuto, settings.KaraokeCheerAuto);
    }

    // ---- Karaoke Settings ----

    private StackPanel SettingsSection()
    {
        var panel = new StackPanel { Spacing = 10 };
        panel.Children.Add(Header("Karaoke Settings"));
        panel.Children.Add(ChoiceRow("Layout", _layout));
        panel.Children.Add(ChoiceRow("Font", _font));
        panel.Children.Add(ChoiceRow("Title", _title));
        panel.Children.Add(ChoiceRow("Background", _background));
        if (_s.Screen is not null) panel.Children.Add(ChoiceRow("Full screen", _fullScreen));
        _layout.SelectionChanged += (_, _) => Choose(KaraokePanel.LayoutRow, _layout);
        _font.SelectionChanged += (_, _) => Choose(KaraokePanel.FontRow, _font);
        _title.SelectionChanged += (_, _) => Choose(KaraokePanel.TitleRow, _title);
        _background.SelectionChanged += (_, _) =>
        {
            if (_putting || Chosen(_background) is not { } id) return;
            var choice = KaraokeBackgroundChoices.Choose(Settings, id, PanelSources());
            if (choice.PickFolder) _ = PickFolderAsync();
            else if (choice.Settings is not null) Update(s => KaraokeBackgroundChoices.Choose(s, id, PanelSources()).Settings ?? s);
        };
        _fullScreen.SelectionChanged += (_, _) =>
        {
            if (_putting || Chosen(_fullScreen) is not { } id) return;
            var display = id == KaraokePanel.OffItem ? null : id;
            if (_s.Screen is { } screen && screen.Raised?.Id != display) screen.Choose(display);
        };
        return panel;
    }

    private KaraokePanelSources PanelSources() => new() { Screen = _s.Screen };

    private void Choose(string row, ComboBox combo)
    {
        if (_putting || Chosen(combo) is not { } id) return;
        Update(s => KaraokePanel.Choose(s, row, id, PanelSources()).Settings ?? s);
    }

    private void RefreshSettings(AppSettings settings)
    {
        static (string, string) Item(KaraokeMenuItem item) => (item.Id, item.Title);
        static string? Checked(IEnumerable<KaraokeMenuItem> items) => items.FirstOrDefault(i => i.Checked)?.Id;
        var layouts = KaraokePanel.LayoutItems(settings);
        Fill(_layout, layouts.Select(Item), Checked(layouts));
        var fonts = KaraokePanel.FontItems(settings);
        Fill(_font, fonts.Select(Item), Checked(fonts));
        // The Mac's Title pop-up lists the modes alone.
        var titles = KaraokePanel.TitleItems(settings).Where(i => i.Kind == KaraokeMenuItemKind.Item && !i.Id.StartsWith("corner.", StringComparison.Ordinal)).ToList();
        Fill(_title, titles.Select(Item), Checked(titles));
        Fill(_background, KaraokeBackgroundChoices.All(settings), KaraokeBackgroundChoices.Current(settings));
        if (_s.Screen is { } screen)
        {
            var displays = screen.Displays();
            var chosen = displays.Any(d => d.Id == settings.KaraokeScreen) ? settings.KaraokeScreen! : KaraokePanel.OffItem;
            Fill(_fullScreen, [(KaraokePanel.OffItem, "Off"), .. displays.Select(d => (d.Id, d.Name))], chosen);
            AutomationProperties.SetItemStatus(_fullScreen, KaraokeControlsCopy.FullScreen(settings.KaraokeScreen, displays));
        }
    }

    /// <summary>Windows' folder picker for My Videos; the folder chosen is kept and played.</summary>
    private async Task PickFolderAsync()
    {
        try
        {
            var picker = new Microsoft.Windows.Storage.Pickers.FolderPicker(AppWindow.Id);
            var folder = await picker.PickSingleFolderAsync();
            if (folder?.Path is { Length: > 0 } path) _s.Settings.Update(s => KaraokePanel.WithVideoFolder(s, path));
            else Refresh();
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            _host.Log.App.Warn("Windows' folder picker couldn't be shown for Karaoke's videos.", ex);
        }
    }

    // ---- Top Scores ----

    private StackPanel RankingSection()
    {
        var panel = new StackPanel { Spacing = 8 };
        panel.Children.Add(Header(KaraokeControlsCopy.TopScores, text: KaraokeControlsCopy.LastDays));
        panel.Children.Add(_ranking);
        _clear.Margin = new Thickness(0, 2, 0, 0);
        _clear.Click += (_, _) => _ = ConfirmClearAsync();
        panel.Children.Add(_clear);
        return panel;
    }

    private void RefreshRanking()
    {
        var ranking = _s.Scoring?.Ranking;
        var entries = ranking?.Entries ?? [];
        _clear.IsEnabled = entries.Count > 0;
        var rows = KaraokeRankingRow.Rows(entries, DateTimeOffset.Now, ranking?.TonightSince, _s.Scoring?.Model.RankedEntry?.Id);
        if (_shownRows is not null && _shownRows.SequenceEqual(rows)) return;
        _shownRows = rows;
        _ranking.Children.Clear();
        if (rows.Count == 0)
        {
            var none = Caption(KaraokeControlsCopy.NoScores);
            none.Margin = new Thickness(0, 6, 0, 6);
            _ranking.Children.Add(none);
            return;
        }
        foreach (var row in rows) _ranking.Children.Add(RankingRow(row));
    }

    /// <summary>One row: rank, score, song with its "Tonight" tag, who and when; the song just sung highlighted.</summary>
    private static Border RankingRow(KaraokeRankingRow row)
    {
        var grid = new Grid { ColumnSpacing = 10 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(14) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(28) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.Children.Add(new TextBlock
        {
            Text = row.Rank.ToString(System.Globalization.CultureInfo.CurrentCulture), FontSize = 13, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
            Foreground = Resource<Brush>("TextFillColorSecondaryBrush"), HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center,
        });
        var score = new TextBlock
        {
            Text = row.Score.ToString(System.Globalization.CultureInfo.CurrentCulture), FontSize = 15, FontWeight = Microsoft.UI.Text.FontWeights.Bold,
            HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Center,
        };
        Grid.SetColumn(score, 1);
        grid.Children.Add(score);
        var title = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
        title.Children.Add(new TextBlock { Text = row.Title, TextTrimming = TextTrimming.CharacterEllipsis });
        if (row.Tonight)
        {
            title.Children.Add(new Border
            {
                Background = Resource<Brush>("AccentFillColorDefaultBrush"), CornerRadius = new CornerRadius(8), Padding = new Thickness(6, 1, 6, 1),
                VerticalAlignment = VerticalAlignment.Center,
                Child = new TextBlock
                {
                    Text = "Tonight", FontSize = 10, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
                    Foreground = Resource<Brush>("TextOnAccentFillColorPrimaryBrush"),
                },
            });
        }
        var text = new StackPanel { Spacing = 1 };
        text.Children.Add(title);
        text.Children.Add(new TextBlock { Text = row.Detail, Style = Resource<Style>("SettingsCaption"), TextTrimming = TextTrimming.CharacterEllipsis });
        Grid.SetColumn(text, 2);
        grid.Children.Add(text);
        var border = new Border { Child = grid, Padding = new Thickness(6, 4, 6, 4), CornerRadius = new CornerRadius(6) };
        if (row.IsNew && Resource<Brush>("AccentFillColorDefaultBrush") is SolidColorBrush accent)
            border.Background = new SolidColorBrush(accent.Color) { Opacity = 0.18 };
        AutomationProperties.SetName(border, $"Number {row.Rank}, {row.Score}, {row.Title}, {row.Detail}{(row.Tonight ? ", tonight" : "")}");
        return border;
    }

    private async Task ConfirmClearAsync()
    {
        if (_s.Scoring?.Ranking is not { } ranking || _root.XamlRoot is null) return;
        var dialog = new ContentDialog
        {
            Title = KaraokeControlsCopy.ClearTitle, Content = KaraokeControlsCopy.ClearMessage,
            PrimaryButtonText = "Clear Ranking", CloseButtonText = "Cancel", DefaultButton = ContentDialogButton.Close,
            XamlRoot = _root.XamlRoot, RequestedTheme = _root.RequestedTheme,
        };
        if (await dialog.ShowAsync() == ContentDialogResult.Primary) ranking.Clear();
    }
}
