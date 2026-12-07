using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Tests.Motion;

/// <summary>
/// The typing dots that stand for an instrumental break (InterludeDots): how they hop, gather before the next line,
/// answer the music and take the lyric colours. Ported from the Mac's InterludeDotsTests.swift (d41c2ee); its
/// testASavedBreakStyleIsIgnored is in Lunalyr.Shell.Tests (InterludeDotsSettingsTests).
/// </summary>
public class InterludeDotsTests
{
    private static readonly Vector3[] Album =
        [new(0.12f, 0.55f, 0.85f), new(0.75f, 0.25f, 0.6f), new(0.95f, 0.6f, 0.2f), new(0.1f, 0.1f, 0.2f), new(0.3f, 0.75f, 0.55f)];

    private static InstrumentalCue Cue(VocalGap gap, double time, double lead = 1, InterludeDotsAudio? audio = null) =>
        Assert.NotNull(gap.InterludeCue(time, lead, audio));

    private static InterludeDotsPose Pose(InstrumentalCue cue, bool reduceMotion = false) => InterludeDots.Pose(cue, reduceMotion);

    private static double Focus(InstrumentalCue cue) => InterludeDots.Focus(cue.Elapsed, cue.Span);

    // ---- Hops ----

    // Ported from InterludeDotsTests.swift: testTheTypingDotsHopInTurn
    [Fact]
    public void TheTypingDotsHopInTurn()
    {
        var peaks = Enumerable.Range(0, 3).Select(index =>
        {
            double best = 0, at = 0;
            for (var step = 0; step <= 120; step++)
            {
                var elapsed = step / 100.0;
                var wave = InterludeDots.Wave(index, elapsed);
                if (wave > best) (best, at) = (wave, elapsed);
            }
            return at;
        }).ToArray();
        Assert.Equal(peaks.Order(), peaks);
        Assert.Equal(InterludeDots.Stagger, peaks[1] - peaks[0], 0.011);
        Assert.Equal(0, InterludeDots.Wave(2, 0));
        // Over three times the dots in Text messages' typing bubble at the same size of type.
        foreach (var size in new[] { 40.0, 90, 150 })
            Assert.True(InterludeDots.Dot(size) > Math.Min(InterludeDots.MaxDot - 1, size * 0.5));
        Assert.Equal(InterludeDots.MaxDot, InterludeDots.Dot(1000));
    }

    // ---- Focus ----

    // Ported from InterludeDotsTests.swift: testOpenBreakNeitherFocusesNorEnds
    [Fact]
    public void OpenBreakNeitherFocusesNorEnds()
    {
        Assert.Equal(0, InterludeDots.Focus(100, null));
        var open = Cue(new VocalGap(10, -1, -1), 40);
        Assert.Equal(0, Focus(open));
        Assert.Equal(1, Pose(open).Scale);
    }

    // Ported from InterludeDotsTests.swift: testTheDotsGatherInTheLastTwoSeconds
    [Fact]
    public void TheDotsGatherInTheLastTwoSeconds()
    {
        Assert.Equal(2, InterludeDots.FocusWindow);
        Assert.Equal(0.86, InterludeDots.FocusScale);
        double span = 20.0, end = span - WallpaperMotion.InterludeOut;
        Assert.Equal(0, InterludeDots.Focus(end - 2.01, span));
        Assert.Equal(0.5, InterludeDots.Focus(end - 1, span), 9);
        Assert.Equal(1, InterludeDots.Focus(end, span));
        Assert.Equal(1, InterludeDots.Focus(span, span));
        // A 3 s break focuses over its last 1.5 s.
        Assert.Equal(0, InterludeDots.Focus(3 - 0.4 - 1.5 - 0.01, 3));
        Assert.True(InterludeDots.Focus(3 - 0.4 - 1.4, 3) > 0);

        var gap = new VocalGap(10, 30, 1); // up until 29
        Assert.Equal(1, Pose(Cue(gap, 18)).Scale);
        var crossing = Pose(Cue(gap, 27.6)).Scale;
        Assert.True(crossing < 1);
        Assert.True(crossing > InterludeDots.FocusScale);
        Assert.Equal(InterludeDots.FocusScale, Pose(Cue(gap, 28.6)).Scale, 9);
    }

    // ---- Motion ----

