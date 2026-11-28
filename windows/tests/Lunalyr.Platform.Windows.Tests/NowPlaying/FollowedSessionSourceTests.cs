using Lunalyr.Core.NowPlaying;
using Lunalyr.Platform.NowPlaying;
using Lunalyr.Tests.Shared;

namespace Lunalyr.Platform.Windows.Tests.NowPlaying;

/// <summary>
/// Following one chosen player (Settings › Music players › Player): the monitor gets only that player's session and never
/// subscribes to or reads the others. Silent fakes only.
/// </summary>
public sealed class FollowedSessionSourceTests : IDisposable
{
    private readonly ManualTimeProvider _time = new();
    private readonly FakeMediaSessionSource _source = new();

    public void Dispose() => _source.Dispose();

    // Was AutomaticFollowsWhatWindowsCallsCurrent: since the Mac's System Now Playing rules (TB179) Windows' current
    // session only breaks a tie, and a bare browser session (no song) no longer counts.
    [Fact]
    public void AutomaticFollowsWhatWindowsCallsCurrentOnATie()
    {
        var spotify = _source.Add(new FakeMediaSession("Spotify.exe", _time));
        var music = _source.Add(new FakeMediaSession("AppleInc.AppleMusicWin_nzyj5cx40ttqa!App", _time));
        using var followed = new FollowedSessionSource(_source, time: _time);
        Assert.Equal(PlayerChoice.Automatic, followed.Choice);
        Assert.Same(music, followed.CurrentSession);
        _source.SetCurrent(spotify);
        Assert.Same(spotify, followed.CurrentSession);
        Assert.Equal([spotify, music], followed.Sessions);
    }

    [Fact]
    public void AChosenPlayerIsTheOnlyOneFollowedAndTheOthersAreNeverRead()
    {
        var spotify = _source.Add(new FakeMediaSession("Spotify.exe", _time).SetTrack("Spotify song").SetPlayback(PlaybackStatus.Paused));
        var edge = _source.Add(new FakeMediaSession("MSEdge", _time).SetTrack("A video").SetPlayback(PlaybackStatus.Playing));
        using var followed = new FollowedSessionSource(_source, "spotify");
        using var monitor = new NowPlayingMonitor(followed, _time);
        monitor.Start();

        Assert.Same(spotify, monitor.Session); // Windows calls Edge current; Spotify is the one chosen
        Assert.Equal([spotify], followed.Sessions);
        Assert.Equal("Spotify song", monitor.Track?.Title);
        Assert.False(edge.HasSubscribers);
        Assert.Equal(0, edge.Reads);
        Assert.Equal(0, edge.PropertyReads);

        // Windows moves to another player and back: Lunalyr stays with Spotify.
        _source.SetCurrent(edge);
        _source.SetCurrent(spotify);
        Assert.Same(spotify, monitor.Session);
        Assert.Equal(0, edge.Reads);
        Assert.Empty(spotify.Commands);
        Assert.Empty(edge.Commands);
    }

    // Ported from SpotifyPlayerTests.swift: testChoosingOnePlayerNeverMessagesTheOther (Windows' sessions for the Mac's
    // scripted apps, silent fakes whose commands only record that they were called; the Mac's idle prompt, "Play a
    // song in Spotify", has no Windows counterpart).
    [Fact]
    public async Task ChoosingOnePlayerNeverMessagesTheOther()
    {
        var spotify = _source.Add(new FakeMediaSession("Spotify.exe", _time).SetTrack("Blinding Lights").SetPlayback(PlaybackStatus.Paused));
        var music = _source.Add(new FakeMediaSession("AppleInc.AppleMusicWin_nzyj5cx40ttqa!App", _time).SetTrack("Song")
            .SetPlayback(PlaybackStatus.Playing));
        using var followed = new FollowedSessionSource(_source, time: _time);
        using var monitor = new NowPlayingMonitor(followed, _time);
        monitor.Start();
        Assert.Same(music, monitor.Session);

        followed.SetChoice("spotify");
        Assert.Same(spotify, monitor.Session);
        Assert.Equal("Blinding Lights", monitor.Track?.Title);
        var reads = (music.Reads, music.PropertyReads);
        music.SetTrack("Song").SetPlayback(PlaybackStatus.Playing);
        music.RaiseTimelineChanged();
        await monitor.Session!.TryTogglePlayPauseAsync(); // the fake only records it
        Assert.Equal(reads, (music.Reads, music.PropertyReads)); // an unchosen player is never read
        Assert.Empty(music.Commands); // nor sent anything
        Assert.Equal(["toggle"], spotify.Commands);

        followed.SetChoice(PlayerChoice.Automatic);
        Assert.Same(music, monitor.Session);
        Assert.True(music.Reads > reads.Reads);
    }

