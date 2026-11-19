using Lunalyr.Core.Floating;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Core.Playback;
using Lunalyr.Platform.Windows.Tests.NowPlaying;
using Lunalyr.Shell.Extras;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Tests.Fakes;
using Lunalyr.Tests.Shared;

namespace Lunalyr.Shell.Tests;

/// <summary>
/// What each display shows once the displays are known (the Mac's 0da0eef7, FloatingLyricsTests): a floating window on
/// each Floating or Both display, lyrics on each Desktop or Both wallpaper, each surface in its own style.
/// </summary>
public sealed class AppControllerDisplayLyricsTests : IAsyncDisposable
{
    private const string Main = "main-display", Side = "side-display";
    private static readonly ConnectedDisplay[] Two = [new(Main, @"\\.\DISPLAY1"), new(Side, @"\\.\DISPLAY2")];

    private readonly ManualTimeProvider _time = new();
    private readonly FakeMediaSessionSource _source = new();
    private readonly FakeLyricLookup _lyrics = new();
    private readonly FakeRenderer _renderer = new();
    private readonly List<FakeMediaSession> _sessions = [];
    private AppController? _controller;

    public async ValueTask DisposeAsync()
    {
        if (_controller is not null) await _controller.DisposeAsync();
        foreach (var session in _sessions) Assert.Empty(session.Commands);
    }

    private AppController Controller(AppSettings settings)
    {
        var options = new AppControllerOptions
        {
            TimeProvider = _time,
            TimelineWait = TimeSpan.FromMilliseconds(60),
            TimelinePoll = TimeSpan.FromMilliseconds(10),
            LateTimelinePoll = TimeSpan.FromMilliseconds(20),
            ArtworkRetries = [],
            ArtworkRechecks = [],
        };
        _controller = new AppController(_source, _lyrics, _renderer, settings, new SongOffsets(), ReadingServices.Basic,
            new PlaybackGuard(), Logger.Null, null, options);
        return _controller;
    }

    private async Task<AppController> PlayingWithLyrics(AppSettings settings)
    {
        _lyrics.Answer("Human Nature", TestLyrics.Found(TestLyrics.Synced("LRCLIB", "First line", "Second line")));
        var session = new FakeMediaSession("Spotify.exe", _time);
        _sessions.Add(session);
        session.SetTrack("Human Nature", "Yot Club", "Rare Hymns").SetPlayback(PlaybackStatus.Playing).SetTimeline(1, 200);
        _source.Add(session);
        var controller = Controller(settings);
        controller.SetDisplays(Two);
        controller.Start();
        await controller.WhenIdleAsync();
        return controller;
    }

    private static AppSettings Showing(DisplayLyrics main, DisplayLyrics side) =>
        new AppSettings().WithDisplayChoice(Main, main).WithDisplayChoice(Side, side);

    [Fact]
    public async Task BothFloatsAWindowAndKeepsTheWallpaperLyrics()
    {
        await PlayingWithLyrics(Showing(DisplayLyrics.Both, DisplayLyrics.None));
        var window = Assert.Single(_renderer.FloatingWindows!);
        Assert.Equal(Main, window.Display);
        Assert.True(window.Enabled);
        Assert.True(window.Shown);
        // The main display keeps its desktop lyrics; the other shows its wallpaper alone.
        Assert.Equal([@"\\.\DISPLAY2"], _renderer.DesktopLyricsOff!);
    }

    [Fact]
    public async Task EachFloatingDisplayGetsItsOwnWindowAndItsWallpaperDrawsNone()
    {
        await PlayingWithLyrics(Showing(DisplayLyrics.Floating, DisplayLyrics.Floating));
        Assert.Equal([Main, Side], _renderer.FloatingWindows!.Select(w => w.Display));
        Assert.Equal([@"\\.\DISPLAY1", @"\\.\DISPLAY2"], _renderer.DesktopLyricsOff!);
    }

    [Fact]
    public async Task DesktopEverywhereFloatsNothing()
    {
        await PlayingWithLyrics(Showing(DisplayLyrics.Desktop, DisplayLyrics.Desktop));
        Assert.Empty(_renderer.FloatingWindows!);
        Assert.Empty(_renderer.DesktopLyricsOff!);
    }

