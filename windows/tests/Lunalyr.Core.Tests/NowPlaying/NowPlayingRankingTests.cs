using Lunalyr.Core.NowPlaying;

namespace Lunalyr.Core.Tests.NowPlaying;

// Written from the Mac's 29 Nov handoff notes (System Now Playing, Test Build 179: SystemNowPlayingFilter.song and
// NowPlayingMonitor.chooseSource), then checked against the Mac's commit a0868de; its ranking test is
// ASongPlayingAnywhereBeatsAPausedOne.
public sealed class NowPlayingRankingTests
{
    private static readonly DateTimeOffset T0 = new(2026, 11, 29, 12, 0, 0, TimeSpan.Zero);

    private static readonly MediaSourceApp Spotify = MediaSourceApp.FromAppId("Spotify.exe");
    private static readonly MediaSourceApp Music = MediaSourceApp.FromAppId("AppleInc.AppleMusicWin_nzyj5cx40ttqa!App");
    private static readonly MediaSourceApp Edge = MediaSourceApp.FromAppId("MSEdge");
    private static readonly MediaSourceApp Foobar = MediaSourceApp.FromAppId("foobar2000.exe");
    private static readonly MediaSourceApp MediaPlayer = MediaSourceApp.FromAppId("Microsoft.ZuneMusic_8wekyb3d8bbwe!Microsoft.ZuneMusic");
    private static readonly MediaTrackInfo Song = new("Scrawny", "Wallows", "", "");
    private static readonly TimeSpan Length = TimeSpan.FromSeconds(200);

    private static NowPlayingCandidate Candidate(MediaSourceApp app, bool playing, double startedAt, double? activeAt = null,
        bool counts = true, bool current = false) =>
        new(app, counts, new NowPlayingActivity("song", playing, T0.AddSeconds(startedAt), T0.AddSeconds(activeAt ?? startedAt)), current);

    // ---- Which sessions count ----

    [Fact]
    public void LunalyrItselfNeverCountsButItsDemoDoes()
    {
        Assert.True(NowPlayingFilter.IsLunalyr("Lunalyr.exe"));
        Assert.True(NowPlayingFilter.IsLunalyr("lunalyr"));
        Assert.True(NowPlayingFilter.IsLunalyr(@"C:\Users\me\AppData\Local\Lunalyr\app\Lunalyr.exe"));
        Assert.False(NowPlayingFilter.IsLunalyr("Lunalyr.Demo"));
        Assert.False(NowPlayingFilter.IsLunalyr("LunalyrFan.exe"));
        Assert.False(NowPlayingFilter.IsLunalyr(""));
        Assert.False(NowPlayingFilter.Counts(MediaSourceApp.FromAppId("Lunalyr.exe"), Song, Length));
        Assert.True(NowPlayingFilter.Counts(new MediaSourceApp("Lunalyr.Demo", MediaSourceKind.Other, "Lunalyr demo"), Song, Length));
    }

    [Theory]
    [InlineData("Microsoft.ZuneVideo_8wekyb3d8bbwe!Microsoft.ZuneVideo")]
    [InlineData("Microsoft.Windows.Photos_8wekyb3d8bbwe!App")]
    [InlineData("Microsoft.WindowsSoundRecorder_8wekyb3d8bbwe!App")]
    [InlineData("Clipchamp.Clipchamp_yxz26nhyzhsrt!App")]
    public void AppsThatPlayNoMusicNeverCount(string appId) =>
        Assert.False(NowPlayingFilter.Counts(MediaSourceApp.FromAppId(appId), Song, Length));

    [Fact]
    public void ABrowserOrOtherAppNeedsATitleAnArtistAndALength()
    {
        foreach (var app in new[] { Edge, Foobar, MediaSourceApp.Unknown })
        {
            Assert.True(NowPlayingFilter.Counts(app, Song, Length));
            Assert.False(NowPlayingFilter.Counts(app, null, Length));
            Assert.False(NowPlayingFilter.Counts(app, Song with { Title = " " }, Length));
            Assert.False(NowPlayingFilter.Counts(app, Song with { Artist = "" }, Length));
            Assert.False(NowPlayingFilter.Counts(app, Song, null));
            Assert.False(NowPlayingFilter.Counts(app, Song, TimeSpan.Zero));
        }
    }

