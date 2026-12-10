using Lunalyr.App.Hosting;
using Lunalyr.App.Settings;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Shell.Settings;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;

namespace Lunalyr.App;

/// <summary>
/// The settings window: Mica, a NavigationView with the Mac's three groups and nine pages (<see cref="SettingsNav"/>), each built in code on first visit from <see cref="SettingsKit"/> rows that write to the settings store, which the
/// running wallpaper follows at once. Values are set from code (no runtime data binding, which Native AOT would trim).
/// </summary>
public sealed partial class SettingsWindow : Window
{
    private readonly AppHost _host;
    private readonly SettingsContext _ctx;
    private readonly Dictionary<string, UIElement> _pages = [];
    private SettingsPreview? _preview;

    internal SettingsWindow(AppHost host, string? page = null)
    {
        _host = host;
        InitializeComponent();
        ExtendsContentIntoTitleBar = true;
        SetTitleBar(TitleBar);
        SizeWindow();
        SetUpSearch();

        _ctx = new SettingsContext(host.Settings, DispatcherQueue, message => host.Log.App.Info(message));
        _ctx.OnRefresh(_ => ApplyTheme());
        // "0.8.1+<40-hex commit>" reads as "Version 0.8.1 (513d709)"; the full text stays selectable in the log.
        var parts = host.Version.Split('+', 2);
        VersionText.Text = parts.Length == 2 && parts[1].Length >= 7 ? $"Version {parts[0]} ({parts[1][..7]})" : $"Version {host.Version}";
        NoticesText.Text = ReadNotices();
        DataText.Text = host.DataRoot;
        Closed += (_, _) =>
        {
            _preview?.Dispose();
            _ctx.Detach();
            // Edit position never outlives the window that turned it on: the lyrics lock again.
            _host.SetFloatingEditing(false);
            RemoveLoader();
        };
        // Each opening builds its page behind the glass logo (SettingsWindow.Loader.cs).
        BuildNav();
        if (!StartLoader(page))
        {
            ShowPage(page ?? SettingsNav.Default.Title);
            RefreshStatus();
        }
        if (_host.SettingsCapturePath is { } capture) CaptureSettings(capture);
    }

    /// <summary>
    /// The sidebar, as the Mac has it (<see cref="SettingsNav"/>): a heading for each group (Look, Words, App) over its
    /// pages. A heading is not selectable and has no tag, so only the pages are found by name.
    /// </summary>
    private void BuildNav()
    {
        foreach (var group in SettingsNav.Groups)
        {
            Nav.MenuItems.Add(new NavigationViewItemHeader { Content = group.Title });
            foreach (var page in group.Pages)
            {
                var item = new NavigationViewItem { Content = page.Title, Tag = page.Title, Icon = new FontIcon { Glyph = page.Glyph } };
                AutomationProperties.SetAutomationId(item, page.AutomationId);
                Nav.MenuItems.Add(item);
            }
        }
    }

    private IEnumerable<NavigationViewItem> PageItems => Nav.MenuItems.OfType<NavigationViewItem>();

    /// <summary>
    /// Shows a page by its title, the Mac's raw value or an older name (<see cref="SettingsNav.Resolve"/>); "about" shows
    /// About (General's About Lunalyr…), "floating" Text with the floating lyrics' rows in view.
    /// </summary>
    internal void ShowPage(string page)
    {
        if (SettingsNav.IsAbout(page))
        {
            ShowAbout();
            return;
        }
        if (SettingsNav.IsFloating(page))
        {
            // The floating lyrics' rows live on Text (Size and place, Readability): open it there, scrolled to them.
            ShowPage(SettingsNav.Text.Title);
            if (PageHost.Content is DependencyObject host && FindTagged(host, FloatingLyricsSection.SectionTag) is { } section)
                DispatcherQueue.TryEnqueue(Microsoft.UI.Dispatching.DispatcherQueuePriority.Low, () =>
                    section.StartBringIntoView(new BringIntoViewOptions { AnimationDesired = false, VerticalAlignmentRatio = 0 }));
            return;
        }
        // A name nothing matches still opens a page: the one showing, else the Mac's first.
        var wanted = SettingsNav.Resolve(page) ?? (Nav.SelectedItem is null || _aboutShowing ? SettingsNav.Default : null);
        if (wanted is null) return;
        if (PageItems.FirstOrDefault(i => i.Tag as string == wanted.Title) is { } item)
        {
            if (ReferenceEquals(Nav.SelectedItem, item) && _aboutShowing) Show(wanted.Title);
            Nav.SelectedItem = item;
        }
    }