    [Fact]
    public void AChosenPlayerThatIsntSharingMeansNothingIsFollowedUntilItIs()
    {
        var edge = _source.Add(new FakeMediaSession("MSEdge", _time).SetTrack("A video").SetPlayback(PlaybackStatus.Playing));
        using var followed = new FollowedSessionSource(_source, "appleMusic");
        using var monitor = new NowPlayingMonitor(followed, _time);
        monitor.Start();
        Assert.Null(monitor.Session);
        Assert.Empty(followed.Sessions);
        Assert.Equal(0, edge.Reads);

        var music = _source.Add(new FakeMediaSession("AppleInc.AppleMusicWin_nzyj5cx40ttqa!App", _time).SetTrack("Song"), makeCurrent: false);
        Assert.Same(music, monitor.Session);
        _source.Remove(music);
        Assert.Null(monitor.Session);
    }

    [Fact]
    public void TwoSessionsOfTheChosenPlayerFollowWindowsBetweenThem()
    {
        var first = _source.Add(new FakeMediaSession("MSEdge", _time));
        var other = _source.Add(new FakeMediaSession("Spotify.exe", _time));
        var second = _source.Add(new FakeMediaSession("MSEdge", _time), makeCurrent: false);
        using var followed = new FollowedSessionSource(_source, "edge");
        Assert.Same(first, followed.CurrentSession); // Spotify is current: Edge's first session
        _source.SetCurrent(second);
        Assert.Same(second, followed.CurrentSession); // Windows' current one when it is Edge's
        Assert.Equal([first, second], followed.Sessions);
        Assert.DoesNotContain(other, followed.Sessions);
    }

    [Fact]
    public void ANewChoiceMovesTheMonitorAtOnce()
    {
        var spotify = _source.Add(new FakeMediaSession("Spotify.exe", _time).SetTrack("Spotify song"));
        // Playing a song with a length (foobar2000 is neither Apple Music nor Spotify, so it needs one to count).
        var player = _source.Add(new FakeMediaSession("foobar2000.exe", _time).SetTrack("Local file").SetPlayback(PlaybackStatus.Playing)
            .SetTimeline(5, 200));
        using var followed = new FollowedSessionSource(_source, time: _time);
        using var monitor = new NowPlayingMonitor(followed, _time);
        monitor.Start();
        Assert.Same(player, monitor.Session);

        followed.SetChoice("spotify");
        Assert.Same(spotify, monitor.Session);
        Assert.False(player.HasSubscribers);

        followed.SetChoice(PlayerChoice.Only(player.SourceApp));
        Assert.Equal("app:foobar2000.exe", followed.Choice);
        Assert.Same(player, monitor.Session);
        Assert.False(spotify.HasSubscribers);

        followed.SetChoice("winamp"); // unknown: Automatic
        Assert.Equal(PlayerChoice.Automatic, followed.Choice);
        Assert.Same(player, monitor.Session);
    }

    // ---- Automatic: the Mac's System Now Playing rules (Test Build 179), written from its 29 Nov handoff notes ----

    private const string Films = "Microsoft.ZuneVideo_8wekyb3d8bbwe!Microsoft.ZuneVideo";

    private FakeMediaSession Song(string appId, string title, PlaybackStatus status = PlaybackStatus.Playing, double? length = 200) =>
        new FakeMediaSession(appId, _time).SetTrack(title, "Artist", "").SetPlayback(status).SetTimeline(10, length);

    [Fact]
    public void AutomaticFollowsTheSongThatStartedLast()
    {
        var spotify = _source.Add(Song("Spotify.exe", "Spotify song"));
        using var followed = new FollowedSessionSource(_source, time: _time);
        using var monitor = new NowPlayingMonitor(followed, _time);
        monitor.Start();
        Assert.Same(spotify, monitor.Session);

        // A video starts in Edge: it started last, so it is followed, even though Windows still calls Spotify current.
        _time.Advance(TimeSpan.FromSeconds(30));
        var edge = _source.Add(Song("MSEdge", "A video", PlaybackStatus.Paused), makeCurrent: false);
        Assert.Same(spotify, monitor.Session); // paused: playing beats it
        _time.Advance(TimeSpan.FromSeconds(5));
        edge.SetPlayback(PlaybackStatus.Playing);
        Assert.Same(edge, monitor.Session);

        // Spotify moves to its next song: that is a start too.
        _time.Advance(TimeSpan.FromSeconds(60));
        spotify.SetTrack("Next Spotify song", "Artist", "");
        Assert.Same(spotify, monitor.Session);

        // Both paused: the one active last (Spotify, paused after Edge).
        _time.Advance(TimeSpan.FromSeconds(10));
        edge.SetPlayback(PlaybackStatus.Paused);
        _time.Advance(TimeSpan.FromSeconds(10));
        spotify.SetPlayback(PlaybackStatus.Paused);
        Assert.Same(spotify, monitor.Session);
        Assert.Empty(spotify.Commands);
        Assert.Empty(edge.Commands);
    }

