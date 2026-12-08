// The seven steps (the Mac's OnboardingSteps.swift at Test Build 203, "Stage": 7cf6149, e6d0cfb, 92d22c7; Lunalyr's own
// lines apart from SwiftUI's reduce-motion declaration, a99fd65, not translated), in WinUI. Each opens on a picture of the
// app with its page on the dark ground under it (OnboardingStage.cs). Each reads the settings through its own
// SettingsContext, so the choices made here are the real settings and the running wallpaper follows them at once; a
// control writes only when used, and only a change (OnboardingChoices).

using Lunalyr.App.Settings;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.MusicVideo;
using Lunalyr.Platform.NowPlaying;
using Lunalyr.Platform.Wallpaper;
using Lunalyr.Shell.Onboarding;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Wallpaper;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using static Lunalyr.App.Settings.SettingsKit;

namespace Lunalyr.App.Onboarding;

internal sealed partial class OnboardingWindow
{
    /// <summary>The look step's live preview (the shape of a 16:9 desktop, 224 high) and its tiles (the Mac's sizes).</summary>
    private const double PreviewHeight = 224, PreviewWidth = PreviewHeight * 16 / 9;

    private const double WallpaperTileWidth = 56, WallpaperTileHeight = 35, LayoutTileWidth = 80, LayoutTileHeight = 50,
        FaceTileWidth = 76, FaceTileHeight = 48, PanelWidth = 138, PanelHeight = 230, TrayColumn = 176;

    private readonly List<OnboardingClipView> _clips = [];
    private BitmapImage? _discordRecording;
    private LayoutThumbnails? _thumbnails;
    private SettingsContext? _partCtx;
    private IMediaSessionSource? _watchedSessions;
    private WallpaperImporter? _importer;

    private FrameworkElement BuildStep(OnboardingStep step, SettingsContext ctx) => step switch
    {
        OnboardingStep.Welcome => WelcomeStep(),
        OnboardingStep.Music => MusicStep(ctx),
        OnboardingStep.Sound => SoundStep(ctx),
        OnboardingStep.Look => LookStep(),
        OnboardingStep.Lyrics => LyricsStep(ctx),
        OnboardingStep.Karaoke => KaraokeStep(),
        _ => ExtrasStep(ctx),
    };

    /// <summary>The pictures that move stop: the step is leaving (UI thread).</summary>
    private void ReleaseStepMedia()
    {
        foreach (var clip in _clips) clip.Stop();
        _clips.Clear();
        _discordRecording?.Stop();
        _discordRecording = null;
        _thumbnails?.Dispose();
        _thumbnails = null;
        _partCtx?.Detach();
        _partCtx = null;
    }

    /// <summary>
    /// A step (the Mac's OnstageSpread): its picture, edge to edge from the window's top, then its page on the dark ground,
    /// 40 from the sides and 22 under the picture (44 with none). The page scrolls only if larger text makes it taller than
    /// the window.
    /// </summary>
    private static Grid Spread(OnboardingStep step, UIElement? picture, IEnumerable<UIElement> page)
    {
        var height = Onstage.Picture(step);
        var grid = new Grid();
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        if (height > 0 && picture is not null)
        {
            var box = new Grid { Height = height };
            box.Children.Add(picture);
            AutomationProperties.SetAccessibilityView(box, AccessibilityView.Raw);
            grid.Children.Add(box);
        }
        var column = new StackPanel { Padding = new Thickness(Onstage.Side, height > 0 ? Onstage.PageTop : Onstage.BareTop, Onstage.Side, 8) };
        foreach (var element in page) column.Children.Add(element);
        var scroller = new ScrollViewer { Content = column, VerticalScrollBarVisibility = ScrollBarVisibility.Auto, HorizontalScrollMode = ScrollMode.Disabled };
        Grid.SetRow(scroller, 1);
        grid.Children.Add(scroller);
        return grid;
    }

    /// <summary>A recording filling the step's picture, the full width of the window.</summary>
    private FrameworkElement Clip(OnboardingStep step, OnboardingClip clip, UnitPoint? focus = null)
    {
        var view = new OnboardingClipView(clip, OnboardingCopy.WindowWidth, Onstage.Picture(step), cornerRadius: 0, focus);
        _clips.Add(view);
        return view.View;
    }

    private static T Top<T>(T element, double top) where T : FrameworkElement
    {
        element.Margin = new Thickness(0, top, 0, 0);
        return element;
    }

    // ---- 1. Welcome: what Lunalyr does, over a montage of it at work ----

