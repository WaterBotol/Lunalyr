// Karaoke mode's setting (the Mac's custom.karaoke, Test Build 178), written from the Mac's handoff notes of 29 Nov
// 2026, then checked against the Mac's commit 39988e5.

using System.Text.Json;
using Lunalyr.Core.Floating;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Core.Playback;
using Lunalyr.Platform.Windows.Tests.NowPlaying;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Tests.Fakes;
using Lunalyr.Tests.Shared;

namespace Lunalyr.Shell.Tests.Extras;

public sealed class KaraokeSettingsTests : IAsyncDisposable
{
    private readonly ManualTimeProvider _time = new();
    private readonly FakeMediaSessionSource _source = new();
    private readonly FakeLyricLookup _lyrics = new();
    private readonly FakeRenderer _renderer = new();
    private readonly List<FakeMediaSession> _sessions = [];
    private AppController? _controller;

    public async ValueTask DisposeAsync()
    {
        if (_controller is not null) await _controller.DisposeAsync();
        foreach (var session in _sessions) Assert.Empty(session.Commands); // nothing here sends a command
    }

    // Ported from KaraokeStageTests.swift: testTheSwitchIsOffAtFirstAndRemembered (off at first; kept once switched on).
    [Fact]
    public void KaraokeIsOffByDefaultAndKeptAsKaraoke()
    {
        Assert.False(new AppSettings().Karaoke);
        var json = JsonSerializer.Serialize(new AppSettings { Karaoke = true }, AppSettingsJsonContext.Default.AppSettings);
        Assert.Contains("\"karaoke\": true", json, StringComparison.Ordinal);
        Assert.True(JsonSerializer.Deserialize(json, AppSettingsJsonContext.Default.AppSettings)!.Normalized().Karaoke);
    }

    [Fact]
    public void KaraokeIsAppWideNotPartOfALyricStyle()
    {
        Assert.DoesNotContain("karaoke", LyricStyleProfiles.Keys);
        // Switching to the floating style keeps it.
        var settings = new AppSettings { Karaoke = true }.WithLyricsSurface(LyricsSurface.Floating);
        Assert.True(settings.Karaoke);
    }

    [Fact]
    public async Task EverySceneCarriesKaraokeOnceSwitchedOn()
    {
        _lyrics.Answer("Human Nature", TestLyrics.Found(TestLyrics.Synced("LRCLIB", "First line", "Second line")));
        var session = new FakeMediaSession("Spotify.exe", _time);
        _sessions.Add(session);
        session.SetTrack("Human Nature", "Yot Club", "Rare Hymns").SetPlayback(PlaybackStatus.Playing).SetTimeline(1, 200);
        _source.Add(session);
        _controller = new AppController(_source, _lyrics, _renderer, new AppSettings(), new SongOffsets(), ReadingServices.Basic,
            new PlaybackGuard(), Logger.Null, null, new AppControllerOptions
            {
                TimeProvider = _time,
                TimelineWait = TimeSpan.FromMilliseconds(60),
                TimelinePoll = TimeSpan.FromMilliseconds(10),
                ArtworkRetries = [],
                ArtworkRechecks = [],
            });
        _controller.Start();
        await _controller.WhenIdleAsync();
        Assert.False(_renderer.Last!.Karaoke);
        _controller.ApplySettings(_controller.Settings with { Karaoke = true });
        await _controller.WhenIdleAsync();
        Assert.True(_renderer.Last!.Karaoke);
        // The layout is left as it was.
        Assert.Equal(_controller.Settings.LyricComposition, new AppSettings().LyricComposition);
        _controller.ApplySettings(_controller.Settings with { Karaoke = false });
        await _controller.WhenIdleAsync();
        Assert.False(_renderer.Last!.Karaoke);
    }
}
