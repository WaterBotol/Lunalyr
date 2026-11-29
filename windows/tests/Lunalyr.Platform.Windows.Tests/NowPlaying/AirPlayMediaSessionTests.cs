using Lunalyr.Core.AirPlay.Timeline;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Platform.AirPlay;
using Lunalyr.Platform.NowPlaying;
using Lunalyr.Tests.Shared;

namespace Lunalyr.Platform.Windows.Tests.NowPlaying;

/// <summary>
/// A scripted stand-in for the AirPlay receiver's Now Playing side: what a sender "casts" is set by the test. No socket,
/// Bonjour or audio output exists anywhere behind it.
/// </summary>
internal sealed class FakeAirPlayFeed : IAirPlaySenderFeed
{
    public AirPlaySenderSnapshot Current { get; private set; } = AirPlaySenderSnapshot.None;

    /// <summary>What <see cref="ReadTimeline"/> answers.</summary>
    public AirPlayTimelineReading Timeline { get; set; }

    public int TimelineReads { get; private set; }

    public event Action<AirPlaySenderSnapshot>? Changed;

    public AirPlayTimelineReading ReadTimeline()
    {
        TimelineReads++;
        return Current.IsConnected ? Timeline : default;
    }

    public bool HasSubscribers => Changed is not null;

    /// <summary>The receiver's event for a new snapshot.</summary>
    public void Send(AirPlaySenderSnapshot snapshot)
    {
        Current = snapshot;
        Changed?.Invoke(snapshot);
    }

    /// <summary>
    /// An iPhone AirPlaying YOASOBI (the Mac's SystemNowPlayingTests.airPlay): <paramref name="elapsed"/> seconds in,
    /// as of now (the Mac's "elapsed 10, stamped 5 s ago" is an elapsed of 15 read now).
    /// </summary>
    public void Cast(string title = "Encore", bool playing = true, double elapsed = 15, byte[]? artwork = null, DateTimeOffset? startedAt = null,
        string? artist = "YOASOBI")
    {
        var duration = TimeSpan.FromSeconds(271.44);
        Timeline = new AirPlayTimelineReading(TimeSpan.FromSeconds(elapsed), duration, playing);
        Send(new AirPlaySenderSnapshot(true, "iPhone", "iPhone17,1", title, artist, "THE BOOK", duration, artwork,
            artwork is null ? null : "image/png", playing, Timeline, 0, startedAt));
    }

    /// <summary>The sender leaves.</summary>
    public void Leave()
    {
        Timeline = default;
        Send(AirPlaySenderSnapshot.None);
    }
}

/// <summary>
/// The AirPlay receiver as one more media session: its song, artwork, timeline and play state, no commands, present only
/// while a sender is connected, and ranked against Windows' players (the Mac's SystemNowPlayingTests, TB179).
/// </summary>
public sealed class AirPlayMediaSessionTests : IDisposable
{
    private static readonly byte[] Png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    private const string AppleMusicId = "AppleInc.AppleMusicWin_nzyj5cx40ttqa!App";

    private readonly ManualTimeProvider _time = new();
    private readonly FakeMediaSessionSource _windows = new();
    private readonly FakeAirPlayFeed _feed = new();

    public void Dispose() => _windows.Dispose();

    [Fact]
    public async Task TheSessionReadsTheSendersSongArtworkAndTimeline()
    {
        var session = new AirPlayMediaSession(_feed, _time);
        Assert.Equal("Lunalyr.AirPlay", session.SourceAppUserModelId);
        Assert.Equal(MediaSourceApp.AirPlay, session.SourceApp);
        Assert.Null(await session.GetMediaPropertiesAsync(TestContext.Current.CancellationToken));
        Assert.Equal(MediaPlaybackInfo.Closed, session.GetPlaybackInfo());
        Assert.Null(session.GetTimeline());

        _feed.Cast(elapsed: 15, artwork: Png);
        session.Apply(_feed.Current);
        var track = await session.GetMediaPropertiesAsync(TestContext.Current.CancellationToken);
        Assert.NotNull(track);
        Assert.Equal("Encore", track.Title);
        Assert.Equal("YOASOBI", track.Artist);
        Assert.Equal("THE BOOK", track.AlbumTitle);
        Assert.True(track.HasThumbnail);
        Assert.Equal(MediaPlaybackType.Music, track.PlaybackType);

        await using (var thumbnail = await session.OpenThumbnailAsync(cancellationToken: TestContext.Current.CancellationToken))
        {
            Assert.NotNull(thumbnail);
            var copy = new MemoryStream();
            await thumbnail.CopyToAsync(copy, TestContext.Current.CancellationToken);
            Assert.Equal(Png, copy.ToArray());
            Assert.False(thumbnail.CanWrite);
        }
        Assert.Null(await session.OpenThumbnailAsync(maxBytes: 4, cancellationToken: TestContext.Current.CancellationToken));

        var playback = session.GetPlaybackInfo();
        Assert.Equal(PlaybackStatus.Playing, playback.Status);
        Assert.Equal(MediaControls.None, playback.Controls);
        var timeline = Assert.IsType<MediaTimeline>(session.GetTimeline());
        Assert.Equal(15, timeline.Position.TotalSeconds, 3);
        Assert.Equal(271.44, Assert.IsType<TimeSpan>(timeline.Duration).TotalSeconds, 3);
        Assert.Equal(_time.UtcNow, timeline.LastUpdatedTime); // the receiver's live reading, stamped now

        _feed.Cast(playing: false, elapsed: 30);
        session.Apply(_feed.Current);
        Assert.Equal(PlaybackStatus.Paused, session.GetPlaybackInfo().Status);
        Assert.False((await session.GetMediaPropertiesAsync(TestContext.Current.CancellationToken))!.HasThumbnail);
        Assert.Null(await session.OpenThumbnailAsync(cancellationToken: TestContext.Current.CancellationToken));

        // No progress from the sender yet: a length alone is no position.
        _feed.Timeline = new AirPlayTimelineReading(null, TimeSpan.FromSeconds(271.44), false);
        Assert.Null(session.GetTimeline());
    }

