using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Motion;
using static Lunalyr.Core.Tests.Compositions.StageLines;

namespace Lunalyr.Core.Tests.Compositions;

/// <summary>
/// Road's geometry and motion (the Mac's RoadLayoutTests, the road layout of 5 Dec 2026), without rendering: the
/// projection words and road share, where a word lands, how the words behind it slide back, the held creep, the crest and
/// the road's travel. Same inputs and values as the Mac.
/// </summary>
public class RoadLayoutTests
{
    /// <summary>The stage on the 14" laptop and on a 16:9 monitor.</summary>
    private static readonly SizeD[] Stages = [ViewportMetrics.For(1728, 1117, 1).Stage, ViewportMetrics.For(2560, 1440, 1).Stage];

    private static (RoadPlan Plan, List<StageRun> Runs) Plan(IReadOnlyList<LyricWord> words)
    {
        var runs = Runs(words);
        return (RoadGeometry.MakePlan(runs, StagePhrases.Analyse(runs)), runs);
    }

    private static RoadPose[] Poses(IReadOnlyList<LyricWord> words, double time, double exitStart = double.PositiveInfinity)
    {
        var (plan, runs) = Plan(words);
        return [.. runs.Select((_, id) => RoadGeometry.Pose(id, plan, runs, time, 1, exitStart))];
    }

    // ---- The projection ----

    // Ported from RoadLayoutTests.swift: testDepthShrinksTowardsTheVanishingPoint
    [Fact]
    public void DepthShrinksTowardsTheVanishingPoint()
    {
        foreach (var stage in Stages)
        {
            var frame = RoadGeometry.Frame.Of(stage);
            var last = RoadGeometry.Point(RoadGeometry.ArrivalSlot, 0, frame);
            Assert.True(last.Y > stage.Height, "A rush starts below the stage");
            for (var step = 1; step <= 40; step++)
            {
                var slot = RoadGeometry.ArrivalSlot + step * 0.2;
                var point = RoadGeometry.Point(slot, 0, frame);
                Assert.True(point.Y < last.Y);
                Assert.True(point.Y > frame.Horizon);
                Assert.True(RoadGeometry.Scale(slot) < RoadGeometry.Scale(slot - 0.2));
                last = point;
            }
            Assert.Equal(frame.Front, RoadGeometry.Point(0, 0, frame).Y, 1e-9);
            Assert.Equal(1, RoadGeometry.Scale(0));
        }
    }

    // Ported from RoadLayoutTests.swift: testVanishingPointIsNearTheMiddleOfTheScreen
    [Fact]
    public void VanishingPointIsNearTheMiddleOfTheScreen()
    {
        foreach (var (width, height) in new[] { (1728.0, 1117.0), (2560.0, 1440.0) })
        {
            var stage = ViewportMetrics.For(width, height, 1).Stage;
            var frame = RoadGeometry.Frame.Of(stage);
            var onScreen = (height - stage.Height) / 2 + frame.Horizon;
            Assert.InRange(onScreen / height, 0.35, 0.45);
            Assert.Equal(stage.Width / 2, frame.Centre);
        }
    }

    // Ported from RoadLayoutTests.swift: testFrontWordFitsAndTheWordsBehindStandClear
    [Fact]
    public void FrontWordFitsAndTheWordsBehindStandClear()
    {
        foreach (var stage in Stages)
        {
            var frame = RoadGeometry.Frame.Of(stage);
            var unit = ViewportMetrics.For(stage.Width / 0.8, stage.Height / 0.72, 1).BaseSize * 0.8;
            // The biggest word, at the size slider's top (1.5).
            var size = RoadGeometry.Size(TorqueRole.Focal, unit * 1.5);
            Assert.True(frame.Front < stage.Height);
            Assert.True(frame.Front - size * 1.25 > frame.Horizon * 0.8, "Room for the front word");
            // Cap height ~0.72 em: each step back's word clears the one in front.
            for (var slot = 0.0; slot <= 4; slot += 1)
            {
                var gap = RoadGeometry.Point(slot, 0, frame).Y - RoadGeometry.Point(slot + 1, 0, frame).Y;
                Assert.True(gap > size * 0.72 * RoadGeometry.Scale(slot + 1) * 0.9, $"Step {slot} at {stage}");
            }
        }
    }

