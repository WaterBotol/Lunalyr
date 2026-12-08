// Text messages' readings with the Windows readings (TextThread.Messages over LyricRomanizer's words): the Mac's
// TextMessagesLayoutTests that need a real romanizer.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;

namespace Lunalyr.Platform.Windows.Tests.Readings;

public class TextThreadReadingTests
{
    // Ported from TextMessagesLayoutTests.swift: testABubblesRomajiIsSpacedByWordHoweverItIsTimed
    // Owner, 3 Dec: a bubble's romaji had double spaces between words and single ones inside them ("touku e  yu ku"),
    // each share joined with a space on top of its own.
    [Fact]
    public void ABubblesRomajiIsSpacedByWordHoweverItIsTimed()
    {
        var romanizer = new LyricRomanizer(TestReadingServices.Windows);
        var options = new RomanizationOptions(RomanizationDisplay.Below, RomanizationLanguage.Automatic, ToneMarks: true, PreferSaved: true);
        // An invented line.
        foreach (var pieces in new[] { new[] { "窓", "を", "開", "け", "て" }, ["窓を", "開けて"], ["窓", "を", "開けて"] })
        {
            var words = pieces.Select((text, i) => new LyricWord(text, 1 + i * 0.4, 1.4 + i * 0.4)).ToList();
            var line = new LyricLine { Start = 1, End = 4, Text = string.Concat(pieces), Words = words, WordTimed = true };
            var glue = LyricRuns.Glue(line, words);
            var pairs = LyricReadingPairs.Shares(romanizer.Readings([line], options, TestContext.Current.CancellationToken).GetValueOrDefault(0), words, glue);
            var messages = TextThread.Messages(0, words, glue, wordTimed: true, liftsBacking: true, readings: pairs);
            Assert.Equal(["mado o akete"], messages[0].Words.Select(word => word.Reading));
        }
    }
}
