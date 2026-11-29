// Karaoke mode's layout, wipe, countdown and text (the Mac's Test Build 178). Written from the Mac's handoff notes of 29
// Nov 2026 before its commit (39988e5) was reachable, then corrected to its code; the Mac's own tests are in
// KaraokeStageTests.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;

namespace Lunalyr.Core.Tests.Compositions;

public sealed class KaraokeLayoutTests
{
    [Fact]
    public void TypeSizeIsEightAndAHalfPercentOfTheHeightScaledBySizeOverOneAndAHalf()
    {
        // 1080 × 0.085 × (1 / 1.5) = 61.2 → 61.
        Assert.Equal(61, KaraokeLayout.TypeSize(1080, 1.0));
        // At 1.5 the full share: 91.8 → 92.
        Assert.Equal(92, KaraokeLayout.TypeSize(1080, 1.5));
        // s is held to 0.6…1.4.
        Assert.Equal(Math.Round(0.085 * 1080 * 0.6), KaraokeLayout.TypeSize(1080, 0.5));
        Assert.Equal(Math.Round(0.085 * 1080 * 1.4), KaraokeLayout.TypeSize(1080, 3));
        // Never under 12.
        Assert.Equal(12, KaraokeLayout.TypeSize(100, 1.0));
    }

    [Fact]
    public void TheFloatingLyricsSetTheLinesAtTheirOwnTextSize()
    {
        // Windows' adaptation: the floating window's text size (pixels), never under 12.
        Assert.Equal(40, KaraokeLayout.FloatingTypeSize(39.6));
        Assert.Equal(12, KaraokeLayout.FloatingTypeSize(8));
        Assert.Equal(12, KaraokeLayout.FloatingTypeSize(double.NaN));
    }

    [Fact]
    public void LinesFitBetweenSevenPercentMarginsAndAreNeverScaledUp()
    {
        Assert.Equal(134.4, KaraokeLayout.Margin(1920), 9);
        Assert.Equal(1920 - 2 * 134.4, KaraokeLayout.Room(1920), 9);
        Assert.Equal(1, KaraokeLayout.Fit(1920, 800));
        Assert.Equal((1920 - 268.8) / 2000, KaraokeLayout.Fit(1920, 2000), 9);
    }

    [Fact]
    public void TheTopRowStartsAtTheLeftMarginAndTheBottomRowEndsAtTheRight()
    {
        Assert.Equal(134.4, KaraokeLayout.RowX(0, 1920, 800), 9);
        Assert.Equal(1920 - 134.4 - 800, KaraokeLayout.RowX(1, 1920, 800), 9);
        // A fitted line spans the room exactly.
        var fit = KaraokeLayout.Fit(1920, 2000);
        Assert.Equal(134.4, KaraokeLayout.RowX(1, 1920, 2000 * fit), 9);
    }

    [Fact]
    public void BaselinesSitAtTheFootWithOrWithoutReadings()
    {
        // Without readings: the bottom 0.085 × H above the foot, the top 1.42 type sizes above it.
        var (top, bottom) = KaraokeLayout.Baselines(1080, 61, readings: false, footInset: 0);
        Assert.Equal(1080 - 91.8, bottom, 9);
        Assert.Equal(1080 - 91.8 - 61 * 1.42, top, 9);
        // With readings: room for the bottom row's reading (0.62 type sizes), and 1.85 type sizes between the rows.
        (top, bottom) = KaraokeLayout.Baselines(1080, 61, readings: true, footInset: 0);
        Assert.Equal(1080 - 91.8 - 0.62 * 61, bottom, 9);
        Assert.Equal(bottom - 61 * 1.85, top, 9);
        // A title card kept at the foot lifts both.
        var (liftedTop, liftedBottom) = KaraokeLayout.Baselines(1080, 61, readings: true, footInset: 40);
        Assert.Equal(bottom - 40, liftedBottom, 9);
        Assert.Equal(top - 40, liftedTop, 9);
    }

    [Fact]
    public void AReadingIsHalfSizeJustUnderItsLineAndFitsNoWiderThanItsLine()
    {
        Assert.Equal(30.5, KaraokeLayout.ReadingSize(61));
        Assert.Equal(900 + 0.62 * 61, KaraokeLayout.ReadingBaseline(900, 61), 9);
        // Its line's fit, unless it needs less.
        Assert.Equal(0.8, KaraokeLayout.ReadingFit(0.8, 1920, 1000), 9);
        Assert.Equal(KaraokeLayout.Room(1920) / 3000, KaraokeLayout.ReadingFit(1, 1920, 3000), 9);
    }

    private static readonly KaraokeWordSpan[] Spans =
    [
        new(10, 11, 0, 100),
        new(11.5, 12, 130, 200),
    ];

    [Fact]
    public void TheWipeRunsAcrossEachWordsOwnLettersAndRestsAtItsLastLetter()
    {
        // At the first word's very start it still stands a type size clear (the Mac's time <= first.start).
        Assert.Equal(-60, KaraokeWipe.X(Spans, 10, 60));
        Assert.Equal(0, KaraokeWipe.X(Spans, 10 + 1e-9, 60), 6);
        Assert.Equal(50, KaraokeWipe.X(Spans, 10.5, 60), 9);
        // Between words it rests at the last letter sung, not on the space.
        Assert.Equal(100, KaraokeWipe.X(Spans, 11, 60));
        Assert.Equal(100, KaraokeWipe.X(Spans, 11.4, 60));
        Assert.Equal(165, KaraokeWipe.X(Spans, 11.75, 60), 9);
    }

