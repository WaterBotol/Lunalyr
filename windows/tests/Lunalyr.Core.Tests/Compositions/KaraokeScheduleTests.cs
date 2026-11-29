// Karaoke mode's schedule (the Mac's Test Build 178). Written from the Mac's handoff notes of 29 Nov 2026 before its
// commit (39988e5) was reachable, then corrected to its code; the Mac's own tests are in KaraokeStageTests.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using static Lunalyr.Core.Tests.Compositions.CompositionTestLines;

namespace Lunalyr.Core.Tests.Compositions;

public sealed class KaraokeScheduleTests
{
    /// <summary>A word-timed line from <paramref name="start"/> to <paramref name="end"/>, two words.</summary>
    private static LyricLine Sung(double start, double end, string text = "la la") => Line(
        [new LyricWord(text.Split(' ')[0], start, (start + end) / 2), new LyricWord(text.Split(' ')[^1], (start + end) / 2, end)]);

    private static KaraokeSchedule Schedule(params LyricLine[] lines) => KaraokeSchedule.Build(lines);

    [Fact]
    public void BreaksCreditsAndBlankLinesAreNotSung()
    {
        LyricLine[] lines =
        [
            Sung(10, 12),
            new() { Start = 12, End = 20, Text = "", IsInstrumental = true },
            new() { Start = 0, End = 0.01, Text = "Produced by: Someone", IsInstrumental = true, Credit = true },
            new() { Start = 20, End = 21, Text = "   " },
            Sung(21, 23),
        ];
        var schedule = KaraokeSchedule.Build(lines);
        Assert.Equal([0, 4], schedule.Lines.Select(line => line.Row));
    }

    [Fact]
    public void SingingEndsAtTheLastWordOrTheEstimatedSweepAndLastsAtLeastATenth()
    {
        Assert.Equal(12.5, KaraokeSchedule.SingingEnd(Sung(10, 12.5)));
        // A word-timed line whose words end at once: at least 0.1 s.
        var instant = Line([new LyricWord("oh", 10, 10)]);
        Assert.Equal(10.1, KaraokeSchedule.SingingEnd(instant), 9);
        // Line-timed: its estimated sweep's end, never past the line's end.
        var lineTimed = Line(Words(["one", "two"], 10, 0.5, 0.4), end: 30, wordTimed: false);
        Assert.Equal(Core.Lyrics.Timing.EstimatedWords.EstimatedSweepEnd(lineTimed), KaraokeSchedule.SingingEnd(lineTimed));
        Assert.True(KaraokeSchedule.SingingEnd(lineTimed) <= 30);
    }

    [Fact]
    public void AVerseStartsAtTheSongsFirstLineAndAfterAGapOfFiveSeconds()
    {
        var schedule = Schedule(Sung(10, 12), Sung(12.5, 14), Sung(18.9, 20), Sung(25, 27));
        Assert.Equal([true, false, false, true], schedule.Lines.Select(line => line.VerseStart));
    }

    [Fact]
    public void RowsAlternateAndRestartWithEachVerse()
    {
        var schedule = Schedule(Sung(10, 12), Sung(12.5, 14), Sung(14.5, 16), Sung(30, 32), Sung(32.5, 34));
        Assert.Equal([0, 1, 0, 0, 1], schedule.Lines.Select(line => line.StageRow));
    }

    [Fact]
    public void AVerseAndItsSecondLineAppearTwoAndAHalfSecondsBeforeItIsSung()
    {
        var schedule = Schedule(Sung(10, 12), Sung(12.5, 14));
        Assert.Equal(7.5, schedule.Lines[0].Appear, 9);
        Assert.Equal(7.5, schedule.Lines[1].Appear, 9);
    }

