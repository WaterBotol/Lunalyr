using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Motion;
using Lunalyr.Render.Compositions;

namespace Lunalyr.Render.Tests;

/// <summary>
/// Action words fit the time the word has (the Mac's Test Build 177, 735fe85). The first five tests were written from
/// the Mac's handoff notes before its code was pushed (held = 1, quick runs ≤ 1.2 s, caps, bounds, ends at rest); the
/// last five are the Mac's own ActionPaceTests.swift, ported as written. A quickly sung word's action runs at elapsed ×
/// pace against its unchanged duration and hold, so it is over at duration / pace.
/// </summary>
public sealed class ActionPaceTests
{
    private static readonly double[] Holds = [.. Enumerable.Range(0, 61).Select(i => i * 0.05)];

    private static double Cap(WordAction action) => action switch
    {
        WordAction.Shake or WordAction.Pulse or WordAction.Glitch => 1,
        WordAction.Shatter => 1.2,
        WordAction.Flicker => 1.4,
        WordAction.Spin => 1.5,
        _ => 2.2,
    };

    // Ported from ActionPaceTests.swift (the handoff notes' "held = 1")
    [Fact]
    public void AWordHeldLongEnoughKeepsItsPace()
    {
        foreach (var action in WordAccents.AllActions)
            foreach (var hold in new[] { 1.1, 1.2, 1.5, 2.0, 2.5, 4.0 })
                Assert.Equal(1.0, LivelyAction.Pace(action, hold));
    }

    // Ported from ActionPaceTests.swift (the handoff notes' "quick runs <= 1.2 s"), with the notes' examples at a
    // 0.25 s word, which Windows' durations give too.
    [Fact]
    public void AQuickWordsActionIsDoneWithinAboutASecond()
    {
        foreach (var action in WordAccents.AllActions)
            foreach (var hold in new[] { 0.1, 0.2, 0.25, 0.3, 0.4 })
            {
                var end = LivelyAction.Duration(action, hold) / LivelyAction.Pace(action, hold);
                Assert.True(end <= 1.2 + 1e-9, $"{action} at {hold} s ends {end:0.000} s after its onset");
            }
        foreach (var (action, duration, paced) in new[]
                 {
                     (WordAction.Dissolve, 2.3, 1.05), (WordAction.Bleed, 2.4, 1.09), (WordAction.Sink, 2.2, 1.0),
                     (WordAction.Hop, 1.15, 0.75), (WordAction.Spin, 1.75, 1.17), (WordAction.Shatter, 1.35, 1.13),
                     (WordAction.Flicker, 1.5, 1.07),
                 })
        {
            Assert.Equal(duration, LivelyAction.Duration(action, 0.25), 9);
            Assert.Equal(paced, LivelyAction.Duration(action, 0.25) / LivelyAction.Pace(action, 0.25), 2);
        }
    }

    // Ported from ActionPaceTests.swift (the handoff notes' "caps")
    [Fact]
    public void EachActionIsSpedUpNoMoreThanItsCap()
    {
        foreach (var action in WordAccents.AllActions)
            foreach (var hold in Holds)
                Assert.True(LivelyAction.Pace(action, hold) <= Cap(action) + 1e-12, $"{action} at {hold} s");
        // Shake, Heartbeat and Glitch are never sped up.
        foreach (var action in new[] { WordAction.Shake, WordAction.Pulse, WordAction.Glitch })
            Assert.All(Holds, hold => Assert.Equal(1.0, LivelyAction.Pace(action, hold)));
        // At a 0.25 s word the caps are reached.
        Assert.Equal(1.2, LivelyAction.Pace(WordAction.Shatter, 0.25), 12);
        Assert.Equal(1.4, LivelyAction.Pace(WordAction.Flicker, 0.25), 12);
        Assert.Equal(1.5, LivelyAction.Pace(WordAction.Spin, 0.25), 12);
        Assert.Equal(2.2, LivelyAction.Pace(WordAction.Dissolve, 0.25), 12);
        // Below the cap, the action ends at the target, 0.35 + 1.6 × hold (at least 0.7 s): Hop at 0.25 s.
        Assert.Equal(0.75, LivelyAction.Duration(WordAction.Hop, 0.25) / LivelyAction.Pace(WordAction.Hop, 0.25), 12);
    }

    // Ported from ActionPaceTests.swift (the handoff notes' "bounds")
    [Fact]
    public void ThePaceIsAtLeastOneAndBounded()
    {
        double[] odd = [-1, 0, double.NaN, double.PositiveInfinity, double.NegativeInfinity, double.Epsilon, 1e9];
        foreach (var action in WordAccents.AllActions)
            foreach (var hold in Holds.Concat(odd))
            {
                var pace = LivelyAction.Pace(action, hold);
                Assert.True(double.IsFinite(pace) && pace >= 1 && pace <= 2.2, $"{action} at {hold} s: {pace}");
            }
        // The speed-up fades out between 0.6 and 1.1 s: a little at 0.9 s, none from 1.1 s.
        Assert.InRange(LivelyAction.Pace(WordAction.Dissolve, 0.9), 1.0001, 2.2);
    }