    private Grid WelcomeStep()
    {
        var kicker = new TextBlock
        {
            Text = OnboardingCopy.WelcomeKicker.ToUpperInvariant(), FontFamily = Onstage.Display, FontSize = Onstage.Kicker, FontWeight = FontWeights.SemiBold,
            CharacterSpacing = Onstage.Tracking(2, Onstage.Kicker), Foreground = Onstage.Brush(Onstage.Accent),
        };
        AutomationProperties.SetAccessibilityView(kicker, AccessibilityView.Raw);
        _stepTitle = Top(Onstage.Headline(OnboardingCopy.WelcomeHeadline, 26), 8);
        var text = Top(Onstage.Paragraph(OnboardingCopy.Welcome), 8);
        text.MaxWidth = 440;
        text.HorizontalAlignment = HorizontalAlignment.Left;
        return Spread(OnboardingStep.Welcome, Clip(OnboardingStep.Welcome, OnboardingClip.Welcome), [kicker, _stepTitle, text]);
    }

    // ---- 2. Your music: the players Windows shares, which one to follow, and what else is followed ----

    private Grid MusicStep(SettingsContext ctx)
    {
        var head = Onstage.Head(OnboardingCopy.MusicHeadline, OnboardingCopy.MusicNote + " " + OnboardingCopy.MusicPromise, out var title);
        _stepTitle = title;

        var rows = new StackPanel();
        rows.Children.Add(PlayerList(ctx));
        rows.Children.Add(Onstage.Divider());
        var follow = new Grid { ColumnSpacing = 12 };
        follow.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        follow.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var followTitle = Onstage.RowTitle(OnboardingCopy.Follow);
        followTitle.VerticalAlignment = VerticalAlignment.Center;
        AutomationProperties.SetAccessibilityView(followTitle, AccessibilityView.Raw);
        follow.Children.Add(followTitle);
        // Settings › Music players' Player, the same setting: the list above marks the player it follows.
        var combo = PlayerChoiceCombo.Build(ctx, _host.SharingPlayers, width: 140);
        combo.VerticalAlignment = VerticalAlignment.Center;
        AutomationProperties.SetName(combo, OnboardingCopy.Follow);
        AutomationProperties.SetHelpText(combo, OnboardingCopy.FollowHelp + " " + OnboardingCopy.FollowCaption);
        ToolTipService.SetToolTip(combo, OnboardingCopy.FollowHelp);
        Grid.SetColumn(combo, 1);
        follow.Children.Add(combo);
        rows.Children.Add(follow);
        rows.Children.Add(Top(Onstage.Paragraph(OnboardingCopy.FollowCaption, Onstage.Caption), 2));

        var notes = new Grid { ColumnSpacing = 24 };
        notes.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        notes.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        notes.Children.Add(Onstage.Note(OnboardingCopy.OtherPlayersTitle, OnboardingCopy.OtherPlayers));
        var airPlay = Onstage.Note(OnboardingCopy.AirPlayTitle, OnboardingCopy.AirPlay);
        Grid.SetColumn(airPlay, 1);
        notes.Children.Add(airPlay);
        return Spread(OnboardingStep.Music, null, [head, Top(Onstage.Group(rows), 14), Top(notes, 14)]);
    }

    /// <summary>The players sharing with Windows now (read only, never a command), refreshed as they come and go.</summary>
    private StackPanel PlayerList(SettingsContext ctx)
    {
        var rows = new StackPanel { Spacing = 8 };
        ctx.OnRefresh(s =>
        {
            WatchPlayers();
            rows.Children.Clear();
            var sessions = _host.MediaSessions;
            // Under Automatic the row marked is the session the app follows (its ranking), not only Windows' current one.
            var found = OnboardingPlayers.Rows(sessions, s.Player, _host.Controller?.Monitor.Session);
            if (found.Count == 0)
            {
                rows.Children.Add(Onstage.Paragraph(sessions is null ? OnboardingCopy.StartingPlayers : OnboardingCopy.NoPlayers, Onstage.Caption));
                return;
            }
            foreach (var row in found) rows.Children.Add(PlayerRow(row));
        });
        return rows;
    }