    // Ported from RoadLayoutTests.swift: testDuetLanes
    [Fact]
    public void DuetLanes()
    {
        Assert.Equal(0, RoadGeometry.Lane(null));
        Assert.Equal(0, RoadGeometry.Lane(LyricLinePart.Both));
        Assert.Equal(-1, RoadGeometry.Lane(LyricLinePart.Main));
        Assert.Equal(1, RoadGeometry.Lane(LyricLinePart.Duet));
        Assert.Null(RoadGeometry.DuetTint(LyricLinePart.Main));
        Assert.NotNull(RoadGeometry.DuetTint(LyricLinePart.Duet));
        // A part's words stay on its side, however they vary.
        foreach (var lateral in new[] { -RoadGeometry.LateralMax, 0, RoadGeometry.LateralMax })
        {
            Assert.True(RoadGeometry.Across(-1, lateral) < 0);
            Assert.True(RoadGeometry.Across(1, lateral) > 0);
        }
        var frame = RoadGeometry.Frame.Of(Stages[0]);
        var right = RoadGeometry.Point(0, 0.5, frame);
        var left = RoadGeometry.Point(0, -0.5, frame);
        Assert.Equal(frame.Centre * 2, left.X + right.X, 1e-9);
        // Every place converges on the vanishing point.
        var far = RoadGeometry.Point(4, 0.5, frame);
        Assert.True(far.X - frame.Centre < right.X - frame.Centre);
    }

    // Ported from RoadLayoutTests.swift: testWordsLandAtVariedPlaces
    [Fact]
    public void WordsLandAtVariedPlaces()
    {
        var roles = Enumerable.Repeat(TorqueRole.Content, 40).ToArray();
        var places = RoadGeometry.Lateral(roles, 1234);
        Assert.Equal(places, RoadGeometry.Lateral(roles, 1234));
        Assert.NotEqual(places, RoadGeometry.Lateral(roles, 99));
        Assert.All(places, place => Assert.InRange(Math.Abs(place), RoadGeometry.LateralMin, RoadGeometry.LateralMax));
        var flips = places.Zip(places.Skip(1)).Count(pair => pair.First < 0 != pair.Second < 0);
        Assert.True(flips > 20, "mostly alternating sides");
        Assert.True(flips < 39, "but not a strict zig-zag");
        Assert.True(places.Select(place => Math.Round(Math.Abs(place) * 10, MidpointRounding.AwayFromZero)).Distinct().Count() > 2, "varied reach");
        // Even at the widest reach, the front word stays on the stage.
        foreach (var stage in Stages)
        {
            var frame = RoadGeometry.Frame.Of(stage);
            var across = RoadGeometry.LateralMax;
            var width = RoadGeometry.Widest(across, frame);
            var centre = RoadGeometry.Point(0, across, frame).X;
            Assert.True(centre + width / 2 <= stage.Width + 1e-6);
            Assert.True(width > stage.Width * 0.5);
        }
    }

    // ---- The words' motion ----

    // Ported from RoadLayoutTests.swift: testWordsStepBackAsTheNextLands
    [Fact]
    public void WordsStepBackAsTheNextLands()
    {
        var words = Even("we keep dreaming under neon rain");
        var settled = Poses(words, words[3].Start + 0.55);
        Assert.Equal(0, settled[3].Slot, 1e-6);
        Assert.Equal(1, settled[2].Slot, 1e-6);
        Assert.Equal(3, settled[0].Slot, 1e-6);
        Assert.Equal(0, settled[4].Opacity); // not yet sung
        Assert.True(settled[3].Pool > 0.9, "its light pools at the front");
        Assert.Equal(0, settled[3].Streak, 1e-6); // no streak once landed
        // Mid-rush: below the front line, with its streak, pushing the rest back.
        var rushing = Poses(words, words[4].Start + 0.05);
        Assert.True(rushing[4].Slot < 0);
        Assert.True(rushing[4].Streak > 0.2);
        Assert.True(rushing[3].Slot > 0);
        Assert.True(rushing[3].Slot < 1);
    }

    // Ported from RoadLayoutTests.swift: testNoWordJumpsBetweenFrames
    [Fact]
    public void NoWordJumpsBetweenFrames()
    {
        var words = Mixed;
        double start = words[0].Start - 0.2, end = words[^1].End + 1;
        var last = Poses(words, start);
        for (var frame = 1; frame <= (int)((end - start) * 120); frame++)
        {
            var now = Poses(words, start + frame / 120.0);
            for (var i = 0; i < now.Length; i++)
                if (last[i].Opacity > 0.01 && now[i].Opacity > 0.01)
                    Assert.True(Math.Abs(last[i].Slot - now[i].Slot) < 0.12, $"at {start + frame / 120.0}");
            last = now;
        }
    }

