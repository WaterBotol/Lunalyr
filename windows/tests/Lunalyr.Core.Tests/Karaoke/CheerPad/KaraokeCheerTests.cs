using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.CheerPad;

namespace Lunalyr.Core.Tests.Karaoke.CheerPad;

/// <summary>
/// The Cheer pad: the emoji's motion and lane, the board, the automatic cheer, and the sounds as plain numbers. Nothing
/// here plays: every player is the silent one, and the sounds are only synthesised into buffers.
/// </summary>
public class KaraokeCheerTests
{
    private const double W = 1920, H = 1080;

    private static KaraokeCheerLane Tv(double? lyricTop = null, bool titleTopRight = false, double topInset = 0) =>
        new(W, H, lyricTop, titleTopRight, topInset);

    // ---- Motion ----

    // Ported from KaraokeCheerTests.swift: testTheRiseFollowsTheSpecCurve
    [Fact]
    public void TheRiseFollowsTheSpecCurve()
    {
        Assert.Equal(0, KaraokeCheerMotion.Rise(0), 12);
        Assert.Equal(1, KaraokeCheerMotion.Rise(1), 12);
        Assert.Equal(1 - Math.Pow(0.5, 1.4), KaraokeCheerMotion.Rise(0.5), 12);
        Assert.Equal(0, KaraokeCheerMotion.Rise(-1));
        Assert.Equal(1, KaraokeCheerMotion.Rise(2));
        // Fast first: a third of the life covers more than a third of the path.
        Assert.True(KaraokeCheerMotion.Rise(1.0 / 3) > 0.4);
    }

    // Ported from KaraokeCheerTests.swift: testAFloatPopsInRisesSwaysAndFades
    [Fact]
    public void AFloatPopsInRisesSwaysAndFades()
    {
        var lane = Tv();
        KaraokeCheerPose? Pose(double age) => KaraokeCheerMotion.Pose(age, 0.3, lane, false);
        Assert.Null(Pose(-0.01));
        Assert.Null(Pose(3.0));
        var start = Pose(0)!.Value;
        Assert.Equal(0.55, start.Scale, 9);
        Assert.Equal(0, start.Opacity, 9);
        Assert.Equal(lane.Bottom, start.Y, 9);
        Assert.Equal(0.5, Pose(0.06)!.Value.Opacity, 9);
        Assert.Equal(1, Pose(0.12)!.Value.Opacity, 9);
        Assert.Equal(1, Pose(0.28)!.Value.Scale, 9);
        Assert.Equal(1, Pose(2.4)!.Value.Opacity, 9);
        Assert.Equal(0.5, Pose(2.7)!.Value.Opacity, 9);
        var middle = Pose(1.5)!.Value;
        Assert.Equal(lane.Bottom + (lane.Top - lane.Bottom) * KaraokeCheerMotion.Rise(0.5), middle.Y, 9);
        // Rises all the way, never pausing; the pop never overshoots; sway and tilt stay within ±18 px (at 1080p) and ±8°.
        var lastY = double.PositiveInfinity;
        var lastScale = 0.0;
        var @base = lane.MinX + (lane.MaxX - lane.MinX) * 0.3;
        for (var step = 0; step < 300; step++)
        {
            var p = Pose(step * 0.01)!.Value;
            Assert.True(p.Y < lastY + 1e-9);
            Assert.True(p.Scale >= lastScale - 1e-12);
            Assert.True(p.Scale <= 1);
            Assert.True(Math.Abs(p.X - @base) <= 18 + 1e-9);
            Assert.True(Math.Abs(p.Tilt) <= 8 + 1e-9);
            lastY = p.Y;
            lastScale = p.Scale;
        }
        Assert.Equal(18, lane.Sway, 9);
    }

    // Ported from KaraokeCheerTests.swift: testTheSwayRunsAtAboutHalfAHertz
    [Fact]
    public void TheSwayRunsAtAboutHalfAHertz()
    {
        var lane = Tv();
        double X(double age) => KaraokeCheerMotion.Pose(age, 0.1, lane, false)!.Value.X;
        var period = 1 / KaraokeCheerMotion.SwayHz;
        Assert.Equal(X(0.4), X(0.4 + period), 6);
        Assert.True(Math.Abs(X(0.4) - X(0.4 + period / 2)) > 1);
    }

