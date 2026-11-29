using Lunalyr.Core.NowPlaying;
using Lunalyr.Shell.Extras;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests;

/// <summary>
/// Karaoke follows AirPlay (the Mac's SystemNowPlayingTests, TB179): the rule alone, then the swap fed the settings as a
/// store would hand them over, follow-ups applied in order. On Windows the swap needs Receive AirPlay on.
/// </summary>
public sealed class KaraokePlayerSwapTests
{
    /// <summary>A settings store in miniature: each change is seen by the swap, and its follow-up applied and seen in turn.</summary>
    private sealed class Harness
    {
        private readonly KaraokePlayerSwap _swap;

        public Harness(AppSettings initial)
        {
            Settings = initial;
            _swap = new KaraokePlayerSwap(initial);
        }

        public AppSettings Settings { get; private set; }

        public int GuidesShown { get; private set; }

        public void Update(Func<AppSettings, AppSettings> change)
        {
            var next = change(Settings);
            if (next == Settings) return;
            Settings = next;
            var step = _swap.Observe(next);
            if (step.ShowGuide) GuidesShown++;
            if (step.Update is { } follow) Update(follow);
        }
    }

    // Ported from SystemNowPlayingTests.swift: testKaraokeSwitchesToAirPlayAndBack
    [Fact]
    public void TestKaraokeSwitchesToAirPlayAndBack()
    {
        var step = KaraokePlayerSwapRule.Karaoke(true, "appleMusic", null);
        Assert.Equal(PlayerChoice.AirPlay, step.Set);
        Assert.Equal("appleMusic", step.Remember);
        step = KaraokePlayerSwapRule.Karaoke(false, PlayerChoice.AirPlay, "appleMusic");
        Assert.Equal("appleMusic", step.Set);
        Assert.Null(step.Remember);
        // Already AirPlay: nothing to put back.
        step = KaraokePlayerSwapRule.Karaoke(true, PlayerChoice.AirPlay, null);
        Assert.Null(step.Set);
        Assert.Null(step.Remember);
        Assert.Null(KaraokePlayerSwapRule.Karaoke(false, PlayerChoice.AirPlay, null).Set);
        // A player picked by hand while Karaoke is on stays.
        Assert.Null(KaraokePlayerSwapRule.ChoiceChanged("spotify", karaokeOn: true, remembered: "appleMusic"));
        Assert.Null(KaraokePlayerSwapRule.Karaoke(false, "spotify", null).Set);
        Assert.Equal(PlayerChoice.Automatic, KaraokePlayerSwapRule.ChoiceChanged(PlayerChoice.AirPlay, karaokeOn: true, remembered: PlayerChoice.Automatic));
        Assert.Equal(PlayerChoice.Automatic, KaraokePlayerSwapRule.ChoiceChanged("spotify", karaokeOn: false, remembered: PlayerChoice.Automatic));
    }

    // Ported from SystemNowPlayingTests.swift: testTheSwapFollowsTheSwitchesAndShowsTheHowTo (with Receive AirPlay on,
    // which the swap needs on Windows; the guide is counted, not opened).
    [Fact]
    public void TestTheSwapFollowsTheSwitchesAndShowsTheHowTo()
    {
        var h = new Harness(new AppSettings().WithAirPlayReceiver(true));
        Assert.Equal(PlayerChoice.Automatic, h.Settings.Player);

        h.Update(s => s with { Karaoke = true });
        Assert.Equal(PlayerChoice.AirPlay, h.Settings.Player);
        Assert.Equal(PlayerChoice.Automatic, h.Settings.KaraokePlayerBefore);
        Assert.Equal(1, h.GuidesShown); // the how-to shows when Karaoke is turned on
        h.Update(s => s with { Karaoke = false });
        Assert.Equal(PlayerChoice.Automatic, h.Settings.Player);
        Assert.Null(h.Settings.KaraokePlayerBefore);

        h.Update(s => s with { KaraokeGuideHidden = true });
        h.Update(s => s with { Karaoke = true });
        Assert.Equal(1, h.GuidesShown); // Don't show this again
        h.Update(s => s with { Player = "spotify" });
        h.Update(s => s with { Karaoke = false });
        Assert.Equal("spotify", h.Settings.Player); // picked by hand while Karaoke was on

        // Karaoke left on from the last session changes nothing at launch.
        h.Update(s => s with { Karaoke = true });
        h.Update(s => s with { Player = "appleMusic" });
        var relaunched = new Harness(h.Settings);
        Assert.Equal("appleMusic", relaunched.Settings.Player);
        relaunched.Update(s => s with { LyricOffset = 0.5 });
        Assert.Equal("appleMusic", relaunched.Settings.Player);
    }

    // Windows only (decided 29 Nov): with Receive AirPlay off, Karaoke leaves the player alone; the how-to still shows.
    [Fact]
    public void WithTheReceiverOffKaraokeLeavesThePlayerAlone()
    {
        var h = new Harness(new AppSettings { Player = "spotify" });
        Assert.False(KaraokePlayerSwap.Applies(h.Settings));
        h.Update(s => s with { Karaoke = true });
        Assert.Equal("spotify", h.Settings.Player);
        Assert.Null(h.Settings.KaraokePlayerBefore);
        Assert.Equal(1, h.GuidesShown);
        h.Update(s => s with { Karaoke = false });
        Assert.Equal("spotify", h.Settings.Player);

        // Switched on while Karaoke is already on: only Karaoke's own change swaps.
        h.Update(s => s with { Karaoke = true });
        h.Update(s => s.WithAirPlayReceiver(true));
        Assert.Equal("spotify", h.Settings.Player);
        Assert.Null(h.Settings.KaraokePlayerBefore);
    }

    // Windows only: the receiver switched off while Karaoke holds Player at AirPlay puts the player back at once.
    [Fact]
    public void SwitchingTheReceiverOffPutsThePlayerBack()
    {
        var h = new Harness(new AppSettings { Player = "appleMusic" }.WithAirPlayReceiver(true));
        h.Update(s => s with { Karaoke = true });
        Assert.Equal(PlayerChoice.AirPlay, h.Settings.Player);
        h.Update(s => s.WithAirPlayReceiver(false));
        Assert.Equal("appleMusic", h.Settings.Player);
        Assert.Null(h.Settings.KaraokePlayerBefore);
        h.Update(s => s with { Karaoke = false });
        Assert.Equal("appleMusic", h.Settings.Player);

        // A hand-picked player while Karaoke is on isn't replaced when the receiver goes off.
        h.Update(s => s.WithAirPlayReceiver(true));
        h.Update(s => s with { Karaoke = true });
        h.Update(s => s with { Player = "spotify" });
        Assert.Null(h.Settings.KaraokePlayerBefore);
        h.Update(s => s.WithAirPlayReceiver(false));
        Assert.Equal("spotify", h.Settings.Player);
    }

    // Only changes count: a swap's own follow-up keeps what it remembered; other settings changes do nothing.
    [Fact]
    public void OnlyChangesCount()
    {
        var h = new Harness(new AppSettings { Player = "edge" }.WithAirPlayReceiver(true));
        h.Update(s => s with { Karaoke = true });
        Assert.Equal("edge", h.Settings.KaraokePlayerBefore);
        h.Update(s => s with { LyricOffset = 0.3 });
        Assert.Equal(PlayerChoice.AirPlay, h.Settings.Player);
        Assert.Equal("edge", h.Settings.KaraokePlayerBefore);
        Assert.Equal(1, h.GuidesShown);
        h.Update(s => s with { Karaoke = false });
        Assert.Equal("edge", h.Settings.Player);
    }
}
