using Lunalyr.Core.Karaoke.Night;
using Lunalyr.Core.Karaoke.ScoreScreen;
using Lunalyr.Core.Karaoke.Scoring;
using F = Lunalyr.Core.Tests.Karaoke.ScoreScreen.KaraokeScoreFixture;

namespace Lunalyr.Core.Tests.Karaoke.ScoreScreen;

/// <summary>
/// The karaoke score's on-screen pieces: held notes, tonight's ranges and the night stats' maths, the layouts, the motion
/// curves at key times, and when the card and the stats show. All synthetic; nothing is heard.
/// </summary>
public class KaraokeScoreViewTests
{
    private static IReadOnlyList<KaraokeLivePoint> Points(IEnumerable<double?> midis, double start = 0) => F.Points(midis, start);

    private static IEnumerable<double?> Rep(double? midi, int count) => F.Repeat(midi, count);

    // ---- Curves ----

    // Ported from KaraokeScoreViewTests.swift: testEasingCurvesMatchTheAppTokens
    [Fact]
    public void EasingCurvesMatchTheAppTokens()
    {
        Assert.Equal(0, KaraokeEasing.EaseOut(0));
        Assert.Equal(1, KaraokeEasing.EaseOut(1));
        Assert.Equal(0, KaraokeEasing.EaseIn(0));
        Assert.Equal(1, KaraokeEasing.EaseIn(1));
        Assert.Equal(0, KaraokeEasing.EaseOut(-1));
        Assert.Equal(1, KaraokeEasing.EaseOut(2));
        Assert.True(KaraokeEasing.EaseOut(0.5) > 0.9);
        Assert.True(KaraokeEasing.EaseIn(0.5) < 0.4);
        var last = 0.0;
        for (var k = 1; k <= 20; k++)
        {
            var y = KaraokeEasing.EaseOut(k / 20.0);
            Assert.True(y >= last);
            last = y;
        }
    }

    // Ported from KaraokeScoreViewTests.swift: testMotionProgressAndReduceMotion
    [Fact]
    public void MotionProgressAndReduceMotion()
    {
        var motion = new KaraokeMotion(0.5);
        Assert.Equal(0, motion.Progress(0.6, 0.3));
        Assert.Equal(1, new KaraokeMotion(0.9).Progress(0.6, 0.3), 9);
        Assert.Equal(1, new KaraokeMotion(1.05).Progress(0.6, 0.45, settle: true), 9);
        Assert.True(new KaraokeMotion(0.8).Progress(0.6, 0.45, settle: true) < 1);
        Assert.Equal(1, KaraokeMotion.Settled.Progress(5, 1));
        var reduced = new KaraokeMotion(0.09, true);
        Assert.Equal(0.5, reduced.Progress(1.5, 0.3), 9);
        Assert.Equal(1, new KaraokeMotion(0.18, true).Progress(2.15, 0.3));
        Assert.Equal(0, reduced.Rise(0, 24));
        Assert.Equal(18, motion.Rise(0.25, 24));
    }

    // Ported from KaraokeScoreViewTests.swift: testExitCurves
    [Fact]
    public void ExitCurves()
    {
        var start = new KaraokeExit(0);
        Assert.Equal(1, start.Content);
        Assert.Equal(1, start.Scrim);
        Assert.Equal(1, new KaraokeExit(0.1).Scrim);
        Assert.Equal(0, new KaraokeExit(0.25).Content, 9);
        Assert.Equal(12, new KaraokeExit(0.25).Lift, 9);
        Assert.Equal(0, new KaraokeExit(0.45).Scrim, 9);
        Assert.False(new KaraokeExit(0.44).Done);
        Assert.True(new KaraokeExit(0.45).Done);
        Assert.True(new KaraokeExit(0.18, true).Done);
        Assert.Equal(new KaraokeExit(0.09, true).Content, new KaraokeExit(0.09, true).Scrim);
        Assert.Equal(0, new KaraokeExit(0.2, true).Lift);
        Assert.False(new KaraokeExit().Done);
    }

