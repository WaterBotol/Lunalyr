using Lunalyr.App.Hosting;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Platform.Settings;
using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Settings;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using static Lunalyr.App.Settings.SettingsKit;

namespace Lunalyr.App.Karaoke;

/// <summary>What the window reads and changes (the Mac's <c>KaraokeControlsSources</c>).</summary>
internal sealed record KaraokeControlsSources
{
    public required SettingsStore<AppSettings> Settings { get; init; }
    public required Func<KaraokeSongNow> Song { get; init; }
    public KaraokeScoringService? Scoring { get; init; }
    public KaraokeMonitorService? Monitor { get; init; }
    public KaraokeCheerService? Cheer { get; init; }
    /// <summary>Song Melodies' charts (null: the section isn't shown).</summary>
    public KaraokeMelodies? Melodies { get; init; }
    public IKaraokeInputDevices? Devices { get; init; }
    public IKaraokeFullScreen? Screen { get; init; }
    /// <summary>The raised display's bounds on the desktop, in pixels, or null (the full-screen part knows its displays).</summary>
    public Func<KaraokeDisplay, KaraokeRect?> Bounds { get; init; } = _ => null;
}

/// <summary>
/// Karaoke Controls (U7; the Mac's KaraokeControlsWindow.swift and KaraokeControlsView.swift, Test Builds 180–191), built
/// in code. Left: Now Playing, Scoring, Microphones (Hear mics through this PC, then each pick with its name, level,
/// effects and sliders, then Add Microphone), the Cheer Pad. Right: Karaoke Settings, Song Melodies and Top Scores · last
/// 30 days. One
/// window per app, 960 × 720 (no smaller than 900 × 560), where it was last left. It never sits on the raised karaoke
/// screen (KaraokeControlsPlacement): moved to the middle of another display, or put away while full screen lasts when
/// there is none. Closing saves where it was and lets it go (the Mac's windowWillClose, re-implemented from its behaviour).
/// Built but never opened while it was written: nothing here was seen on screen. Every word and rule is Shell's
/// (KaraokeControlsCopy and the rest), tested there.
/// </summary>
internal sealed partial class KaraokeControlsWindow : Window
{
    private const double WidthDips = 960, HeightDips = 720, MinWidthDips = 900, MinHeightDips = 560, LeftWidth = 500;

    private readonly AppHost _host;
    private readonly KaraokeControlsSources _s;
    private readonly Grid _root = new();
    private readonly DispatcherQueueTimer _meters;
    private readonly DispatcherQueueTimer _clock;
    private bool _closed, _putting, _hiddenWhileRaised;

    // Now Playing
    private readonly TextBlock _songTitle = new() { FontSize = 15, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, TextTrimming = TextTrimming.CharacterEllipsis };
    private readonly TextBlock _songArtist = new() { TextTrimming = TextTrimming.CharacterEllipsis };
    private readonly ProgressBar _progress = new() { Minimum = 0, Maximum = 1, VerticalAlignment = VerticalAlignment.Center };
    private readonly TextBlock _elapsed = new(), _total = new();
    private readonly Grid _progressRow = new() { ColumnSpacing = 8, Margin = new Thickness(0, 2, 0, 0) };

    // Scoring
    private readonly ToggleSwitch _scoring = new() { Header = "Scoring", OnContent = "", OffContent = "" };
    private readonly TextBlock _scoringCaption = Caption("");

    // Microphones
    private readonly TextBlock _micsValue = new();
    private readonly StackPanel _mics = new() { Spacing = 10 };
    private readonly Button _add = new();
    private string _micsKey = "";
    private readonly List<MicView> _micViews = [];

    // Cheer pad
    private readonly List<Button> _tiles = [];
    private Slider? _cheerVolume;
    private readonly List<Button> _emoji = [];
    private readonly TextBlock _floatCaption = Caption("");
    private readonly ToggleSwitch _cheerAuto = new() { OnContent = "", OffContent = "" };

    // Karaoke Settings
    private readonly ComboBox _layout = Choice("Layout"), _font = Choice("Font"), _title = Choice("Title"),
                              _background = Choice("Background"), _fullScreen = Choice("Full screen");

    // Top Scores
    private readonly StackPanel _ranking = new() { Spacing = 2 };
    private readonly Button _clear = new() { Content = KaraokeControlsCopy.ClearRanking, HorizontalAlignment = HorizontalAlignment.Right };

    /// <summary>One pick's row: its name, meter, effects and sliders.</summary>
    private sealed record MicView(string Id, TextBox Name, TextBlock Source, Border[] Meter, ComboBox Effects, Slider Volume, Slider Echo,
                                  Slider Reverb, FrameworkElement Root);