    [Fact]
    public void BeforeTheFirstWordAndAfterTheLastTheWipeStandsATypeSizeClear()
    {
        Assert.Equal(-60, KaraokeWipe.X(Spans, 9, 60));
        Assert.Equal(260, KaraokeWipe.X(Spans, 12, 60));
        Assert.Equal(260, KaraokeWipe.X(Spans, 30, 60));
        Assert.Equal(double.NegativeInfinity, KaraokeWipe.X([], 10, 60));
    }

    [Fact]
    public void ARightToLeftLineIsWipedFromTheRight()
    {
        // Not in the Mac's notes: an Arabic or Hebrew line reads from the right, so its wipe does too.
        KaraokeWordSpan[] spans = [new(10, 11, 100, 200), new(11.5, 12, 0, 70)];
        Assert.Equal(260, KaraokeWipe.X(spans, 9, 60, rightToLeft: true));
        Assert.Equal(150, KaraokeWipe.X(spans, 10.5, 60, rightToLeft: true), 9);
        Assert.Equal(100, KaraokeWipe.X(spans, 11.2, 60, rightToLeft: true));
        Assert.Equal(35, KaraokeWipe.X(spans, 11.75, 60, rightToLeft: true), 9);
        Assert.Equal(-60, KaraokeWipe.X(spans, 12, 60, rightToLeft: true));
        Assert.Equal(double.PositiveInfinity, KaraokeWipe.X([], 10, 60, rightToLeft: true));
    }

    [Fact]
    public void WordsAreFoundInTheLinesTextInOrder()
    {
        LyricWord[] words = [new("We ", 0, 1), new("keep", 1, 2), new(" ", 2, 2), new("missing", 2, 3), new("we", 3, 4)];
        var found = KaraokeWipe.Find(words, "We keep we");
        Assert.Equal((0, 2), found[0]);
        Assert.Equal((3, 4), found[1]);
        Assert.Null(found[2]);
        Assert.Null(found[3]);
        // Found after the words before it, not the first "We".
        Assert.Equal((8, 2), found[4]);
    }

    [Fact]
    public void CountdownDotsGoRightmostFirstShrinkingToFortyPercent()
    {
        // Dot 3 (the rightmost) is gone 1.5 s before the start, dot 0 as the line starts, each shrinking over the 0.12 s
        // before (the Mac's countdown, 39988e5).
        Assert.Equal((1.0, 1.0), KaraokeCountdown.Dot(3, 8.38, 10));
        var half = KaraokeCountdown.Dot(3, 8.44, 10);
        Assert.Equal(0.7, half.Scale, 9);
        Assert.Equal(0.5, half.Opacity, 9);
        Assert.Equal((0.4, 0.0), KaraokeCountdown.Dot(3, 8.5, 10));
        Assert.Equal((1.0, 1.0), KaraokeCountdown.Dot(0, 9.87, 10));
        Assert.Equal(0.0, KaraokeCountdown.Dot(0, 10, 10).Opacity);
        // Placed from the line's x: 0.1 em in, 0.3 em wide, 0.5 em apart.
        Assert.Equal(0.25, KaraokeCountdown.CentreX(0), 9);
        Assert.Equal(1.75, KaraokeCountdown.CentreX(3), 9);
    }

    private static LyricLine Japanese() => new()
    {
        Start = 10, End = 13, WordTimed = true, Text = "夕焼けの帰り道",
        Words = [new("夕焼け", 10, 10.6), new("の", 10.6, 10.8), new("帰り道", 10.9, 11.5)],
    };

    private static readonly LyricWord[] Romaji = [new("yuuyake", 10, 10.6), new("no", 10.6, 10.8), new("kaerimichi", 10.9, 11.5)];

    [Fact]
    public void UnderTheLineAReadingIsDrawnWithItsOwnWordTimes()
    {
        var text = KaraokeText.For(Japanese(), Romaji, null, RomanizationDisplay.Below);
        Assert.Equal("夕焼けの帰り道", text.Text);
        Assert.Equal("yuuyake no kaerimichi", text.Reading);
        Assert.Same(Romaji, text.ReadingWords);
    }

    [Fact]
    public void InPlaceOfTheLineTheReadingIsTheLine()
    {
        var text = KaraokeText.For(Japanese(), Romaji, null, RomanizationDisplay.Replace);
        Assert.Equal("yuuyake no kaerimichi", text.Text);
        Assert.Same(Romaji, text.Words);
        Assert.Null(text.Reading);
    }

    [Fact]
    public void ReadingsOffOrNotDistinctShowNone()
    {
        Assert.Null(KaraokeText.For(Japanese(), Romaji, null, RomanizationDisplay.Off).Reading);
        var english = new LyricLine { Start = 0, End = 1, Text = "Hello there", Words = [new("Hello", 0, 0.5), new("there", 0.5, 1)] };
        Assert.Null(KaraokeText.For(english, [new("hello", 0, 0.5), new("there", 0.5, 1)], null, RomanizationDisplay.Below).Reading);
    }

    [Fact]
    public void AReadingForTheWholeLineIsWipedOverItsSinging()
    {
        var text = KaraokeText.For(Japanese(), null, " yuuyake no kaerimichi ", RomanizationDisplay.Below);
        Assert.Equal("yuuyake no kaerimichi", text.Reading);
        var word = Assert.Single(text.ReadingWords);
        Assert.Equal((10.0, 11.5), (word.Start, word.End));
    }
}