    [Fact]
    public void TheDedicatedPlayersAreFollowedAsTheyAre()
    {
        // A radio stream (no length) or an untagged file (no artist) in them still shows, with Windows' own status.
        foreach (var app in new[] { Spotify, Music, MediaPlayer })
        {
            Assert.True(NowPlayingFilter.Counts(app, Song, null));
            Assert.True(NowPlayingFilter.Counts(app, Song with { Artist = "" }, null));
            Assert.True(NowPlayingFilter.Counts(app, null, null));
        }

        Assert.True(NowPlayingFilter.IsDedicatedPlayer(Spotify));
        Assert.True(NowPlayingFilter.IsDedicatedPlayer(Music));
        Assert.False(NowPlayingFilter.IsDedicatedPlayer(MediaPlayer));
        Assert.False(NowPlayingFilter.IsDedicatedPlayer(Edge));
    }

    // ---- When a session starts ----

    [Fact]
    public void ASessionStartsWhenItBeginsPlayingOrChangesSong()
    {
        var a = NowPlayingActivity.First("one", false, T0);
        Assert.Equal((T0, T0), (a.StartedAt, a.ActiveAt));

        a = a.Observe("one", false, T0.AddSeconds(10)); // still paused: nothing new
        Assert.Equal((T0, T0), (a.StartedAt, a.ActiveAt));

        a = a.Observe("one", true, T0.AddSeconds(20)); // begins playing
        Assert.Equal(T0.AddSeconds(20), a.StartedAt);

        a = a.Observe("one", true, T0.AddSeconds(30)); // plays on: active, not started
        Assert.Equal((T0.AddSeconds(20), T0.AddSeconds(30)), (a.StartedAt, a.ActiveAt));

        a = a.Observe("two", true, T0.AddSeconds(40)); // next song
        Assert.Equal(T0.AddSeconds(40), a.StartedAt);

        a = a.Observe("two", false, T0.AddSeconds(50)); // pauses: last active now
        Assert.Equal((T0.AddSeconds(40), T0.AddSeconds(50)), (a.StartedAt, a.ActiveAt));

        a = a.Observe("two", false, T0.AddSeconds(90));
        Assert.Equal(T0.AddSeconds(50), a.ActiveAt);

        a = a.Observe("three", false, T0.AddSeconds(95)); // a new song while paused starts it too
        Assert.Equal((T0.AddSeconds(95), T0.AddSeconds(95)), (a.StartedAt, a.ActiveAt));
    }

    [Fact]
    public void AMomentWithoutASongBetweenTracksIsNotAChange()
    {
        var a = NowPlayingActivity.First("one", true, T0);
        a = a.Observe("", true, T0.AddSeconds(5));
        Assert.Equal(("one", T0), (a.TrackKey, a.StartedAt));
        a = a.Observe("one", true, T0.AddSeconds(6));
        Assert.Equal(T0, a.StartedAt);
        Assert.Equal(T0.AddSeconds(6), NowPlayingActivity.First("", true, T0).Observe("one", true, T0.AddSeconds(6)).ActiveAt);
        Assert.Equal(T0, NowPlayingActivity.First("", true, T0).Observe("one", true, T0.AddSeconds(6)).StartedAt); // first song learned
    }

    // ---- The choice ----

    [Fact]
    public void PlayingBeatsPaused()
    {
        var paused = Candidate(Spotify, playing: false, startedAt: 50, current: true);
        var playing = Candidate(Edge, playing: true, startedAt: 0);
        Assert.Equal(1, NowPlayingRanking.Choose([paused, playing]));
    }