    // Ported from RoadLayoutTests.swift: testOnlyTheLastFewWordsStayInSight
    [Fact]
    public void OnlyTheLastFewWordsStayInSight()
    {
        var words = Even("one two three four five six seven eight nine ten eleven twelve");
        var poses = Poses(words, words[11].Start + 1);
        var visible = poses.Count(pose => pose.Opacity > 0.05);
        Assert.InRange(visible, 4, 6);
        Assert.Equal(0, poses[0].Opacity); // the first word is long gone
    }

    // Ported from RoadLayoutTests.swift: testHeldWordCreepsForwardThenLetsGo
    [Fact]
    public void HeldWordCreepsForwardThenLetsGo()
    {
        var words = Mixed;
        var (plan, _) = Plan(words);
        var held = Array.FindIndex(plan.Held, value => value > 0);
        Assert.True(held >= 0, "the long line has a held word");
        var late = Poses(words, words[held].End - 0.05)[held];
        Assert.True(late.Slot < -RoadGeometry.HeldCreep * 0.8);
        // Once the words after it have landed, it is a whole number of steps back.
        var after = Poses(words, words[^1].End + 1)[held];
        Assert.Equal(words.Count - 1 - held, after.Slot, 1e-5);
    }

    // Ported from RoadLayoutTests.swift: testLineGoesOverTheCrest
    [Fact]
    public void LineGoesOverTheCrest()
    {
        var words = Even("hold me close");
        var exit = words[^1].End + 0.3;
        var before = Poses(words, exit, exit);
        var during = Poses(words, exit + RoadGeometry.CrestTime / 2, exit);
        var gone = Poses(words, exit + RoadGeometry.CrestTime + 0.01, exit);
        Assert.True(during[2].Slot > before[2].Slot);
        Assert.True(during[2].Opacity < before[2].Opacity);
        Assert.All(gone, pose => Assert.True(pose.Opacity < 0.001));
    }

    // Ported from RoadLayoutTests.swift: testNextLinePushesTheLineBackThenItCrests
    [Fact]
    public void NextLinePushesTheLineBackThenItCrests()
    {
        var words = Even("hold me close");
        var (plan, runs) = Plan(words);
        var nextOnset = words[^1].End + 0.4;
        var hand = new StageCarry.Hand(new LyricPhraseRuns.Boundary(words[2].Start, nextOnset), nextOnset - 0.3);
        var handover = StageCarryMotion.RoadHandover(hand);
        Assert.Equal(nextOnset - StageMotion.Lead, handover, 1e-9);
        RoadPose Pose(double time) => RoadGeometry.Pose(2, plan, runs, time, 1, double.PositiveInfinity, handover);
        Assert.Equal(0, Pose(handover).Slot, 1e-6);
        // As the new word lands (its rush is never slower than this), the old one is at least a step back: the two never
        // share the front.
        Assert.True(Pose(handover + RoadGeometry.Rush).Slot > 1);
        Assert.True(Pose(handover + 0.1).Slot > 0.5);
        Assert.Equal(0, Pose(handover + StageCarryMotion.RoadHandoverSpan).Opacity, 1e-9);
        Assert.Equal(handover + StageCarryMotion.RoadHandoverSpan,
                     StageCarryMotion.HeldUntil(new StageCarry(0, 0, null, hand), CompositionKind.Road) ?? 0, 1e-9);
    }

    // Ported from RoadLayoutTests.swift: testLineTimedLineIsLaidAlongTheRoad
    [Fact]
    public void LineTimedLineIsLaidAlongTheRoad()
    {
        var words = new[] { "no", "timing", "on", "this", "line", "yet" }.Select(text => new LyricWord(text, 2, 4)).ToList();
        var (plan, _) = Plan(words);
        Assert.True(plan.LineTimed);
        Assert.Equal(RoadGeometry.VisibleSlots, plan.LineSlots[0], 1e-9);
        Assert.Equal(0, plan.LineSlots[^1]);
        var settled = Poses(words, 3);
        Assert.Equal(0, settled[5].Slot, 1e-6);
        Assert.True(settled[4].Slot > settled[5].Slot);
    }