    // Ported from KaraokeScoreViewTests.swift: testCardTimelineAtKeyTimes
    [Fact]
    public void CardTimelineAtKeyTimes()
    {
        var card = F.Card(2);
        static double Scrim(KaraokeEndCard card, KaraokeMotion motion) => new KaraokeScoreFrame(null, new KaraokeCardState(card, motion), null).Scrim;
        Assert.Equal(0, Scrim(card, new KaraokeMotion(0)));
        Assert.Equal(1, Scrim(card, new KaraokeMotion(0.4)), 9);
        var countUp = KaraokeCardTimeline.CountUp;
        var slash = KaraokeCardTimeline.Slash;
        Assert.Equal(0, new KaraokeMotion(0.3).Progress(countUp.Start, countUp.Duration));
        Assert.Equal(1, new KaraokeMotion(1.5).Progress(countUp.Start, countUp.Duration), 9);
        Assert.Equal(0, new KaraokeMotion(1.45).Progress(slash.Start, slash.Duration, settle: true));
        Assert.Equal(1, new KaraokeMotion(1.75).Progress(slash.Start, slash.Duration, settle: true), 9);
        Assert.Equal(KaraokeCardTimeline.Settled, KaraokeCardTimeline.Light.Start + KaraokeCardTimeline.Light.Duration, 9);
        Assert.Equal(0.98, KaraokeCardTimeline.RowsStart + 4 * KaraokeCardTimeline.RowStagger, 9);
        Assert.Null(KaraokeInterlude.Card(-0.1, false));
        Assert.Null(KaraokeInterlude.Card(KaraokeCardTimeline.ExitAt - 0.01, false)!.Value.Exit.Age);
        Assert.Equal(0.1, KaraokeInterlude.Card(KaraokeCardTimeline.ExitAt + 0.1, false)!.Value.Exit.Age ?? 0, 9);
        Assert.Null(KaraokeInterlude.Card(KaraokeCardTimeline.ExitAt + KaraokeExit.Clear, false));
        Assert.Null(KaraokeInterlude.Card(KaraokeCardTimeline.ExitAt + 0.18, true));
        Assert.Equal(1, KaraokeInterlude.CardOpacity(12, 10, true));
    }

    // Ported from KaraokeScoringTests.swift: testViewTiming
    [Fact]
    public void ViewTiming()
    {
        Assert.Equal(0, KaraokeInterlude.CardOpacity(29, 30, true));
        Assert.Equal(1, KaraokeInterlude.CardOpacity(31, 30, true));
        Assert.Equal(0, KaraokeInterlude.CardOpacity(31, 30, false));
        Assert.Equal(0, KaraokeInterlude.CardOpacity(30 + KaraokeCardTimeline.ExitAt + KaraokeExit.Clear, 30, true), 9);
    }

    // Ported from KaraokeScoreViewTests.swift: testStripPresenceAndHeadMotion
    [Fact]
    public void StripPresenceAndHeadMotion()
    {
        Assert.Equal(0, KaraokeStripTimeline.Presence(-1, -20, false).Opacity);
        Assert.Equal(-48, KaraokeStripTimeline.Presence(0, -20, false).X);
        Assert.Equal(1, KaraokeStripTimeline.Presence(0.3, -20, false).Opacity, 9);
        Assert.Equal(0, KaraokeStripTimeline.Presence(0.45, -20, false).X, 9);
        var leaving = KaraokeStripTimeline.Presence(30, 0.25, false);
        Assert.Equal(0, leaving.Opacity, 9);
        Assert.Equal(-32, leaving.X, 9);
        Assert.Equal(0.5, KaraokeStripTimeline.Presence(0.09, -20, true).Opacity, 9);
        Assert.Equal(0, KaraokeStripTimeline.Presence(0.09, -20, true).X);
        Assert.Equal(0, KaraokeStripTimeline.Presence(30, 0.18, true).Opacity);
        Assert.Equal(0.4, KaraokeStripTimeline.PopScale(0, false), 9);
        Assert.Equal(1, KaraokeStripTimeline.PopScale(0.28, false), 9);
        Assert.Equal(1, KaraokeStripTimeline.PopScale(0, true));
        Assert.Equal(1, KaraokeStripTimeline.PopScale(null, false));
        Assert.Equal(0, KaraokeStripTimeline.Chevron(0, null, false));
        Assert.Equal(1, KaraokeStripTimeline.Chevron(0.12, null, false), 9);
        Assert.Equal(1, KaraokeStripTimeline.Chevron(null, 0, false));
        Assert.Equal(0, KaraokeStripTimeline.Chevron(null, 0.16, false), 9);
        Assert.Equal(0, KaraokeStripTimeline.Chevron(null, null, false));
        Assert.Equal(0.5, KaraokeStripTimeline.Chevron(0.09, null, true), 9);
    }