    // Ported from ActionPaceTests.swift (the handoff notes' "ends at rest"): through the pose every layout draws, the
    // letters' state and Reduce Motion's cue.
    [Fact]
    public void APacedActionEndsAtRest()
    {
        static double Turn(LivelyPose p)
        {
            var a = p.Turn % 360;
            return a > 180 ? a - 360 : a < -180 ? a + 360 : a;
        }
        foreach (var action in WordAccents.AllActions)
            foreach (var hold in new[] { 0.2, 0.25, 0.4, 0.7 })
            {
                var accent = new RunAccent(null, action);
                var duration = LivelyAction.Duration(action, hold);
                var pace = LivelyAction.Pace(action, hold);
                var end = duration / pace;
                var label = $"{action} hold {hold}";
                // Just before its paced end it has come back to rest.
                var late = LivelyWord.Pose(accent, (duration - 0.002) / pace, hold, LivelyAction.Wild, false);
                Assert.True(Math.Abs(late.Dx) <= 0.01 && Math.Abs(late.Dy) <= 0.01, label);
                Assert.True(Math.Abs(late.Sx - 1) <= 0.01 && Math.Abs(late.Sy - 1) <= 0.01, label);
                Assert.True(Math.Abs(late.Tilt) <= 0.5 && Math.Abs(Turn(late)) <= 1, label);
                // From its paced end on, nothing moves: not the pose, the letters or Reduce Motion's cue.
                foreach (var t in new[] { end + 1e-9, end + 0.01, duration - 0.01 })
                {
                    if (t < end) continue;
                    Assert.True(LivelyWord.Pose(accent, t, hold, LivelyAction.Wild, false).IsIdentity, $"{label} at {t}");
                    Assert.True(LivelyWord.Pose(accent, t, hold, LivelyAction.Wild, true).IsIdentity, $"{label} at {t}, reduced");
                    Assert.Null(LivelyState.For(accent, t, hold, LivelyAction.Wild, false, 40, Vector4.One, 0));
                }
                // The letters run on the action's own time.
                if (LivelyState.For(accent, 0.5 * end, hold, LivelyAction.Wild, false, 40, Vector4.One, 0) is { } state)
                {
                    Assert.Equal(0.5 * duration, state.T, 9);
                    Assert.Equal(duration, state.Duration, 9);
                }
                else Assert.Fail($"{label}: no letters mid-action");
                Assert.Equal(0.5 * duration, LivelyWord.Paced(action, 0.5 * end, hold), 9);
            }
    }

    // ---- The Mac's ActionPaceTests.swift (735fe85), as written there ----

    // Ported from ActionPaceTests.swift: testHeldWordsKeepTheirPace
    [Fact]
    public void HeldWordsKeepTheirPace()
    {
        foreach (var action in WordAccents.AllActions)
            foreach (var hold in new[] { 1.1, 1.2, 1.6, 2.5, 4.0 })
                Assert.Equal(1.0, LivelyAction.Pace(action, hold));
    }

    // Ported from ActionPaceTests.swift: testQuickWordsFitTheirTime
    [Fact]
    public void QuickWordsFitTheirTime()
    {
        foreach (var action in WordAccents.AllActions)
        {
            var pace = LivelyAction.Pace(action, 0.25);
            Assert.True(pace >= 1, $"{action}");
            var run = LivelyAction.Duration(action, 0.25) / pace;
            // At most the longest floor over its cap (Bleed 2.4 s / 2.2).
            Assert.True(run <= 1.2, $"{action} runs {run} s for a 0.25 s word");
        }
        Assert.Equal(2.3 / 2.2, LivelyAction.Duration(WordAction.Dissolve, 0.25) / LivelyAction.Pace(WordAction.Dissolve, 0.25), 1e-9);
        Assert.Equal(0.75, LivelyAction.Duration(WordAction.Hop, 0.25) / LivelyAction.Pace(WordAction.Hop, 0.25), 1e-9);
    }

    // Ported from ActionPaceTests.swift: testRatesThatWouldStrobeAreCapped
    [Fact]
    public void RatesThatWouldStrobeAreCapped()
    {
        Assert.Equal(1.5, LivelyAction.Pace(WordAction.Spin, 0.2), 1e-9);
        Assert.Equal(1.4, LivelyAction.Pace(WordAction.Flicker, 0.2), 1e-9);
        Assert.Equal(1.2, LivelyAction.Pace(WordAction.Shatter, 0.2), 1e-9);
        foreach (var action in new[] { WordAction.Shake, WordAction.Pulse, WordAction.Glitch })
            Assert.Equal(1.0, LivelyAction.Pace(action, 0.2));
    }

    // Ported from ActionPaceTests.swift: testPaceStaysWithinItsCap. Never slower than before and never past its cap, at
    // any hold (Spin's two-turn version, from 0.9 s, may start a touch faster than the one-turn version just below it).
    [Fact]
    public void PaceStaysWithinItsCap()
    {
        var quickest = WordAccents.AllActions.ToDictionary(a => a, a => LivelyAction.Pace(a, 0.2));
        foreach (var action in WordAccents.AllActions)
            for (var step = 0; step <= 120; step++)
            {
                var pace = LivelyAction.Pace(action, step * 0.02);
                Assert.True(pace >= 1, $"{action}");
                Assert.True(pace <= Math.Max(quickest[action], 1.2) + 1e-9, $"{action}");
            }
    }

    // Ported from ActionPaceTests.swift: testSpedUpMotionEndsAtRest. The motion still starts and ends at rest: the clock
    // is only scaled.
    [Fact]
    public void SpedUpMotionEndsAtRest()
    {
        foreach (var action in WordAccents.AllActions.Where(a => a != WordAction.Hide))
        {
            const double hold = 0.25;
            var run = LivelyAction.Duration(action, hold) / LivelyAction.Pace(action, hold);
            var d = LivelyAction.Duration(action, hold);
            var a = LivelyAction.Intensity(1, hold);
            var end = LivelyPose.Make(action, (run - 0.001) * LivelyAction.Pace(action, hold), d, a, hold);
            Assert.True(Math.Abs(end.Dx) <= 0.02, $"{action}");
            Assert.True(Math.Abs(end.Dy) <= 0.02, $"{action}");
        }
    }
}