    [Fact]
    public async Task AFloatingWindowDrawsItsDisplaysFloatingStyle()
    {
        // The Desktop style is edited; the main display's floating window draws its own kept Floating style.
        var spoken = MonitorLooks.Top(new AppSettings { LyricComposition = "spoken" }, MonitorLookKeys.Style);
        var settings = MonitorLooks.Store(Showing(DisplayLyrics.Both, DisplayLyrics.Desktop), spoken, new LookSlot(Main, LyricsSurface.Floating));
        await PlayingWithLyrics(settings);
        var looks = _renderer.Looks!.Value;
        Assert.Equal("spoken", looks.Floating[Main].LyricId);
        Assert.Equal("spoken", Assert.Single(_renderer.FloatingWindows!).Layout);
        // The edited slot draws the scene's own style; the side display's desktop draws its parked copy.
        Assert.False(looks.Desktop.ContainsKey(@"\\.\DISPLAY1"));
        Assert.True(looks.Desktop.ContainsKey(@"\\.\DISPLAY2"));
    }

    [Fact]
    public async Task EditingTheFloatingStyleDrawsItOnTheEditedDisplaysWindow()
    {
        // The main display is the one edited (as the host's DisplaysChanged sets it before any switch).
        var settings = (Showing(DisplayLyrics.Both, DisplayLyrics.Desktop) with { LookMonitor = Main }).WithLyricsSurface(LyricsSurface.Floating);
        await PlayingWithLyrics(settings);
        var looks = _renderer.Looks!.Value;
        Assert.False(looks.Floating.ContainsKey(Main));
        // Its wallpaper draws its Desktop style, parked.
        Assert.True(looks.Desktop.ContainsKey(@"\\.\DISPLAY1"));
    }

    // ---- Each monitor's own wallpaper (the Mac's per-monitor looks, item B) ----

    private static AppSettings WithSideWallpaper(AppSettings settings, AppSettings side) =>
        MonitorLooks.Store(settings, MonitorLooks.Top(side, MonitorLookKeys.All), new LookSlot(Side, LyricsSurface.Desktop));

    [Fact]
    public async Task EachMonitorDrawsItsOwnWallpaperAndAdjustments()
    {
        var settings = WithSideWallpaper(Showing(DisplayLyrics.Desktop, DisplayLyrics.None) with { LookMonitor = Main },
            new AppSettings { BackgroundMode = "colourOnly", Vividness = 0.5 });
        await PlayingWithLyrics(settings);
        var side = _renderer.Looks!.Value.Desktop[@"\\.\DISPLAY2"];
        Assert.Equal("colour", side.BackgroundId);
        Assert.Equal(0.5, side.Adjustments!.Vividness);
        // A monitor showing the wallpaper alone draws no lyrics, so its look carries no style.
        Assert.Null(side.Style);
        // The edited monitor draws the shared layers.
        Assert.False(_renderer.Looks!.Value.Desktop.ContainsKey(@"\\.\DISPLAY1"));
    }

    [Fact]
    public async Task SameOnEveryMonitorDrawsTheEditedWallpaperEverywhere()
    {
        var settings = WithSideWallpaper(Showing(DisplayLyrics.Desktop, DisplayLyrics.Desktop) with { LookMonitor = Main, BackgroundMode = "desktop" },
            new AppSettings { BackgroundMode = "colourOnly" });
        await PlayingWithLyrics(settings with { LookSameEverywhere = true });
        Assert.Equal("desktop", _renderer.Looks!.Value.Desktop[@"\\.\DISPLAY2"].BackgroundId);
    }

    [Fact]
    public async Task AMusicVideoPlaysOnThePrimaryDisplayOnly()
    {
        var settings = WithSideWallpaper(Showing(DisplayLyrics.Desktop, DisplayLyrics.Desktop) with { LookMonitor = Main },
            new AppSettings { BackgroundMode = "musicVideo", MusicVideoFallback = "colourOnly" });
        await PlayingWithLyrics(settings);
        Assert.Equal("colour", _renderer.Looks!.Value.Desktop[@"\\.\DISPLAY2"].BackgroundId);
    }

    [Fact]
    public async Task AnotherMonitorsImportedFileGetsALayerOfItsOwn()
    {
        var file = Path.Combine(Path.GetTempPath(), $"lunalyr-test-{Guid.NewGuid():N}.png");
        await File.WriteAllBytesAsync(file, [0x89, 0x50, 0x4E, 0x47], TestContext.Current.CancellationToken);
        try
        {
            var settings = WithSideWallpaper(Showing(DisplayLyrics.Desktop, DisplayLyrics.Desktop) with { LookMonitor = Main },
                new AppSettings { BackgroundMode = "custom", WallpaperPath = file });
            await PlayingWithLyrics(settings);
            var id = _renderer.Looks!.Value.Desktop[@"\\.\DISPLAY2"].BackgroundId!;
            Assert.StartsWith("custom.", id);
            var factory = Assert.IsType<Render.Backgrounds.CustomLayerFactory>(_renderer.Replaced.Single(f => f.Id == id));
            Assert.Equal(file, factory.Path);
        }
        finally
        {
            File.Delete(file);
        }
    }