    // Ported from KaraokeCheerTests.swift: testTheMotionIsAPureFunctionOfTime
    [Fact]
    public void TheMotionIsAPureFunctionOfTime()
    {
        var lane = Tv(700);
        for (var age = 0.0; age < 3.0; age += 0.37)
            Assert.Equal(KaraokeCheerMotion.Pose(age, 0.42, lane, false), KaraokeCheerMotion.Pose(age, 0.42, lane, false));
    }

    // Ported from KaraokeCheerTests.swift: testReduceMotionFadesInPlace
    [Fact]
    public void ReduceMotionFadesInPlace()
    {
        var lane = Tv();
        KaraokeCheerPose? Pose(double age) => KaraokeCheerMotion.Pose(age, 0.6, lane, true);
        var spot = Pose(0.5)!.Value;
        for (var age = 0.0; age < 1.55; age += 0.05)
        {
            var p = Pose(age)!.Value;
            Assert.Equal((spot.X, spot.Y), (p.X, p.Y));
            Assert.Equal(1, p.Scale);
            Assert.Equal(0, p.Tilt);
        }
        Assert.Equal(0.5, Pose(0.09)!.Value.Opacity, 9);
        Assert.Equal(1, Pose(1.0)!.Value.Opacity, 9);
        Assert.Equal(0.5, Pose(1.47)!.Value.Opacity, 9);
        Assert.Null(Pose(1.56));
        Assert.InRange(spot.Y, lane.Top, lane.Bottom);
    }

    // ---- The lane ----

    // Ported from KaraokeCheerTests.swift: testTheLaneAtTheDesignedSize
    [Fact]
    public void TheLaneAtTheDesignedSize()
    {
        var lane = Tv();
        Assert.Equal(1699.2, lane.MinX, 6);
        Assert.Equal(1852.8, lane.MaxX, 6);
        Assert.Equal(631.8, lane.Bottom, 6);
        Assert.Equal(108, lane.Top, 6);
        Assert.Equal(73.44, lane.Size, 6);
        Assert.Equal(172.8, Tv(titleTopRight: true).Top, 6);
        Assert.Equal(132, Tv(topInset: 24).Top, 6);
    }

    // Ported from KaraokeCheerTests.swift: testStageWithReadingsKeepsTheDesignedStart
    [Fact]
    public void StageWithReadingsKeepsTheDesignedStart()
    {
        var top = KaraokeCheerLane.LyricTop(KaraokeLook.Stage, 1080, 1, true)!.Value;
        Assert.InRange(Tv(top).Bottom, 632 - 12, 632 + 12);
    }

    // Ported from KaraokeCheerTests.swift: testTheLaneStaysClearOfTheLyricRows
    [Fact]
    public void TheLaneStaysClearOfTheLyricRows()
    {
        (double W, double H)[] sizes = [(1920, 1080), (1280, 720), (3840, 2160), (1470, 956)];
        foreach (var size in sizes)
            foreach (var look in Enum.GetValues<KaraokeLook>())
                foreach (var scale in (double[])[0.6, 0.8, 1, 1.2, 1.4])
                    foreach (var spaced in (bool[])[false, true])
                    {
                        var lyricTop = KaraokeCheerLane.LyricTop(look, size.H, scale, spaced);
                        if (look is KaraokeLook.Stage or KaraokeLook.Neon)
                        {
                            // At least the top row's capitals and kanji (0.84 em) with their edge.
                            var type = KaraokeCheerLane.TypeSize(look, size.H, scale);
                            var baseline = KaraokeLayout.Baselines(size.H, type, spaced, 0).Top;
                            Assert.True(lyricTop!.Value <= baseline - type * 0.84);
                        }
                        foreach (var titleTopRight in (bool[])[false, true])
                        {
                            var lane = new KaraokeCheerLane(size.W, size.H, lyricTop, titleTopRight);
                            var what = $"{look} {size} scale {scale} spaced {spaced} title {titleTopRight}";
                            Assert.True(lane.Bottom - lane.Top > size.H * 0.2, "room to rise: " + what);
                            AssertClear(lane, size.W, size.H, lyricTop, what);
                        }
                    }
    }

    // Ported from KaraokeCheerTests.swift: testLyricsSetVeryHighLeaveTheEmojiFadingInPlace
    [Fact]
    public void LyricsSetVeryHighLeaveTheEmojiFadingInPlace()
    {
        var lane = Tv(150);
        Assert.Equal(lane.Top, lane.Bottom);
        Assert.Equal(lane.Top, KaraokeCheerMotion.Pose(1, 0.5, lane, false)!.Value.Y);
    }

