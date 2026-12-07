// The Mac's KaraokeStageTests.swift (39988e5), ported case for case where they test the schedule, the wipe, the layout
// and the readings. The wipe's letters are measured by Windows' renderer (DirectWrite), not in Core, so the wipe cases
// run on the spans the renderer measures, given here by hand; the Mac's font-measured assertions about the glyphs
// themselves (a fallback face's paths, the line cache) are not ported (see the report of this port). The switch's own
// test is KaraokeSettingsTests.KaraokeIsOffByDefaultAndKeptAsKaraoke.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;

namespace Lunalyr.Core.Tests.Compositions;

public sealed class KaraokeStageTests
{
    /// <summary>The Mac's <c>line(_:_:_:)</c>: its words share the line's time evenly, each 0.02 s short of the next.</summary>
    private static LyricLine Line(string text, double start, double end)
    {
        var tokens = text.Split(' ');
        var step = (end - start) / tokens.Length;
        return new LyricLine
        {
            Start = start, End = end + 0.3, Text = text, WordTimed = true,
            Words = [.. tokens.Select((token, index) => new LyricWord(token, start + index * step, start + (index + 1) * step - 0.02))],
        };
    }

    private static LyricLine[] Song =>
    [
        Line("one two three", 4, 6.6), Line("four five six", 7, 9.6), Line("seven eight nine", 10, 12.6),
        Line("ten eleven twelve", 13, 15.6),
        new() { Start = 15.9, End = 21, Text = "", IsInstrumental = true },
        Line("again we go", 21, 23.6), Line("and on", 24, 26.6),
    ];

    // ---- Schedule ----

    // Ported from KaraokeStageTests.swift: testRowsAlternateAndEachVerseStartsAtTheTop
    [Fact]
    public void RowsAlternateAndEachVerseStartsAtTheTop()
    {
        var schedule = KaraokeSchedule.Build(Song);
        Assert.Equal([0, 1, 2, 3, 5, 6], schedule.Lines.Select(line => line.Row)); // the break is skipped
        Assert.Equal([0, 1, 0, 1, 0, 1], schedule.Lines.Select(line => line.StageRow));
    }

    // Ported from KaraokeStageTests.swift: testAVersesFirstTwoLinesComeInTogetherWithACountdown
    [Fact]
    public void AVersesFirstTwoLinesComeInTogetherWithACountdown()
    {
        var entries = KaraokeSchedule.Build(Song).Lines;
        Assert.Equal(4 - KaraokeSchedule.VerseLead, entries[0].Appear, 1e-9);
        Assert.Equal(entries[0].Appear, entries[1].Appear, 1e-9);
        Assert.Equal(4 - 3, entries[0].Countdown!.Value, 1e-9);
        Assert.Null(entries[1].Countdown);
        // After the 5 s break, verse two counts in again.
        Assert.Equal(18, entries[4].Countdown!.Value, 1e-9);
        Assert.Equal(21 - KaraokeSchedule.VerseLead, entries[4].Appear, 1e-9);
    }

    // Ported from KaraokeStageTests.swift: testALineComesInAsItsRowFreesAndTheOldLineHasLingered
    [Fact]
    public void ALineComesInAsItsRowFreesAndTheOldLineHasLingered()
    {
        var entries = KaraokeSchedule.Build(Song).Lines;
        // The third line (start 10) shares the first one's row. The first is sung by 6.58 and lingers until 7.58; 1.9 s
        // ahead of 10 is 8.1, the later of the two. So the first fades out after its linger and the row stays empty for
        // half a second, as on DAM.
        Assert.Equal(8.1, entries[2].Appear, 1e-9);
        Assert.False(entries[0].Replaced);
        Assert.Equal(entries[0].End + KaraokeSchedule.Linger, entries[0].Leave, 1e-9);
        // The verse's last lines fade out a second after they are sung.
        Assert.False(entries[3].Replaced);
        Assert.Equal(entries[3].End + KaraokeSchedule.Linger, entries[3].Leave, 1e-9);
    }

