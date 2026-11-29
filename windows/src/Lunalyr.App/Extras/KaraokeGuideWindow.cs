using Lunalyr.App.Hosting;
using Lunalyr.Shell.Extras;
using Microsoft.UI;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.System;
using static Lunalyr.App.Settings.SettingsKit;

namespace Lunalyr.App.Extras;

/// <summary>
/// The Karaoke how-to (the Mac's KaraokeGuideView and KaraokeGuideWindowController, TB179): why Windows can't lower the
/// vocals, the three steps (Sing on an iPhone or iPad, AirPlay it here, Lunalyr follows along) and the video line, with
/// "Don't show this again" and Done. Esc closes it as Done does. A small window of its own, so the wallpaper and the
/// lyrics stay uncovered; one per app, brought forward when asked again. Looks like Settings (Mica, the app's theme).
/// </summary>
internal sealed class KaraokeGuideWindow : Window
{
    private const double WidthDips = 460;
    private const double HeightDips = 520;

    private readonly AppHost _host;
    private readonly Grid _root = new();
    private readonly CheckBox _dontShow = new() { Content = KaraokeGuideCopy.DontShow };
    private readonly Button _done = new() { Content = KaraokeGuideCopy.Done };
    private bool _closed;

    internal KaraokeGuideWindow(AppHost host)
    {
        _host = host;
        Title = KaraokeGuideCopy.Title;
        SystemBackdrop = new MicaBackdrop();
        Interop.AppIcon.Apply(AppWindow);
        var scale = Interop.Win32.GetDpiForSystem() / 96.0;
        AppWindow.Resize(new Windows.Graphics.SizeInt32((int)Math.Round(WidthDips * scale), (int)Math.Round(HeightDips * scale)));
        if (AppWindow.Presenter is OverlappedPresenter presenter)
        {
            presenter.IsMinimizable = false;
            presenter.IsMaximizable = false;
            presenter.IsResizable = false;
        }
        var work = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Primary).WorkArea;
        AppWindow.Move(new Windows.Graphics.PointInt32(work.X + Math.Max(0, (work.Width - AppWindow.Size.Width) / 2),
            work.Y + Math.Max(0, (work.Height - AppWindow.Size.Height) / 2)));

        var secondary = Resource<Brush>("TextFillColorSecondaryBrush");
        var content = new StackPanel { Spacing = 20, Padding = new Thickness(28, 24, 28, 12) };
        var heading = new TextBlock { Text = KaraokeGuideCopy.Title, TextWrapping = TextWrapping.Wrap, Style = Resource<Style>("SubtitleTextBlockStyle") };
        AutomationProperties.SetHeadingLevel(heading, AutomationHeadingLevel.Level1);
        var intro = new StackPanel { Spacing = 8 };
        intro.Children.Add(heading);
        intro.Children.Add(new TextBlock { Text = KaraokeGuideCopy.Lead, TextWrapping = TextWrapping.Wrap, Foreground = secondary });
        content.Children.Add(intro);

        var steps = new StackPanel { Spacing = 14 };
        for (var i = 0; i < KaraokeGuideCopy.Steps.Count; i++) steps.Children.Add(Step(i, secondary));
        content.Children.Add(steps);
        content.Children.Add(new TextBlock { Text = KaraokeGuideCopy.Video, TextWrapping = TextWrapping.Wrap, Style = Resource<Style>("CaptionTextBlockStyle"), Foreground = secondary });

        _dontShow.IsChecked = host.Settings.Current.KaraokeGuideHidden;
        _done.Style = Resource<Style>("AccentButtonStyle");
        _done.MinWidth = 88;
        _done.Click += (_, _) => Finish();
        var footer = new Grid { ColumnSpacing = 12, Padding = new Thickness(28, 12, 28, 20) };
        footer.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        footer.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        footer.Children.Add(_dontShow);
        Grid.SetColumn(_done, 1);
        footer.Children.Add(_done);

