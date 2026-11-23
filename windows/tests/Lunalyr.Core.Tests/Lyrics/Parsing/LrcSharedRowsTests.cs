using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Parsing;
using Lunalyr.Core.Lyrics.Readings;
using Script = Lunalyr.Core.Lyrics.Parsing.TranslationLanguages.Script;

namespace Lunalyr.Core.Tests.Lyrics.Parsing;

/// <summary>
/// Rows of an LRC that share a timestamp: a translation only when the file is bilingual, and only one the listener can
/// read; otherwise a second singer's words, kept on the line. Ported from the Mac's LRCSharedRowsTests.swift. The Mac
/// tells two languages of one alphabet apart with NLLanguageRecognizer; here a fake guesser stands in for the platform's
/// (ELS on Windows, whose own run is in the Platform tests' LrcSharedRowsWithElsTests).
/// </summary>
public class LrcSharedRowsTests
{
    /// <summary>Spanish where a Spanish word shows, English for other Latin text, the script guess otherwise.</summary>
    private sealed class FakeGuesser : ILanguageGuesser
    {
        private static readonly string[] Spanish = ["noche", "palabra", "luna", "espero"];

        public string? DominantLanguage(string text)
        {
            if (Spanish.Any(word => text.Contains(word, StringComparison.OrdinalIgnoreCase))) return "es";
            if (TranslationLanguages.DominantScript(text) == Script.Latin) return "en";
            return ScriptLanguageGuesser.Instance.DominantLanguage(text);
        }
    }

    private static List<LyricLine> Parse(string text, params string[] languages) =>
        LrcParser.ParseWith(text, 60, new LyricParseOptions(PreferredLanguages: languages.Length == 0 ? ["en-AU"] : languages,
                                                            LanguageGuesser: new FakeGuesser()))
            .Where(line => !line.IsInstrumental).ToList();

    // Ported from LRCSharedRowsTests.swift: testAJapaneseFileWithEnglishRowsIsTranslated
    [Fact]
    public void AJapaneseFileWithEnglishRowsIsTranslated()
    {
        var lines = Parse("""
            [00:01.00]月が綺麗ですね
            [00:01.00]The moon is beautiful
            [00:05.00]走り出す夜
            [00:05.00]A night that starts running
            """);
        Assert.Equal(["月が綺麗ですね", "走り出す夜"], lines.Select(line => line.Text));
        Assert.Equal(["The moon is beautiful", "A night that starts running"], lines.Select(line => line.Translation));
    }

    // Ported from LRCSharedRowsTests.swift: testAChineseTranslationIsLeftOutForAReaderWhoCantReadIt
    [Fact]
    public void AChineseTranslationIsLeftOutForAReaderWhoCantReadIt()
    {
        const string file = """
            [00:01.00]月が綺麗ですね
            [00:01.00]月色真美
            [00:05.00]走り出す夜
            [00:05.00]奔向夜晚
            """;
        Assert.Equal([null, null], Parse(file, "en-AU").Select(line => line.Translation));
        // Nor is it joined to the lyric.
        Assert.Equal(["月が綺麗ですね", "走り出す夜"], Parse(file, "en-AU").Select(line => line.Text));
        Assert.Equal(["月色真美", "奔向夜晚"], Parse(file, "zh-Hans-CN").Select(line => line.Translation));
    }

    // Ported from LRCSharedRowsTests.swift: testADuetsSharedRowsStayLyricsNotATranslation
    [Fact]
    public void ADuetsSharedRowsStayLyricsNotATranslation()
    {
        var lines = Parse("""
            [00:01.00]I will wait for you tonight
            [00:01.00]And I will be there when you call
            [00:05.00]Hold on to everything we know
            [00:05.00]We never let each other go
            """);
        Assert.Equal([null, null], lines.Select(line => line.Translation));
        Assert.Equal("I will wait for you tonight / And I will be there when you call", lines[0].Text);
    }

    // Ported from LRCSharedRowsTests.swift: testTheSameScriptInAnotherLanguageIsATranslation
    [Fact]
    public void TheSameScriptInAnotherLanguageIsATranslation()
    {
        var lines = Parse("""
            [00:01.00]Te espero esta noche bajo la luna
            [00:01.00]I wait for you tonight under the moon
            [00:05.00]Y cada palabra que me dices se queda conmigo
            [00:05.00]And every word you tell me stays with me
            """);
        Assert.Equal(["I wait for you tonight under the moon", "And every word you tell me stays with me"],
                     lines.Select(line => line.Translation));
    }

    // Ported from LRCSharedRowsTests.swift: testAReadingIsStillARomanisation
    [Fact]
    public void AReadingIsStillARomanisation()
    {
        var lines = Parse("""
            [00:01.00]君の名は
            [00:01.00]kimi no na wa
            [00:01.00]Your name
            """);
        Assert.Equal("kimi no na wa", lines[0].Romanization);
        Assert.Equal("Your name", lines[0].Translation);
    }

    // Ported from LRCSharedRowsTests.swift: testTheDominantScriptTreatsKanjiAndKanaAsOne
    [Fact]
    public void TheDominantScriptTreatsKanjiAndKanaAsOne()
    {
        Assert.Equal(Script.Kana, TranslationLanguages.DominantScript("月が綺麗ですね 漢字漢字漢字"));
        Assert.Equal(Script.Han, TranslationLanguages.DominantScript("月色真美"));
        Assert.Equal(Script.Han, TranslationLanguages.DominantScript("Baby 我爱你 我爱你"));
        Assert.Equal(Script.None, TranslationLanguages.DominantScript("123 ♪"));
    }

    /// <summary>
    /// Without a guesser that can tell English from Spanish (the script-only one, which every parse without the readings
    /// layer's services falls back to), rows of one alphabet are taken as a translation, the common case: nothing is
    /// joined that the Mac would not join. A Windows check of its own.
    /// </summary>
    [Fact]
    public void WithoutALanguageGuessOneAlphabetIsATranslation()
    {
        var lines = LrcParser.ParseWith("[00:01.00]I will wait for you tonight\n[00:01.00]And I will be there when you call", 10,
                                        new LyricParseOptions(PreferredLanguages: ["en-AU"]));
        Assert.Equal("I will wait for you tonight", lines[0].Text);
        Assert.Equal("And I will be there when you call", lines[0].Translation);
    }
}