    // Ported from KaraokeStageTests.swift: testAFastLineNeverComesInOnTopOfTheLineBeforeItInItsRow
    [Fact]
    public void AFastLineNeverComesInOnTopOfTheLineBeforeItInItsRow()
    {
        // Lines a second apart: the third can't wait for a linger.
        var entries = KaraokeSchedule.Build([Line("a b", 1, 2.0), Line("c d", 2.0, 3.0), Line("e f", 3.0, 4.0)]).Lines;
        Assert.True(entries[2].Appear >= entries[0].End + KaraokeSchedule.ReplaceClearance - 1e-9);
        Assert.True(entries[2].Appear <= 3.0 - KaraokeSchedule.LatestLead + 1e-9);
        // It takes the first line's row before its linger is over: a quick swap.
        Assert.True(entries[0].Replaced);
        Assert.Equal(entries[2].Appear, entries[0].Leave, 1e-9);
    }

    // Ported from KaraokeStageTests.swift: testASongThatStartsSingingAtOnceHasNoCountdown
    [Fact]
    public void ASongThatStartsSingingAtOnceHasNoCountdown()
    {
        var entries = KaraokeSchedule.Build([Line("right away", 0.5, 2), Line("next", 2.2, 3)]).Lines;
        Assert.Null(entries[0].Countdown);
    }

    // Ported from KaraokeStageTests.swift: testCreditsAndEmptyLinesAreNotSung
    [Fact]
    public void CreditsAndEmptyLinesAreNotSung()
    {
        var credit = Line("Produced by Someone", 0, 1) with { Credit = true };
        var blank = new LyricLine { Start = 1, End = 2, Text = "  " };
        Assert.Equal([2], KaraokeSchedule.Build([credit, blank, Line("sing", 3, 4)]).Lines.Select(line => line.Row));
    }

    // Ported from KaraokeStageTests.swift: testTheStageMovesOnlyWhileSomethingChanges
    [Fact]
    public void TheStageMovesOnlyWhileSomethingChanges()
    {
        var schedule = KaraokeSchedule.Build(Song);
        Assert.True(schedule.IsActive(5)); // a wipe
        Assert.True(schedule.IsActive(2.5)); // the countdown
        Assert.True(schedule.IsActive(8.1 - 0.1)); // just before a line comes in
        Assert.False(schedule.IsActive(17.5)); // the empty break, before the count in
    }

    // Ported from KaraokeStageTests.swift: testLineTimedLinesWipeToTheirEstimatedEnd (the Mac's makeLine: a line with no
    // word times)
    [Fact]
    public void LineTimedLinesWipeToTheirEstimatedEnd()
    {
        var plain = new LyricLine { Start = 10, End = 14, Text = "no word times here" };
        Assert.False(plain.WordTimed);
        var end = KaraokeSchedule.SingingEnd(plain);
        Assert.True(end > 10);
        Assert.True(end <= 14);
    }

    // ---- Wipe ----

    // Ported from KaraokeStageTests.swift: testTheWipeRunsThroughEachWordAndRestsBetweenThem, on "Hold me" as measured
    // spans (40 px type: "Hold" 0–80, a space, "me" 100–140).
    [Fact]
    public void TheWipeRunsThroughEachWordAndRestsBetweenThem()
    {
        LyricWord[] words = [new("Hold", 1, 2), new("me", 3, 4)];
        var ranges = KaraokeWipe.Ranges(words, "Hold me", 1, 4);
        Assert.Equal(2, ranges.Count);
        const double size = 40;
        KaraokeWordSpan[] spans = [new(ranges[0].Start, ranges[0].End, 0, 80), new(ranges[1].Start, ranges[1].End, 100, 140)];
        double Wipe(double time) => KaraokeWipe.X(spans, time, size);
        Assert.True(Wipe(0.5) < spans[0].Left - size / 2, "nothing sung, edges included");
        Assert.Equal((spans[0].Left + spans[0].Right) / 2, Wipe(1.5), 0.01);
        Assert.Equal(spans[0].Right, Wipe(2.5), 0.01); // rests at the word's end
        // The space has no letters to wipe: the wipe steps over it as the next word starts.
        Assert.True(spans[0].Right < spans[1].Left);
        Assert.Equal(spans[1].Left, Wipe(3), 0.01);
        Assert.True(Wipe(5) > spans[^1].Right, "all sung, edges included");
    }