    [Fact]
    public void AmongPlayingTheMostRecentlyStartedWins()
    {
        var early = Candidate(Spotify, playing: true, startedAt: 0, activeAt: 100);
        var late = Candidate(Edge, playing: true, startedAt: 30, activeAt: 30);
        Assert.Equal(1, NowPlayingRanking.Choose([early, late]));
        Assert.Equal(0, NowPlayingRanking.Choose([late, early]));
    }

    [Fact]
    public void AmongPausedTheMostRecentlyActiveWins()
    {
        var older = Candidate(Spotify, playing: false, startedAt: 40, activeAt: 50);
        var newer = Candidate(Edge, playing: false, startedAt: 0, activeAt: 80);
        Assert.Equal(1, NowPlayingRanking.Choose([older, newer]));
    }

    [Fact]
    public void OnATieAPlayerLunalyrReadsItselfWinsThenWindowsCurrentThenTheFirst()
    {
        var edge = Candidate(Edge, playing: true, startedAt: 0, current: true);
        var spotify = Candidate(Spotify, playing: true, startedAt: 0);
        Assert.Equal(1, NowPlayingRanking.Choose([edge, spotify]));

        var music = Candidate(Music, playing: true, startedAt: 0, current: true);
        Assert.Equal(2, NowPlayingRanking.Choose([edge, spotify, music]));

        var foobar = Candidate(Foobar, playing: true, startedAt: 0);
        Assert.Equal(0, NowPlayingRanking.Choose([edge, foobar]));
        Assert.Equal(0, NowPlayingRanking.Choose([foobar, Candidate(Edge, playing: true, startedAt: 0)]));
    }

    // Ported from SystemNowPlayingTests.swift: testASongPlayingAnywhereBeatsAPausedOne. Apple Music stands for the Mac's
    // Music (a player Lunalyr reads itself) and an Edge session for its system Now Playing (AirPlay); a missing activity
    // is the earliest time. Not ported: the Mac's stopped system reading (a stopped snapshot carries no song there), which
    // has no counterpart in Windows' ranking.
    [Fact]
    public void ASongPlayingAnywhereBeatsAPausedOne()
    {
        static NowPlayingCandidate At(MediaSourceApp app, bool playing, double? at)
        {
            var time = at is { } seconds ? T0.AddSeconds(seconds) : DateTimeOffset.MinValue;
            return new(app, true, new NowPlayingActivity("song", playing, time, time), false);
        }
        int Choose(bool musicPlaying, double? music, bool? systemPlaying, double? system)
        {
            List<NowPlayingCandidate> list = [At(Music, musicPlaying, music)];
            if (systemPlaying is { } playing) list.Add(At(Edge, playing, system));
            return NowPlayingRanking.Choose(list);
        }
        const int music = 0, system = 1;
        // The owner's case: Music paused, the iPhone AirPlaying.
        Assert.Equal(system, Choose(false, 100, true, 50)); // however recently Music was paused
        Assert.Equal(music, Choose(true, 50, false, 100));
        Assert.Equal(system, Choose(true, 50, true, 100)); // the most recently started
        Assert.Equal(music, Choose(true, 100, true, 50));
        Assert.Equal(music, Choose(false, 100, false, 50)); // both paused: the most recent
        Assert.Equal(music, Choose(false, null, false, null)); // a tie goes to the player
        Assert.Equal(0, NowPlayingRanking.Choose([At(Edge, false, null)]));
        Assert.Equal(music, Choose(false, 100, null, null));
    }

    [Fact]
    public void OnlySessionsThatCountAreChosen()
    {
        var films = Candidate(MediaSourceApp.FromAppId("Microsoft.ZuneVideo_8wekyb3d8bbwe!Microsoft.ZuneVideo"), playing: true, startedAt: 90, counts: false);
        var spotify = Candidate(Spotify, playing: false, startedAt: 0);
        Assert.Equal(1, NowPlayingRanking.Choose([films, spotify]));
        Assert.Equal(-1, NowPlayingRanking.Choose([films]));
        Assert.Equal(-1, NowPlayingRanking.Choose([]));
    }
}