    [Fact]
    public async Task EveryCommandIsRefusedAndNoControlIsOffered()
    {
        var session = new AirPlayMediaSession(_feed, _time);
        _feed.Cast();
        session.Apply(_feed.Current);
        Assert.False(await session.TryPlayAsync());
        Assert.False(await session.TryPauseAsync());
        Assert.False(await session.TryTogglePlayPauseAsync());
        Assert.False(await session.TrySkipNextAsync());
        Assert.False(await session.TrySkipPreviousAsync());
        Assert.False(await session.TryChangePlaybackPositionAsync(TimeSpan.FromSeconds(100)));
        Assert.False(await session.TryChangePlaybackRateAsync(2));
        Assert.False(await session.TryChangeShuffleActiveAsync(true));
        Assert.False(await session.TryChangeRepeatModeAsync(MediaRepeatMode.List));
        var caps = PlayerCapabilities.From(session.GetPlaybackInfo(), session.SourceApp);
        Assert.False(caps.CanPlayPause);
        Assert.False(caps.CanSkipNext);
        Assert.False(caps.CanSkipPrevious);
        Assert.False(caps.CanSeek);
    }

    [Fact]
    public void EventsSayWhatChanged()
    {
        var session = new AirPlayMediaSession(_feed, _time);
        var raised = new List<string>();
        session.MediaPropertiesChanged += (s, _) => { Assert.Same(session, s); raised.Add("song"); };
        session.PlaybackInfoChanged += (s, _) => { Assert.Same(session, s); raised.Add("playback"); };
        session.TimelinePropertiesChanged += (s, _) => { Assert.Same(session, s); raised.Add("timeline"); };

        _feed.Cast(playing: false, elapsed: 0);
        session.Apply(_feed.Current);
        Assert.Equal(["song", "playback", "timeline"], raised);

        raised.Clear(); // it starts playing (the song's start is stamped)
        _feed.Cast(playing: true, elapsed: 0, startedAt: _time.UtcNow);
        session.Apply(_feed.Current);
        Assert.Equal(["playback", "timeline"], raised);

        raised.Clear(); // a seek (a new progress): the timeline alone
        _feed.Cast(playing: true, elapsed: 120, startedAt: _time.UtcNow);
        session.Apply(_feed.Current);
        Assert.Equal(["timeline"], raised);

        raised.Clear(); // the artwork arrives
        _feed.Cast(playing: true, elapsed: 121, artwork: Png, startedAt: _time.UtcNow);
        session.Apply(_feed.Current);
        Assert.Equal(["song", "timeline"], raised);

        raised.Clear(); // paused
        _feed.Cast(playing: false, elapsed: 121, artwork: _feed.Current.Artwork, startedAt: _time.UtcNow);
        session.Apply(_feed.Current);
        Assert.Equal(["playback", "timeline"], raised);
    }