    [Fact]
    public void ALaterLineAppearsLeadingByOneNinePastTheLineItReplacesLingering()
    {
        // Line 2 replaces line 0 (ended 12): max(16 − 1.9, 12 + 1.0) = 14.1, not later than 16 − 0.6.
        var lead = Schedule(Sung(10, 12), Sung(12.5, 15.5), Sung(16, 18));
        Assert.Equal(14.1, lead.Lines[2].Appear, 9);
        // Line 0 still sung until 14: its linger holds line 2 back to 15.0.
        var linger = Schedule(Sung(10, 14), Sung(14.2, 15.5), Sung(16, 18));
        Assert.Equal(15.0, linger.Lines[2].Appear, 9);
        // At the latest 0.6 s before it is sung: line 0 ends at 15.8, 16.8 would be past 16 − 0.6.
        var latest = Schedule(Sung(10, 15.8), Sung(14.2, 15.5), Sung(16, 18));
        Assert.Equal(15.92, latest.Lines[2].Appear, 9); // then no sooner than 15.8 + 0.12
        var clear = Schedule(Sung(10, 15.0), Sung(14.2, 15.5), Sung(16, 18));
        Assert.Equal(15.4, clear.Lines[2].Appear, 9);
    }

    [Fact]
    public void ALineLeavesASecondAfterItsSingingUnlessTheLineAfterNextReplacesIt()
    {
        // Line 2 appears at 14.1, after 12 + 1.0: line 0 leaves at 13 on its own.
        var own = Schedule(Sung(10, 12), Sung(12.5, 15.5), Sung(16, 18));
        Assert.Equal(13.0, own.Lines[0].Leave, 9);
        Assert.False(own.Lines[0].Replaced);
        // Line 2 appears at 15.0 (16 − 1.9, held back to line 0's end + 1.0) ≤ 14 + 1.0: line 0 makes way as it comes in.
        var replaced = Schedule(Sung(10, 14), Sung(14.0, 15), Sung(16, 18));
        Assert.Equal(15.0, replaced.Lines[2].Appear, 9);
        Assert.Equal(15.0, replaced.Lines[0].Leave, 9);
        Assert.True(replaced.Lines[0].Replaced);
        // The last lines leave on their own.
        Assert.Equal(19.0, replaced.Lines[2].Leave, 9);
        Assert.False(replaced.Lines[2].Replaced);
    }

    [Fact]
    public void TheLineAfterNextReplacesALineOnlyInItsOwnRow()
    {
        // Overlapping lines (one held under the next): line 3 starts a new verse 5 s after line 2 while line 1 is still
        // sung. It takes the top row afresh and leaves line 1, in the bottom row, to finish and linger.
        var schedule = Schedule(Sung(10, 11), Sung(11.2, 22), Sung(11.5, 12), Sung(17, 18));
        Assert.True(schedule.Lines[3].VerseStart);
        Assert.Equal(0, schedule.Lines[3].StageRow);
        Assert.Equal(1, schedule.Lines[1].StageRow);
        Assert.False(schedule.Lines[1].Replaced);
        Assert.Equal(23.0, schedule.Lines[1].Leave, 9);
        // Line 2 (the top row) is replaced by nothing: the next line in its row is in the next verse and comes later.
        Assert.False(schedule.Lines[2].Replaced);
        Assert.Equal(13.0, schedule.Lines[2].Leave, 9);
    }

    [Fact]
    public void TheCountdownRunsOnlyBeforeAVerseWithTwoAndAHalfSecondsOfRoom()
    {
        var schedule = Schedule(Sung(3, 5), Sung(5.5, 7), Sung(13, 15), Sung(15.5, 16));
        // The first line, 3 s into the song: counts in from 3 − 4 × 0.5.
        Assert.Equal(1.0, schedule.Lines[0].Countdown);
        Assert.Null(schedule.Lines[1].Countdown);
        // A verse start 6 s after the singing before it.
        Assert.Equal(11.0, schedule.Lines[2].Countdown);
        Assert.Null(schedule.Lines[3].Countdown);
        // A song that starts singing at once has no room for one.
        Assert.Null(Schedule(Sung(2, 4)).Lines[0].Countdown);
        Assert.Equal(0.5, Schedule(Sung(2.5, 4)).Lines[0].Countdown);
    }