    [Fact]
    public async Task ASongsRememberedStyleReachesEverySurface()
    {
        // The Mac applies style memory when drawing, to every surface: the parked Floating style takes the song's colour too.
        var controller = await PlayingWithLyrics(Showing(DisplayLyrics.Both, DisplayLyrics.Desktop));
        await controller.WhenIdleAsync();
        var song = controller.CurrentQuery!;
        controller.ApplySettings(StyleMemory.Remember(controller.Settings, new RememberedStyle("cascade", "musicReactive"), song, StyleScope.Artist));
        var looks = _renderer.Looks!.Value;
        Assert.Equal(Core.Colour.LyricColourMode.MusicReactive, looks.Floating[Main].Style!.ColourMode);
        Assert.Equal(Core.Colour.LyricColourMode.MusicReactive, looks.Desktop[@"\\.\DISPLAY2"].Style!.ColourMode);
    }

    // After the Mac's b11a1ab3 (FloatingLyricsTests.swift): the song title card floats beside each display's lyrics.
    [Fact]
    public async Task TheTitleCardFloatsBesideEachFloatingDisplaysLyrics()
    {
        var controller = await PlayingWithLyrics(Showing(DisplayLyrics.Floating, DisplayLyrics.Both));
        var cards = _renderer.TitleCardWindows!;
        Assert.Equal([Main, Side], cards.Select(w => w.Display));
        Assert.All(cards, w => Assert.True(w.Enabled && w.Shown));
        // Placed by hand on one display: that card's frame reaches the renderer; resetting puts it back beside the lyrics.
        controller.ApplySettings(controller.Settings.WithTitleFrame(new FloatingRect(30, 600, 300, 66), Main));
        Assert.Equal([30.0, 600, 300, 66], _renderer.TitleCardWindows![0].TitleFrames[Main]);
        controller.ApplySettings(controller.Settings.WithTitleFramesReset());
        Assert.Empty(_renderer.TitleCardWindows![0].TitleFrames);
        // "Show the song title card" off: no card windows; the lyrics' windows stay.
        controller.ApplySettings(controller.Settings with { FloatingTitleCard = false });
        Assert.Empty(_renderer.TitleCardWindows!);
        Assert.Equal(2, _renderer.FloatingWindows!.Count);
    }

    // The owner, 17 Nov 2026: "copying to all monitors doesnt work". Copy to All Monitors must reach the other monitor's
    // surfaces: its desktop draws the copied style and wallpaper, its floating window the copied Floating style.
    [Fact]
    public async Task CopyToAllMonitorsReachesTheOtherMonitor()
    {
        // The side monitor has a look of its own on both surfaces.
        var own = MonitorLooks.Top(new AppSettings { LyricComposition = "constellation", BackgroundMode = "pattern" }, MonitorLookKeys.All);
        var start = MonitorLooks.Store(Showing(DisplayLyrics.Both, DisplayLyrics.Both) with { LookMonitor = Main }, own,
            new LookSlot(Side, LyricsSurface.Desktop));
        start = MonitorLooks.Store(start, own, new LookSlot(Side, LyricsSurface.Floating));
        var controller = await PlayingWithLyrics(start);
        string[] keys = [Main, Side];
        const string side = @"\\.\DISPLAY2";
        Assert.Equal("constellation", _renderer.Looks!.Value.Desktop[side].LyricId);
        // The main display's Desktop style and wallpaper changed, then its Floating style too.
        controller.ApplySettings(controller.Settings with { LyricComposition = "spoken", BackgroundMode = "visualizer", LyricScale = 1.4 });
        var floating = controller.Settings.WithLyricsSurface(LyricsSurface.Floating);
        controller.ApplySettings(floating with { LyricComposition = "spoken", LyricScale = 0.8 });
        Assert.Equal("constellation", _renderer.Looks!.Value.Floating[Side].LyricId);
        controller.ApplySettings(MonitorLooks.CopyEdited(controller.Settings, keys, Main));
        var looks = _renderer.Looks!.Value;
        var size = Lunalyr.Render.Scene.LyricStyle.Default.SizeFraction;
        Assert.Equal("spoken", looks.Floating[Side].LyricId); // the Floating style
        Assert.Equal(size * 0.8, looks.Floating[Side].Style!.SizeFraction, 3);
        Assert.Equal("spoken", looks.Desktop[side].LyricId); // the Desktop style
        Assert.Equal(size * 1.4, looks.Desktop[side].Style!.SizeFraction, 3);
        Assert.StartsWith("visualizer", looks.Desktop[side].BackgroundId ?? ""); // the wallpaper
    }