    // Ported from KaraokeScoreViewTests.swift: testVoicesEnteringAndLeavingTheWindow
    [Fact]
    public void VoicesEnteringAndLeavingTheWindow()
    {
        var trail = Points(Rep(null, 200).Concat(Rep(60, 20)));
        Assert.Equal(2.0, KaraokeStripLayout.Entered(trail)!.Value, 9);
        var breath = Points(Rep(60, 50).Concat(Rep(null, 30)).Concat(Rep(62, 10)));
        Assert.Null(KaraokeStripLayout.Entered(breath));
        Assert.Null(KaraokeStripLayout.Entered(Points([null, null])));
        var @out = Points(Rep(60, 10).Concat(Rep(90, 6)));
        var away = KaraokeStripLayout.Outside(@out, 48, 78, 0.15);
        Assert.Equal(0.05, away.Outside!.Value, 9);
        Assert.Null(away.Back);
        var back = Points(Rep(90, 6).Concat(Rep(60, 10)));
        var returned = KaraokeStripLayout.Outside(back, 48, 78, 0.15);
        Assert.Null(returned.Outside);
        Assert.Equal(0.10, returned.Back!.Value, 9);
    }

    // Ported from KaraokeScoreViewTests.swift: testStripLayout
    [Fact]
    public void StripLayout()
    {
        var (x, y, width, height) = KaraokeStripLayout.Rect(1920, 1080);
        Assert.Equal(67.2, x, 6);
        Assert.Equal(633.6, x + width, 6);
        Assert.Equal(54, y, 6);
        Assert.Equal(664.2, y + height, 6);
        Assert.Equal(20.34, height / KaraokeViewFollow.Span, 2);
    }

    // Windows' own, for the Mac's 2388a67 (KaraokeStripDrawing's guidedNow and speed): with the notes ahead known, "now"
    // moves to the middle at the same speed, about two seconds behind and three ahead; without them nothing moves.
    [Fact]
    public void WithTheNotesAheadKnownNowMovesToTheMiddleAtTheSameSpeed()
    {
        var (_, _, width, _) = KaraokeStripLayout.Rect(1920, 1080);
        var gutter = 1080 * KaraokeStripLayout.Gutter;
        // Unguided, as before: the gutter is Seconds behind "now" at Now.
        Assert.Equal(width * KaraokeStripLayout.Now, KaraokeStripLayout.X(10, 10, width, gutter, guided: false), 9);
        Assert.Equal(gutter, KaraokeStripLayout.X(10 - KaraokeStripLayout.Seconds, 10, width, gutter, guided: false), 9);
        // Guided: "now" at GuidedNow, the same speed.
        var now = KaraokeStripLayout.X(10, 10, width, gutter, guided: true);
        Assert.Equal(width * KaraokeStripLayout.GuidedNow, now, 9);
        var speed = KaraokeStripLayout.X(11, 10, width, gutter, guided: true) - now;
        Assert.Equal(KaraokeStripLayout.X(11, 10, width, gutter, guided: false) - KaraokeStripLayout.X(10, 10, width, gutter, guided: false), speed, 9);
        var behind = (now - gutter) / speed;
        var ahead = (width - now) / speed;
        Assert.InRange(behind, 1.5, 2.2);
        Assert.InRange(ahead, 2.8, 3.4);
    }

    // ---- Held notes and ranges ----

    // Ported from KaraokeScoreViewTests.swift: testHeldNotes
    [Fact]
    public void HeldNotes()
    {
        var steady = KaraokeHeldNotes.Bars(Points(Rep(55.1, 30)));
        Assert.Single(steady);
        Assert.Equal(55, steady[0].Lane);
        Assert.Empty(KaraokeHeldNotes.Bars(Points(Rep(55, 9))));
        var vibrato = Enumerable.Range(0, 60).Select(i => (double?)(64 + 0.35 * Math.Sin(2 * Math.PI * 5.6 * i * 0.01)));
        Assert.All(KaraokeHeldNotes.Bars(Points(vibrato)), bar => Assert.True(bar.End - bar.Start < 0.3));
        var leap = KaraokeHeldNotes.Bars(Points(Rep(48, 20).Concat(Rep(60, 20))));
        Assert.Equal([48, 60], leap.Select(b => b.Lane));
        Assert.Equal(2, KaraokeHeldNotes.Bars(Points(Rep(50, 15).Concat([null]).Concat(Rep(50, 15)))).Count);
    }

    // Ported from KaraokeScoreViewTests.swift: testABarKeepsItsLane
    [Fact]
    public void ABarKeepsItsLane()
    {
        // A note held between two semitones keeps its lane as it goes on.
        var drifting = Enumerable.Range(0, 80).Select(i => (double?)(54.46 + 0.1 * Math.Min(1, i / 40.0))).ToList();
        var lanes = Enumerable.Range(20, 61)
            .Select(n => KaraokeHeldNotes.Bars(Points(drifting.Take(n))) is { Count: > 0 } bars ? bars[0].Lane : (int?)null)
            .OfType<int>().ToHashSet();
        Assert.Equal([54], lanes);
    }

