// The Mac's KaraokeBackingLaneTests.swift (db72d4b, 47c23fb): backing vocals on their own lane with their own countdown
// (Stage, Neon, Band), the owner's pick, "B · own lane", 1 Dec 2026. The drawing is the renderer's (KaraokeStage.DrawLane).

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.CheerPad;
using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Tests.Compositions;

public sealed class KaraokeBackingLaneTests
{
    /// <summary>The Mac's <c>line(_:_:backing:gap:)</c>: lead words 0.4 s each, a gap, then the backing words 0.5 s each in brackets.</summary>
    private static LyricLine Line(double start, string[] tokens, string[]? backing = null, double gap = 0.2)
    {
        backing ??= [];
        var words = new List<LyricWord>();
        var t = start;
        foreach (var token in tokens)
        {
            words.Add(new LyricWord(token, t, t + 0.4));
            t += 0.4;
        }
        t += gap;
        for (var index = 0; index < backing.Length; index++)
        {
            var text = backing[index];
            if (index == 0) text = "(" + text;
            if (index == backing.Length - 1) text += ")";
            words.Add(new LyricWord(text, t, t + 0.5));
            t += 0.5;
        }
        return new LyricLine { Start = start, End = t + 0.3, Text = string.Join(' ', words.Select(w => w.Text)), Words = words, WordTimed = true };
    }

    // Ported from KaraokeBackingLaneTests.swift: testBackingWordsGoToTheLaneWithTheirOwnCountdown
    [Fact]
    public void BackingWordsGoToTheLaneWithTheirOwnCountdown()
    {
        LyricLine[] lines = [Line(10, ["Calling", "out", "your", "name"], ["calling", "out"]), Line(15, ["Every", "night", "the", "same"])];
        var schedule = KaraokeSchedule.Build(lines);
        var item = Assert.Single(schedule.Lane.Items);
        Assert.Equal(0, item.Line);
        Assert.Equal("calling out", item.Text);
        Assert.Equal(11.8, item.Start, 9); // after the lead's four words and the gap
        Assert.Equal(item.Start - KaraokeBackingLane.Lead, item.Appear, 9);
        Assert.Equal(0, KaraokeBackingLane.Presence(item, item.Appear - 0.1));
        Assert.Equal(1, KaraokeBackingLane.Presence(item, item.Start));
        Assert.Equal(3, KaraokeBackingLane.Count(item, item.Start - 2.5)?.Number);
        Assert.Equal(2, KaraokeBackingLane.Count(item, item.Start - 1.5)?.Number);
        Assert.Equal(1, KaraokeBackingLane.Count(item, item.Start - 0.5)?.Number);
        Assert.Null(KaraokeBackingLane.Count(item, item.Start + 0.5)); // gone once it starts
        Assert.True(schedule.Moves(item.Start - 2.5, KaraokeLook.Stage)); // the count ticks at every frame
        Assert.True(schedule.Moves(item.Appear, KaraokeLook.Neon));
    }

    // Ported from KaraokeBackingLaneTests.swift: testALineOfOnlyBackingWordsStaysInItsRow
    [Fact]
    public void ALineOfOnlyBackingWordsStaysInItsRow()
    {
        LyricLine[] lines = [Line(10, ["Calling", "out"]), Line(13, [], ["ooh", "ooh"], gap: 0)];
        var schedule = KaraokeSchedule.Build(lines);
        Assert.Empty(schedule.Lane.Items);
        Assert.Equal(2, schedule.Lines.Count); // still a line of its own in the rows
        Assert.True(KaraokeBackingLane.UnderLine(schedule, 1, KaraokeLook.Stage));
    }

    // Ported from KaraokeBackingLaneTests.swift: testOneBackingLineAtATimeTheNextWaitsForTheOneBefore
    [Fact]
    public void OneBackingLineAtATimeTheNextWaitsForTheOneBefore()
    {
        LyricLine[] lines = [Line(10, ["One"], ["a", "b"]), Line(11.6, ["Two"], ["c"])];
        var lane = KaraokeSchedule.Build(lines).Lane;
        Assert.Equal(2, lane.Items.Count);
        var (first, second) = (lane.Items[0], lane.Items[1]);
        Assert.True(second.Appear >= first.End + KaraokeBackingLane.Swap - 1e-9); // never over the line before while it is sung
        Assert.True(first.Replaced);
        Assert.Equal(second.Appear, first.Leave, 9);
        // Under a second's notice: no countdown, the line just comes in.
        Assert.True(second.Start - second.Appear < 1);
        Assert.Null(KaraokeBackingLane.Count(second, second.Start - 0.3));
    }

    // Ported from KaraokeBackingLaneTests.swift: testScrollAndTextMessagesKeepTheirBackingUnderTheLine
    [Fact]
    public void ScrollAndTextMessagesKeepTheirBackingUnderTheLine()
    {
        Assert.True(KaraokeBackingLane.HasLane(KaraokeLook.Stage));
        Assert.True(KaraokeBackingLane.HasLane(KaraokeLook.Neon));
        Assert.True(KaraokeBackingLane.HasLane(KaraokeLook.Band)); // the owner's look
        Assert.True(KaraokeBackingLane.Rise(KaraokeLook.Band) > KaraokeBackingLane.Rise(KaraokeLook.Stage)); // above Band's centred verse badge
        Assert.False(KaraokeBackingLane.HasLane(KaraokeLook.Scroll));
        Assert.False(KaraokeBackingLane.HasLane(KaraokeLook.TextMessages));
        // Windows' own: a line with a lead keeps its backing under it only where there is no lane.
        var schedule = KaraokeSchedule.Build([Line(10, ["Calling", "out"], ["calling"])]);
        Assert.False(KaraokeBackingLane.UnderLine(schedule, 0, KaraokeLook.Band));
        Assert.True(KaraokeBackingLane.UnderLine(schedule, 0, KaraokeLook.Scroll));
    }

    // Windows' own, for the Mac's db72d4b and 47c23fb change to KaraokeCheerLane.lyricTop: the Cheer pad's emoji keep clear
    // of the lane, and of Band's band reaching over it.
    [Fact]
    public void TheCheerPadKeepsClearOfTheLane()
    {
        const double height = 1080;
        var schedule = KaraokeSchedule.Build([Line(10, ["Calling", "out"], ["calling"])]);
        var plan = KaraokeStackPlan.For(schedule, _ => false, _ => false, lane: true);
        foreach (var look in new[] { KaraokeLook.Stage, KaraokeLook.Neon, KaraokeLook.Band })
        {
            var without = KaraokeCheerLane.LyricTop(look, height, 1, false, plan)!.Value;
            var with = KaraokeCheerLane.LyricTop(look, height, 1, false, plan, lane: true)!.Value;
            Assert.True(with < without, $"{look}: {with} under {without}");
        }
        Assert.Null(KaraokeCheerLane.LyricTop(KaraokeLook.Scroll, height, 1, false, plan, lane: true));
    }
}
