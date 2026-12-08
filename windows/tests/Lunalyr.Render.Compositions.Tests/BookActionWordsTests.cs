// Book's action words (the Mac's d149288 and f32753d, which add no tests of their own): a word-timed line's action word
// is found under the number Book gives the word (its words with text), at 60% of its share; a line set as its readings,
// or one that isn't word-timed, has none.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;

namespace Lunalyr.Render.Compositions.Tests;

public sealed class BookActionWordsTests
{
    private static LyricLine Line(double start, params string[] texts)
    {
        var words = texts.Select((text, i) => new LyricWord(text + (i < texts.Length - 1 && text.Trim().Length > 0 ? " " : ""),
                                                            start + i * 0.5, start + i * 0.5 + 0.45)).ToList();
        return new LyricLine
        {
            Start = start, End = start + texts.Length * 0.5, Text = string.Concat(words.Select(w => w.Text)), WordTimed = true,
            Words = words,
        };
    }

    private static readonly IReadOnlySet<int> None = new HashSet<int>();

    [Fact]
    public void AnActionWordIsFoundUnderBooksNumberForItAtSixtyPercent()
    {
        var lines = new[] { Line(3, "we", "spin", "tonight") };
        var actions = BookLayer.ActionsOf(lines, WordAccentLists.Defaults, symbols: true, None, replaced: null);
        var accent = Assert.Single(Assert.Contains(0, actions));
        Assert.Equal(1, accent.Key);
        Assert.Equal(WordAction.Spin, accent.Value.Action);
        Assert.Equal(BookLayer.ActionShare, accent.Value.Share, 6);
        Assert.Equal(0.6, BookLayer.ActionShare);
    }

    [Fact]
    public void WordsWithoutTextAreNotCounted()
    {
        var lines = new[] { Line(3, "we", " ", "spin") };
        var actions = BookLayer.ActionsOf(lines, WordAccentLists.Defaults, symbols: true, None, replaced: null);
        Assert.Equal(WordAction.Spin, Assert.Contains(1, Assert.Contains(0, actions)).Action);
    }

    [Fact]
    public void LinesSetAsTheirReadingsOrNotWordTimedHaveNone()
    {
        var timed = Line(3, "we", "spin", "tonight");
        var lineTimed = Line(10, "we", "spin", "again") with { WordTimed = false };
        var replaced = new Dictionary<int, IReadOnlyList<LyricWord>> { [0] = [new LyricWord("wi", 3, 3.4)] };
        Assert.Empty(BookLayer.ActionsOf([timed, lineTimed], WordAccentLists.Defaults, symbols: true, None, replaced));
        Assert.Equal([0], BookLayer.ActionsOf([timed, lineTimed], WordAccentLists.Defaults, symbols: true, None, replaced: null).Keys);
    }

    [Fact]
    public void AChorusRepeatMovesGently()
    {
        var lines = new[] { Line(3, "we", "spin", "tonight") };
        var gentle = BookLayer.ActionsOf(lines, WordAccentLists.Defaults, symbols: true, new HashSet<int> { 0 }, replaced: null);
        Assert.True(gentle[0][1].Gentle);
    }
}