    // Ported from KaraokeScoreViewTests.swift: testWhatIsDrawnStaysDrawn
    [Fact]
    public void WhatIsDrawnStaysDrawn()
    {
        // A held note on the strip is drawn the same until it leaves it, even in one long breath that wanders between lanes.
        static int Hundredths(double time) => (int)Math.Round(time * 100, MidpointRounding.AwayFromZero);
        static int? Lane(Dictionary<int, int> lanes, int at) => lanes.TryGetValue(at, out var lane) ? lane : null;
        var scorer = new KaraokeScorer([]);
        var last = new Dictionary<int, int>();
        int changed = 0, bars = 0, wasGrowing = 0;
        for (var k = 0; k < 1000; k++)
        {
            var midi = 56 + 1.4 * Math.Sin(k * 0.013) + 0.5 * Math.Sin(k * 0.031);
            scorer.Add(new KaraokeFrame(k / 100.0, k % 450 < 20 ? null : KaraokePitch.Hz(midi), 0.1));
            if (k <= 100 || k % 3 != 0) continue;
            var trail = scorer.Live.Trail;
            var lanes = new Dictionary<int, int>();
            var found = KaraokeHeldNotes.Bars(trail);
            // The bar still being sung may yet move to the next lane.
            var growing = found.Count > 0 ? Hundredths(found[^1].Last == trail.Count - 1 ? found[^1].Start : trail[^1].Time) : k;
            foreach (var bar in found)
            {
                bars++;
                for (var index = bar.First; index <= bar.Last; index++) lanes[Hundredths(trail[index].Time)] = bar.Lane;
            }
            var oldest = Math.Max(0, k - (int)(KaraokeStripLayout.Seconds * 100) + 1);
            for (var old = oldest; old < Math.Max(oldest, Math.Min(k - 30, Math.Min(growing, wasGrowing))); old++)
                if (last.Count > 0 && Lane(last, old) != Lane(lanes, old)) changed++;
            last = lanes;
            wasGrowing = growing;
        }
        Assert.True(bars > 100, $"{bars}");
        Assert.Equal(0, changed);
    }

    // Ported from KaraokeScoreViewTests.swift: testTheDotRestsWhereTheVoiceWas
    [Fact]
    public void TheDotRestsWhereTheVoiceWas()
    {
        // Through a breath the dot stays by its last note, inside the strip. The strip: y 100 to 300.
        static double Y(double midi) => 200 - (midi - 60) * 10;
        Assert.Equal(200, KaraokeStripLayout.RestingY([], 100, 300, Y));
        Assert.Equal(160, KaraokeStripLayout.RestingY(Points([64, 64, null, null]), 100, 300, Y));
        Assert.Equal(100, KaraokeStripLayout.RestingY(Points([90, null]), 100, 300, Y));
    }

    // Ported from KaraokeScoreViewTests.swift: testTheStripDropsBlipsOnly
    [Fact]
    public void TheStripDropsBlipsOnly()
    {
        // Blips between leaps aren't notes; a note, a glide and a held leap are.
        var held = Rep(55, 20).ToList();
        var blip = Rep(67, 3).ToList();
        var steady = KaraokeSteadyTrail.Steady(Points(held.Concat(blip).Concat(held)));
        // Gone, and the note it cut is whole again.
        Assert.Equal(held.Concat([55, 55, 55]).Concat(held), steady.Select(p => p.Midi));
        // Between two different notes it leaves its gap.
        var apart = Rep(60, 20).ToList();
        Assert.Equal(held.Concat([null, null, null]).Concat(apart), KaraokeSteadyTrail.Steady(Points(held.Concat(blip).Concat(apart))).Select(p => p.Midi));
        var leap = Points(held.Concat(Rep(67, 8)));
        Assert.Equal(leap, KaraokeSteadyTrail.Steady(leap));
        var glide = Points(Enumerable.Range(0, 24).Select(i => (double?)(50 + i * 0.5)));
        Assert.Equal(glide, KaraokeSteadyTrail.Steady(glide));
    }

