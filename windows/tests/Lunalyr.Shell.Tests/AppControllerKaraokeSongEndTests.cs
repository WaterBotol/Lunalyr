// Karaoke's "stop after each song" wired through the controller: the one place Lunalyr sends a player a command nobody
// clicked. Only fake sessions here (they record commands and play nothing); the checks run on a real 0.2 s timer, the
// song's position on the test's manual clock.

using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Core.Playback;
using Lunalyr.Platform.Windows.Tests.NowPlaying;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Tests.Fakes;
using Lunalyr.Tests.Shared;

namespace Lunalyr.Shell.Tests;

public sealed class AppControllerKaraokeSongEndTests : IAsyncDisposable
{
    private readonly ManualTimeProvider _time = new();
    private readonly FakeMediaSessionSource _source = new();
    private readonly FakeLyricLookup _lyrics = new();
    private readonly FakeRenderer _renderer = new();
    private readonly PlaybackGuard _guard = new();
    private AppController? _controller;

    public async ValueTask DisposeAsync()
    {
        if (_controller is not null) await _controller.DisposeAsync();
    }

    private async Task<FakeMediaSession> Playing(AppSettings settings)
    {
        var session = new FakeMediaSession("Spotify.exe", _time);
        session.SetTrack("Song", "Artist").SetPlayback(PlaybackStatus.Playing).SetTimeline(30, 200);
        _source.Add(session);
        _controller = new AppController(_source, _lyrics, _renderer, settings, new SongOffsets(), ReadingServices.Basic, _guard,
            Logger.Null, new FakeConnectivity(), new AppControllerOptions
            {
                TimeProvider = _time,
                TimelineWait = TimeSpan.FromMilliseconds(60),
                TimelinePoll = TimeSpan.FromMilliseconds(10),
                LateTimelinePoll = TimeSpan.FromMilliseconds(20),
                ArtworkRetries = [],
            });
        _controller.Start();
        await _controller.WhenIdleAsync();
        return session;
    }

    [Fact]
    public async Task KaraokePausesOnceJustBeforeTheEndAndNeverToggles()
    {
        var session = await Playing(new AppSettings { Karaoke = true });
        await Task.Delay(500, TestContext.Current.CancellationToken);
        Assert.Empty(session.Commands); // mid-song: nothing
        _time.AdvanceSeconds(169.5); // 199.5 of 200
        for (var i = 0; i < 300 && session.Commands.Count == 0; i++) await Task.Delay(10, TestContext.Current.CancellationToken);
        await Task.Delay(500, TestContext.Current.CancellationToken);
        Assert.Equal(["pause"], session.Commands);
    }

    [Fact]
    public async Task ABlockedGuardSendsNothing()
    {
        _guard.Block("--no-playback");
        var session = await Playing(new AppSettings { Karaoke = true });
        _time.AdvanceSeconds(169.5);
        await Task.Delay(700, TestContext.Current.CancellationToken);
        Assert.Empty(session.Commands);
        Assert.True(_guard.RefusedCount > 0);
    }

    [Fact]
    public async Task WithKaraokeOffNothingIsSent()
    {
        var session = await Playing(new AppSettings());
        _time.AdvanceSeconds(169.5);
        await Task.Delay(700, TestContext.Current.CancellationToken);
        Assert.Empty(session.Commands);
    }

    [Fact]
    public async Task TurningKaraokeOffStopsTheChecks()
    {
        var session = await Playing(new AppSettings { Karaoke = true });
        _controller!.ApplySettings(_controller.Settings with { Karaoke = false });
        _time.AdvanceSeconds(169.5);
        await Task.Delay(700, TestContext.Current.CancellationToken);
        Assert.Empty(session.Commands);
    }
}
