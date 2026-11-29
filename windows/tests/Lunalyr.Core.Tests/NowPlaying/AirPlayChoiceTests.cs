using Lunalyr.Core.NowPlaying;

namespace Lunalyr.Core.Tests.NowPlaying;

/// <summary>
/// The AirPlay player choice and the AirPlay session's app (the Mac's SystemNowPlayingTests, Test Build 179). On the
/// Mac the choice follows the system Now Playing; on Windows it follows Lunalyr's own AirPlay receiver.
/// </summary>
public sealed class AirPlayChoiceTests
{
    private static readonly MediaSourceApp AppleMusic = MediaSourceApp.FromAppId("AppleInc.AppleMusicWin_nzyj5cx40ttqa!App");
    private static readonly MediaSourceApp Spotify = MediaSourceApp.FromAppId("Spotify.exe");
    private static readonly MediaSourceApp Edge = MediaSourceApp.FromAppId("MSEdge");

    // Ported from SystemNowPlayingTests.swift: testTheAirPlayChoiceFollowsOnlyTheSystem (the receiver's session stands
    // for the system Now Playing; the Mac's followsSystem(enabled: false) switch has no Windows counterpart: the AirPlay
    // choice follows the receiver whatever else is set).
    [Fact]
    public void TestTheAirPlayChoiceFollowsOnlyTheSystem()
    {
        Assert.Equal("AirPlay", PlayerChoice.Title(PlayerChoice.AirPlay));
        Assert.Equal(PlayerChoice.AirPlay, PlayerChoice.Normalize("airPlay"));
        Assert.False(PlayerChoice.IsAutomatic(PlayerChoice.AirPlay));
        // It follows no player.
        Assert.All(new[] { AppleMusic, Spotify, Edge }, app => Assert.False(PlayerChoice.Follows(PlayerChoice.AirPlay, app)));
        Assert.True(PlayerChoice.Follows(PlayerChoice.AirPlay, MediaSourceApp.AirPlay));
        // Always offered, whatever shares.
        Assert.Contains(PlayerChoice.AirPlay, PlayerChoice.Offered([], PlayerChoice.Automatic));
        Assert.Contains(PlayerChoice.AirPlay, PlayerChoice.Offered([AppleMusic, Edge], "spotify"));
        Assert.Single(PlayerChoice.Offered([MediaSourceApp.AirPlay, AppleMusic], PlayerChoice.AirPlay), c => c == PlayerChoice.AirPlay);
    }

    [Fact]
    public void TheReceiversSessionIsAirPlayAndNotLunalyrItself()
    {
        var app = MediaSourceApp.FromAppId(MediaSourceApp.AirPlayAppId);
        Assert.Equal(MediaSourceKind.AirPlay, app.Kind);
        Assert.Equal("AirPlay", app.DisplayName);
        Assert.True(app.IsAirPlay);
        Assert.Equal(MediaSourceApp.AirPlay, app);
        Assert.Equal(PlayerChoice.AirPlay, PlayerChoice.Only(app));
        // Lunalyr's own session would be left out; its AirPlay receiver's is a source like any player.
        Assert.False(NowPlayingFilter.IsLunalyr(MediaSourceApp.AirPlayAppId));
        Assert.True(NowPlayingFilter.IsLunalyr("Lunalyr.exe"));
        Assert.False(NowPlayingFilter.IsNonMusicApp(app));
        Assert.False(NowPlayingFilter.IsDedicatedPlayer(app));
        // Under Automatic it counts as a song like a browser's: with a title, an artist and a length (the Mac's filter).
        var song = new MediaTrackInfo("Encore", "YOASOBI", "THE BOOK", "YOASOBI");
        Assert.True(NowPlayingFilter.Counts(app, song, TimeSpan.FromSeconds(271.44)));
        Assert.False(NowPlayingFilter.Counts(app, song with { Artist = " " }, TimeSpan.FromSeconds(271.44)));
        Assert.False(NowPlayingFilter.Counts(app, song, TimeSpan.Zero));
        Assert.False(NowPlayingFilter.Counts(app, song, null));
    }

    // Ported from SystemNowPlayingTests.swift: testASongPlayingAnywhereBeatsAPausedOne (the ranking part, with the
    // receiver's session as the system source: playing beats paused, then the most recently started, then on a tie the
    // player).
    [Fact]
    public void TestASongPlayingAnywhereBeatsAPausedOne()
    {
        var music = AppleMusic;
        var airPlay = MediaSourceApp.AirPlay;
        var t = DateTimeOffset.UnixEpoch;
        NowPlayingCandidate Candidate(MediaSourceApp app, bool playing, double? at) =>
            new(app, true, new NowPlayingActivity("k", playing, at is { } s ? t.AddSeconds(s) : DateTimeOffset.MinValue,
                at is { } a ? t.AddSeconds(a) : DateTimeOffset.MinValue), false);
        int Choose(params NowPlayingCandidate[] candidates) => NowPlayingRanking.Choose(candidates);

        // The owner's case: Music paused, the iPhone AirPlaying.
        Assert.Equal(1, Choose(Candidate(music, false, 100), Candidate(airPlay, true, 50)));
        Assert.Equal(0, Choose(Candidate(music, true, 50), Candidate(airPlay, false, 100)));
        Assert.Equal(1, Choose(Candidate(music, true, 50), Candidate(airPlay, true, 100)));
        Assert.Equal(0, Choose(Candidate(music, true, 100), Candidate(airPlay, true, 50)));
        Assert.Equal(0, Choose(Candidate(music, false, 100), Candidate(airPlay, false, 50)));
        Assert.Equal(0, Choose(Candidate(music, false, null), Candidate(airPlay, false, null)));
        Assert.Equal(0, Choose(Candidate(airPlay, false, null)));
        Assert.Equal(0, Choose(Candidate(music, false, 100)));
    }
}