    // Ported from KaraokeScoreViewTests.swift: testRangesAndTheSharedScale
    [Fact]
    public void RangesAndTheSharedScale()
    {
        var lead = new KaraokeNoteRange(48, 62);
        var alto = new KaraokeNoteRange(60, 74);
        Assert.Equal("C3–D4", lead.Text);
        Assert.Equal("C♯4–F♯4", new KaraokeNoteRange(61, 66).Text);
        Assert.Equal(new KaraokeNoteRange(48, 74), lead.Union(alto));
        Assert.Equal(new KaraokeNoteRange(50, 70), new KaraokeNoteRange(70, 50));
        Assert.Equal(new KaraokeNoteRange(48, 84), KaraokeNoteRange.Scale([lead, alto, new KaraokeNoteRange(52, 65)]));
        Assert.Equal(new KaraokeNoteRange(48, 84), KaraokeNoteRange.Scale([]));
        Assert.Equal(new KaraokeNoteRange(60, 72), KaraokeNoteRange.Scale([new KaraokeNoteRange(60, 60)]));
        Assert.Equal("C4", KaraokeNoteName.Name(60));
        Assert.Equal("G3", KaraokeNoteName.Name(54.6));
    }

    // Ported from KaraokeScoreViewTests.swift: testTonightsRangesComeFromTheMicsThatSang
    [Fact]
    public void TonightsRangesComeFromTheMicsThatSang()
    {
        var ranges = new KaraokeNightRanges();
        var low = new KaraokeLiveState { Trail = Points(Rep(48, 20).Concat(Rep(55, 20))) };
        var high = new KaraokeLiveState { Trail = Points(Rep(67, 30)) };
        var idle = new KaraokeLiveState { Trail = Points(Rep(40, 30)) };
        var board = new KaraokeLiveBoard
        {
            Mics = [new("a", 0, "Lead", low), new("b", 1, "Alto", high), new("c", 2, "Bass", idle)],
        };
        ranges.Observe(board);
        ranges.Observe(board);
        Assert.Equal(new KaraokeNoteRange(48, 55), ranges.Song["a"]);
        var quiet = F.Score(80) with { Details = new KaraokeScoreDetails { VoicedShare = 0.05 } };
        var result = KaraokeSongResult.Of([new("a", 0, "Lead", F.Score(90)), new("b", 1, "Alto", F.Score(92)), new("c", 2, "Bass", quiet)])!;
        ranges.Commit(result);
        ranges.Commit(result);
        Assert.Equal(new KaraokeNoteRange(48, 55), ranges.Tonight["Lead"]);
        Assert.Equal(new KaraokeNoteRange(67, 67), ranges.Tonight["Alto"]);
        Assert.False(ranges.Tonight.ContainsKey("Bass"), "a mic that didn't sing adds nothing");
        Assert.Equal(1, ranges.MicIndex["Alto"]);
        ranges.BeginSong();
        Assert.Empty(ranges.Song);
        board = new KaraokeLiveBoard { Mics = [new("a", 0, "Lead", new KaraokeLiveState { Trail = Points(Rep(45, 20)) })] };
        ranges.Observe(board);
        ranges.Commit(KaraokeSongResult.Of([new("a", 0, "Lead", F.Score(88))])!);
        Assert.Equal(new KaraokeNoteRange(45, 55), ranges.Tonight["Lead"]);
        ranges.StartNight();
        Assert.Equal(new KaraokeNightRanges(), ranges);
    }

    // ---- Night stats ----

    // Ported from KaraokeScoreViewTests.swift: testNightStatsMaths
    [Fact]
    public void NightStatsMaths()
    {
        KaraokeRankingEntry[] entries =
        [
            F.Entry(95, "A", ["Lead"], F.DaysAgo(8)),
            F.Entry(97, "B", ["Lead", "Alto"], F.DaysAgo(8)),
            F.Entry(80, "C", ["Lead"], F.DaysAgo(40)),
            F.Entry(84, "D", ["Lead", "Alto"], F.Now.AddSeconds(-3000)),
            F.Entry(99, "E", ["Alto"], F.Now.AddSeconds(-600)),
            F.Entry(70, "F", ["Bass"], F.Now.AddSeconds(-1200)),
        ];
        var ranges = new KaraokeNightRanges();
        ranges.Commit(KaraokeSongResult.Of([new("b", 1, "Alto", F.Score(99))])!);
        var stats = KaraokeNightStats.Make(entries, F.Now, F.Tonight, ranges, "  Neon Harbour ")!;
        Assert.Equal(3, stats.SongsTonight);
        Assert.Equal("Neon Harbour", stats.UpNext);
        Assert.Equal(["Alto", "Lead", "Bass"], stats.Singers.Select(s => s.Name));
        var lead = stats.Singers.Single(s => s.Name == "Lead");
        Assert.Equal(3, lead.Songs);
        Assert.Equal(1, lead.Tonight);
        Assert.Equal(97, lead.Best);
        Assert.False(lead.BestTonight);
        Assert.Null(lead.UpFrom);
        Assert.Equal(92, lead.Average);
        Assert.Equal(F.DaysAgo(8), lead.BestDate);
        var alto = stats.Singers.Single(s => s.Name == "Alto");
        Assert.Equal(99, alto.Best);
        Assert.True(alto.BestTonight);
        Assert.Equal(97, alto.UpFrom);
        Assert.Equal(93, alto.Average);
        var bass = stats.Singers.Single(s => s.Name == "Bass");
        Assert.True(bass.BestTonight, "a first song is set tonight");
        Assert.Null(bass.UpFrom);
        Assert.Equal(new KaraokeNoteRange(48, 84), stats.Scale);
        Assert.Equal([1, 0, 2], stats.Singers.Select(s => s.ColourIndex));
        var tie = KaraokeNightStats.Singer("Lead", KaraokeRanking.Ranked([F.Entry(90, "A", ["Lead"], F.DaysAgo(2)), F.Entry(90, "B", ["Lead"], F.Now)]),
                                           F.Tonight, null, 0)!;
        Assert.False(tie.BestTonight);
        Assert.Null(tie.UpFrom);
    }

