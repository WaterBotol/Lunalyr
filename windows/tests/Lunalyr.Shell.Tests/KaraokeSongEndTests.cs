// Karaoke stops after each song, ported from the Mac's KaraokeSongEndTests.swift (1cd5dc6). No player is ever sent a
// command here: the driver's pause is a counting stand-in (AGENT-RULES: no playback commands in tests).

using Lunalyr.Shell.Extras;

namespace Lunalyr.Shell.Tests;

public sealed class KaraokeSongEndTests
{
    // Windows' own: scoring places the end card by the pause's own lead and length (the Mac reads the rule itself).
    [Fact]
    public void ScoringKnowsThePausesLeadAndShortestSong()
    {
        Assert.Equal(KaraokeSongEndRule.Lead, Lunalyr.Core.Karaoke.Scoring.KaraokeScoringModel.EndPauseLead);
        Assert.Equal(KaraokeSongEndRule.Shortest, Lunalyr.Core.Karaoke.Scoring.KaraokeScoringModel.ShortestSong);
    }

    [Fact]
    public void ItPausesJustBeforeTheEndOnce()
    {
        // Ported from KaraokeSongEndTests.swift: testItPausesJustBeforeTheEndOnce
        const double d = 240;
        Assert.False(KaraokeSongEndRule.PausesNow(200, d, playing: true, isStream: false, stopped: false));
        Assert.False(KaraokeSongEndRule.PausesNow(d - 1, d, playing: true, isStream: false, stopped: false));
        Assert.True(KaraokeSongEndRule.PausesNow(d - 0.7, d, playing: true, isStream: false, stopped: false));
        Assert.True(KaraokeSongEndRule.PausesNow(d + 2, d, playing: true, isStream: false, stopped: false), "a late reading still pauses");
        Assert.False(KaraokeSongEndRule.PausesNow(d - 0.5, d, playing: true, isStream: false, stopped: true), "stopped once: play goes on");
        Assert.False(KaraokeSongEndRule.PausesNow(d - 0.5, d, playing: false, isStream: false, stopped: false));
    }

    [Fact]
    public void StreamsJinglesAndBadLengthsAreLeftAlone()
    {
        // Ported from KaraokeSongEndTests.swift: testStreamsJinglesAndBadLengthsAreLeftAlone
        Assert.False(KaraokeSongEndRule.PausesNow(10, 0, playing: true, isStream: true, stopped: false));
        Assert.False(KaraokeSongEndRule.PausesNow(14.5, 15, playing: true, isStream: false, stopped: false));
        Assert.False(KaraokeSongEndRule.PausesNow(double.NaN, 240, playing: true, isStream: false, stopped: false));
    }

    [Fact]
    public void PlayingItAgainStopsItAgain()
    {
        // Ported from KaraokeSongEndTests.swift: testPlayingItAgainStopsItAgain
        Assert.True(KaraokeSongEndRule.Rearms(12, 240));
        Assert.False(KaraokeSongEndRule.Rearms(237, 240));
    }

    [Fact]
    public void ASongThatSlippedPastTheEndPausesTheNextOne()
    {
        // Ported from KaraokeSongEndTests.swift: testASongThatSlippedPastTheEndPausesTheNextOne
        Assert.True(KaraokeSongEndRule.EndedUnstopped(239.2, 240, stopped: false));
        Assert.False(KaraokeSongEndRule.EndedUnstopped(239.2, 240, stopped: true), "stopped, then played on: the next song plays");
        Assert.False(KaraokeSongEndRule.EndedUnstopped(120, 240, stopped: false), "skipped");
        Assert.False(KaraokeSongEndRule.EndedUnstopped(null, 240, stopped: false));
    }

    // ---- The driver (the Mac's KaraokeSongEnd.tick, with a stand-in for the player) ----

    private sealed class Player
    {
        public KaraokeSongEndTrack? Track;
        public double Time;
        public bool Playing = true;
        public int Pauses;

        public KaraokeSongEnd Driver() => new(() => Track, () => (Time, Playing), () =>
        {
            Pauses++;
            Playing = false;
        });
    }

    [Fact]
    public void TheDriverPausesOnceAtTheEndAndTellsScoring()
    {
        var player = new Player { Track = new KaraokeSongEndTrack("a", 240, false), Time = 10 };
        var driver = player.Driver();
        var ends = 0;
        driver.PausedAtEnd += () => ends++;
        driver.Tick();
        for (player.Time = 200; player.Time < 239.5; player.Time += 0.2) driver.Tick();
        Assert.Equal(1, player.Pauses);
        Assert.Equal(1, ends);
        // Played on from the pause: the song finishes, and the next one plays.
        player.Playing = true;
        player.Time = 239.9;
        driver.Tick();
        player.Track = new KaraokeSongEndTrack("b", 200, false);
        player.Time = 0;
        driver.Tick();
        Assert.Equal(1, player.Pauses);
    }

    [Fact]
    public void TheDriverPausesTheNextSongWhenOneSlippedPast()
    {
        var player = new Player { Track = new KaraokeSongEndTrack("a", 240, false), Time = 238 };
        var driver = player.Driver();
        driver.Tick();
        player.Time = 239.0;
        driver.Tick();
        // The next song started before a reading inside the last 0.75 s.
        player.Track = new KaraokeSongEndTrack("b", 200, false);
        player.Time = 0.1;
        driver.Tick();
        Assert.Equal(1, player.Pauses);
    }

    [Fact]
    public void TheDriverLeavesStreamsAlone()
    {
        var player = new Player { Track = new KaraokeSongEndTrack("radio", 0, true), Time = 5000 };
        var driver = player.Driver();
        driver.Tick();
        driver.Tick();
        Assert.Equal(0, player.Pauses);
    }
}