    /// <summary>Every float, at every moment, keeps its ink above <paramref name="lyricTop"/> (with the gap), inside the layer, and under the lane's head.</summary>
    private static void AssertClear(KaraokeCheerLane lane, double width, double height, double? lyricTop, string what)
    {
        foreach (var seed in (double[])[0, 0.25, 0.5, 0.75, 0.999])
            foreach (var reduceMotion in (bool[])[false, true])
                for (var step = 0; step <= 300; step++)
                {
                    if (KaraokeCheerMotion.Pose(step * 0.01, seed, lane, reduceMotion) is not { } pose) continue;
                    var half = lane.Size * pose.Scale * KaraokeCheerLane.InkHalf;
                    if (lyricTop is { } top && lane.Bottom > lane.Top)
                        Assert.True(pose.Y + half <= top - height * KaraokeCheerLane.GapShare + 1e-6, what);
                    Assert.True(pose.X + half <= width, what);
                    Assert.True(pose.Y - half >= 0, what);
                    Assert.True(pose.Y >= lane.Top - 1e-6, what);
                }
    }

    // Ported from KaraokeCheerTests.swift: testTheLaneKeepsAboveDeepStacksAsTheStageSetsThem
    [Fact]
    public void TheLaneKeepsAboveDeepStacksAsTheStageSetsThem()
    {
        var deep = new KaraokeStack(reading: true, translation: true, backing: true);
        var plan = new KaraokeStackPlan(new Dictionary<int, KaraokeStack> { [0] = deep }, spaced: true);
        var plain = KaraokeCheerLane.LyricTop(KaraokeLook.Stage, 1080, 1, true)!.Value;
        var lifted = KaraokeCheerLane.LyricTop(KaraokeLook.Stage, 1080, 1, true, plan)!.Value;
        Assert.True(lifted < plain, "deep stacks raise the top row, so the lane's foot rises with it");
        Assert.True(Tv(lifted).Bottom < lifted);
    }

    // ---- The board ----

    // Ported from KaraokeCheerTests.swift: testTheBoardKeepsAtMost24AndDropsTheOldest
    [Fact]
    public void TheBoardKeepsAtMost24AndDropsTheOldest()
    {
        var board = new KaraokeCheerBoard();
        for (var n = 0; n < 30; n++) board.Add(n % 2 == 0 ? "👏" : "🔥", 100 + n * 0.01);
        Assert.Equal(KaraokeCheerBoard.Cap, board.Floats.Count);
        Assert.Equal(6, board.Floats[0].Id);
        Assert.Equal(29, board.Floats[^1].Id);
        Assert.Equal(24, board.Alive(100.5, false).Count);
        Assert.Equal(100.29 + 3, board.End(false) ?? 0, 9);
    }

    // Ported from KaraokeCheerTests.swift: testTheBoardForgetsFinishedFloatsAndWaitsForFutureOnes
    [Fact]
    public void TheBoardForgetsFinishedFloatsAndWaitsForFutureOnes()
    {
        var board = new KaraokeCheerBoard();
        board.Add("❤️", 10);
        board.Add("😂", 14);
        Assert.Equal(["😂"], board.Floats.Select(f => f.Emoji));
        board.Add("👏", 14.5);
        Assert.Equal(["😂"], board.Alive(14.2, false).Select(f => f.Emoji));
        Assert.Equal(["👏"], board.Alive(15.6, true).Select(f => f.Emoji));
        Assert.Null(new KaraokeCheerBoard().End(false));
    }

    // Ported from KaraokeCheerTests.swift: testFloatsSentInTurnTakeDifferentPlacesInTheLane
    [Fact]
    public void FloatsSentInTurnTakeDifferentPlacesInTheLane()
    {
        var seeds = Enumerable.Range(0, 8).Select(KaraokeCheerMotion.Seed).ToList();
        for (var i = 0; i < seeds.Count; i++)
        {
            Assert.InRange(seeds[i], 0, 0.999_999_999);
            for (var j = i + 1; j < seeds.Count; j++) Assert.True(Math.Abs(seeds[i] - seeds[j]) > 0.05);
        }
    }

    // ---- The automatic cheer ----