    // Ported from KaraokeScoreViewTests.swift: testWhenTheNightStatsShow
    [Fact]
    public void WhenTheNightStatsShow()
    {
        KaraokeRankingEntry[] one = [F.Entry(90, "A", ["Lead"], F.Now)];
        Assert.Null(KaraokeNightStats.Make(one, F.Now, F.Tonight, new KaraokeNightRanges(), null));
        KaraokeRankingEntry[] older = [.. one, F.Entry(90, "B", ["Lead"], F.DaysAgo(2))];
        Assert.Null(KaraokeNightStats.Make(older, F.Now, F.Tonight, new KaraokeNightRanges(), null));
        Assert.Null(KaraokeNightStats.Make(older, F.Now, null, new KaraokeNightRanges(), null));
        KaraokeRankingEntry[] two = [.. one, F.Entry(85, "C", ["Alto"], F.Now)];
        Assert.NotNull(KaraokeNightStats.Make(two, F.Now, F.Tonight, new KaraokeNightRanges(), null));
        Assert.False(KaraokeInterlude.StatsAllowed(false, 4));
        Assert.False(KaraokeInterlude.StatsAllowed(true, 1));
        Assert.True(KaraokeInterlude.StatsAllowed(true, 2));
        var start = KaraokeInterlude.StatsStart;
        Assert.Equal(KaraokeCardTimeline.ExitAt + KaraokeExit.Clear, start, 9);
        Assert.Null(KaraokeInterlude.StatsAge(start - 0.01, true));
        Assert.Equal(1, KaraokeInterlude.StatsAge(start + 1, true) ?? -1, 9);
        Assert.Null(KaraokeInterlude.StatsAge(start + 1, false));
        Assert.Null(KaraokeInterlude.StatsAge(null, true));
    }

    // Ported from KaraokeScoreViewTests.swift: testNightStatsWords
    [Fact]
    public void NightStatsWords()
    {
        Assert.Equal("Sunday 30 November", KaraokeNightStats.Day(F.Now, F.Culture, F.TimeZone));
        Assert.Equal("Sat 22 Nov", KaraokeNightStats.ShortDay(F.DaysAgo(8), F.Culture, F.TimeZone));
        Assert.Equal("seven songs so far", KaraokeNightStats.SoFar(7));
        Assert.Equal("25 songs so far", KaraokeNightStats.SoFar(25));
        Assert.Equal("1 song tonight", KaraokeNightStats.TonightLine(1));
        Assert.Equal("3 songs tonight", KaraokeNightStats.TonightLine(3));
    }

    // Ported from KaraokeScoreViewTests.swift: testColumnsFitOneToFourSingers
    [Fact]
    public void ColumnsFitOneToFourSingers()
    {
        Assert.Empty(KaraokeNightStatsLayout.Columns(0));
        Assert.Equal([762.0], KaraokeNightStatsLayout.Columns(1).Select(c => c.Width));
        var two = KaraokeNightStatsLayout.Columns(2);
        Assert.Equal([762.0, 762.0], two.Select(c => c.Width));
        Assert.Equal(858, two[1].X);
        Assert.Equal(1620, two[1].X + two[1].Width);
        var three = KaraokeNightStatsLayout.Columns(3);
        Assert.Equal([476.0, 476.0, 476.0], three.Select(c => c.Width));
        Assert.Equal([0.0, 572.0, 1144.0], three.Select(c => c.X));
        Assert.Equal(1, KaraokeNightStatsLayout.TypeScale(476));
        var four = KaraokeNightStatsLayout.Columns(4);
        Assert.Equal(1620, four[3].X + four[3].Width, 6);
        Assert.Equal(333.0 / 476, KaraokeNightStatsLayout.TypeScale(four[0].Width), 6);
        var narrow = KaraokeNightStatsLayout.Columns(3, 1440 - 300);
        Assert.Equal(1140, narrow[^1].X + narrow[^1].Width, 6);
    }