    [Fact]
    public void TheCountdownIsShownUntilAFifthOfASecondPastTheStart()
    {
        // From when the line comes in (all four dots until the countdown starts at 8), as the Mac draws it (39988e5).
        var line = Schedule(Sung(10, 12)).Lines[0];
        Assert.True(line.CountsDownAt(7.5));
        Assert.True(line.CountsDownAt(7.99));
        Assert.True(line.CountsDownAt(8.0));
        Assert.True(line.CountsDownAt(10.19));
        Assert.False(line.CountsDownAt(10.2));
        Assert.False(Schedule(Sung(10, 12), Sung(12.5, 14)).Lines[1].CountsDownAt(11));
    }

    [Fact]
    public void PresenceEasesInOverEighteenHundredthsAndOutOverThirtyFiveOrTwelve()
    {
        var schedule = Schedule(Sung(10, 14), Sung(14.0, 15), Sung(16, 18));
        var first = schedule.Lines[0];
        Assert.Equal(0, first.Presence(7.5));
        Assert.Equal(0.5, first.Presence(7.5 + 0.09), 9);
        Assert.Equal(1, first.Presence(7.68), 9);
        Assert.Equal(1, first.Presence(15.0), 9);
        // Replaced: gone 0.12 s after it starts to leave.
        Assert.Equal(0.5, first.Presence(15.06), 9);
        Assert.Equal(0, first.Presence(15.12), 9);
        // On its own: over 0.35 s.
        var last = schedule.Lines[2];
        Assert.Equal(0.5, last.Presence(19.175), 9);
        Assert.Equal(0, last.Presence(19.35), 9);
    }

    [Fact]
    public void TheFrameClockRunsAroundEachMovementAndRestsBetween()
    {
        var schedule = Schedule(Sung(10, 12));
        // Countdown from 8 (and the arrival at 7.5, to 7.73), each from 0.15 s before.
        Assert.False(schedule.IsActive(7.3));
        Assert.True(schedule.IsActive(7.36));
        Assert.True(schedule.IsActive(7.72));
        // The countdown runs into the wipe, which runs to 12.05.
        Assert.True(schedule.IsActive(9.0));
        Assert.True(schedule.IsActive(12.04));
        Assert.False(schedule.IsActive(12.2));
        // Leaving at 13: from 12.85 to 13.40 (its fade and 0.05 s, as the Mac's moves(at:)).
        Assert.False(schedule.IsActive(12.8));
        Assert.True(schedule.IsActive(12.86));
        Assert.True(schedule.IsActive(13.39));
        Assert.False(schedule.IsActive(13.45));
        Assert.False(schedule.IsActive(double.NaN));
    }

    [Fact]
    public void TheNextMovementIsWhereTheNextWindowOpens()
    {
        var schedule = Schedule(Sung(10, 12));
        Assert.Equal(7.35, schedule.NextActive(0), 9);
        Assert.Equal(9.0, schedule.NextActive(9.0));
        Assert.Equal(12.85, schedule.NextActive(12.5), 9);
        Assert.Equal(double.PositiveInfinity, schedule.NextActive(14));
        Assert.Equal(double.PositiveInfinity, KaraokeSchedule.Empty.NextActive(0));
    }

    [Fact]
    public void ALongVerseFillsTheRowsInTurn()
    {
        // Four lines of a verse: rows 0 1 0 1, each later line coming into its row as the one before it there makes way.
        var schedule = Schedule(Sung(10, 12), Sung(12.2, 14), Sung(14.2, 16), Sung(16.2, 18));
        Assert.Equal([0, 1, 0, 1], schedule.Lines.Select(line => line.StageRow));
        Assert.Equal(13.0, schedule.Lines[2].Appear, 9); // max(14.2 − 1.9, 12 + 1) = 13.0
        Assert.Equal(15.0, schedule.Lines[3].Appear, 9); // max(16.2 − 1.9, 14 + 1) = 15.0
        Assert.True(schedule.Lines[0].Replaced);
        Assert.Equal(13.0, schedule.Lines[0].Leave, 9);
        Assert.True(schedule.Lines[1].Replaced);
        Assert.Equal(15.0, schedule.Lines[1].Leave, 9);
    }
}
