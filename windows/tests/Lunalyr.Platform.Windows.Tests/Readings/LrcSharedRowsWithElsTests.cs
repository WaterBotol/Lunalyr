using Lunalyr.Core.Lyrics.Parsing;
using Lunalyr.Platform.Readings;

namespace Lunalyr.Platform.Windows.Tests.Readings;

/// <summary>
/// The Mac's LRCSharedRowsTests.swift cases that need a language to be told within one alphabet, with Windows' own
/// detector (ELS) where the Mac uses NLLanguageRecognizer: an English duet's shared rows stay lyrics, a Spanish song's
/// English rows are its translation.
/// </summary>
public class LrcSharedRowsWithElsTests
{
    private static IReadOnlyList<Core.Lyrics.LyricLine> Parse(string text) =>
        LrcParser.ParseWith(text, 60, new LyricParseOptions(PreferredLanguages: ["en-AU"], LanguageGuesser: ElsLanguageDetector.TryCreate()!));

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
}