    private static FrameworkElement? FindTagged(DependencyObject root, string tag)
    {
        if (root is FrameworkElement { Tag: string t } found && t == tag) return found;
        IEnumerable<UIElement> children = root switch
        {
            Panel panel => panel.Children,
            Border { Child: { } child } => [child],
            ContentControl { Content: UIElement content } => [content],
            _ => [],
        };
        foreach (var child in children)
            if (FindTagged(child, tag) is { } hit) return hit;
        return null;
    }

    private bool _aboutShowing;

    /// <summary>About (the Mac's About sheet, from General › App's About Lunalyr…): no sidebar page is selected while it shows.</summary>
    internal void ShowAbout()
    {
        _aboutShowing = true;
        Nav.SelectedItem = null;
        PageTitle.Text = "About Lunalyr";
        AboutPanel.Visibility = Visibility.Visible;
        PageHost.Visibility = Visibility.Collapsed;
        PageHost.Content = null;
        ShowPreview(null);
        Scroller.ChangeView(null, 0, null, disableAnimation: true);
        RefreshStatus();
        _host.Log.App.Debug("Settings page: About.");
    }

    /// <summary>Lunalyr's own look: the run's <c>--theme</c>, else the App theme setting, else Windows'. Windows' setting is never changed.</summary>
    internal void ApplyTheme()
    {
        var theme = _host.ThemeOverride ?? _ctx.Current.AppTheme;
        Root.RequestedTheme = theme switch
        {
            "light" => ElementTheme.Light,
            "dark" => ElementTheme.Dark,
            _ => ElementTheme.Default,
        };
        // The caption buttons follow the same look.
        AppWindow.TitleBar.PreferredTheme = theme switch
        {
            "light" => TitleBarTheme.Light,
            "dark" => TitleBarTheme.Dark,
            _ => TitleBarTheme.UseDefaultAppMode,
        };
    }

    /// <summary>Shows the controller's latest status in the pages that show it.</summary>
    internal void RefreshStatus()
    {
        var status = _host.Controller?.Status;
        if (status is null)
        {
            NowPlayingText.Text = "Starting…";
            PlayerText.Text = SourceText.Text = StatusText.Text = LookupsText.Text = "—";
        }
        else
        {
            NowPlayingText.Text = status.Title is { } title
                ? $"{title}{(status.Artist is { Length: > 0 } artist ? " — " + artist : "")}{(status.Duration is { } d ? $" ({TimeSpan.FromSeconds(d):m\\:ss})" : "")}"
                : "Nothing";
            PlayerText.Text = status.Player is { } player ? $"{player} · {Describe(status.Playback)}" : "No player is sharing what it plays";
            SourceText.Text = status.LyricSource ?? "—";
            StatusText.Text = status.Status;
            LookupsText.Text = $"{status.Lookups} this session";
        }

        WallpaperText.Text = _host.Settings.Current.WallpaperPaused ? "Paused from the tray" : "Running";
        CommandsText.Text = _host.Guard.Reason is { } reason
            ? $"Off for this run ({reason}); {_host.Guard.RefusedCount} refused"
            : "Allowed only for your own clicks on Lunalyr's player controls";
        _ctx.QueueRefresh();
    }

    /// <summary>The page showing (its nav tag), or null before one is chosen.</summary>
    internal string? CurrentPage => (Nav.SelectedItem as NavigationViewItem)?.Tag as string;

    private void Nav_SelectionChanged(NavigationView sender, NavigationViewSelectionChangedEventArgs args)
    {
        if (args.SelectedItem is not NavigationViewItem item || PageTitle is null) return;
        Show(item.Tag as string ?? "");
    }

    private void Show(string page)
    {
        _aboutShowing = false;
        PageTitle.Text = page;
        AboutPanel.Visibility = Visibility.Collapsed;
        PageHost.Visibility = Visibility.Visible;
        PageHost.Content = PageFor(page);
        ShowPreview(page);
        Scroller.ChangeView(null, 0, null, disableAnimation: true);
        _host.Log.App.Debug($"Settings page: {page}.");
    }