    // ---- The end card ----

    // Ported from KaraokeScoreViewTests.swift: testEndCardData
    [Fact]
    public void EndCardData()
    {
        var duet = F.Card(2);
        Assert.Equal(96, duet.Total);
        Assert.Equal(["Lead", "Alto"], duet.Singers.Select(s => s.Name));
        Assert.Equal([0, 1], duet.Singers.Select(s => s.ColourIndex));
        Assert.Equal("City Lights", duet.Song);
        Assert.Equal(3, duet.Rank);
        Assert.Equal("No. 3 of the last thirty days", duet.PlaceLine);
        Assert.Equal(5, duet.Rows.Count);
        Assert.Equal([98, 97, 96, 94, 91], duet.Rows.Select(r => r.Score));
        Assert.True(duet.Rows[2].IsNew);
        Assert.Equal([false, false, true, true, false], duet.Rows.Select(r => r.Tonight));
        Assert.Equal("Alto · Sat 22 Nov", duet.Rows[0].Detail);
        Assert.Equal("Lead & Alto", duet.Rows[3].Detail);
        Assert.Equal("Performance score · no melody data", duet.Footnote);
        Assert.Equal("Performance score · melody estimated from the song", F.Card(2, melody: true).Footnote);
        Assert.Equal(97, F.Card(1).Total);
        Assert.Equal(3, F.Card(1).Rank);
    }

    // ---- The clock between songs ----

    // Ported from KaraokeScoreViewTests.swift: testInterludeClockCountsOnlyTheStill
    [Fact]
    public void InterludeClockCountsOnlyTheStill()
    {
        var clock = new KaraokeInterludeClock();
        clock.Update("a", true, 100);
        Assert.Equal(0, clock.Held(150));
        clock.Update("a", false, 150);
        Assert.Equal(3, clock.Held(153));
        clock.Update("a", false, 153);
        Assert.Equal(4, clock.Held(154));
        clock.Update("a", true, 155);
        Assert.Equal(5, clock.Held(170));
        Assert.Null(clock.SinceChange(170));
        clock.Update("b", true, 171, 9);
        Assert.Equal(0, clock.Held(180));
        Assert.Equal(0.2, clock.SinceChange(171.2) ?? -1, 9);
        Assert.Equal(9, clock.LastClockAtChange);
    }

    // ---- The stage: card, stats and exits on one clock ----

    // Ported from KaraokeScoreViewTests.swift: testStagePlaysTheCardThenTheStatsWhileTheSongStandsStill
    [Fact]
    public void StagePlaysTheCardThenTheStatsWhileTheSongStandsStill()
    {
        var stage = new KaraokeScoreStage();
        var night = new KaraokeNight();
        var result = KaraokeSongResult.Of([new("0", 0, "Lead", F.Score(90))])!;
        var entry = F.Entry(90, "City Lights", ["Lead"], F.Now);
        KaraokeRankingEntry[] entries = [entry, F.Entry(85, "Paper Moon Radio", ["Alto"], F.Now.AddSeconds(-900))];
        void Feed(string song, double time, bool playing, double wall, bool sung = true) =>
            stage.Feed(new KaraokeScoreStage.Facts
            {
                Song = song, Lines = F.Lines, Time = time, Playing = playing, Wall = wall, CardStart = 30,
                Result = sung ? result : null, Entry = sung ? entry : null, Entries = entries, TonightSince = F.Tonight,
                Now = F.Now, UpNext = "Neon Harbour",
            }, night);
        KaraokeScoreFrame Frame(double wall, double time, bool live = true) =>
            stage.Frame(KaraokeLiveBoard.Empty, time, wall, listening: false, reduced: false, live);

        Feed("a", 29, true, 100, sung: false);
        Assert.Null(Frame(100, 29).Card);
        Feed("a", 31.6, false, 200);
        Assert.Equal(1.6, Frame(200, 31.6).Card!.Motion.Age ?? -1, 9);
        Assert.True(stage.Moves(200.5, false), "the count-up still runs while paused");
        Assert.True(stage.Moves(205, false), "awake through the hold, for the exit");
        Assert.Null(Frame(205, 31.6).Card!.Exit.Age);
        var exiting = Frame(200 + KaraokeCardTimeline.ExitAt - 1.6 + 0.1, 31.6).Card!;
        Assert.Equal(0.1, exiting.Exit.Age ?? -1, 9);
        var statsWall = 200 + KaraokeInterlude.StatsStart - 1.6;
        Assert.Null(Frame(statsWall + 0.2, 31.6).Card);
        Assert.Equal(0.2, Frame(statsWall + 0.2, 31.6).Stats!.Motion.Age ?? -1, 9);
        Assert.Equal("Neon Harbour", Frame(statsWall + 0.2, 31.6).Stats!.Stats.UpNext);
        Assert.True(stage.Moves(statsWall + 1, false));
        Assert.False(stage.Moves(statsWall + 30, false), "settled: no more frames");
        Assert.NotNull(Frame(statsWall + 30, 31.6).Stats);
        Feed("b", 0, true, 300, sung: false);
        Assert.Equal(0.1, Frame(300.1, 0, live: false).Stats!.Exit.Age ?? -1, 9);
        Assert.Null(Frame(300.1, 0).Stats);
        Assert.Null(Frame(300.1, 0).Card);
        Assert.Null(Frame(300 + KaraokeExit.Clear + 0.01, 0, live: false).Stats);
        Assert.True(stage.Moves(300.2, false));
        Feed("b", 10, false, 310, sung: false);
        Assert.Equal(0, stage.Clock.Held(400));
        Feed("c", 40, true, 500);
        Assert.Null(Frame(500, 40).Card);
        Assert.Null(Frame(500, 40).Stats);
        Feed("c", 32, true, 501);
        Assert.NotNull(Frame(501, 32).Card);
    }