    [Fact]
    public void AutomaticAmongPausedFollowsTheOneActiveLast()
    {
        var edge = _source.Add(Song("MSEdge", "A video"));
        var foobar = _source.Add(Song("foobar2000.exe", "Local file"), makeCurrent: false);
        using var followed = new FollowedSessionSource(_source, time: _time);
        Assert.Same(edge, followed.CurrentSession); // a tie: Windows' current one

        _time.Advance(TimeSpan.FromSeconds(10));
        foobar.SetPlayback(PlaybackStatus.Paused);
        _time.Advance(TimeSpan.FromSeconds(10));
        edge.SetPlayback(PlaybackStatus.Paused);
        Assert.Same(edge, followed.CurrentSession);
        _time.Advance(TimeSpan.FromSeconds(10));
        foobar.SetPlayback(PlaybackStatus.Playing);
        _time.Advance(TimeSpan.FromSeconds(10));
        foobar.SetPlayback(PlaybackStatus.Paused);
        Assert.Same(foobar, followed.CurrentSession);
    }

    [Fact]
    public void OnATieAutomaticPrefersAPlayerLunalyrReadsItself()
    {
        var edge = _source.Add(Song("MSEdge", "A video"));
        var spotify = _source.Add(Song("Spotify.exe", "Spotify song"), makeCurrent: false);
        _source.SetCurrent(edge);
        using var followed = new FollowedSessionSource(_source, time: _time);
        Assert.Same(spotify, followed.CurrentSession); // both seen start at once; Windows calls Edge current
    }

    [Fact]
    public void AutomaticSkipsWhatIsntASong()
    {
        var spotify = _source.Add(Song("Spotify.exe", "Spotify song", PlaybackStatus.Paused));
        using var followed = new FollowedSessionSource(_source, time: _time);
        using var monitor = new NowPlayingMonitor(followed, _time);
        monitor.Start();

        _time.Advance(TimeSpan.FromSeconds(1));
        var films = _source.Add(Song(Films, "A film"));
        var lunalyr = _source.Add(Song("Lunalyr.exe", "Lunalyr itself"));
        var stream = _source.Add(Song("MSEdge", "A live stream", length: null));
        var noArtist = _source.Add(new FakeMediaSession("foobar2000.exe", _time).SetTrack("Untagged", "", "").SetPlayback(PlaybackStatus.Playing)
            .SetTimeline(10, 200));
        Assert.Same(spotify, monitor.Session); // paused, but the only song

        // The stream's length arrives: now it counts, and playing beats paused.
        _time.Advance(TimeSpan.FromSeconds(1));
        stream.SetTimeline(12, 240);
        Assert.Same(stream, monitor.Session);
        Assert.All([films, lunalyr, stream, noArtist, spotify], s => Assert.Empty(s.Commands));
    }

    [Fact]
    public void AutomaticFollowsNothingWhenNothingIsASong()
    {
        _source.Add(Song(Films, "A film"));
        _source.Add(Song("MSEdge", "A live stream", length: null));
        using var followed = new FollowedSessionSource(_source, time: _time);
        Assert.Null(followed.CurrentSession);
        Assert.Equal(2, followed.Sessions.Count); // still offered (the Player picker lists them)
    }

    [Fact]
    public void ADedicatedPlayersStreamIsStillFollowed()
    {
        // Spotify, Apple Music and Media Player are followed as they are, so a stream there still shows the "stream" status.
        var spotify = _source.Add(new FakeMediaSession("Spotify.exe", _time).SetTrack("Radio", "").SetPlayback(PlaybackStatus.Playing)
            .SetTimeline(5, null));
        using var followed = new FollowedSessionSource(_source, time: _time);
        Assert.Same(spotify, followed.CurrentSession);
    }

    [Fact]
    public void TheFollowedSessionSurvivesTheMomentBetweenSongs()
    {
        _source.Add(Song("Spotify.exe", "Spotify song", PlaybackStatus.Paused));
        _time.Advance(TimeSpan.FromSeconds(1));
        var edge = _source.Add(Song("MSEdge", "A video"));
        using var followed = new FollowedSessionSource(_source, time: _time);
        using var monitor = new NowPlayingMonitor(followed, _time);
        monitor.Start();
        Assert.Same(edge, monitor.Session);
        var switches = 0;
        monitor.SessionChanged += (_, _) => switches++;

        // Between videos the browser reports no title and no length for a moment.
        _time.Advance(TimeSpan.FromSeconds(1));
        edge.SetTrack("", "", "");
        edge.SetTimeline(0, null);
        edge.SetPlayback(PlaybackStatus.Changing);
        edge.SetPlayback(PlaybackStatus.Playing);
        edge.SetTrack("Next video", "Artist", "");
        edge.SetTimeline(0, 180);
        Assert.Same(edge, monitor.Session);
        Assert.Equal(0, switches);
        Assert.Equal("Next video", monitor.Track?.Title);
    }