    // Ported from InterludeDotsTests.swift: testReduceMotionKeepsTheDotsTheirSize
    [Fact]
    public void ReduceMotionKeepsTheDotsTheirSize()
    {
        var gap = new VocalGap(10, 30, 1);
        var loud = new InterludeDotsAudio(1, 1);
        var poses = new[] { 10.6, 11.0, 14.0, 17.3, 22.9 }.Select(t => Pose(Cue(gap, t, audio: loud), reduceMotion: true)).ToArray();
        foreach (var pose in poses)
        {
            Assert.Equal(1, pose.Scale); // no growing in, gathering or shrinking away
            Assert.Equal(1, pose.DotScale); // the music does not swell them
        }
        // Arrival and leaving are opacity alone.
        Assert.True(poses[0].Opacity < 1);
        Assert.Equal(1, poses[2].Opacity);
        Assert.True(Pose(Cue(gap, 28.85), reduceMotion: true).Opacity < 1);
        Assert.Equal(1, Pose(Cue(gap, 28.85), reduceMotion: true).Scale);
    }

    // Ported from InterludeDotsTests.swift: testEaseInAndShrinkAwayTiming
    [Fact]
    public void EaseInAndShrinkAwayTiming()
    {
        var gap = new VocalGap(10, 30, 1);
        double lead = 1.0, cueEnd = 30 - lead;
        double delay = WallpaperMotion.InterludeInDelay, ease = WallpaperMotion.InterludeIn;
        Assert.Equal(0.5, ease);
        Assert.Equal(0.4, WallpaperMotion.InterludeOut);
        Assert.Null(gap.InterludeCue(10 + delay, lead)); // nothing before the delay
        Assert.Equal(0.5, Cue(gap, 10 + delay + ease / 2).Entering, 9);
        Assert.Equal(1, Cue(gap, 10 + delay + ease).Entering, 9);
        Assert.Equal(0, Cue(gap, 10 + delay + ease).Leaving);
        Assert.Equal(19, Cue(gap, 12).Span);
        Assert.Equal(17, Assert.NotNull(Cue(gap, 12).Remaining), 9);
        Assert.Equal(0.55, InterludeDots.EnterScale);
        Assert.Equal(0.30, InterludeDots.ExitScale);
        // Grows from 55% as it fades in.
        var start = Pose(Cue(gap, 10 + delay + 0.001));
        Assert.Equal(InterludeDots.EnterScale, start.Scale, 0.03);
        // Shrinks to 30% (of its focused size) and fades over the 0.4 s before the next line's preview.
        var half = Cue(gap, cueEnd - WallpaperMotion.InterludeOut / 2);
        Assert.Equal(0.5, half.Leaving, 9);
        Assert.Equal(0.5, half.Opacity, 9);
        var leaving = Pose(Cue(gap, cueEnd - 0.01));
        Assert.Equal(InterludeDots.ExitScale * InterludeDots.FocusScale, leaving.Scale, 0.03);
        Assert.True(leaving.Opacity < 0.01);
        Assert.Null(gap.InterludeCue(cueEnd, lead));
        var open = Cue(new VocalGap(10, -1, -1), 40);
        Assert.Equal(0, open.Leaving);
        Assert.Null(open.Remaining);
    }

    // ---- Audio ----

    // Ported from InterludeDotsTests.swift: testAudioSmoothingAttacksIn60msAndReleasesIn250ms
    [Fact]
    public void AudioSmoothingAttacksIn60msAndReleasesIn250ms()
    {
        Assert.Equal(0.06, InterludeDots.Attack);
        Assert.Equal(0.25, InterludeDots.Release);
        var follower = new InterludeDotsAudioFollower();
        follower.Step(0, 0, 100);
        var audio = new InterludeDotsAudio(0, 0);
        for (var frame = 1; frame <= 6; frame++) audio = follower.Step(1, 1, 100 + frame / 100.0);
        Assert.Equal(1 - Math.Exp(-1), audio.Level, 0.01); // 63% of a step in one attack time
        Assert.Equal(1 - Math.Exp(-1), audio.Onset, 0.01);
        for (var frame = 7; frame <= 200; frame++) audio = follower.Step(1, 1, 100 + frame / 100.0);
        Assert.Equal(1, audio.Level, 1e-6);
        const double top = 102.0;
        for (var frame = 1; frame <= 25; frame++) audio = follower.Step(0, 0, top + frame / 100.0);
        Assert.Equal(Math.Exp(-1), audio.Level, 0.01); // falls to 37% in one release time
        // The same frame twice changes nothing.
        var again = follower.Step(1, 1, top + 0.25);
        Assert.Equal(audio, again);
        // A stall is one short step, not a jump.
        var stalled = follower.Step(1, 1, top + 5);
        Assert.True(stalled.Level < 1);
        // At 24 fps (a break's frame rate) it lands in the same place.
        InterludeDotsAudioFollower slow = new(), fast = new();
        slow.Step(0, 0, 0);
        fast.Step(0, 0, 0);
        InterludeDotsAudio a = slow.Audio, b = fast.Audio;
        for (var frame = 1; frame <= 24; frame++) a = slow.Step(0.8, 0, frame / 24.0);
        for (var frame = 1; frame <= 120; frame++) b = fast.Step(0.8, 0, frame / 120.0);
        Assert.Equal(a.Level, b.Level, 1e-6);
    }