        _root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        _root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        _root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        _root.Children.Add(new ScrollViewer { Content = content, VerticalScrollBarVisibility = ScrollBarVisibility.Auto });
        var divider = new Border { Height = 1, Background = Resource<Brush>("DividerStrokeColorDefaultBrush") };
        Grid.SetRow(divider, 1);
        _root.Children.Add(divider);
        Grid.SetRow(footer, 2);
        _root.Children.Add(footer);
        _root.KeyDown += (_, e) =>
        {
            if (e.Handled || e.Key != VirtualKey.Escape) return;
            e.Handled = true;
            Finish();
        };
        Closed += (_, _) => _closed = true;
        ApplyTheme();
        Content = _root;
    }

    public bool IsOpen => !_closed;

    /// <summary>One numbered step: an accent disc with its number, the step's title and what to do.</summary>
    private static Grid Step(int index, Brush secondary)
    {
        var step = KaraokeGuideCopy.Steps[index];
        var row = new Grid { ColumnSpacing = 12 };
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        var disc = new Border
        {
            Width = 22,
            Height = 22,
            CornerRadius = new CornerRadius(11),
            VerticalAlignment = VerticalAlignment.Top,
            Margin = new Thickness(0, 1, 0, 0),
            Background = Resource<Brush>("AccentFillColorDefaultBrush"),
            Child = new TextBlock
            {
                Text = (index + 1).ToString(System.Globalization.CultureInfo.InvariantCulture),
                FontSize = 12,
                FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
                Foreground = Resource<Brush>("TextOnAccentFillColorPrimaryBrush"),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
            },
        };
        var words = new StackPanel { Spacing = 2 };
        words.Children.Add(new TextBlock { Text = step.Title, TextWrapping = TextWrapping.Wrap, Style = Resource<Style>("BodyStrongTextBlockStyle") });
        words.Children.Add(new TextBlock { Text = step.Detail, TextWrapping = TextWrapping.Wrap, Foreground = secondary });
        Grid.SetColumn(words, 1);
        row.Children.Add(disc);
        row.Children.Add(words);
        // Narrator reads the step as one sentence, as the Mac's VoiceOver label.
        AutomationProperties.SetName(row, KaraokeGuideCopy.Spoken(index));
        AutomationProperties.SetAccessibilityView(disc, AccessibilityView.Raw);
        AutomationProperties.SetAccessibilityView(words, AccessibilityView.Raw);
        return row;
    }

    /// <summary>Done or Esc: "Don't show this again" is kept, and the window closes.</summary>
    private void Finish()
    {
        var hidden = _dontShow.IsChecked == true;
        _host.Settings.Update(s => s with { KaraokeGuideHidden = hidden });
        Close();
    }

    /// <summary>
    /// Shown and brought forward with Done focused. <paramref name="quiet"/> (<c>--quiet-windows</c>): shown without being
    /// activated and under every other window.
    /// </summary>
    internal void Open(bool quiet)
    {
        _dontShow.IsChecked = _host.Settings.Current.KaraokeGuideHidden;
        if (quiet)
        {
            AppWindow.Show(activateWindow: false);
            Interop.Win32.SendToBottom(Win32Interop.GetWindowFromWindowId(AppWindow.Id));
            return;
        }
        AppWindow.Show(activateWindow: true);
        Activate();
        _done.Focus(FocusState.Programmatic);
    }

    private void ApplyTheme()
    {
        var theme = _host.ThemeOverride ?? _host.Settings.Current.AppTheme;
        _root.RequestedTheme = theme switch { "light" => ElementTheme.Light, "dark" => ElementTheme.Dark, _ => ElementTheme.Default };
        AppWindow.TitleBar.PreferredTheme = theme switch
        {
            "light" => TitleBarTheme.Light,
            "dark" => TitleBarTheme.Dark,
            _ => TitleBarTheme.UseDefaultAppMode,
        };
    }
}