    [Fact]
    public void TheSessionIsListedOnlyWhileASenderIsConnected()
    {
        var music = _windows.Add(new FakeMediaSession(AppleMusicId, _time).SetTrack("First Light").SetPlayback(PlaybackStatus.Paused));
        using var source = new AirPlaySessionSource(_windows, _feed, _time);
        var changes = 0;
        source.SessionsChanged += (_, _) => changes++;
        Assert.Equal([music], source.Sessions);
        Assert.Null(source.AirPlaySession);
        Assert.Same(music, source.CurrentSession);

        _feed.Cast();
        var airPlay = Assert.IsType<AirPlayMediaSession>(source.AirPlaySession);
        Assert.Equal(1, changes);
        Assert.Equal([music, airPlay], source.Sessions); // after Windows' players: a tie goes to a player
        Assert.Same(music, source.CurrentSession); // Windows' current session is Windows' own
        Assert.Equal("Encore", airPlay.Snapshot.Title); // its first snapshot was in before it was listed

        _feed.Cast(title: "Harujion");
        Assert.Same(airPlay, source.AirPlaySession); // the same connection, the same session
        Assert.Equal(1, changes);

        var closedSeen = false;
        airPlay.PlaybackInfoChanged += (s, _) => closedSeen = ((IMediaSession)s!).GetPlaybackInfo().Status == PlaybackStatus.Closed;
        _feed.Leave();
        Assert.True(closedSeen);
        Assert.Equal(2, changes);
        Assert.Equal([music], source.Sessions);
        Assert.Null(source.AirPlaySession);

        _feed.Cast();
        Assert.NotSame(airPlay, source.AirPlaySession); // a new connection is a new session
        Assert.Equal(3, changes);

        source.Dispose();
        Assert.False(_feed.HasSubscribers);
        Assert.False(_windows.HasSubscribers);
        Assert.Empty(music.Commands);
    }

    [Fact]
    public void ASenderConnectedBeforehandIsListedAtOnce()
    {
        _feed.Cast();
        using var source = new AirPlaySessionSource(_windows, _feed, _time);
        Assert.Equal("Encore", Assert.Single(source.Sessions) is AirPlayMediaSession s ? s.Snapshot.Title : null);
    }

    // Music paused on this PC with "First Light" at 42 s: the Mac harness's FakeMusicApp.
    private (AirPlaySessionSource Source, FollowedSessionSource Followed, NowPlayingMonitor Monitor, FakeMediaSession Music) Harness(string choice = PlayerChoice.Automatic)
    {
        var music = _windows.Add(new FakeMediaSession(AppleMusicId, _time).SetTrack("First Light", album: "Dawn")
            .SetPlayback(PlaybackStatus.Paused).SetTimeline(42, duration: 200));
        var source = new AirPlaySessionSource(_windows, _feed, _time);
        var followed = new FollowedSessionSource(source, choice, time: _time);
        var monitor = new NowPlayingMonitor(followed, _time);
        monitor.Start();
        return (source, followed, monitor, music);
    }

    // Ported from SystemNowPlayingTests.swift: testAnAirPlaySongTakesOverFromAPausedMusicAndGivesItBack (the receiver's
    // session for the system Now Playing; the Mac's "elapsed 10, stamped 5 s ago" is the receiver's live reading of 15
    // s, and its "elapsed 30, stamped now" one of 30; the Mac's transportTarget/canControlPlayback are the capabilities).
    [Fact]
    public async Task TestAnAirPlaySongTakesOverFromAPausedMusicAndGivesItBack()
    {
        var (source, followed, monitor, music) = Harness();
        using var s = source;
        using var f = followed;
        using var m = monitor;
        Assert.Equal("First Light", monitor.Track?.Title);
        Assert.Same(music, monitor.Session);

        _feed.Cast(elapsed: 15, artwork: Png);
        Assert.Equal("Encore", monitor.Track?.Title);
        Assert.Equal(MediaSourceKind.AirPlay, monitor.Session?.SourceApp.Kind);
        Assert.Equal("AirPlay", monitor.Session?.SourceApp.DisplayName);
        Assert.True(monitor.PlaybackInfo.IsPlaying);
        Assert.Equal(15, monitor.Clock.Read().Position.TotalSeconds, 0.2); // elapsed 10 s, stamped 5 s ago
        Assert.NotNull(await monitor.Session!.OpenThumbnailAsync(cancellationToken: TestContext.Current.CancellationToken)); // the cover AirPlay sent
        _time.AdvanceSeconds(3);
        Assert.Equal(18, monitor.Clock.Read().Position.TotalSeconds, 0.2);

        // Lunalyr's buttons must never start Music under an AirPlay song.
        Assert.False(monitor.Capabilities.CanPlayPause);
        Assert.False(monitor.Capabilities.CanSkipNext);
        Assert.False(monitor.Capabilities.CanSeek);
        Assert.False(await monitor.Session.TryTogglePlayPauseAsync());
        Assert.False(await monitor.Session.TrySkipNextAsync());
        Assert.False(await monitor.Session.TryChangePlaybackPositionAsync(TimeSpan.FromSeconds(100)));
        Assert.Empty(music.Commands); // nothing was sent to Music

        // Paused on the iPhone: it stays, held where it stopped.
        _feed.Cast(playing: false, elapsed: 30, artwork: _feed.Current.Artwork);
        Assert.Equal("Encore", monitor.Track?.Title);
        Assert.False(monitor.PlaybackInfo.IsPlaying);
        _time.AdvanceSeconds(10);
        Assert.Equal(30, monitor.Clock.Read().Position.TotalSeconds, 0.2);

        // AirPlay ends: Music's paused song comes back.
        _feed.Leave();
        Assert.Equal("First Light", monitor.Track?.Title);
        Assert.Same(music, monitor.Session);
        Assert.True(PlayerCapabilities.From(music.GetPlaybackInfo(), music.SourceApp).CanPlayPause);
        Assert.Empty(music.Commands);
    }