    // Ported from InterludeDotsTests.swift: testTheMusicSwellsTheDots
    [Fact]
    public void TheMusicSwellsTheDots()
    {
        Assert.Equal(0.42, InterludeDots.Targets(0.1, 0.2, 0.5).Level, 9);
        Assert.Equal(1, InterludeDots.Targets(1, 1, 3).Level);
        Assert.Equal(1, InterludeDots.Targets(1, 1, 3).Onset);

        var gap = new VocalGap(10, 30, 1);
        var quiet = Pose(Cue(gap, 16));
        var loud = Pose(Cue(gap, 16, audio: new InterludeDotsAudio(1, 1)));
        Assert.Equal(1, quiet.DotScale);
        Assert.Equal(1 + 0.12 + 0.25, loud.DotScale, 9);
        Assert.Equal(quiet.Scale, loud.Scale); // the dots swell where they are
    }

    // ---- Colour ----

    private static readonly OkLab Orange = Perceptual.ToOkLab(new Double3(0.95, 0.6, 0.2));

    private static LyricInk Ink(double backdrop, LyricColourMode mode = LyricColourMode.AlbumDrift, bool increaseContrast = false)
    {
        var director = new LyricInkDirector();
        var ink = LyricInk.White;
        for (var frame = 0; frame < 300; frame++)
            ink = director.Ink(new LyricInkInputs(mode) { Album = Album, Backdrop = backdrop, IncreaseContrast = increaseContrast, Accent = Orange },
                               frame / 60.0);
        return ink;
    }

    private static OkLab[] Dots(LyricInk ink)
    {
        var stops = Assert.NotNull(InterludeDots.Stops(ink, Orange));
        return [stops.Primary, stops.Neighbour1, stops.Neighbour2];
    }

    // Ported from InterludeDotsTests.swift: testDarkLyricsGiveDeepDots (the light half: Windows' lyrics are always light,
    // so the deep dots on the user's own dark colours and the light shade under them are not ported)
    [Fact]
    public void DarkLyricsGiveDeepDots()
    {
        // Automatic colours stay light on a light wallpaper, dots included.
        Assert.Equal(0, Ink(0.85).Dark);

        var bright = Ink(0.05);
        Assert.Equal(0, bright.Dark);
        foreach (var dot in Dots(bright))
            Assert.True(Perceptual.Contrast(Perceptual.Luminance(dot), 0.05) >= 2.95);
        // The highlight in the middle, its neighbours either side.
        var stops = Assert.NotNull(InterludeDots.Stops(bright, Orange));
        var shown = InterludeDots.Colours(bright, Orange, OkLab.White);
        Assert.Equal([stops.Neighbour1, stops.Primary, stops.Neighbour2], new[] { shown.Left, shown.Middle, shown.Right });
        Assert.Equal((0.0, 0.25), (shown.Shade.L, shown.ShadeOpacity));
        // Their colours are the palette's, not one hue three times.
        Assert.NotEqual(stops.Neighbour1, stops.Neighbour2);
        // Ink no director made: the album accent (here, the fallback the layer passes).
        var red = Perceptual.ToOkLab(new Double3(1, 0, 0));
        var bare = InterludeDots.Colours(LyricInk.White, null, red);
        Assert.Equal([red, red, red], new[] { bare.Left, bare.Middle, bare.Right });
        // Every colour mode gives them colours, Static white included.
        foreach (var mode in Enum.GetValues<LyricColourMode>())
        {
            Assert.Equal(3, Dots(Ink(0.05, mode)).Length);
            Assert.Equal(3, Dots(Ink(0.85, mode)).Length);
        }
    }

