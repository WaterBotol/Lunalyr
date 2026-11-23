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
