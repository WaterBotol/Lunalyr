using Lunalyr.Core.Compositions;

namespace Lunalyr.Core.Tests.Compositions;

/// <summary>
/// A translation wider than its line does not widen what is fitted to the stage, so the sung words keep their size.
/// Ported from the Mac's LineAndTranslationsTests.swift.
/// </summary>
public class LineAndTranslationsTests
{
    // Ported from LineAndTranslationsTests.swift: testTheStackIsAsWideAsTheLineNotItsTranslation
    [Fact]
    public void TheStackIsAsWideAsTheLineNotItsTranslation()
    {
        var size = LineAndTranslations.Size([new SizeD(400, 80), new SizeD(900, 40)], [false, true], 10);
        Assert.Equal(400, size.Width);
        // Still tall enough for both.
        Assert.Equal(130, size.Height);
    }

    // Ported from LineAndTranslationsTests.swift: testAWideLineKeepsItsOwnWidth
    [Fact]
    public void AWideLineKeepsItsOwnWidth()
    {
        var size = LineAndTranslations.Size([new SizeD(40, 20), new SizeD(1000, 80), new SizeD(600, 20)], [true, false, true], 0);
        Assert.Equal(1000, size.Width);
        Assert.Equal(120, size.Height);
    }

    // Ported from LineAndTranslationsTests.swift: testOnlyTranslationsStillHaveAWidth
    [Fact]
    public void OnlyTranslationsStillHaveAWidth()
    {
        Assert.Equal(300, LineAndTranslations.Size([new SizeD(300, 20)], [true], 4).Width);
        Assert.Equal(SizeD.Zero, LineAndTranslations.Size([], [], 4));
    }
}

/// <summary>Translations lean, readings and CJK translations do not. Ported from the Mac's LineAndTranslationsTests.swift
/// (TranslationSlantTests).</summary>
public class TranslationSlantTests
{
    // Ported from LineAndTranslationsTests.swift: testLatinCyrillicAndGreekTranslationsLean
    [Fact]
    public void LatinCyrillicAndGreekTranslationsLean()
    {
        Assert.True(TranslationSlant.Leans("The moon is beautiful"));
        Assert.True(TranslationSlant.Leans("Луна прекрасна"));
        Assert.True(TranslationSlant.Leans("Το φεγγάρι"));
    }

    // Ported from LineAndTranslationsTests.swift: testChineseJapaneseAndKoreanStayUpright
    [Fact]
    public void ChineseJapaneseAndKoreanStayUpright()
    {
        Assert.False(TranslationSlant.Leans("月色真美"));
        Assert.False(TranslationSlant.Leans("月が綺麗ですね"));
        Assert.False(TranslationSlant.Leans("달이 예쁘네요"));
        // A reading passes no text and stays upright.
        Assert.False(TranslationSlant.Leans(""));
    }
}

/// <summary>Echo's repeats step back on the side a translation sits at. Ported from the Mac's
/// LineAndTranslationsTests.swift (EchoUnderTranslationTests).</summary>
public class EchoUnderTranslationTests
{
    // Ported from LineAndTranslationsTests.swift: testRepeatsOnTheTranslationsSideAreQuieted
    [Fact]
    public void RepeatsOnTheTranslationsSideAreQuieted()
    {
        Assert.Equal(EchoBackdrop.QuietUnderTranslation, EchoBackdrop.Strength(true, TranslationPlacement.Bottom));
        Assert.Equal(1, EchoBackdrop.Strength(false, TranslationPlacement.Bottom));
        Assert.Equal(EchoBackdrop.QuietUnderTranslation, EchoBackdrop.Strength(false, TranslationPlacement.Top));
        Assert.Equal(1, EchoBackdrop.Strength(true, TranslationPlacement.Top));
        Assert.Equal(1, EchoBackdrop.Strength(true, null));
    }
}

/// <summary>One translation size in every layout (the Mac's a475c97, which has no test of its own).</summary>
public class TranslationSizeTests
{
    [Fact]
    public void ARollingStagesBandKeepsRoomForTwoLinesAtTheOneSize()
    {
        Assert.Equal(0.34, LineTranslations.Share);
        // Two lines of translation at 0.34 of the base size, and a little air.
        Assert.Equal(100 * 0.34 * 2.7 + 30, LineTranslations.RollingBand(100, 1, true), 9);
        Assert.Equal(0, LineTranslations.RollingBand(100, 1, false));
    }
}
