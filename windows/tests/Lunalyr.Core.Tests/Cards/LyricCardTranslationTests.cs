using Lunalyr.Core.Cards;

namespace Lunalyr.Core.Tests.Cards;

/// <summary>Cards carry the line's translation, as the wallpaper shows it, and a whole-line reading. Ported from the Mac's
/// LyricCardTranslationTests.swift.</summary>
public class LyricCardTranslationTests
{
    // Ported from LyricCardTranslationTests.swift: testOnlyARealTranslationIsKept
    [Fact]
    public void OnlyARealTranslationIsKept()
    {
        Assert.Equal("The moon is beautiful", CardPage.TranslationOf("  The moon is beautiful \n"));
        Assert.Null(CardPage.TranslationOf("   "));
        Assert.Null(CardPage.TranslationOf(null));
    }

    // Ported from LyricCardTranslationTests.swift: testATranslationIsSetSmallerThanItsLineButStaysReadable
    [Fact]
    public void ATranslationIsSetSmallerThanItsLineButStaysReadable()
    {
        Assert.Equal(60, CardPage.TranslationSize(200));
        // Never below 30 pt on a 1080 px card.
        Assert.Equal(30, CardPage.TranslationSize(40));
    }

    // Ported from LyricCardTranslationTests.swift: testAPageHasNoTranslationUnlessGivenOne
    [Fact]
    public void APageHasNoTranslationUnlessGivenOne()
    {
        Assert.Null(new CardPage(["hello"]).Translation);
        Assert.Equal("Moon", new CardPage(["月"], Translation: "Moon").Translation);
        Assert.Null(new CardPage(["月"]).Reading);
        Assert.Equal("tsuki", new CardPage(["月"], Reading: "tsuki").Reading);
    }
}
