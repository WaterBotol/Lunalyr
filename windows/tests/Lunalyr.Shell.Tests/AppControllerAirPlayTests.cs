using Lunalyr.Core.AirPlay.Remote;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Core.Playback;
using Lunalyr.Render.Scene;
using Lunalyr.Shell.Demo;
using Lunalyr.Shell.Flyout;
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
    public async Task ACastSongIsFollowedAndItsTransportIsOffUntilItGivesItsRemoteControl()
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
        Assert.Empty(_receiver.RemoteCommands);

        // Switched off: the sender is let go and Music's paused song comes back.
        controller.ApplySettings(controller.Settings.WithAirPlayReceiver(false));
        await controller.WhenAirPlaySettledAsync();
        await controller.WhenIdleAsync();
        Assert.Same(music, controller.Monitor.Session);
        Assert.Empty(music.Commands);
    }

    // The owner's choice of 7 Dec 2026: with the sender's remote control (DACP) known, Lunalyr's buttons reach the iPhone,
    // but only when pressed. Following the song, Karaoke going on and off and the receiver stopping send it nothing.
    [Fact]
    public async Task ACastSongWithItsRemoteControlTakesTheButtonsOnlyWhenPressed()
    {
        _lyrics.Answer("Encore", TestLyrics.Found(TestLyrics.Synced("LRCLIB", "A line")));
        var controller = Controller(new AppSettings().WithAirPlayReceiver(true));
        controller.Start();
        await controller.WhenAirPlaySettledAsync();
        _receiver.Cast(remote: true);
        await controller.WhenIdleAsync();
        Assert.Equal(MediaSourceApp.AirPlayAppId, controller.Status.PlayerAppId);
        Assert.True(controller.Monitor.Capabilities.CanPlayPause);
        Assert.True(controller.Monitor.Capabilities.CanSkipNext);
        Assert.True(controller.Monitor.Capabilities.CanSkipPrevious);
        Assert.True(controller.Monitor.Capabilities.CanSeek);

        controller.ApplySettings(controller.Settings with { Karaoke = true });
        await controller.WhenIdleAsync();
        _receiver.Cast(title: "Harujion", elapsed: 0, remote: true);
        await controller.WhenIdleAsync();
        controller.ApplySettings(controller.Settings with { Karaoke = false });
        await controller.WhenIdleAsync();
        Assert.Empty(_receiver.RemoteCommands);

        // A click on the tray's pause reaches the iPhone.
        var transport = new PlaybackCommands(_guard);
        Assert.Equal(TransportOutcome.Sent,
            await transport.SendAsync(controller.Monitor.Session, controller.Monitor.Capabilities, TransportCommand.PlayPause, playing: true));
        Assert.Equal(TransportOutcome.Sent,
            await transport.SendAsync(controller.Monitor.Session, controller.Monitor.Capabilities, TransportCommand.Next, playing: true));
        Assert.Equal([DacpCommand.Pause, DacpCommand.NextItem], _receiver.RemoteCommands);

        // With playback commands off for the run nothing goes, whatever the session.
        _guard.Block("--no-playback");
        Assert.Equal(TransportOutcome.Refused,
            await transport.SendAsync(controller.Monitor.Session, controller.Monitor.Capabilities, TransportCommand.PlayPause, playing: true));
        Assert.Equal(2, _receiver.RemoteCommands.Count);

        controller.ApplySettings(controller.Settings.WithAirPlayReceiver(false));
        await controller.WhenAirPlaySettledAsync();
        await controller.WhenIdleAsync();
        Assert.Equal(2, _receiver.RemoteCommands.Count);
    }

    private static async Task WaitUntil(Func<bool> condition)
    {
        for (var i = 0; i < 400 && !condition(); i++) await Task.Delay(10, TestContext.Current.CancellationToken);
        Assert.True(condition(), "Timed out waiting for the controller.");
    }

    // AirPlay sends the cover after the title, and may change or clear it while the song plays: each new cover is read
    // again for the song showing (GSMTC players keep their usual track-change reads and retries).
    [Fact]
    public async Task ACoverSentLaterOrChangedOrClearedIsShown()
    {
        byte[] red = DemoCover.Paint(new(210, 30, 40), new(190, 20, 50), new(220, 40, 30), new(200, 30, 60), new(230, 50, 50), 64);
        byte[] blue = DemoCover.Paint(new(30, 40, 210), new(20, 50, 190), new(40, 30, 220), new(30, 60, 200), new(50, 50, 230), 64);
        _lyrics.Answer("Encore", TestLyrics.Found(TestLyrics.Synced("LRCLIB", "A line")));
        var controller = Controller(new AppSettings().WithAirPlayReceiver(true));
        controller.Start();
        await controller.WhenAirPlaySettledAsync();

        // The title first: no cover yet, so the default colours and no picture (no retries in these tests).
        _receiver.Cast(artwork: null);
        await controller.WhenIdleAsync();
        await WaitUntil(() => controller.Scene.Title == "Encore");
        Assert.Null(controller.Scene.Cover);
        Assert.Same(PaletteMapper.Fallback, controller.Scene.Palette);

        // Ten seconds later the cover comes: it is shown, with its colours.
        _time.AdvanceSeconds(10);
        _receiver.Cast(elapsed: 25, artwork: red);
        await WaitUntil(() => controller.Scene.Cover is not null && !ReferenceEquals(controller.Scene.Palette, PaletteMapper.Fallback));
        var redPalette = controller.Scene.Palette;
        var redAccent = redPalette.Accents[0];
        Assert.True(redAccent.X > redAccent.Z + 0.2f, $"the red cover's colours: {redAccent}");

        // The same picture sent again changes nothing; a new one replaces it.
        _receiver.Cast(elapsed: 26, artwork: [.. red]);
        await controller.WhenIdleAsync();
        Assert.Same(redPalette, controller.Scene.Palette);
        _receiver.Cast(elapsed: 27, artwork: blue);
        await WaitUntil(() => controller.Scene.Cover is not null && controller.Scene.Palette.Accents[0] is var a && a.Z > a.X + 0.2f);

        // Cleared: the usual fallback, the default colours and no picture.
        _receiver.Cast(elapsed: 28, artwork: null);
        await WaitUntil(() => controller.Scene.Cover is null && ReferenceEquals(controller.Scene.Palette, PaletteMapper.Fallback));
        Assert.Equal("Encore", controller.Scene.Title);
    }
}