    // Ported from KaraokeStageTests.swift: testWordsNotFoundInTheTextWipeTheWholeLine
    [Fact]
    public void WordsNotFoundInTheTextWipeTheWholeLine()
    {
        var ranges = KaraokeWipe.Ranges([new LyricWord("zzz", 1, 2)], "Hello", 5, 7);
        var whole = Assert.Single(ranges);
        Assert.Equal((0, 5, 5.0), (whole.From, whole.Length, whole.Start));
        KaraokeWordSpan[] spans = [new(whole.Start, whole.End, 0, 100)];
        Assert.Equal(50, KaraokeWipe.X(spans, 6, 40), 0.01);
    }

    // Ported from KaraokeStageTests.swift: testJapaneseTokensAreFoundWithoutSpaces (the finding; the fallback face's
    // outlines are the renderer's)
    [Fact]
    public void JapaneseTokensAreFoundWithoutSpaces()
    {
        string[] tokens = ["夜空", "に", "光る"];
        var words = tokens.Select((token, index) => new LyricWord(token, index, index + 0.9)).ToArray();
        var ranges = KaraokeWipe.Ranges(words, "夜空に光る", 0, 3);
        Assert.Equal(3, ranges.Count);
        Assert.Equal([(0, 2), (2, 1), (3, 2)], ranges.Select(r => (r.From, r.Length)));
        Assert.True(ranges[0].From + ranges[0].Length < ranges[2].From + ranges[2].Length);
    }

    // ---- Placement and readings ----

    // Ported from KaraokeStageTests.swift: testTheRowsSitInTheLowerThirdAboveATitleCard
    [Fact]
    public void TheRowsSitInTheLowerThirdAboveATitleCard()
    {
        var rows = KaraokeLayout.Baselines(1080, 92, false, 0);
        Assert.True(rows.Top > 1080.0 * 2 / 3);
        Assert.True(rows.Bottom < 1080);
        var lifted = KaraokeLayout.Baselines(1080, 92, false, 100);
        Assert.Equal(rows.Bottom - 100, lifted.Bottom, 1e-9);
        Assert.Equal(92, KaraokeLayout.TypeSize(1080, KaraokeLayout.ShippedLyricScale));
    }

    // Ported from KaraokeStageTests.swift: testReadingsGoUnderTheLineOrInPlaceOfIt
    [Fact]
    public void ReadingsGoUnderTheLineOrInPlaceOfIt()
    {
        var line = Line("夜空", 1, 2);
        LyricWord[] reading = [new("yozora", 1, 1.98)];
        var below = KaraokeText.For(line, reading, null, RomanizationDisplay.Below);
        Assert.Equal("夜空", below.Text);
        Assert.Equal("yozora", below.Reading);
        Assert.Equal(reading, below.ReadingWords);
        var replaced = KaraokeText.For(line, reading, null, RomanizationDisplay.Replace);
        Assert.Equal("yozora", replaced.Text);
        Assert.Equal(reading, replaced.Words);
        Assert.Null(replaced.Reading);
        Assert.Null(KaraokeText.For(line, reading, null, RomanizationDisplay.Off).Reading);
    }

    // Ported from KaraokeStageTests.swift: testTheLyricSizeScalesTheTypeWithinReason
    [Fact]
    public void TheLyricSizeScalesTheTypeWithinReason()
    {
        Assert.Equal(1, KaraokeLayout.Scale(KaraokeLayout.ShippedLyricScale), 1e-9);
        Assert.Equal(1.4, KaraokeLayout.Scale(10), 1e-9);
        Assert.Equal(0.6, KaraokeLayout.Scale(0.1), 1e-9);
    }

    // The Mac joins a reading's words with a space each (KaraokeStage and karaokeLines, 39988e5), glued syllables too.
    [Fact]
    public void AReadingsWordsAreJoinedWithASpaceEach()
    {
        var line = new LyricLine
        {
            Start = 1, End = 2, WordTimed = true, Text = "夜空",
            Words = [new("夜", 1, 1.5), new("空", 1.5, 2)],
        };
        LyricWord[] reading = [new("yo", 1, 1.5), new(" ", 1.5, 1.5), new("zora", 1.5, 2)];
        Assert.Equal("yo zora", KaraokeText.For(line, reading, null, RomanizationDisplay.Below).Reading);
        Assert.Equal("yo zora", KaraokeText.For(line, reading, null, RomanizationDisplay.Replace).Text);
    }
}