    // Ported from RoadLayoutTests.swift: testReduceMotionSteps
    [Fact]
    public void ReduceMotionSteps()
    {
        var words = Even("we keep dreaming");
        var (plan, runs) = Plan(words);
        var pose = RoadGeometry.Pose(1, plan, runs, words[2].Start + 0.01, 1, double.PositiveInfinity, arrivedCount: 3);
        Assert.Equal(1, pose.Slot);
        Assert.Equal(0, pose.Streak);
        Assert.Equal(1, pose.Opacity, 1e-9);
    }

    // ---- The road ----

    // Ported from RoadLayoutTests.swift: testTravelIsContinuousAndFollowsTheSong
    [Fact]
    public void TravelIsContinuousAndFollowsTheSong()
    {
        double[] onsets = [1.0, 1.4, 1.8, 4.0];
        double[] crests = [3.9];
        var last = RoadGeometry.Travel(0, 0.5, onsets, crests);
        for (var frame = 1; frame <= 6 * 240; frame++)
        {
            var now = RoadGeometry.Travel(frame / 240.0, 0.5, onsets, crests);
            Assert.True(now > last);
            Assert.True(now - last < 0.05);
            last = now;
        }
        Assert.True(RoadGeometry.Cruise(0.9) > RoadGeometry.Cruise(0.2));
        var plain = RoadGeometry.Travel(6, 0.5, [], []);
        Assert.Equal(onsets.Length * RoadGeometry.WordSurge + RoadGeometry.CrestSurge, last - plain, 1e-6);
        Assert.Equal(0, RoadGeometry.CrestLift(2, crests));
        Assert.True(RoadGeometry.CrestLift(3.9 + RoadGeometry.CrestTime * 0.8, crests) > 0.02);
    }

    // Ported from RoadLayoutTests.swift: testRoadAndWordsShareOneProjection
    [Fact]
    public void RoadAndWordsShareOneProjection()
    {
        foreach (var stage in Stages)
        {
            var frame = RoadGeometry.Frame.Of(stage);
            var road = new RoadProjection(frame, stage.Height * RoadGeometry.Reach);
            foreach (var slot in new[] { 0.0, 1, 2.5, 4 })
            {
                var word = RoadGeometry.Point(slot, 0, frame);
                var dash = road.Point(0, Math.Pow(RoadGeometry.DepthRatio, slot));
                Assert.Equal(word.Y, dash.Y, 1e-6);
                Assert.Equal(word.X, dash.X, 1e-6);
            }
            Assert.Equal(stage.Height * RoadGeometry.Reach, road.Point(0, road.Nearest).Y, 1e-6);
            Assert.Equal(0, road.Light(road.Nearest), 1e-6); // faded out at the screen's foot
            Assert.True(road.Light(road.Farthest) < 0.05, "and into the distance");
            Assert.True(road.Light(1.5) > 0.9);
        }
    }

    // Ported from RoadLayoutTests.swift: testRoadIsAStageLayout
    [Fact]
    public void RoadIsAStageLayout()
    {
        Assert.True(CompositionKind.Road.FillsStage());
        Assert.True(CompositionKind.Road.CarriesStage());
        Assert.Equal("Road", CompositionKind.Road.Title());
        Assert.Equal(WordArrival.Fade, WordArrival.Automatic.Resolved(CompositionKind.Road));
    }

    // Ported from RoadLayoutTests.swift: testStreaksAreSpacedOut
    [Fact]
    public void StreaksAreSpacedOut()
    {
        const double size = 60;
        Span<double> lanes = stackalloc double[4];
        for (double width = 20; width <= 600; width += 7)
        {
            var count = RoadGeometry.StreakLanes(width, size, lanes);
            Assert.InRange(count, 2, 4);
            Assert.Equal(width * 0.1, lanes[0], 0.001);
            Assert.Equal(width * 0.9, lanes[count - 1], 0.001);
            if (count > 2)
                for (var i = 1; i < count; i++)
                    Assert.True(lanes[i] - lanes[i - 1] >= size * RoadGeometry.StreakGap - 0.001, $"gap at {width}");
        }
        // A word three sizes wide: three beams, not six.
        Assert.Equal(3, RoadGeometry.StreakLanes(size * 3, size, lanes));
    }
}
