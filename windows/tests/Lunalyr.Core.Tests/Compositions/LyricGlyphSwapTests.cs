using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Tests.Compositions;

/// <summary>
/// Accented letters a lyric face lacks are written as its plain letters, so a pixel face with only A–Z and a–z
/// (Minecrafter) draws "Supré" in its own letters instead of borrowing a thin system "é" (the Mac's LyricGlyphSwapTests).
/// </summary>
public class LyricGlyphSwapTests
{
    private static LyricGlyphSwap Covering(string characters)
    {
        var set = characters.EnumerateRunes().Select(rune => rune.Value).ToHashSet();
        return new LyricGlyphSwap(set.Contains);
    }

    /// <summary>A face with the plain Latin letters and digits, nothing else.</summary>
    private readonly LyricGlyphSwap _plain = Covering("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 ");

    // Ported from LyricGlyphSwapTests.swift: testAnAccentedLetterTheFaceLacksIsWrittenPlainly
    [Fact]
    public void AnAccentedLetterTheFaceLacksIsWrittenPlainly()
    {
        Assert.Equal("Supre", _plain.Text("Supré"));
        Assert.Equal("Ich weiss, Madchen", _plain.Text("Ich weiß, Mädchen")); // the comma is not a letter: it keeps its fallback
        Assert.Equal("Tokyo Osaka", _plain.Text("Tōkyō Ōsaka"));
        Assert.Equal("OEuvre AEro", _plain.Text("Œuvre Ærø"));
        Assert.Equal("Senor Nandu", _plain.Text("Señor Ñandú"));
    }

    // Ported from LyricGlyphSwapTests.swift: testOnlyLettersWithAPlainFormTheFaceHasAreSwapped
    [Fact]
    public void OnlyLettersWithAPlainFormTheFaceHasAreSwapped()
    {
        Assert.Equal("東京 夜に駆ける", _plain.Text("東京 夜に駆ける")); // no plain form: the fallback stays
        Assert.Equal("사랑해", _plain.Text("사랑해"));
        Assert.Equal("don’t stop", _plain.Text("don’t stop")); // punctuation is left to its fallback
        var accents = Covering("abcdefghijklmnopqrstuvwxyzé ");
        Assert.Equal("café creme", accents.Text("café crème")); // a letter the face has is kept
    }

    // Ported from LyricGlyphSwapTests.swift: testAWordsTimingIsKept
    [Fact]
    public void AWordsTimingIsKept()
    {
        var line = new LyricLine
        {
            Start = 1, End = 3, Text = "bought at Supré", Words = [new LyricWord("Supré", 2, 2.5)], WordTimed = true,
            Translation = "achete",
        };
        var swapped = _plain.Line(line);
        Assert.Equal("bought at Supre", swapped.Text);
        Assert.Equal([new LyricWord("Supre", 2, 2.5)], swapped.Words);
        Assert.Equal(1, swapped.Start);
        Assert.Equal(3, swapped.End);
    }

    /// <summary>The rule the Mac's testAFaceWithAccentsNeedsNoSwap checks on real faces (LyricGlyphSwapFaceTests checks
    /// Windows' own): a face with most accented letters needs no swap; one with fewer than half has its letters swapped.</summary>
    [Fact]
    public void OnlyAFaceWithoutAccentsIsSwapped()
    {
        var accented = LyricGlyphSwap.Accented.EnumerateRunes().Select(rune => rune.Value).ToArray();
        bool Latin(int code) => code < 0x80;
        Assert.NotNull(LyricGlyphSwap.Make([Latin, Latin]));
        // A text face missing a rare one or two (Charter has no "ă") is left alone.
        bool Text(int code) => code != 'ă' && code != 'Ă';
        Assert.Null(LyricGlyphSwap.Make([Text, Text]));
        // Every face must have a letter: half the accents in one cut and the other half in the other is not enough.
        var half = accented.Length / 2;
        bool First(int code) => code < 0x80 || Array.IndexOf(accented, code) is >= 0 and var i && i < half;
        bool Second(int code) => code < 0x80 || Array.IndexOf(accented, code) >= half;
        Assert.NotNull(LyricGlyphSwap.Make([First, Second]));
        Assert.Null(LyricGlyphSwap.Make([Second, Second]));
    }
}
