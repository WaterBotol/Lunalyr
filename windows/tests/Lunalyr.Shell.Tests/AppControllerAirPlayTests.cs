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

/// <summary>
/// Receive AirPlay: the controller owns the receiver, switches it with the setting on a background queue, says why it
/// isn't receiving, and follows what is cast like any player. The receiver is a silent fake: nothing opens a socket.
/// </summary>
public sealed class AppControllerAirPlayTests : IAsyncDisposable
{
    private readonly ManualTimeProvider _time = new();
    private readonly FakeMediaSessionSource _source = new();
    private readonly FakeLyricLookup _lyrics = new();
    private readonly FakeRenderer _renderer = new();
    private readonly PlaybackGuard _guard = new();
    private readonly FakeAirPlayReceiver _receiver = new();
    private AppController? _controller;

    public async ValueTask DisposeAsync()
    {
        if (_controller is not null) await _controller.DisposeAsync();
    }

    private AppController Controller(AppSettings? settings = null, string? offReason = null)
    {
        _controller = new AppController(_source, _lyrics, _renderer, settings ?? new AppSettings(), new SongOffsets(), ReadingServices.Basic,
            _guard, Logger.Null, options: new AppControllerOptions
            {
                TimeProvider = _time,
                TimelineWait = TimeSpan.FromMilliseconds(60),
                TimelinePoll = TimeSpan.FromMilliseconds(10),
                LateTimelinePoll = TimeSpan.FromMilliseconds(20),
                ArtworkRetries = [],
                AirPlay = _receiver,
                AirPlayOffReason = offReason,
            });
        return _controller;
    }

    [Fact]
    public async Task TheReceiverStaysOffUntilTheSwitchIsOn()
    {
        var controller = Controller();
        controller.Start();
        await controller.WhenAirPlaySettledAsync();
        Assert.True(controller.HasAirPlay);
        Assert.Empty(_receiver.Calls);
        Assert.Null(controller.AirPlayProblem);

        // Switched on and off from the settings' thread, which never waits for the receiver: a start or stop held up
        // (Stop can take seconds) doesn't hold up ApplySettings.
        using var release = new ManualResetEventSlim();
        _receiver.OnSwitch = () => release.Wait(TimeSpan.FromSeconds(10));
        controller.ApplySettings(controller.Settings.WithAirPlayReceiver(true));
        Assert.Empty(_receiver.Calls);
        release.Set();
        await controller.WhenAirPlaySettledAsync();
        Assert.True(_receiver.IsRunning);
        release.Reset();
        controller.ApplySettings(controller.Settings.WithAirPlayReceiver(false));
        Assert.True(_receiver.IsRunning);
        release.Set();
        await controller.WhenAirPlaySettledAsync();
        Assert.False(_receiver.IsRunning);
        Assert.Equal(["start", "stop"], _receiver.Calls);
    }

    [Fact]
    public async Task ASavedSwitchStartsItAtLaunchAndShutdownStopsIt()
    {
        var controller = Controller(new AppSettings().WithAirPlayReceiver(true));
        Assert.Empty(_receiver.Calls); // nothing before Start
        controller.Start();
        await controller.WhenAirPlaySettledAsync();
        Assert.True(_receiver.IsRunning);
        await controller.DisposeAsync();
        _controller = null;
        Assert.False(_receiver.IsRunning);
        Assert.True(_receiver.IsDisposed);
        Assert.Equal(["start", "stop"], _receiver.Calls);
    }

    [Fact]
    public async Task OnOffOnInQuickSuccessionEndsOn()
    {
        var controller = Controller();
        controller.Start();
        controller.ApplySettings(controller.Settings.WithAirPlayReceiver(true));
        controller.ApplySettings(controller.Settings.WithAirPlayReceiver(false));
        controller.ApplySettings(controller.Settings.WithAirPlayReceiver(true));
        await controller.WhenAirPlaySettledAsync();
        Assert.True(_receiver.IsRunning);
    }

    [Fact]
    public async Task AFailedStartIsSaidUnderTheSwitch()
    {
        _receiver.StartSucceeds = false;
        var controller = Controller();
        controller.Start();
        var changes = 0;
        controller.StatusChanged += (_, _) => Interlocked.Increment(ref changes);
        controller.ApplySettings(controller.Settings.WithAirPlayReceiver(true));
        await controller.WhenAirPlaySettledAsync();
        Assert.Equal("Couldn't start AirPlay: Port 7000 is in use", controller.AirPlayProblem);
        Assert.True(changes > 0);

        controller.ApplySettings(controller.Settings.WithAirPlayReceiver(false));
        await controller.WhenAirPlaySettledAsync();
        Assert.Null(controller.AirPlayProblem);

        _receiver.StartSucceeds = true; // on again: it tries again
        controller.ApplySettings(controller.Settings.WithAirPlayReceiver(true));
        await controller.WhenAirPlaySettledAsync();
        Assert.True(_receiver.IsRunning);
        Assert.Null(controller.AirPlayProblem);
    }

    [Fact]
    public async Task ARunWithoutSoundNeverStartsIt()
    {
        _guard.Block("--no-playback");
        var controller = Controller(new AppSettings().WithAirPlayReceiver(true));
        controller.Start();
        await controller.WhenAirPlaySettledAsync();
        Assert.Empty(_receiver.Calls);
        Assert.Equal("AirPlay is off for this run (--no-playback).", controller.AirPlayProblem);
        controller.ApplySettings(controller.Settings.WithAirPlayReceiver(false));
        Assert.Null(controller.AirPlayProblem);
        await controller.WhenAirPlaySettledAsync();
        Assert.Empty(_receiver.Calls);
    }

    [Fact]
    public async Task ARunWithoutTheNetworkNeverStartsIt()
    {
        var controller = Controller(new AppSettings().WithAirPlayReceiver(true), offReason: "--no-network");
        controller.Start();
        await controller.WhenAirPlaySettledAsync();
        Assert.Empty(_receiver.Calls);
        Assert.Equal("AirPlay is off for this run (--no-network).", controller.AirPlayProblem);
    }

    [Fact]
    public async Task ACastSongIsFollowedAndItsTransportIsOff()
    {
        _lyrics.Answer("Encore", TestLyrics.Found(TestLyrics.Synced("LRCLIB", "A line")));
        var music = _source.Add(new FakeMediaSession("AppleInc.AppleMusicWin_nzyj5cx40ttqa!App", _time)
            .SetTrack("First Light").SetPlayback(PlaybackStatus.Paused).SetTimeline(42, 200));
        var controller = Controller(new AppSettings().WithAirPlayReceiver(true));
        controller.Start();
        await controller.WhenAirPlaySettledAsync();
        Assert.Same(music, controller.Monitor.Session);

        _receiver.Cast();
        await controller.WhenIdleAsync();
        Assert.Equal("AirPlay", controller.Status.Player);
        Assert.Equal(MediaSourceApp.AirPlayAppId, controller.Status.PlayerAppId);
        Assert.Equal("Encore", controller.Status.Title);
        Assert.False(controller.Monitor.Capabilities.CanPlayPause);

        // Switched off: the sender is let go and Music's paused song comes back.
        controller.ApplySettings(controller.Settings.WithAirPlayReceiver(false));
        await controller.WhenAirPlaySettledAsync();
        await controller.WhenIdleAsync();
        Assert.Same(music, controller.Monitor.Session);
        Assert.Empty(music.Commands);
    }
}