    internal KaraokeControlsWindow(AppHost host, KaraokeControlsSources sources)
    {
        _host = host;
        _s = sources;
        Title = KaraokeControlsCopy.Title;
        SystemBackdrop = new MicaBackdrop();
        Interop.AppIcon.Apply(AppWindow);
        if (AppWindow.Presenter is OverlappedPresenter presenter)
        {
            presenter.PreferredMinimumWidth = Scaled(MinWidthDips);
            presenter.PreferredMinimumHeight = Scaled(MinHeightDips);
        }
        PlaceAtStart();

        var left = new StackPanel { Spacing = 22, Width = LeftWidth, Margin = new Thickness(28, 0, 24, 0) };
        left.Children.Add(NowPlaying());
        left.Children.Add(ScoringRow());
        left.Children.Add(Microphones());
        left.Children.Add(CheerPad());
        var right = new StackPanel { Spacing = 26, Margin = new Thickness(24, 0, 28, 0) };
        right.Children.Add(SettingsSection());
        if (_s.Melodies is not null) right.Children.Add(MelodiesSection());
        right.Children.Add(RankingSection());
        var columns = new Grid { Padding = new Thickness(0, 24, 0, 20) };
        columns.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        columns.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1) });
        columns.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        columns.Children.Add(left);
        // The column rule runs to the foot of the window.
        var rule = new Border { Background = Resource<Brush>("DividerStrokeColorDefaultBrush"), Margin = new Thickness(0, 0, 0, 16) };
        Grid.SetColumn(rule, 1);
        columns.Children.Add(rule);
        Grid.SetColumn(right, 2);
        columns.Children.Add(right);
        var scroll = new ScrollViewer { Content = columns, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
        _root.Children.Add(scroll);
        _root.KeyDown += (_, e) =>
        {
            if (e.Handled || e.Key != Windows.System.VirtualKey.Escape) return;
            e.Handled = true;
            Close();
        };
        Content = _root;
        ApplyTheme();

        _meters = DispatcherQueue.CreateTimer();
        _meters.Interval = TimeSpan.FromMilliseconds(50);
        _meters.Tick += (_, _) => ShowLevels();
        _clock = DispatcherQueue.CreateTimer();
        _clock.Interval = TimeSpan.FromSeconds(1);
        _clock.Tick += (_, _) => ShowSong();
        Follow(true);
        Refresh();
        ShowSong();
        Closed += (_, _) =>
        {
            // AppWindow.Closing comes only from the title bar's close; Esc and the host close through here.
            try
            {
                if (!_closed) SaveFrame();
            }
            catch (Exception ex) when (ex is not OutOfMemoryException)
            {
                _host.Log.App.Warn("Karaoke Controls couldn't keep where it was.", ex);
            }
            _closed = true;
            _meters.Stop();
            _clock.Stop();
            Follow(false);
        };
        AppWindow.Closing += (_, _) => SaveFrame();
        AppWindow.Changed += (_, e) =>
        {
            if (e.DidVisibilityChange) Pace();
            if (e.DidPositionChange || e.DidSizeChange) Place();
        };
    }

    public bool IsOpen => !_closed;

    /// <summary>Shows it, or brings it forward. <paramref name="quiet"/>: under every other window, not activated.</summary>
    internal void Open(bool quiet)
    {
        _hiddenWhileRaised = false;
        if (quiet)
        {
            AppWindow.Show(activateWindow: false);
            Interop.Win32.SendToBottom(Microsoft.UI.Win32Interop.GetWindowFromWindowId(AppWindow.Id));
        }
        else
        {
            AppWindow.Show(activateWindow: true);
            Activate();
        }
        Pace();
        Place();
    }

    internal void ApplyTheme()
    {
        var theme = _host.ThemeOverride ?? _s.Settings.Current.AppTheme;
        _root.RequestedTheme = theme switch { "light" => ElementTheme.Light, "dark" => ElementTheme.Dark, _ => ElementTheme.Default };
        AppWindow.TitleBar.PreferredTheme = theme switch
        {
            "light" => TitleBarTheme.Light,
            "dark" => TitleBarTheme.Dark,
            _ => TitleBarTheme.UseDefaultAppMode,
        };
    }

    private AppSettings Settings => _s.Settings.Current;

    private void Update(Func<AppSettings, AppSettings> change)
    {
        if (!_putting) _s.Settings.Update(change);
    }

    // ---- Following what changes ----

    private void Follow(bool on)
    {
        if (on)
        {
            _s.Settings.Changed += OnSettings;
            if (_s.Scoring is { } scoring)
            {
                scoring.Model.Changed += OnAnything;
                scoring.Ranking.Changed += OnAnything;
            }
            if (_s.Monitor is { } monitor) monitor.Changed += OnAnything;
            if (_s.Melodies is { } melodies) melodies.Changed += OnAnything;
            if (_s.Screen is { } screen) screen.Changed += OnScreen;
        }
        else
        {
            _s.Settings.Changed -= OnSettings;
            if (_s.Scoring is { } scoring)
            {
                scoring.Model.Changed -= OnAnything;
                scoring.Ranking.Changed -= OnAnything;
            }
            if (_s.Monitor is { } monitor) monitor.Changed -= OnAnything;
            if (_s.Melodies is { } melodies) melodies.Changed -= OnAnything;
            if (_s.Screen is { } screen) screen.Changed -= OnScreen;
        }
    }

    private void OnSettings(object? sender, SettingsChangedEventArgs<AppSettings> e) => OnAnything(sender, e);

    private void OnAnything(object? sender, EventArgs e) => DispatcherQueue.TryEnqueue(() =>
    {
        if (!_closed) Refresh();
    });

    private void OnScreen(object? sender, EventArgs e) => DispatcherQueue.TryEnqueue(() =>
    {
        if (_closed) return;
        Refresh();
        Place();
    });

    /// <summary>The meters run only while the window shows; the song's time only while it shows.</summary>
    private void Pace()
    {
        if (_closed) return;
        if (AppWindow.IsVisible)
        {
            _meters.Start();
            _clock.Start();
        }
        else
        {
            _meters.Stop();
            _clock.Stop();
        }
    }

    // ---- Placement ----

    /// <summary>Where it was last left while that is on a display; otherwise 960 × 720 in the middle of the primary display.</summary>
    private void PlaceAtStart()
    {
        if (Settings.KaraokeControlsWindow is [var x, var y, var w, var h]
            && DisplayArea.FindAll() is var areas && Enumerable.Range(0, areas.Count).Any(i => Rect(areas[i].WorkArea).Overlaps(new KaraokeRect(x, y, w, h))))
        {
            AppWindow.MoveAndResize(new Windows.Graphics.RectInt32((int)x, (int)y, (int)w, (int)h));
            return;
        }
        var work = DisplayArea.Primary.WorkArea;
        var width = Math.Min(Scaled(WidthDips), work.Width);
        var height = Math.Min(Scaled(HeightDips), work.Height);
        AppWindow.MoveAndResize(new Windows.Graphics.RectInt32(work.X + (work.Width - width) / 2, work.Y + (work.Height - height) / 2, width, height));
    }

    private void SaveFrame()
    {
        var p = AppWindow.Position;
        var size = AppWindow.Size;
        if (size.Width <= 0 || size.Height <= 0 || _hiddenWhileRaised) return;
        _s.Settings.Update(s => s with { KaraokeControlsWindow = [p.X, p.Y, size.Width, size.Height] });
    }

    /// <summary>Applies the placement rule: full screen started or ended, the window moved, or a display came or went.</summary>
    private void Place()
    {
        if (_closed) return;
        var raised = _s.Screen?.Raised is { } display ? _s.Bounds(display) : null;
        var areas = DisplayArea.FindAll();
        var screens = Enumerable.Range(0, areas.Count).Select(i => new KaraokeControlsPlacement.Screen(Rect(areas[i].OuterBounds), Rect(areas[i].WorkArea)))
                                .ToList();
        var p = AppWindow.Position;
        var size = AppWindow.Size;
        var action = KaraokeControlsPlacement.Place(new KaraokeRect(p.X, p.Y, size.Width, size.Height), raised, screens);
        switch (action.Kind)
        {
            case KaraokeControlsPlacement.Kind.Move:
                var f = action.Frame;
                AppWindow.MoveAndResize(new Windows.Graphics.RectInt32((int)f.X, (int)f.Y, (int)f.Width, (int)f.Height));
                BringBack();
                break;
            case KaraokeControlsPlacement.Kind.Hide:
                if (!AppWindow.IsVisible) return;
                _hiddenWhileRaised = true;
                AppWindow.Hide();
                break;
            default:
                BringBack();
                break;
        }
    }

    private void BringBack()
    {
        if (!_hiddenWhileRaised) return;
        _hiddenWhileRaised = false;
        AppWindow.Show(activateWindow: false);
    }

    private static KaraokeRect Rect(Windows.Graphics.RectInt32 r) => new(r.X, r.Y, r.Width, r.Height);

    private static int Scaled(double dips) => (int)Math.Round(dips * Interop.Win32.GetDpiForSystem() / 96.0);

    // ---- Shared parts ----

    /// <summary>A section's header with its value at the trailing edge (the Mac's <c>ThemedSectionHeader</c>).</summary>
    private static Grid Header(string title, TextBlock? value = null, string? text = null)
    {
        var grid = new Grid { Margin = new Thickness(0, 0, 0, 2) };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var heading = new TextBlock { Text = title, Style = Resource<Style>("BodyStrongTextBlockStyle") };
        AutomationProperties.SetHeadingLevel(heading, Microsoft.UI.Xaml.Automation.Peers.AutomationHeadingLevel.Level2);
        grid.Children.Add(heading);
        value ??= new TextBlock();
        if (text is not null) value.Text = text;
        value.Style = Resource<Style>("SettingsCaption");
        value.VerticalAlignment = VerticalAlignment.Center;
        Grid.SetColumn(value, 1);
        grid.Children.Add(value);
        return grid;
    }

    private static ComboBox Choice(string name)
    {
        var combo = new ComboBox { MinWidth = 200, HorizontalAlignment = HorizontalAlignment.Right };
        AutomationProperties.SetName(combo, name);
        return combo;
    }

    /// <summary>A name and its pop-up on one line (the Mac's <c>ChoiceMenu</c>, one line).</summary>
    private static Grid ChoiceRow(string name, ComboBox combo)
    {
        var grid = new Grid();
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.Children.Add(new TextBlock { Text = name, VerticalAlignment = VerticalAlignment.Center });
        Grid.SetColumn(combo, 1);
        grid.Children.Add(combo);
        return grid;
    }

    /// <summary>Fills <paramref name="combo"/> with (id, title) items, <paramref name="selected"/> chosen, without reporting a choice.</summary>
    private void Fill(ComboBox combo, IEnumerable<(string Id, string Title)> items, string? selected)
    {
        var list = items.ToList();
        var same = combo.Items.Count == list.Count
                   && combo.Items.Cast<ComboBoxItem>().Select(i => ((string)i.Tag, i.Content as string)).SequenceEqual(list.Select(i => (i.Id, (string?)i.Title)));
        _putting = true;
        try
        {
            if (!same)
            {
                combo.Items.Clear();
                foreach (var (id, title) in list) combo.Items.Add(new ComboBoxItem { Content = title, Tag = id });
            }
            var index = list.FindIndex(i => i.Id == selected);
            if (combo.SelectedIndex != index) combo.SelectedIndex = index;
        }
        finally
        {
            _putting = false;
        }
    }

    private static string? Chosen(ComboBox combo) => combo.SelectedItem is ComboBoxItem { Tag: string id } ? id : null;

    /// <summary>A 0…1 slider with its title and value, "Off" at 0 (the Mac's <c>ValueSlider</c>).</summary>
    private static (FrameworkElement Root, Slider Slider) ValueSlider(string title, Action<double> changed)
    {
        var slider = new Slider { Minimum = 0, Maximum = 1, StepFrequency = 0.01, IsThumbToolTipEnabled = false };
        AutomationProperties.SetName(slider, title);
        var value = new TextBlock { Style = Resource<Style>("SettingsCaption"), HorizontalAlignment = HorizontalAlignment.Right };
        var top = new Grid();
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        top.Children.Add(new TextBlock { Text = title, Style = Resource<Style>("SettingsCaption") });
        Grid.SetColumn(value, 1);
        top.Children.Add(value);
        slider.ValueChanged += (_, e) =>
        {
            value.Text = KaraokeControlsCopy.Percent(e.NewValue);
            AutomationProperties.SetItemStatus(slider, value.Text);
            changed(e.NewValue);
        };
        value.Text = KaraokeControlsCopy.Percent(slider.Value);
        var root = new StackPanel { Spacing = 0 };
        root.Children.Add(top);
        root.Children.Add(slider);
        return (root, slider);
    }

    private void Put(Slider slider, double value)
    {
        if (Math.Abs(slider.Value - value) < 1e-9) return;
        _putting = true;
        try
        {
            slider.Value = value;
        }
        finally
        {
            _putting = false;
        }
    }

    private void Put(ToggleSwitch toggle, bool on)
    {
        if (toggle.IsOn == on) return;
        _putting = true;
        try
        {
            toggle.IsOn = on;
        }
        finally
        {
            _putting = false;
        }
    }

    // ---- Refresh ----

    private void Refresh()
    {
        var settings = Settings;
        var picks = KaraokeMicEdits.Picks(settings);
        // Scoring
        Put(_scoring, settings.KaraokeScoring);
        _scoringCaption.Text = KaraokeControlsCopy.Scoring(settings.KaraokeScoring, settings.Karaoke, picks.Count,
                                                           _s.Scoring?.Model.Status ?? KaraokeScoringStatus.Off);
        RefreshMicrophones(settings, picks);
        RefreshCheer(settings);
        RefreshSettings(settings);
        RefreshMelodies();
        RefreshRanking();
    }
}