    private static Grid PlayerRow(OnboardingPlayerRow row)
    {
        var grid = new Grid { ColumnSpacing = 8 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(18) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        var icon = Onstage.Glyph(row.Followed ? "" : "", 13, row.Followed ? Onstage.Success : null);
        icon.VerticalAlignment = VerticalAlignment.Top;
        icon.Margin = new Thickness(0, 2, 0, 0);
        grid.Children.Add(icon);
        var texts = new StackPanel { Spacing = 1 };
        texts.Children.Add(Onstage.RowTitle(row.Name));
        texts.Children.Add(Onstage.Paragraph(row.Status, Onstage.Caption));
        Grid.SetColumn(texts, 1);
        grid.Children.Add(texts);
        return grid;
    }

    private void WatchPlayers()
    {
        var sessions = _host.MediaSessions;
        if (sessions is null || ReferenceEquals(sessions, _watchedSessions)) return;
        UnwatchPlayers();
        _watchedSessions = sessions;
        sessions.SessionsChanged += OnPlayersChanged;
        sessions.CurrentSessionChanged += OnPlayersChanged;
    }

    private void UnwatchPlayers()
    {
        if (_watchedSessions is not { } sessions) return;
        sessions.SessionsChanged -= OnPlayersChanged;
        sessions.CurrentSessionChanged -= OnPlayersChanged;
        _watchedSessions = null;
    }

    // From any thread: the step follows on the UI thread.
    private void OnPlayersChanged(object? sender, EventArgs e) => _ctx?.QueueRefresh();

    // ---- 3. Sound & microphone: what each is for and how it stands, over karaoke's pitch strip ----

    private Grid SoundStep(SettingsContext ctx)
    {
        var head = Onstage.Head(OnboardingCopy.SoundHeadline, OnboardingCopy.Sound, out var title);
        _stepTitle = title;
        var rows = new StackPanel { Spacing = 12 };
        // Reads the switches (the step appearing, the window active again); opens nothing.
        _sound.Refresh();
        ctx.OnRefresh(_ =>
        {
            rows.Children.Clear();
            foreach (var row in _sound.Rows) rows.Children.Add(SoundRow(row));
        });
        var detail = Top(Onstage.Paragraph(OnboardingCopy.SoundDetail, Onstage.Caption), 12);
        return Spread(OnboardingStep.Sound, Clip(OnboardingStep.Sound, OnboardingClip.KaraokeStage, OnboardingClips.PitchStrip),
            [head, Top(Onstage.Group(rows), 14), detail]);
    }

    /// <summary>One permission: its name, what it's for, how it stands, and Open Privacy Settings while it's off.</summary>
    private Grid SoundRow(OnboardingSoundRow row)
    {
        var grid = new Grid { ColumnSpacing = 8 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(18) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var icon = Onstage.Glyph(row.Allowed ? "" : "", 13, row.Allowed ? Onstage.Success : Onstage.Warning);
        icon.VerticalAlignment = VerticalAlignment.Top;
        icon.Margin = new Thickness(0, 2, 0, 0);
        grid.Children.Add(icon);
        var texts = new StackPanel { Spacing = 2 };
        texts.Children.Add(Onstage.RowTitle(row.Title));
        texts.Children.Add(Onstage.Paragraph(row.Purpose, Onstage.Caption));
        var summary = Onstage.Paragraph(row.Summary, Onstage.Caption);
        if (!row.Allowed) summary.Foreground = Onstage.Brush(Onstage.Warning);
        texts.Children.Add(summary);
        AutomationProperties.SetName(texts, $"{row.Title}, {row.Purpose} {row.Summary}");
        AutomationProperties.SetAccessibilityView(texts, AccessibilityView.Content);
        Grid.SetColumn(texts, 1);
        grid.Children.Add(texts);
        if (row.OpensSettings)
        {
            var open = new Button { Content = OnboardingCopy.OpenPrivacySettings, VerticalAlignment = VerticalAlignment.Center, Padding = new Thickness(10, 4, 10, 5) };
            ToolTipService.SetToolTip(open, OnboardingCopy.OpenPrivacySettingsHelp);
            AutomationProperties.SetHelpText(open, OnboardingCopy.OpenPrivacySettingsHelp);
            open.Click += (_, _) => _sound.OpenMicrophoneSettings();
            Grid.SetColumn(open, 2);
            grid.Children.Add(open);
        }
        return grid;
    }

    // ---- 4. Look: the wallpaper, the lyrics' layout, their typeface and music videos, over the live preview ----

    private Grid LookStep()
    {
        var previewBox = new Grid { Height = PreviewHeight, Margin = new Thickness(0, -6, 0, 0) };
        _preview ??= SettingsPreview.TryCreate(_host, DispatcherQueue, () => AppWindow.IsVisible, width: PreviewWidth, titleHandles: false, framed: false);
        if (_preview is { View: Border view })
        {
            view.Margin = new Thickness(0);
            view.Padding = new Thickness(0);
            view.BorderThickness = new Thickness(0);
            view.Background = null;
            view.HorizontalAlignment = HorizontalAlignment.Center;
            view.VerticalAlignment = VerticalAlignment.Center;
            previewBox.Children.Add(view);
            _preview.UpdateVisibility();
            _preview.SetActive(true);
        }
        else
        {
            // No preview on this PC: the welcome's poster stands in for it (the Mac's LookPreview off-screen).
            previewBox.Children.Add(new Border
            {
                Width = PreviewWidth, Height = PreviewHeight, CornerRadius = new CornerRadius(10), HorizontalAlignment = HorizontalAlignment.Center,
                Child = new Image { Source = Poster(OnboardingClip.Welcome), Stretch = Stretch.UniformToFill },
            });
        }

        var header = new Grid { Margin = new Thickness(0, 18, 0, 0) };
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        _stepTitle = Onstage.Headline(OnboardingCopy.LookHeadline, 20);
        header.Children.Add(_stepTitle);
        var part = new Grid { Margin = new Thickness(0, 14, 0, 0) };
        Onstage.Tabs<OnboardingLookPart>? tabs = null;
        tabs = Onstage.MakeTabs(OnboardingSteps.LookParts, p => p.Title(), _flow.LookPart, chosen =>
        {
            if (chosen == _flow.LookPart) return;
            _flow.LookPart = chosen;
            tabs?.Select(chosen);
            ShowPart(fade: true);
        }, underline: false);
        tabs.View.VerticalAlignment = VerticalAlignment.Bottom;
        AutomationProperties.SetName(tabs.View, "Look");
        Grid.SetColumn(tabs.View, 1);
        header.Children.Add(tabs.View);
        ShowPart(fade: false);
        return Spread(OnboardingStep.Look, null, [previewBox, header, part]);

        void ShowPart(bool fade)
        {
            part.Children.Clear();
            _thumbnails?.Dispose();
            _thumbnails = null;
            // Each part follows the settings through its own context, let go with the part: a part left behind
            // refreshes nothing and listens to nothing (the importer, the layout tiles).
            _partCtx?.Detach();
            var partCtx = _partCtx = new SettingsContext(_host.Settings, DispatcherQueue, message =>
                _host.Log.App.Info(message.Replace("in the window", "in the welcome", StringComparison.Ordinal)));
            FrameworkElement content = _flow.LookPart switch
            {
                OnboardingLookPart.Wallpaper => WallpaperPart(partCtx),
                OnboardingLookPart.Layout => LayoutPart(partCtx),
                OnboardingLookPart.Typeface => TypefacePart(partCtx),
                _ => VideoPart(partCtx),
            };
            if (fade && AnimationsEnabled() && !_capture)
            {
                content.Opacity = 0;
                content.OpacityTransition = new ScalarTransition { Duration = Onstage.Quick };
                content.Loaded += (_, _) => content.Opacity = 1;
            }
            part.Children.Add(content);
        }
    }

    private static BitmapImage? Poster(OnboardingClip clip)
    {
        try
        {
            return new BitmapImage(new Uri(Path.Combine(AppContext.BaseDirectory, clip.PosterPath())));
        }
        catch (Exception ex) when (ex is UriFormatException or ArgumentException)
        {
            return null;
        }
    }

    /// <summary>The wallpaper part: each type the desktop can draw as a tile, and what the chosen one draws (or the import's progress or failure).</summary>
    private StackPanel WallpaperPart(SettingsContext ctx)
    {
        var half = new StackPanel { Spacing = 12 };
        _importer ??= new WallpaperImporter(_host.DataRoot, () => _host.Settings.Current, change => _ctx?.Update(change));
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        AutomationProperties.SetName(row, OnboardingCopy.WallpaperGroup);
        var tiles = new List<(Onstage.Tile Tile, string Value)>();
        // Music video is the Video part's switch.
        foreach (var type in SettingsCopy.WallpaperTypes.Where(t => t.Value != "musicVideo"))
        {
            var tile = new Onstage.Tile(type.ShortTitle, WallpaperTileWidth, WallpaperTileHeight, Onstage.Filled(Onstage.Glyph(type.Glyph, 15)), () =>
            {
                if (type.Value == "custom" && !CustomWallpaperStore.IsAvailable(ctx.Current.WallpaperPath))
                {
                    Import();
                    return;
                }
                ctx.Update(s => s.BackgroundMode == type.Value ? s : s with { BackgroundMode = type.Value });
            }, type.NotYet is null ? type.Summary : $"{type.Summary} {type.NotYet}");
            tile.Button.IsEnabled = type.Available;
            row.Children.Add(tile.Button);
            tiles.Add((tile, type.Value));
        }
        half.Children.Add(row);

        var summary = Onstage.Paragraph("", Onstage.Caption);
        AutomationProperties.SetLiveSetting(summary, AutomationLiveSetting.Polite);
        var another = new Button { Style = Resource<Style>("OnstagePlain"), Content = Link(OnboardingCopy.ChooseAnother) };
        another.Click += (_, _) => Import();
        var status = new StackPanel { Spacing = 2 };
        status.Children.Add(summary);
        status.Children.Add(another);
        half.Children.Add(status);
        ctx.OnRefresh(s =>
        {
            foreach (var (tile, value) in tiles) tile.Chosen = s.BackgroundMode == value;
            var custom = s.BackgroundMode == "custom";
            if (_importer is { ShowsProgress: true }) summary.Text = OnboardingCopy.Importing;
            else if (_importer?.Message is { } message) summary.Text = $"{OnboardingCopy.ImportFailed} {message}";
            else summary.Text = OnboardingCopy.LookSummary(s);
            another.Visibility = custom && _importer is not { ShowsProgress: true } ? Visibility.Visible : Visibility.Collapsed;
        });
        var importer = _importer;
        void ImportChanged() => DispatcherQueue.TryEnqueue(() => ctx.QueueRefresh());
        importer.Changed += ImportChanged;
        ctx.Detached += () => importer.Changed -= ImportChanged;
        return half;
    }

    /// <summary>A link's words: peach, at caption size.</summary>
    private static TextBlock Link(string text) => new() { Text = text, FontSize = Onstage.Caption, FontWeight = FontWeights.SemiBold, Foreground = Onstage.Brush(Onstage.Accent) };

    /// <summary>Image or video with nothing imported yet, or Choose Another…: Windows' file picker, then the import.</summary>
    private async void Import()
    {
        if (_importer is not { Importing: false } importer) return;
        try
        {
            _host.Log.App.Info("Choosing a picture or video for the wallpaper (welcome).");
            var picker = new Microsoft.Windows.Storage.Pickers.FileOpenPicker(AppWindow.Id)
            {
                CommitButtonText = "Choose",
                SuggestedStartLocation = Microsoft.Windows.Storage.Pickers.PickerLocationId.PicturesLibrary,
            };
            foreach (var type in WallpaperPicture.Extensions.Concat(WallpaperPicture.VideoExtensions)) picker.FileTypeFilter.Add(type);
            var file = await picker.PickSingleFileAsync();
            if (file?.Path is { } path) await importer.ImportAsync(path);
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            _host.Log.App.Warn("Windows' file picker couldn't be shown (welcome).", ex);
        }
    }

    /// <summary>
    /// The layout part (the Mac's <c>LayoutChoices</c>): Custom Mix, a few layouts drawn by the wallpaper's own layers (the
    /// one in use always among them), and how many more Settings has; the chosen one's line under them.
    /// </summary>
    private StackPanel LayoutPart(SettingsContext ctx)
    {
        var half = new StackPanel { Spacing = 12 };
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 12 };
        AutomationProperties.SetName(row, OnboardingCopy.LayoutGroup);
        var caption = Onstage.Paragraph("", Onstage.Caption);
        caption.MaxLines = 2;
        AutomationProperties.SetLiveSetting(caption, AutomationLiveSetting.Polite);
        half.Children.Add(row);
        half.Children.Add(caption);
        _thumbnails ??= new LayoutThumbnails(_host, DispatcherQueue);
        var thumbnails = _thumbnails;
        string? shownFor = null;
        var tiles = new List<(Onstage.Tile Tile, string Layout)>();

        ctx.OnRefresh(s =>
        {
            var current = s.LyricComposition;
            caption.Text = OnboardingCopy.LayoutCaption(current);
            foreach (var (tile, layout) in tiles) tile.Chosen = layout == current;
            if (shownFor == current && tiles.Count > 0) return;
            shownFor = current;
            var shown = LayoutChoices.Shown(current);
            row.Children.Clear();
            tiles.Clear();
            var mix = new Onstage.Tile(SettingsCopy.WallpaperTypeOf("auto").Title, LayoutTileWidth, LayoutTileHeight, Onstage.Filled(Onstage.Glyph("", 17)),
                () => ctx.Update(s2 => OnboardingChoices.WithLayout(s2, AppSettings.AllLayoutsKey)), OnboardingCopy.LayoutCaption(null));
            row.Children.Add(mix.Button);
            tiles.Add((mix, AppSettings.AllLayoutsKey));
            foreach (var layout in shown)
            {
                var choice = SettingsCopy.Layouts.FirstOrDefault(l => l.Value == layout);
                var picture = new Image { Source = thumbnails.Bitmap(layout), Stretch = Stretch.UniformToFill };
                var tile = new Onstage.Tile(choice?.Title ?? layout, LayoutTileWidth, LayoutTileHeight, picture,
                    () => ctx.Update(s2 => OnboardingChoices.WithLayout(s2, layout)), choice?.Detail);
                row.Children.Add(tile.Button);
                tiles.Add((tile, layout));
            }
            var more = LayoutChoices.More(shown);
            var count = new Border
            {
                Width = 48, Height = LayoutTileHeight, CornerRadius = new CornerRadius(6), Background = Onstage.Brush(Onstage.TileFill), VerticalAlignment = VerticalAlignment.Top,
                Child = new TextBlock
                {
                    Text = $"+{more}", FontFamily = Onstage.Display, FontSize = 13, FontWeight = FontWeights.SemiBold, Foreground = Onstage.Brush(Onstage.Ink2),
                    HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
                },
            };
            AutomationProperties.SetName(count, OnboardingCopy.MoreLayouts(more));
            ToolTipService.SetToolTip(count, OnboardingCopy.MoreLayouts(more));
            row.Children.Add(count);
            foreach (var (tile, layout) in tiles) tile.Chosen = layout == current;
            // Every tile holds its line, sung in full; none plays (the Mac's stills).
            thumbnails.Show(shown, null, animate: false);
        });
        return half;
    }

    /// <summary>The typeface part: each face offered on this PC setting the sample line, and what the choice covers.</summary>
    private StackPanel TypefacePart(SettingsContext ctx)
    {
        IReadOnlyList<OnboardingTypeface> faces;
        try
        {
            faces = OnboardingTypefaces.Offered(InstalledFonts.Families());
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            _host.Log.App.Warn("Couldn't list the installed fonts for the welcome's typefaces; only the system face is offered.", ex);
            faces = OnboardingTypefaces.Offered([]);
        }
        var half = new StackPanel { Spacing = 12 };
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 12 };
        AutomationProperties.SetName(row, OnboardingCopy.TypefaceGroup);
        var tiles = new List<(Onstage.Tile Tile, OnboardingTypeface Face)>();
        foreach (var face in faces)
        {
            var sample = new TextBlock
            {
                Text = string.Join("\n", OnboardingCopy.TypefaceSample), FontSize = 14, LineHeight = 15, LineStackingStrategy = LineStackingStrategy.BlockLineHeight,
                FontFamily = new FontFamily(face.FontChoice == "system" ? "Segoe UI Variable Display" : face.FontFamily), FontWeight = FontWeights.ExtraBold,
                Foreground = Onstage.Brush(Onstage.Ink), TextAlignment = TextAlignment.Center,
            };
            // A wide face (Georgia, Rockwell) is set smaller to keep its whole line in the tile.
            var fitted = new Viewbox { Child = sample, Stretch = Stretch.Uniform, StretchDirection = StretchDirection.DownOnly, Margin = new Thickness(6, 4, 6, 4) };
            var tile = new Onstage.Tile(face.Name, FaceTileWidth, FaceTileHeight, Onstage.Filled(fitted), () =>
            {
                var before = ctx.Current;
                ctx.Update(s => OnboardingChoices.WithTypeface(s, face, faces));
                if (!ReferenceEquals(before, ctx.Current)) _host.Log.App.Info($"Welcome: the lyrics' typeface is now {face.Name}.");
            }, face.Help);
            row.Children.Add(tile.Button);
            tiles.Add((tile, face));
        }
        half.Children.Add(row);
        half.Children.Add(Onstage.Paragraph(OnboardingCopy.Typeface + " " + OnboardingCopy.LookLater, Onstage.Caption));
        ctx.OnRefresh(s =>
        {
            var chosen = OnboardingTypefaces.Chosen(s, faces);
            foreach (var (tile, face) in tiles) tile.Chosen = face == chosen;
        });
        return half;
    }