    // Ported from KaraokeCheerTests.swift: testTheGateFiresOncePerSongAtNinetyOrMore
    [Fact]
    public void TheGateFiresOncePerSongAtNinetyOrMore()
    {
        var gate = new KaraokeAutoCheerGate();
        Assert.False(gate.Observe(null, true));
        Assert.True(gate.Observe(96, true), "the card shows 96");
        Assert.False(gate.Observe(96, true), "once per song");
        Assert.False(gate.Observe(97, true));
        Assert.False(gate.Observe(null, true), "the next song starts");
        Assert.False(gate.Observe(89, true), "under 90");
        Assert.False(gate.Observe(95, true), "that song already had its result");
        gate.Observe(null, true);
        Assert.True(gate.Observe(90, true), "90 is enough");
        gate.Observe(null, true);
        Assert.False(gate.Observe(100, false), "switched off");
        Assert.False(gate.Observe(100, true), "switching on after the card doesn't cheer late");
    }

    private sealed class Options
    {
        public double Volume { get; set; }
        public bool Auto { get; set; }
    }

    // Ported from KaraokeCheerTests.swift: testTheAutomaticCheerPlaysApplauseAndFloatsOnce
    // (the Mac follows a publisher of scores; here each score is handed to Scored, as the shell's service does.)
    [Fact]
    public void TheAutomaticCheerPlaysApplauseAndFloatsOnce()
    {
        var options = new Options { Auto = true, Volume = 0.4 };
        var player = new KaraokeCheerSilentPlayer();
        var clock = 500.0;
        var cheer = new KaraokeCheer(() => options.Volume, () => options.Auto, () => clock, () => player);
        cheer.Scored(null);
        cheer.Scored(96);
        Assert.Equal([KaraokeCheerSound.Applause], player.Played.Select(p => p.Sound));
        Assert.Equal(0.4, player.Played[0].Volume, 9);
        Assert.Equal(["👏", "🔥", "👏", "🔥"], cheer.Board.Floats.Select(f => f.Emoji));
        foreach (var (f, born) in cheer.Board.Floats.Zip((double[])[500, 500.35, 500.7, 501.05]))
            Assert.Equal(born, f.Born, 9);
        cheer.Scored(96);
        Assert.Single(player.Played);
        clock = 900;
        cheer.Scored(null);
        cheer.Scored(91);
        Assert.Equal(2, player.Played.Count);
        cheer.Scored(null);
        cheer.Scored(70);
        Assert.Equal(2, player.Played.Count);
    }

    // Ported from KaraokeCheerTests.swift: testTheAutomaticCheerIsOffByDefaultAndSilentAtVolumeOff
    [Fact]
    public void TheAutomaticCheerIsOffByDefaultAndSilentAtVolumeOff()
    {
        var options = new Options();
        var player = new KaraokeCheerSilentPlayer();
        var cheer = new KaraokeCheer(() => options.Volume, () => options.Auto, () => 10, () => player);
        cheer.Scored(null);
        cheer.Scored(99);
        Assert.Empty(player.Played);
        Assert.Empty(cheer.Board.Floats);
        options.Auto = true;
        cheer.Scored(null);
        cheer.Scored(99);
        Assert.Empty(player.Played);
        Assert.Equal(KaraokeCheer.AutoBurst.Count, cheer.Board.Floats.Count);
    }

    // Ported from KaraokeCheerTests.swift: testTilesPlayAtTheVolumeAndEmojiAreSilent
    [Fact]
    public void TilesPlayAtTheVolumeAndEmojiAreSilent()
    {
        var options = new Options();
        var made = 0;
        var player = new KaraokeCheerSilentPlayer();
        var cheer = new KaraokeCheer(() => options.Volume, () => options.Auto, () => 42, () => { made++; return player; });
        cheer.Play(KaraokeCheerSound.Wow);
        Assert.Equal(0, made);
        options.Volume = 0.65;
        foreach (var sound in KaraokeCheerSounds.All) cheer.Play(sound);
        Assert.Equal(1, made);
        Assert.Equal(KaraokeCheerSounds.All, player.Played.Select(p => p.Sound));
        Assert.All(player.Played, p => Assert.True(Math.Abs(p.Volume - 0.65) < 1e-9));
        foreach (var (emoji, _) in KaraokeCheer.Emoji) cheer.Float(emoji);
        Assert.Equal(4, player.Played.Count);
        Assert.Equal(["👏", "🔥", "❤️", "😂"], cheer.Board.Floats.Select(f => f.Emoji));
        Assert.All(cheer.Board.Floats, f => Assert.Equal(42, f.Born));
    }