    // Ported from InterludeDotsTests.swift: testIncreaseContrastHoldsTheDotColoursToFourAndAHalf
    [Fact]
    public void IncreaseContrastHoldsTheDotColoursToFourAndAHalf()
    {
        var ink = Ink(0.05, increaseContrast: true);
        var dots = Dots(ink);
        Assert.Equal(3, dots.Length);
        foreach (var dot in dots)
            Assert.True(Perceptual.Contrast(Perceptual.Luminance(dot), ink.Backdrop) >= 4.45);
        // And the dots at rest are lit further (the Mac's 0.7 with Increase Contrast).
        Assert.Equal(InterludeDots.DimmestIncreasedContrast, InterludeDots.DimmestFor(ink));
        Assert.Equal(InterludeDots.Dimmest, InterludeDots.DimmestFor(Ink(0.05)));
    }

    // Ported from OrganicMotionTests.swift: testInterludeDotsMoveSmoothlyAndKeepMoving
    [Fact]
    public void InterludeDotsMoveSmoothlyAndKeepMoving()
    {
        var gap = new VocalGap(30, 46, 4);
        InterludeDotsPose PoseAt(double time) => Pose(Assert.NotNull(gap.InterludeCue(time, 0.5)));
        double[] Waves(double time) => [.. Enumerable.Range(0, 3).Select(i => InterludeDots.Wave(i, time - gap.Start))];
        var previous = (Pose: PoseAt(32), Waves: Waves(32));
        for (var step = 1; step <= 13_000; step++)
        {
            var time = 32 + step / 1000.0;
            var current = (Pose: PoseAt(time), Waves: Waves(time));
            // Neither the hops nor the scale ever jump.
            for (var i = 0; i < 3; i++) Assert.True(Math.Abs(current.Waves[i] - previous.Waves[i]) < 0.01);
            Assert.True(Math.Abs(current.Pose.Scale - previous.Pose.Scale) < 0.01);
            previous = current;
        }
        // All through the break, every dot goes right up and right down.
        for (var start = 32.0; start < 44; start += InterludeDots.Turn)
        {
            var turn = new List<double[]>();
            for (var t = start; t <= start + InterludeDots.Turn + 1e-9; t += 0.01) turn.Add(Waves(t));
            for (var index = 0; index < 3; index++)
            {
                Assert.True(turn.Max(w => w[index]) > 0.99);
                Assert.Equal(0, turn.Min(w => w[index]));
            }
        }
    }

    // Ported from RenderingPerformanceTests.swift: testInterludeDotsGatherTowardTheEndAndLeavesRoomForTheNextWordPreview
    // (the cue's half; the picture is in the render tests)
    [Fact]
    public void InterludeDotsGatherTowardTheEndAndLeavesRoomForTheNextWordPreview()
    {
        var gap = new VocalGap(10, 26, 3);
        Assert.Null(gap.InterludeCue(10, 0.5));
        var cue = Assert.NotNull(gap.InterludeCue(16, 0.5));
        Assert.Equal(1, cue.Opacity);
        // The time-remaining cue: the dots gather in their last two seconds.
        double FocusAt(double time) => Focus(Assert.NotNull(gap.InterludeCue(time, 0.5)));
        InterludeDotsPose PoseAt(double time) => Pose(Assert.NotNull(gap.InterludeCue(time, 0.5)));
        Assert.Equal(0, FocusAt(20));
        Assert.True(FocusAt(24.5) > 0.5);
        Assert.True(PoseAt(24.5).Scale < PoseAt(20).Scale);
        var unknown = new VocalGap(10, -1, -1).InterludeCue(17, 0.5);
        Assert.Null(unknown?.Progress);
    }

    [Fact]
    public void OneColourTakesItsHueAStepUpThenAStepDown()
    {
        // The Mac's neighbours: +0.4 rad first, then −0.4, at chroma at least 0.06; a neutral takes the tint and the
        // tint a step round.
        var red = OkLab.FromLch(0.7, 0.15, 0.5);
        var (up, down) = InterludeDots.Neighbours(red, null);
        Assert.Equal(0.9, up.Hue, 6);
        Assert.Equal(0.1, down.Hue, 6);
        var grey = OkLab.FromLch(0.7, 0.01, 1.0);
        var (first, second) = InterludeDots.Neighbours(grey, Orange);
        Assert.Equal(Orange.Hue, first.Hue, 6);
        Assert.Equal(Orange.Hue + 0.4, second.Hue, 6);
        Assert.True(first.Chroma >= 0.06 - 1e-9);
    }
}