    // Ported from KaraokeScoreViewTests.swift: testACardUpAsTheTrackMovesOnStaysWhileTheNextSongIsHeldPaused
    [Fact]
    public void ACardUpAsTheTrackMovesOnStaysWhileTheNextSongIsHeldPaused()
    {
        // The owner, 1 Dec 2026: "sometimes the pause happens on the next song ... does that still show the card". The
        // card, up as the track moves on, stays over the next song while Karaoke holds that one paused.
        var stage = new KaraokeScoreStage();
        var night = new KaraokeNight();
        var result = KaraokeSongResult.Of([new("0", 0, "Lead", F.Score(90))])!;
        var entry = F.Entry(90, "City Lights", ["Lead"], F.Now);
        void Feed(string song, double time, bool playing, double wall, bool sung = true) =>
            stage.Feed(new KaraokeScoreStage.Facts
            {
                Song = song, Lines = F.Lines, Time = time, Playing = playing, Wall = wall, CardStart = sung ? 30 : null,
                Result = sung ? result : null, Entry = sung ? entry : null, Entries = [entry], TonightSince = F.Tonight,
                Now = F.Now, UpNext = null,
            }, night);
        KaraokeCardState? Card(double wall, double time) =>
            stage.Frame(KaraokeLiveBoard.Empty, time, wall, listening: false, reduced: false).Card;

        // The card came in 2 s before the track ended; the track moves on by itself.
        Feed("a", 30, true, 100);
        Feed("a", 32, true, 102);
        Assert.NotNull(Card(102, 32));
        // The next song plays a moment, then Karaoke's pause reaches it.
        Feed("b", 0.1, true, 102.2, sung: false);
        Feed("b", 0.4, false, 102.6, sung: false);
        var held = Card(104, 0.4);
        Assert.NotNull(held); // the last song's card stays over the paused next song
        Assert.Null(held!.Exit.Age);
        Assert.Equal(2 + (104 - 102.2), held.Motion.Age ?? -1, 9); // its clock runs on from where it was
        Assert.True(stage.Moves(104, false));
        // Play goes on: after the grace, it leaves.
        Feed("b", 0.4, true, 106, sung: false);
        Assert.Null(Card(107, 1.4)!.Exit.Age); // within the grace
        var leaving = Card(106 + KaraokeScoreStage.Carried.Grace + 0.1, 2);
        Assert.NotNull(leaving);
        Assert.Equal(0.1, leaving!.Exit.Age ?? -1, 9);
        Feed("b", 3, true, 106 + KaraokeScoreStage.Carried.Grace + KaraokeExit.Clear + 0.2, sung: false);
        Assert.Null(stage.CarriedNow); // gone
    }

    // Ported from KaraokeScoreViewTests.swift: testTheStripShowsOnlyWithScoringAndAMic
    [Fact]
    public void TheStripShowsOnlyWithScoringAndAMic()
    {
        var pick = new KaraokeMicPick("usb");
        Assert.True(KaraokeStripLayout.StripShows(true, [pick]));
        Assert.False(KaraokeStripLayout.StripShows(true, []));
        Assert.False(KaraokeStripLayout.StripShows(false, [pick]));
    }
}