    /// <summary>The live preview above Text and Animation (one for the window, so both pages show the same one).</summary>
    private void ShowPreview(string? page)
    {
        var shows = page == SettingsNav.Text.Title || page == SettingsNav.Animation.Title;
        if (shows && PreviewHost.Content is null && Preview() is { } view) PreviewHost.Content = view;
        PreviewHost.Visibility = shows && PreviewHost.Content is not null ? Visibility.Visible : Visibility.Collapsed;
        _preview?.SetActive(shows);
    }

    private UIElement PageFor(string page)
    {
        if (_pages.TryGetValue(page, out var built)) return built;
        try
        {
            built = SettingsGroups.Fold(BuildPage(page));
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            // A page that can't be built says so calmly; the rest of the window keeps working.
            _host.ReportCrash(ex, $"settings page {page}", fatal: false);
            return new InfoBar
            {
                IsOpen = true, IsClosable = false, Severity = InfoBarSeverity.Error, Title = "This page couldn’t be shown",
                Message = "The details are in Lunalyr’s log. The other pages still work.",
            };
        }
        _pages[page] = built;
        return built;
    }

    private UIElement BuildPage(string page)
    {
        var floating = new FloatingHooks(AppHost.FloatingDisplays, () => _host.FloatingEditing, _host.SetFloatingEditing);
        return SettingsNav.Resolve(page)?.Key switch
        {
            "wallpaper" => WallpaperPage.Build(_ctx, Importer(), ChooseWallpaperFileAsync, () => _host.ReduceMotion, floating),
            "typography" => TextPage.Build(_ctx, floating, () => _host.Controller),
            "animation" => AnimationPage.Build(_ctx, () => _host.ReduceMotion, floating),
            "covers" => CoversPage.Build(_ctx, () => _host.Controller, () => _host.ReduceMotion),
            "lyrics" => TimingPage.Build(_ctx, () => _host.Controller, ChooseFolderAsync, new TimingTools(_host.ToggleTapSync, ChooseLyricsFileAsync)),
            "readings" => ReadingsPage.Build(_ctx, () => _host.Controller, ChooseReadingFileAsync),
            "general" => GeneralPage.Build(_ctx, _host.Version, () => _host.ThemeOverride, () => _host.Controller, () => _host.SharingPlayers(),
                _host.Packaging, _host.Mirroring, ShowAbout),
            "share" => SharingPage.Build(_ctx, _host.DiscordHooks),
            "performance" => PerformancePage.Build(_ctx, () => _host.Controller),
            _ => new TextBlock { Text = page },
        };
    }

    private UIElement? Preview()
    {
        if (_preview is null)
        {
            _preview = SettingsPreview.TryCreate(_host, DispatcherQueue, WindowVisible);
            AppWindow.Changed += (_, e) =>
            {
                if (e.DidPresenterChange || e.DidVisibilityChange || e.DidSizeChange) _preview?.UpdateVisibility();
            };
        }
        return _preview?.View;
    }

    /// <summary>Shown and not minimised (the preview draws only then).</summary>
    private bool WindowVisible() =>
        AppWindow.IsVisible && AppWindow.Presenter is not OverlappedPresenter { State: OverlappedPresenterState.Minimized };

    /// <summary>Windows' folder picker, over this window; null when cancelled or when it can't be shown (logged).</summary>
    private async Task<string?> ChooseFolderAsync()
    {
        try
        {
            _host.Log.App.Info("Choosing the Lyrimuse lyrics folder.");
            // The Windows App SDK's picker, made for desktop apps (the older Windows.Storage one never opened here).
            var picker = new Microsoft.Windows.Storage.Pickers.FolderPicker(AppWindow.Id);
            var folder = await picker.PickSingleFolderAsync();
            _host.Log.App.Info(folder is null ? "No folder chosen." : "A Lyrimuse lyrics folder was chosen.");
            return folder?.Path;
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            _host.Log.App.Warn("Windows' folder picker couldn't be shown.", ex);
            return null;
        }
    }

    private static string Describe(PlaybackStatus status) => status switch
    {
        PlaybackStatus.Playing => "playing",
        PlaybackStatus.Paused => "paused",
        PlaybackStatus.Stopped => "stopped",
        PlaybackStatus.Changing => "changing tracks",
        PlaybackStatus.Opened => "opened",
        _ => "closed",
    };

    private static string ReadNotices()
    {
        try
        {
            return File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "THIRD-PARTY-NOTICES.txt")).Trim();
        }
        catch (Exception)
        {
            return "THIRD-PARTY-NOTICES.txt is missing from the app folder.";
        }
    }
}
