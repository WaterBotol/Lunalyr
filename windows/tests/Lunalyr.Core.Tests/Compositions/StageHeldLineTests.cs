using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Tests.Compositions;

/// <summary>
/// The stage-filling layouts (Hinge, Portal, Mosaic, Torque, Fable, Broadside) no longer keep a held line on stage under
/// the next one: the Mac's LyricLayer.stageClearance (Test Build 142, fix/mosaic-doubling, confirmed by the owner on
/// 19 Nov 2026). The Mac's StageHeldLineTests.swift was not available here: these cover the cases the Mac session
/// described for it, with the same rule.
/// </summary>
public sealed class StageHeldLineTests
{
    private static LyricLine Line(double start, double end, params LyricWord[] words) =>
        new() { Start = start, End = end, Text = string.Join(' ', words.Select(w => w.Text)), WordTimed = true, Words = words };

    // "hold on", its last note ringing 2.5 s into the next line; then "tonight".
    private static readonly LyricLine[] Held =
    [
        Line(10, 15.5, new LyricWord("hold", 10, 10.5), new LyricWord("on", 10.6, 15.5)),
        Line(13, 14, new LyricWord("tonight", 13, 13.9)),
    ];

    [Fact]
    public void AHeldNoteRingingIntoTheNextLineClearsAQuarterSecondBeforeIt()
    {
        Assert.True(LyricPhraseTiming.IsHeld(0, Held)); // it was held, up to 4 s
        var handOver = LyricPhraseTiming.HandOver(0, Held);
        var leavesBy = LineFlow.StageClearance(0, Held, fillsStage: true, heldUntil: null);
        Assert.Equal(12.75, leavesBy);
        var pose = new LyricPhraseTiming(Held[0], handOver, 13, leavesBy: leavesBy);
        Assert.Equal(12.75, pose.ExitStart);
        Assert.Equal(12.75, LineFlow.StageExitStart(Held[0], pose));
        Assert.Equal(12.75, LineFlow.RenderedExitStart(0, Held, handOver, rolls: false, fillsStage: true));
        // Without the clearance it stayed until its note ended.
        Assert.True(LyricPhraseTiming.ExitStartOf(Held[0], handOver) > 15);
    }

    [Fact]
    public void OtherLayoutsStillHoldTheLine()
    {
        Assert.Null(LineFlow.StageClearance(0, Held, fillsStage: false, heldUntil: null));
        var handOver = LyricPhraseTiming.HandOver(0, Held);
        Assert.True(LineFlow.RenderedExitStart(0, Held, handOver, rolls: false, fillsStage: false) > 15);
    }

    [Fact]
    public void ACarryingHandOverKeepsItsTime()
    {
        // Torque, Hinge and Portal carry a line until they hand it over: that hand-over is its exit.
        Assert.Null(LineFlow.StageClearance(0, Held, fillsStage: true, heldUntil: 14.2));
        var pose = new LyricPhraseTiming(Held[0], LyricPhraseTiming.HandOver(0, Held), 13, heldUntil: 14.2);
        Assert.True(pose.ExitStart >= 14.2);
    }

    [Fact]
    public void AnOrdinaryLineChangeIsUnchanged()
    {
        LyricLine[] lines = [Line(10, 12, new LyricWord("hello", 10, 10.8), new LyricWord("there", 11, 11.8)), Line(13, 14, new LyricWord("again", 13, 13.9))];
        var handOver = LyricPhraseTiming.HandOver(0, lines);
        var before = Math.Min(LyricPhraseTiming.ExitStartOf(lines[0], handOver), LyricPhraseTiming.StageHeldUntil(lines[0]));
        Assert.Equal(before, LineFlow.RenderedExitStart(0, lines, handOver, rolls: false, fillsStage: true));
        var leavesBy = LineFlow.StageClearance(0, lines, fillsStage: true, heldUntil: null);
        Assert.Equal(LyricPhraseTiming.ExitStartOf(lines[0], handOver), new LyricPhraseTiming(lines[0], handOver, 11, leavesBy: leavesBy).ExitStart);
    }

    [Fact]
    public void ALineHasHalfASecondOnStageAtLeast()
    {
        LyricLine[] lines = [Line(10, 12, new LyricWord("oh", 10, 12)), Line(10.2, 11, new LyricWord("yeah", 10.2, 10.9))];
        Assert.Equal(10.5, LineFlow.StageClearance(0, lines, fillsStage: true, heldUntil: null));
    }

    [Fact]
    public void NoClearanceBeforeAnInstrumentalBreakOrAfterTheLastLine()
    {
        LyricLine[] lines = [Held[0], new() { Start = 13, End = 20, Text = "", IsInstrumental = true }];
        Assert.Null(LineFlow.StageClearance(0, lines, fillsStage: true, heldUntil: null));
        Assert.Null(LineFlow.StageClearance(1, Held, fillsStage: true, heldUntil: null));
    }
}
