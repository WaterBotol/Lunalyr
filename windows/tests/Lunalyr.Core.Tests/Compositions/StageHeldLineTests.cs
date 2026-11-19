using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Tests.Compositions;

/// <summary>
/// The stage-filling layouts (Hinge, Portal, Mosaic, Torque, Fable, Broadside) no longer keep a held line on stage under
/// the next one: the Mac's LyricLayer.stageClearance (Test Build 142, fix/mosaic-doubling, confirmed by the owner on
/// 19 Nov 2026). Ported from StageHeldLineTests.swift with its fixtures and numbers, as the Mac session sent them (the
/// Swift file itself is on an unpushed branch).
/// </summary>
public sealed class StageHeldLineTests
{
    /// <summary>Words <paramref name="step"/> apart from <paramref name="start"/>, each sung for 90% of the step; the line ends with its last word.</summary>
    private static LyricLine Line(string[] texts, double start, double step = 0.4, double? lastEnd = null)
    {
        var words = texts.Select((text, i) => new LyricWord(text, start + i * step, start + i * step + 0.9 * step)).ToList();
        if (lastEnd is { } end) words[^1] = words[^1] with { End = end };
        return new LyricLine { Start = start, End = words.Max(w => w.End), Text = string.Join(' ', texts), WordTimed = true, Words = words };
    }

    // A held line: "so far away" from 10, its last word ringing to 13.5; "and now I know" from 11.
    private static readonly LyricLine[] Held = [Line(["so", "far", "away"], 10, lastEnd: 13.5), Line(["and", "now", "I", "know"], 11)];

    private static double HandOver(IReadOnlyList<LyricLine> lines) => LineFlow.HandOver(0, lines, new StageRules(RollsWordTimed: false));

    // Ported from StageHeldLineTests.swift: a held note ringing into the next line clears a quarter second before it.
    [Fact]
    public void AHeldLineClearsTheStageAQuarterSecondBeforeTheNextLine()
    {
        Assert.True(LyricPhraseTiming.IsHeld(0, Held));
        var handOver = HandOver(Held);
        Assert.Equal(10.75, LineFlow.RenderedExitStart(0, Held, handOver, rolls: false, fillsStage: true));
        var leavesBy = LineFlow.StageClearance(0, Held, fillsStage: true, heldUntil: null);
        var pose = new LyricPhraseTiming(Held[0], handOver, 11.5, leavesBy: leavesBy);
        Assert.Equal(10.75, LineFlow.StageExitStart(Held[0], pose));
        Assert.True(pose.Exit > 0.9, $"exit {pose.Exit}");
    }

    // Ported from StageHeldLineTests.swift: other layouts still hold the line.
    [Fact]
    public void OtherLayoutsStillHoldTheLine()
    {
        Assert.Null(LineFlow.StageClearance(0, Held, fillsStage: false, heldUntil: null));
        Assert.True(LineFlow.RenderedExitStart(0, Held, HandOver(Held), rolls: false, fillsStage: false) > 13.5);
    }

    // Ported from StageHeldLineTests.swift: a carrying hand-over keeps its time.
    [Fact]
    public void ACarryingHandOverKeepsItsTime()
    {
        Assert.Null(LineFlow.StageClearance(0, Held, fillsStage: true, heldUntil: 11.4));
        Assert.True(LineFlow.RenderedExitStart(0, Held, HandOver(Held), rolls: false, fillsStage: true, heldUntil: 11.4) > 13.5);
    }

    // Ported from StageHeldLineTests.swift: an ordinary line change is unchanged.
    [Fact]
    public void AnOrdinaryLineChangeIsUnchanged()
    {
        LyricLine[] lines = [Line(["one", "two"], 10), Line(["three"], 12)];
        var expected = Math.Min(LyricPhraseTiming.ExitStartOf(lines[0], 12), LyricPhraseTiming.StageHeldUntil(lines[0]));
        Assert.Equal(expected, LineFlow.RenderedExitStart(0, lines, HandOver(lines), rolls: false, fillsStage: true));
    }

    // Ported from StageHeldLineTests.swift: a line has half a second on stage at least.
    [Fact]
    public void ALineHasHalfASecondOnStageAtLeast()
    {
        LyricLine[] lines = [Line(["oh"], 10), Line(["yeah", "yeah"], 10.1)];
        Assert.Equal(10.5, LineFlow.StageClearance(0, lines, fillsStage: true, heldUntil: null));
    }

    // Windows' own (the Mac is mirroring it): no clearance before an instrumental break or after the last line.
    [Fact]
    public void NoClearanceBeforeAnInstrumentalBreakOrAfterTheLastLine()
    {
        LyricLine[] lines = [Held[0], new() { Start = 11, End = 20, Text = "", IsInstrumental = true }];
        Assert.Null(LineFlow.StageClearance(0, lines, fillsStage: true, heldUntil: null));
        Assert.Null(LineFlow.StageClearance(1, Held, fillsStage: true, heldUntil: null));
    }
}