    // The owner, 17 Nov 2026: the Settings picture must edit the floating lyrics of the monitor picked in the monitor bar,
    // not always the first floating display's (the Mac's rule).
    [Fact]
    public async Task TheSettingsPictureEditsThePickedMonitorsFloatingLyrics()
    {
        var controller = await PlayingWithLyrics(Showing(DisplayLyrics.Floating, DisplayLyrics.Floating) with { LookMonitor = Main });
        Assert.Equal(Main, controller.EditedFloating.Display);
        Assert.False(controller.EditedFloating.TitleCard);
        controller.ApplySettings(controller.Settings.WithEditedMonitor(Side, Main));
        Assert.Equal(Side, controller.EditedFloating.Display);
        Assert.True(controller.EditedFloating.Enabled);
        Assert.Same(controller.EditedFloating, controller.EditedFloating); // the stored options: no change, no new copy
        Assert.Equal(Main, controller.Floating.Display); // the first window is still the first
        // A picked monitor whose lyrics stay on its desktop: the picture is its desktop, with no window to move.
        controller.ApplySettings(controller.Settings.WithDisplayShows(Side, DisplayLyrics.Desktop, Main));
        Assert.False(controller.EditedFloating.Enabled);
        Assert.True(controller.Floating.Enabled);
    }

    // The owner's setup on 17 Nov 2026 (the log at 23:45): the main monitor showed only floating lyrics, its Floating
    // style edited, and the side monitor only desktop lyrics. Copy to All Monitors gives the side's desktop lyrics the
    // style the owner sees on the main monitor, at the size of the main monitor's desktop lyrics.
    [Fact]
    public async Task CopyToAllMonitorsFromFloatingLyricsReachesTheOthersDesktopLyrics()
    {
        var start = Showing(DisplayLyrics.Floating, DisplayLyrics.Desktop) with { LookMonitor = Main, LyricComposition = "constellation", LyricScale = 1.4 };
        var controller = await PlayingWithLyrics(start);
        const string side = @"\\.\DISPLAY2";
        var floating = controller.Settings.WithLyricsSurface(LyricsSurface.Floating);
        controller.ApplySettings(floating with { LyricComposition = "spoken", LyricScale = 0.8 });
        Assert.Equal(new LookSlot(Main, LyricsSurface.Floating), controller.Settings.EditingSlot(Main));
        Assert.Equal("constellation", _renderer.Looks!.Value.Desktop[side].LyricId);
        controller.ApplySettings(MonitorLooks.CopyEdited(controller.Settings, [Main, Side], Main, asShown: true));
        var looks = _renderer.Looks!.Value;
        var size = Lunalyr.Render.Scene.LyricStyle.Default.SizeFraction;
        Assert.Equal("spoken", looks.Desktop[side].LyricId);
        Assert.Equal(size * 1.4, looks.Desktop[side].Style!.SizeFraction, 3);
    }