    [Fact]
    public void AGoneSessionHandsOverAndIsLetGo()
    {
        var spotify = _source.Add(Song("Spotify.exe", "Spotify song", PlaybackStatus.Paused));
        _time.Advance(TimeSpan.FromSeconds(1));
        var edge = _source.Add(Song("MSEdge", "A video"));
        using var followed = new FollowedSessionSource(_source, time: _time);
        Assert.Same(edge, followed.CurrentSession);
        _source.Remove(edge);
        Assert.Same(spotify, followed.CurrentSession);
        Assert.False(edge.HasSubscribers);
    }

    [Fact]
    public void ChoosingAPlayerStopsWatchingTheOthers()
    {
        var spotify = _source.Add(Song("Spotify.exe", "Spotify song"));
        var edge = _source.Add(Song("MSEdge", "A video"));
        var followed = new FollowedSessionSource(_source, time: _time);
        Assert.True(edge.HasSubscribers);
        followed.SetChoice("spotify");
        Assert.False(edge.HasSubscribers);
        Assert.False(spotify.HasSubscribers); // nothing here watches it either: the monitor does, when it follows it
        var reads = edge.Reads + edge.PropertyReads;
        edge.SetTrack("Another video").SetPlayback(PlaybackStatus.Playing);
        Assert.Equal(reads, edge.Reads + edge.PropertyReads);
        followed.SetChoice(PlayerChoice.Automatic);
        Assert.True(edge.HasSubscribers);
        followed.Dispose();
        Assert.False(edge.HasSubscribers);
        Assert.False(_source.HasSubscribers);
    }

    // The real clock moves between reads: sessions first seen together still tie (at start-up, or back to Automatic).
    [Fact]
    public void SessionsSeenTogetherTieOnAClockThatMoves()
    {
        var ticking = new TickingTime();
        var edge = _source.Add(Song("MSEdge", "A video"));
        var spotify = _source.Add(Song("Spotify.exe", "Spotify song"), makeCurrent: false);
        var foobar = _source.Add(Song("foobar2000.exe", "Local file"), makeCurrent: false);
        _source.SetCurrent(edge);
        using var followed = new FollowedSessionSource(_source, time: ticking);
        Assert.Same(spotify, followed.CurrentSession); // not foobar2000, though it was seen last

        followed.SetChoice("edge");
        followed.SetChoice(PlayerChoice.Automatic);
        Assert.Same(spotify, followed.CurrentSession);
        Assert.Empty(foobar.Commands);
    }

    // Real GSMTC reads finish later: a browser tab counts once its song is known, and an older read finishing late is dropped.
    [Fact]
    public void ABrowserCountsOnceItsSongArrivesAndALateOldReadIsDropped()
    {
        var spotify = _source.Add(Song("Spotify.exe", "Spotify song", PlaybackStatus.Paused));
        var edge = new FakeMediaSession("MSEdge", _time) { HoldPropertyReads = true };
        edge.SetPlayback(PlaybackStatus.Playing).SetTimeline(10, 200);
        _source.Add(edge, makeCurrent: false);
        using var followed = new FollowedSessionSource(_source, time: _time);
        Assert.Same(spotify, followed.CurrentSession); // Edge's song isn't known yet
        Assert.Equal(1, edge.PendingPropertyReads);

        edge.ReleaseProperties(0, new MediaTrackInfo("A video", "Channel", "", ""));
        Assert.Same(edge, followed.CurrentSession);

        // Two newer songs: the newest read lands first, then the older one (with no artist, so it would not count).
        edge.SetTrack("Second video", "Channel", "");
        edge.SetTrack("Third video", "Channel", "");
        Assert.Equal(2, edge.PendingPropertyReads);
        edge.ReleaseProperties(1, new MediaTrackInfo("Third video", "Channel", "", ""));
        edge.ReleaseProperties(0, new MediaTrackInfo("Second video", "", "", ""));
        Assert.Same(edge, followed.CurrentSession);
    }

    /// <summary>A clock that moves on every read, as the real one does between two reads.</summary>
    private sealed class TickingTime : TimeProvider
    {
        private DateTimeOffset _now = new(2026, 11, 29, 12, 0, 0, TimeSpan.Zero);

        public override DateTimeOffset GetUtcNow() => _now = _now.AddTicks(10);
    }

    [Fact]
    public void DisposingLeavesTheInnerSourceToItsOwner()
    {
        var followed = new FollowedSessionSource(_source, "spotify");
        Assert.True(_source.HasSubscribers);
        followed.Dispose();
        Assert.False(_source.HasSubscribers);
    }
}