    // ---- The sounds, as numbers ----

    private static double Rms(ReadOnlySpan<float> samples)
    {
        var sum = 0.0;
        foreach (var s in samples) sum += (double)s * s;
        return Math.Sqrt(sum / samples.Length);
    }

    // Ported from KaraokeCheerTests.swift: testEverySoundIsTheRightLengthLoudButNeverClipping
    [Fact]
    public void EverySoundIsTheRightLengthLoudButNeverClipping()
    {
        foreach (var sound in KaraokeCheerSounds.All)
        {
            var samples = KaraokeCheerSynth.Samples(sound);
            Assert.Equal((int)(KaraokeCheerSynth.Duration(sound) * 44_100), samples.Length);
            Assert.All(samples, s => Assert.True(float.IsFinite(s)));
            var peak = samples.Max(Math.Abs);
            Assert.Equal(KaraokeCheerSynth.Peak, peak, 1e-4f);
            Assert.True(peak < 1, $"{sound} never clips");
            Assert.True(Rms(samples) > 0.04, $"{sound} is not silent");
            // Not one click: the middle second holds sound too.
            var middle = samples.AsSpan(samples.Length / 2 - 11_025, 22_050);
            Assert.True(Rms(middle) > 0.03, $"{sound} sounds through its middle");
            Assert.True(Math.Abs(samples[0]) < 1e-3, $"{sound} fades in from silence");
            Assert.True(Math.Abs(samples[^1]) < 1e-3, $"{sound} fades out to silence");
        }
    }

    // Ported from KaraokeCheerTests.swift: testTheSoundsAreTheSameEveryTimeAndDifferentFromEachOther
    [Fact]
    public void TheSoundsAreTheSameEveryTimeAndDifferentFromEachOther()
    {
        var all = KaraokeCheerSounds.All.Select(KaraokeCheerSynth.Samples).ToList();
        Assert.Equal(all[2], KaraokeCheerSynth.Samples(KaraokeCheerSound.Laugh));
        for (var i = 0; i < all.Count; i++)
            for (var j = i + 1; j < all.Count; j++)
            {
                var n = Math.Min(all[i].Length, all[j].Length);
                var difference = 0.0;
                for (var k = 0; k < n; k++) difference += Math.Abs(all[i][k] - all[j][k]);
                Assert.True(difference / n > 0.01, $"{KaraokeCheerSounds.All[i]} vs {KaraokeCheerSounds.All[j]}");
            }
    }

    // Ported from KaraokeCheerTests.swift: testTheApplauseIsMadeOfClaps
    [Fact]
    public void TheApplauseIsMadeOfClaps()
    {
        // Claps are short bursts: the loudness swings from 10 ms window to window far more than a steady tone's or a hiss's would.
        var samples = KaraokeCheerSynth.Samples(KaraokeCheerSound.Applause);
        const int window = 441;
        var levels = new List<double>();
        for (var start = 0; start < samples.Length - window; start += window) levels.Add(Rms(samples.AsSpan(start, window)));
        var body = levels.GetRange(20, 180);
        var mean = body.Average();
        var spread = Math.Sqrt(body.Sum(l => (l - mean) * (l - mean)) / body.Count);
        Assert.True(spread / mean > 0.15);
    }

    // Ported from KaraokeCheerTests.swift: testTheFiltersAndRandomNumbersBehave
    [Fact]
    public void TheFiltersAndRandomNumbersBehave()
    {
        KaraokeCheerRandom a = new(7), b = new(7);
        for (var i = 0; i < 100; i++)
        {
            var x = a.Unit();
            Assert.Equal(x, b.Unit());
            Assert.InRange(x, 0, 0.999_999_999_999);
        }
        // A band-pass passes its centre at 0 dB and cuts far from it.
        static double Gain(double frequency)
        {
            var filter = new KaraokeCheerFilter();
            filter.BandPass(1000, 2, 44_100);
            var peak = 0.0;
            for (var n = 0; n < 44_100; n++)
            {
                var y = filter.Process(Math.Sin(2 * Math.PI * frequency * n / 44_100));
                if (n > 22_050) peak = Math.Max(peak, Math.Abs(y));
            }
            return peak;
        }
        Assert.Equal(1, Gain(1000), 0.02);
        Assert.True(Gain(100) < 0.1);
        Assert.True(Gain(10_000) < 0.1);
    }
}
