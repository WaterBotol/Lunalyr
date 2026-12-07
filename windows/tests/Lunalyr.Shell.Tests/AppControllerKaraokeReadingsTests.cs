// Karaoke's readings in the controller (the Mac's LyricsViewModel.karaokeReadingDisplays, Test Build 191's 063c541):
// Readings › Romanisation shows romaji under the line even with Settings' readings off, so the controller works them out
// as another surface's (SceneSnapshot.OtherReadings), and again when Karaoke or its choice changes. Silent fakes only.

using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Core.Playback;
using Lunalyr.Platform.Windows.Tests.NowPlaying;
using Lunalyr.Render.Scene;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Tests.Fakes;
using Lunalyr.Tests.Shared;

namespace Lunalyr.Shell.Tests;

public sealed class AppControllerKaraokeReadingsTests : IAsyncDisposable
{
    private readonly ManualTimeProvider _time = new();
    private readonly FakeMediaSessionSource _source = new();
    private readonly FakeLyricLookup _lyrics = new();
    private readonly FakeRenderer _renderer = new();
    private FakeMediaSession? _session;
    private AppController? _controller;

    public async ValueTask DisposeAsync()
    {
        if (_controller is not null) await _controller.DisposeAsync();
        if (_session is not null) Assert.Empty(_session.Commands);
    }

    private async Task<AppController> Playing(AppSettings settings)
    {
        _lyrics.Answer("Human Nature", TestLyrics.Found(TestLyrics.Synced("LRCLIB", "안녕하세요 친구", "Hello")));
        _session = new FakeMediaSession("Spotify.exe", _time);
        _session.SetTrack("Human Nature", "Yot Club", "Rare Hymns").SetPlayback(PlaybackStatus.Playing).SetTimeline(1, 200);
        _source.Add(_session);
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
        _controller.Start();
        await _controller.WhenIdleAsync();
        return _controller;
    }

    private static async Task Until(AppController controller, Func<SceneSnapshot, bool> done)
    {
        for (var i = 0; i < 200 && !done(controller.Scene); i++)
        {
            await Task.Delay(10, TestContext.Current.CancellationToken);
            await controller.WhenIdleAsync();
        }
    }

    [Fact]
    public async Task KaraokeRomanisationIsWorkedOutWithSettingsReadingsOff()
    {
        var controller = await Playing(new AppSettings { RomanizationDisplay = "off", Karaoke = true, KaraokeReadings = "romanisation" });
        await Until(controller, s => s.OtherReadings.ContainsKey(ReadingPlacement.Below));
        var scene = controller.Scene;
        // Settings' own style shows none; karaoke's romaji are there for it.
        Assert.Empty(scene.Readings);
        Assert.Contains("annyeong", scene.OtherReadings[ReadingPlacement.Below].Lines[0], StringComparison.OrdinalIgnoreCase);
        // Karaoke off: none are worked out for it.
        controller.ApplySettings(controller.Settings with { Karaoke = false });
        await Until(controller, s => s.OtherReadings.Count == 0);
        Assert.Empty(controller.Scene.OtherReadings);
        // Back on, with Readings › Translation: still none (it does not romanise).
        controller.ApplySettings(controller.Settings with { Karaoke = true, KaraokeReadings = "translation" });
        await controller.WhenIdleAsync();
        Assert.Empty(controller.Scene.OtherReadings);
        // Readings › Both romanises again.
        controller.ApplySettings(controller.Settings with { KaraokeReadings = "both" });
        await Until(controller, s => s.OtherReadings.ContainsKey(ReadingPlacement.Below));
        Assert.True(controller.Scene.OtherReadings.ContainsKey(ReadingPlacement.Below));
    }

    [Fact]
    public async Task WithSettingsReadingsOnKaraokeUsesTheSceneOwn()
    {
        // Nothing picked: Settings' readings below decide, so the scene's own readings serve karaoke as they are.
        var controller = await Playing(new AppSettings { RomanizationDisplay = "below", Karaoke = true });
        await Until(controller, s => s.Readings.Count > 0);
        Assert.NotEmpty(controller.Scene.Readings);
        Assert.Empty(controller.Scene.OtherReadings);
    }
}