    // Ported from SystemNowPlayingTests.swift: testANewSongOnTheIPhoneIsANewSong (the Mac's "elapsed 0.04, stamped 0.3 s
    // ago" is a live reading of 0.34 s).
    [Fact]
    public void TestANewSongOnTheIPhoneIsANewSong()
    {
        var (source, followed, monitor, _) = Harness();
        using var s = source;
        using var f = followed;
        using var m = monitor;
        _feed.Cast(title: "Encore", elapsed: 200);
        Assert.Equal(200, monitor.Clock.Read().Position.TotalSeconds, 0.2);
        _feed.Cast(title: "Harujion", elapsed: 0.34);
        Assert.Equal("Harujion", monitor.Track?.Title);
        Assert.Equal(0.34, monitor.Clock.Read().Position.TotalSeconds, 0.2); // not eased from the last song's position
    }

    // Stands in for SystemNowPlayingTests.swift: testNothingIsFollowedWhileTheSettingIsOff. Windows has no "follow the
    // system" switch: with the receiver off no sender ever connects; with another player chosen an AirPlay song is not
    // followed, and its session is never watched.
    [Fact]
    public void AnAirPlaySongIsNotFollowedUnderAnotherPlayer()
    {
        var (source, followed, monitor, music) = Harness("appleMusic");
        using var s = source;
        using var f = followed;
        using var m = monitor;
        _feed.Cast();
        Assert.Equal("First Light", monitor.Track?.Title);
        Assert.Same(music, monitor.Session);
        Assert.Equal([music], followed.Sessions);
    }

    // Ported from SystemNowPlayingTests.swift: testWithAirPlayChosenTheIdleLineSaysSo (the following part; the idle
    // prompt is FlyoutText's, tested in the Shell's AirPlayCopyTests): with AirPlay chosen nothing else is followed, and
    // an AirPlay song is.
    [Fact]
    public void TestWithAirPlayChosenOnlyAirPlayIsFollowed()
    {
        var (source, followed, monitor, music) = Harness(PlayerChoice.AirPlay);
        using var s = source;
        using var f = followed;
        using var m = monitor;
        music.SetPlayback(PlaybackStatus.Playing);
        Assert.Null(monitor.Session);
        Assert.Empty(followed.Sessions);
        _feed.Cast();
        Assert.Equal("Encore", monitor.Track?.Title);
        Assert.Equal(MediaSourceKind.AirPlay, monitor.Session?.SourceApp.Kind);
        _feed.Leave();
        Assert.Null(monitor.Session);
    }

    // The ranking under Automatic with a playing player: the song started last wins either way.
    [Fact]
    public void UnderAutomaticTheSongStartedLastWins()
    {
        var (source, followed, monitor, music) = Harness();
        using var s = source;
        using var f = followed;
        using var m = monitor;
        _time.AdvanceSeconds(1);
        music.SetPlayback(PlaybackStatus.Playing);
        Assert.Same(music, monitor.Session);
        _time.AdvanceSeconds(1);
        _feed.Cast(playing: false, elapsed: 0);
        Assert.Same(music, monitor.Session); // playing beats paused
        _time.AdvanceSeconds(1);
        _feed.Cast(playing: true, elapsed: 0, startedAt: _time.UtcNow);
        Assert.Equal(MediaSourceKind.AirPlay, monitor.Session?.SourceApp.Kind); // started after Music
        _time.AdvanceSeconds(1);
        music.SetTrack("Second Light");
        Assert.Same(music, monitor.Session); // a new song on this PC started last
        // An AirPlay "song" without an artist is not a song under Automatic (the Mac's filter).
        _time.AdvanceSeconds(1);
        _feed.Cast(title: "Voice memo", artist: null, startedAt: _time.UtcNow);
        Assert.Same(music, monitor.Session);
    }
}