    /// <summary>The video part: music videos as the wallpaper, their framing, and whether YouTube may be searched.</summary>
    private static StackPanel VideoPart(SettingsContext ctx)
    {
        var half = new StackPanel { Spacing = 12 };
        // On: Music video. Off: back to the type it replaced (the Mac's musicVideoFallback).
        half.Children.Add(Onstage.SwitchRow(OnboardingCopy.VideoWallpaper, OnboardingCopy.VideoWallpaperCaption,
            Toggle(ctx, s => s.BackgroundMode == "musicVideo", OnboardingCopy.WithVideoWallpaper)));
        var framing = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 14 };
        var framingTitle = Onstage.RowTitle(OnboardingCopy.Framing);
        AutomationProperties.SetAccessibilityView(framingTitle, AccessibilityView.Raw);
        framing.Children.Add(framingTitle);
        var tabs = Onstage.MakeTabs(MusicVideoFramings.All, f => f.Title(), ctx.Current.YouTubeFraming,
            f => ctx.Update(s => s.YouTubeFraming == f ? s : s with { MusicVideoFraming = f.Value() }), underline: false, spacing: 14);
        AutomationProperties.SetName(tabs.View, OnboardingCopy.Framing);
        framing.Children.Add(tabs.View);
        ctx.OnRefresh(s => tabs.Select(s.YouTubeFraming));
        half.Children.Add(framing);
        half.Children.Add(Onstage.SwitchRow(OnboardingCopy.SearchYouTube, OnboardingCopy.YouTubePrivacy,
            Toggle(ctx, s => s.MusicVideoOnline, (s, v) => s.MusicVideoOnline == v ? s : s with { MusicVideoOnline = v })));
        return half;
    }

    // ---- 5. Lyrics: where they come from, their timing, readings and translations, over a line with both ----

    private Grid LyricsStep(SettingsContext ctx)
    {
        var top = new Grid { ColumnSpacing = 20 };
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        _stepTitle = Onstage.Headline(OnboardingCopy.LyricsHeadline);
        top.Children.Add(_stepTitle);
        var line = Onstage.Paragraph(OnboardingCopy.Lyrics, Onstage.Small);
        line.VerticalAlignment = VerticalAlignment.Bottom;
        line.Margin = new Thickness(0, 0, 0, 4);
        Grid.SetColumn(line, 1);
        top.Children.Add(line);

        var grid = new Grid { ColumnSpacing = 24, RowSpacing = 14, Margin = new Thickness(0, 16, 0, 0) };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        Place(Onstage.Note(OnboardingCopy.SourcesTitle, OnboardingCopy.Sources), 0, 0);
        Place(Onstage.Note(OnboardingCopy.TimingTitle, OnboardingCopy.Timing), 0, 1);
        var readings = new StackPanel { Spacing = 8 };
        readings.Children.Add(Onstage.Note(OnboardingCopy.ReadingsTitle, OnboardingCopy.Readings));
        var displays = SettingsCopy.ReadingDisplays;
        var tabs = Onstage.MakeTabs(displays.Select(d => d.Value).ToList(), v => displays.First(d => d.Value == v).Title, ctx.Current.RomanizationDisplay,
            v => ctx.Update(s => s.RomanizationDisplay == v ? s : s with { RomanizationDisplay = v }), underline: false, spacing: 14);
        AutomationProperties.SetName(tabs.View, OnboardingCopy.ReadingsTitle);
        ctx.OnRefresh(s => tabs.Select(s.RomanizationDisplay));
        readings.Children.Add(tabs.View);
        Place(readings, 1, 0);
        // Settings › Readings' Show translations, the same setting.
        Place(Onstage.SwitchRow(TranslationsCopy.Title, OnboardingCopy.Translations,
            Toggle(ctx, s => s.ShowTranslations, (s, v) => s.ShowTranslations == v ? s : s with { ShowTranslations = v })), 1, 1);
        return Spread(OnboardingStep.Lyrics, Clip(OnboardingStep.Lyrics, OnboardingClip.Readings), [top, grid]);

        void Place(FrameworkElement element, int row, int column)
        {
            element.VerticalAlignment = VerticalAlignment.Top;
            Grid.SetRow(element, row);
            Grid.SetColumn(element, column);
            grid.Children.Add(element);
        }
    }

    // ---- 6. Karaoke: what it is and how it goes, over a recording of a look (choosing only swaps the recording) ----

    private Grid KaraokeStep()
    {
        var picture = new Grid();
        void ShowLook()
        {
            foreach (var old in _clips) old.Stop();
            _clips.Clear();
            picture.Children.Clear();
            picture.Children.Add(Clip(OnboardingStep.Karaoke, OnboardingClips.ForKaraoke(_flow.KaraokeLook)));
            UpdateMotion();
        }
        ShowLook();

        var header = new Grid();
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        header.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        _stepTitle = Onstage.Headline(OnboardingCopy.KaraokeHeadline);
        header.Children.Add(_stepTitle);
        Onstage.Tabs<KaraokeLook>? tabs = null;
        tabs = Onstage.MakeTabs(OnboardingCopy.KaraokeRecorded, look => look.Title(), _flow.KaraokeLook, look =>
        {
            if (look == _flow.KaraokeLook) return;
            _flow.KaraokeLook = look;
            tabs?.Select(look);
            ShowLook();
        }, underline: false);
        tabs.View.VerticalAlignment = VerticalAlignment.Bottom;
        AutomationProperties.SetName(tabs.View, "Karaoke look");
        Grid.SetColumn(tabs.View, 1);
        header.Children.Add(tabs.View);

        var airPlay = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6, Margin = new Thickness(0, 12, 0, 0) };
        airPlay.Children.Add(Onstage.Glyph("", 12));
        airPlay.Children.Add(Onstage.Paragraph(OnboardingCopy.KaraokeAirPlay, Onstage.Small));
        return Spread(OnboardingStep.Karaoke, picture,
            [header, Top(Onstage.Paragraph(OnboardingCopy.Karaoke), 10), Top(Onstage.Paragraph(OnboardingCopy.KaraokeOtherLooks, Onstage.Small), 6), airPlay]);
    }

    // ---- 7. Encore: the extras and the tray, with a picture of its panel; then Done ----

    private Grid ExtrasStep(SettingsContext ctx)
    {
        var head = Onstage.Head(OnboardingCopy.ExtrasHeadline, OnboardingCopy.TrayNote, out var title);
        _stepTitle = title;

        var columns = new Grid { ColumnSpacing = 24, Margin = new Thickness(0, 16, 0, 0) };
        columns.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        columns.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(TrayColumn) });

        var extras = new StackPanel { Spacing = 10 };
        extras.Children.Add(Onstage.Label(OnboardingCopy.ExtrasLabel));
        // Settings › Performance's Show player on hover.
        extras.Children.Add(Onstage.SwitchRow(OnboardingCopy.PlayerTitle, OnboardingCopy.Player,
            Toggle(ctx, s => s.ShowControlsOnHover, (s, v) => s.ShowControlsOnHover == v ? s : s with { ShowControlsOnHover = v })));
        // Settings › Lyrics' surface: floating swaps the lyric style with it.
        extras.Children.Add(Onstage.SwitchRow(OnboardingCopy.FloatingTitle, OnboardingCopy.Floating,
            Toggle(ctx, s => s.IsFloating, OnboardingChoices.WithFloating)));
        extras.Children.Add(Discord(ctx));
        extras.Children.Add(Onstage.Note(OnboardingCopy.CardsTitle, OnboardingCopy.Cards));
        columns.Children.Add(extras);

        var tray = new StackPanel { Spacing = 10 };
        tray.Children.Add(Onstage.Label(OnboardingCopy.TrayLabel));
        tray.Children.Add(new Border
        {
            Width = PanelWidth, Height = PanelHeight, CornerRadius = new CornerRadius(9), BorderBrush = Onstage.Brush(Onstage.Rule), BorderThickness = new Thickness(1),
            HorizontalAlignment = HorizontalAlignment.Left, Child = OnboardingArt.TrayPanel(PanelWidth, PanelHeight),
        });
        tray.Children.Add(Onstage.SwitchRow(OnboardingCopy.TrayLineTitle, null,
            Toggle(ctx, s => s.TrayLyric, (s, v) => s.TrayLyric == v ? s : s with { TrayLyric = v })));
        tray.Children.Add(LaunchAtLoginRow());
        // The guide, for later: optional, never opened for them.
        var guide = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6, Margin = new Thickness(0, 2, 0, 0) };
        guide.Children.Add(Onstage.Paragraph(OnboardingCopy.GuideNote, Onstage.Caption));
        var open = new Button { Style = Resource<Style>("OnstagePlain"), Content = Link(OnboardingCopy.GuideButton) };
        ToolTipService.SetToolTip(open, OnboardingCopy.GuideHint);
        AutomationProperties.SetHelpText(open, OnboardingCopy.GuideHint);
        open.Click += (_, _) => App.GuideNavigation.Open();
        guide.Children.Add(open);
        tray.Children.Add(guide);
        Grid.SetColumn(tray, 1);
        columns.Children.Add(tray);
        return Spread(OnboardingStep.Extras, null, [head, columns]);
    }

    /// <summary>The Discord status: the recording of it, and Off or what it shows (the Mac's one Status shows choice).</summary>
    private StackPanel Discord(SettingsContext ctx)
    {
        var block = new StackPanel { Spacing = 6 };
        var top = new Grid { ColumnSpacing = 12 };
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        top.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var title = Onstage.RowTitle(OnboardingCopy.DiscordTitle);
        title.VerticalAlignment = VerticalAlignment.Center;
        AutomationProperties.SetAccessibilityView(title, AccessibilityView.Raw);
        top.Children.Add(title);
        var (picture, recording) = OnboardingArt.DiscordStatus(168, 34, animates: MotionAllowed(), scale: 1.2, cornerRadius: 10);
        _discordRecording = recording;
        // Play and Stop only take once the GIF has been decoded.
        if (recording is not null) recording.ImageOpened += (_, _) => UpdateMotion();
        Grid.SetColumn(picture, 1);
        top.Children.Add(picture);
        block.Children.Add(top);
        var tabs = Onstage.MakeTabs(OnboardingChoices.DiscordChoices, c => c?.Title() ?? OnboardingCopy.DiscordOff, OnboardingChoices.Discord(ctx.Current),
            c => ctx.Update(s => OnboardingChoices.WithDiscord(s, c)), underline: false, spacing: 12, hint: OnboardingCopy.DiscordPrivacy);
        AutomationProperties.SetName(tabs.View, OnboardingCopy.DiscordTitle);
        ctx.OnRefresh(s => tabs.Select(OnboardingChoices.Discord(s)));
        block.Children.Add(tabs.View);
        var privacy = Onstage.Paragraph(OnboardingCopy.DiscordPrivacyShort, Onstage.Caption);
        ToolTipService.SetToolTip(privacy, OnboardingCopy.DiscordPrivacy);
        block.Children.Add(privacy);
        return block;
    }

    /// <summary>Launch at login belongs to its own branch: the host hands over whether it is on and how to change it.</summary>
    private StackPanel LaunchAtLoginRow()
    {
        var stack = new StackPanel { Spacing = 4 };
        var login = new ToggleSwitch { IsOn = SafeLaunchAtLogin() };
        var warning = Onstage.Paragraph("", Onstage.Caption);
        warning.Foreground = Onstage.Brush(Onstage.Warning);
        warning.Visibility = Visibility.Collapsed;
        AutomationProperties.SetLiveSetting(warning, AutomationLiveSetting.Assertive);
        var setting = false;
        login.Toggled += (_, _) =>
        {
            if (setting) return;
            string? error;
            try
            {
                error = _setLaunchAtLogin(login.IsOn);
            }
            catch (Exception ex) when (ex is not OutOfMemoryException)
            {
                _host.Log.App.Warn("Launch at login couldn't be changed from the welcome.", ex);
                error = "Lunalyr couldn’t change this. Try again in Settings › General.";
            }
            warning.Text = error is null ? "" : $"Warning: {error}";
            warning.Visibility = error is null ? Visibility.Collapsed : Visibility.Visible;
            // Show what is true now, whatever was asked for.
            setting = true;
            login.IsOn = SafeLaunchAtLogin();
            setting = false;
        };
        stack.Children.Add(Onstage.SwitchRow(OnboardingCopy.LaunchAtLogin, null, login));
        stack.Children.Add(warning);
        return stack;
    }

    private bool SafeLaunchAtLogin()
    {
        try
        {
            return _isLaunchAtLoginOn();
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            _host.Log.App.Warn("Couldn't read whether Lunalyr launches at login.", ex);
            return false;
        }
    }
}