    // A gap from the 19 Nov 2026 hand-off: readings were worked out once, for the edited style. Here the edited Desktop
    // style shows none, the main display's floating lyrics show them below and the side monitor's desktop instead of
    // the words: each gets readings in its own shape.
    [Fact]
    public async Task EachSurfaceGetsReadingsInItsOwnStylesShape()
    {
        _lyrics.Answer("Human Nature", TestLyrics.Found(TestLyrics.Synced("LRCLIB", "안녕하세요 친구", "Hello")));
        var session = new FakeMediaSession("Spotify.exe", _time);
        _sessions.Add(session);
        session.SetTrack("Human Nature", "Yot Club", "Rare Hymns").SetPlayback(PlaybackStatus.Playing).SetTimeline(1, 200);
        _source.Add(session);
        var start = Showing(DisplayLyrics.Both, DisplayLyrics.Desktop) with { LookMonitor = Main, RomanizationDisplay = "off" };
        start = MonitorLooks.Store(start, MonitorLooks.Top(new AppSettings { RomanizationDisplay = "below" }, MonitorLookKeys.Style),
            new LookSlot(Main, LyricsSurface.Floating));
        start = MonitorLooks.Store(start, MonitorLooks.Top(new AppSettings { RomanizationDisplay = "replace" }, MonitorLookKeys.All),
            new LookSlot(Side, LyricsSurface.Desktop));
        var controller = Controller(start);
        controller.SetDisplays(Two);
        controller.Start();
        await controller.WhenIdleAsync();
        for (var i = 0; i < 200 && controller.Scene.OtherReadings.Count < 2; i++)
        {
            await Task.Delay(10, TestContext.Current.CancellationToken);
            await controller.WhenIdleAsync();
        }
        var scene = controller.Scene;
        Assert.Empty(scene.Readings); // the edited style shows none
        Assert.Contains("annyeong", scene.OtherReadings[Render.Scene.ReadingPlacement.Below].Lines[0], StringComparison.OrdinalIgnoreCase);
        Assert.True(scene.OtherReadings[Render.Scene.ReadingPlacement.Instead].Words.ContainsKey(0));
    }

    // A gap from the 19 Nov 2026 hand-off: a monitor not being edited drew the edited monitor's visualiser scene. Its own
    // look's scene and album-colour choice now reach its wallpaper.
    [Fact]
    public async Task EachMonitorsVisualiserShowsItsOwnScene()
    {
        var own = MonitorLooks.Top(new AppSettings { BackgroundMode = "visualizer", VisualizerStyle = "wavefield", WavefieldColours = "original" },
            MonitorLookKeys.All);
        var start = MonitorLooks.Store(Showing(DisplayLyrics.Desktop, DisplayLyrics.Desktop) with
        {
            LookMonitor = Main, BackgroundMode = "visualizer", VisualizerStyle = "silk",
        }, own, new LookSlot(Side, LyricsSurface.Desktop));
        await PlayingWithLyrics(start);
        var adjustments = _renderer.Looks!.Value.Desktop[@"\\.\DISPLAY2"].Adjustments!;
        Assert.Equal(Core.Visualisers.VisualizerStyle.Wavefield, adjustments.VisualiserStyle);
        Assert.False(adjustments.WavefieldAlbumColours);
    }

    [Fact]
    public async Task EditPositionWorksWhileAnyDisplayFloats()
    {
        var controller = await PlayingWithLyrics(Showing(DisplayLyrics.Desktop, DisplayLyrics.Floating));
        controller.SetFloatingEditing(true);
        Assert.True(controller.FloatingEditing);
        Assert.True(Assert.Single(_renderer.FloatingWindows!).Editing);
        // Floating turned off everywhere ends edit position.
        controller.ApplySettings(controller.Settings.WithDisplayChoice(Side, DisplayLyrics.Desktop));
        Assert.False(controller.FloatingEditing);
        Assert.Empty(_renderer.FloatingWindows!);
    }

    [Fact]
    public async Task PauseWallpaperLeavesAFloatingDisplayRunning()
    {
        await PlayingWithLyrics(Showing(DisplayLyrics.Desktop, DisplayLyrics.Floating) with { WallpaperPaused = true });
        Assert.True(_renderer.IsRunning);
    }

    [Fact]
    public async Task PauseWallpaperStopsItWhenNothingFloats()
    {
        // The surface still says Floating (the style being edited), but no display floats.
        await PlayingWithLyrics(Showing(DisplayLyrics.Desktop, DisplayLyrics.None).WithLyricsSurface(LyricsSurface.Floating) with { WallpaperPaused = true });
        Assert.False(_renderer.IsRunning);
    }

    [Fact]
    public void TheLinkTogglesTheMainDisplayOnAndEveryFloatingDisplayOff()
    {
        var settings = Showing(DisplayLyrics.Desktop, DisplayLyrics.None);
        var extras = new LunalyrExtras(() => settings, change =>
        {
            settings = change(settings);
            return true;
        }, new ExtrasHooks { Displays = () => [Main, Side] });
        extras.ToggleFloating();
        Assert.Equal(DisplayLyrics.Floating, settings.DisplayChoice(Main));
        Assert.Equal(DisplayLyrics.None, settings.DisplayChoice(Side));
        extras.ToggleFloating();
        Assert.Equal(DisplayLyrics.Desktop, settings.DisplayChoice(Main));
        // None stays None after toggling off.
        Assert.Equal(DisplayLyrics.None, settings.DisplayChoice(Side));
    }
}
