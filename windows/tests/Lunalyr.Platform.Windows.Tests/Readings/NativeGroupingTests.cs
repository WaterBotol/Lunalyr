using System.Globalization;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Parsing;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Motion;

namespace Lunalyr.Platform.Windows.Tests.Readings;

/// <summary>
/// Ported from NativeGroupingTests.swift (the Mac's Test Build 149, fix/native-grouping c6ba42e3..7a3bf4d7): lines in
/// scripts other than the Latin alphabet group and arrive as a native reader expects: whole words, never a word cut apart
/// or its characters scattered. Uses Windows' own word breaker, as the layouts do; where it parts a line differently from
/// the Mac's NLTokenizer the test says so.
/// </summary>
public sealed class NativeGroupingTests
{
    private static readonly IWordBreaker Breaker = TestReadingServices.Windows.WordBreaker;

    private static List<LyricWord> Timed(IEnumerable<string> pieces, double step = 0.2) =>
        [.. pieces.Select((text, i) => new LyricWord(text, 1 + i * step, 1 + (i + 1) * step))];

    private static List<LyricWord> Characters(string text)
    {
        var pieces = new List<string>();
        var elements = StringInfo.GetTextElementEnumerator(text);
        while (elements.MoveNext())
        {
            var element = (string)elements.Current;
            if (!string.IsNullOrWhiteSpace(element)) pieces.Add(element);
        }
        return Timed(pieces);
    }

    // ---- Mosaic's letter-by-letter setting ----

    [Fact]
    public void MosaicSetsOnlyStandingAlphabetsLetterByLetter()
    {
        foreach (var word in new[] { "dreaming", "Ты", "αγάπη", "Người", "naïve", "don't", "café!" })
            Assert.True(MosaicGeometry.SetsLetters(word), word);
        foreach (var word in new[] { "未来", "ストロベリー", "사랑해", "เธอ", "ສະບາຍ", "မင်္ဂလာ", "ស្រលាញ់", "नमस्ते", "حبيبي", "שלום", "love未来" })
            Assert.False(MosaicGeometry.SetsLetters(word), word);
    }

    [Fact]
    public void MosaicKeepsAWholeWordInsideTheFrame()
    {
        Assert.Equal(1.1, MosaicGeometry.HugeWidth("dreaming", sway: 0.9));
        for (var sway = 0.0; sway <= 1.0001; sway += 0.1)
        {
            var width = MosaicGeometry.HugeWidth("ショートケーキを", sway);
            var centre = 0.5 + (sway - 0.5) * 0.24;
            Assert.True(centre - width / 2 >= -1e-9, $"{sway}");
            Assert.True(centre + width / 2 <= 1 + 1e-9, $"{sway}");
        }
    }

    [Fact]
    public void MosaicNeverPicksLettersForOtherScripts()
    {
        for (var run = 0; run < 200; run++)
        {
            Assert.NotEqual(MosaicGeometry.Letters, MosaicGeometry.Kind(7, run, "未来"));
            Assert.NotEqual(MosaicGeometry.Letters, MosaicGeometry.Kind(7, run, "사랑해"));
        }
        Assert.Contains(Enumerable.Range(0, 200), run => MosaicGeometry.Kind(7, run, "dreaming") == MosaicGeometry.Letters);
    }

    // ---- Stage runs cut only between words ----

    private static List<string> StageRuns(string text)
    {
        var words = Characters(text);
        return [.. StageRun.Make(words, LyricRuns.Glue(words, string.Concat(text.Where(c => !char.IsWhiteSpace(c)))), Breaker).Select(r => r.Text)];
    }

    [Fact]
    public void StageRunsKeepALongKatakanaWordWhole()
    {
        var runs = StageRuns("ストロベリーショートケーキを食べた");
        Assert.True(runs.Contains("ストロベリー"), string.Join(" | ", runs));
        Assert.True(runs.Any(run => run.StartsWith("ショートケーキ", StringComparison.Ordinal)), string.Join(" | ", runs));
    }

    [Fact]
    public void StageRunsKeepAKoreanWordWhole()
    {
        var words = Timed(["우", "리", "의", "사", "랑", "했", "었", "는", "데"]);
        var runs = StageRun.Make(words, LyricRuns.Glue(words, "우리의 사랑했었는데"), Breaker).Select(r => r.Text);
        Assert.Equal(["우리의", "사랑했었는데"], runs);
    }

    [Fact]
    public void StageRunsStillCutARunTheSystemCouldNotPart()
    {
        var runs = StageRun.Make(Timed(Enumerable.Repeat("ラ", 30)), [false, .. Enumerable.Repeat(true, 29)]);
        Assert.True(runs.Count > 1);
        Assert.All(runs, run => Assert.True(run.Text.Length <= StageRun.UnspacedWordLimit, run.Text));
    }

    // ---- A word of these scripts arrives whole ----

    [Fact]
    public void AKoreanWordArrivesWholeAndLightsAsItIsSung()
    {
        var run = StageRun.Make(Timed(["사", "랑", "해"], step: 0.4), [false, true, true])[0];
        Assert.Equal(0, StageRun.PartOpacity(2, run.Parts, 0.9)); // nothing before the word arrives
        // The rest of the word is there, faint, from its first syllable.
        Assert.Equal(StageRun.WaitingPart, StageRun.PartOpacity(2, run.Parts, 1.05), 9);
        Assert.Equal(1, StageRun.PartOpacity(2, run.Parts, 1.8 - 0.03 + StageMotion.SyllableFade), 6);
        var between = StageRun.PartOpacity(1, run.Parts, 1.45);
        Assert.True(between > StageRun.WaitingPart);
        Assert.True(between < 1);
    }

    [Fact]
    public void AJapaneseWordArrivesWhole()
    {
        var run = StageRun.Make(Timed(["未", "来"]), [false, true])[0];
        Assert.Equal(StageRun.WaitingPart, StageRun.PartOpacity(1, run.Parts, 1.0), 9);
        // A reading under it still fills in from clear.
        Assert.Equal(0, StageRun.PartOpacity(1, run.Parts, 1.0, waits: false));
    }

    [Fact]
    public void ALatinWordStillArrivesSyllableBySyllable()
    {
        var run = StageRun.Make(Timed(["beau", "ti", "ful"]), [false, true, true])[0];
        Assert.False(StageRun.ShowsWhole(run.Parts));
        Assert.Equal(0, StageRun.PartOpacity(1, run.Parts, 1.05));
    }

    // ---- Chinese words ----

    private static List<string> RollingLabels(string text, IWordBreaker? breaker = null)
    {
        var words = Characters(text);
        return LyricRuns.Labels(words, LyricRuns.SplittingWords(words, LyricRuns.Glue(words, text), breaker ?? Breaker, LyricRuns.Parting.Words));
    }

    /// <summary>A breaker that parts a text into the given tokens, as the Mac's NLTokenizer did.</summary>
    private sealed class TokensBreaker(params string[] tokens) : IWordBreaker
    {
        public IReadOnlyList<(int Start, int Length)> Words(string text)
        {
            var result = new List<(int, int)>();
            var at = 0;
            foreach (var token in tokens)
            {
                var found = text.IndexOf(token, at, StringComparison.Ordinal);
                if (found < 0) break;
                result.Add((found, token.Length));
                at = found + token.Length;
            }
            return result;
        }
    }

    [Fact]
    public void ChineseParticlesStayWithTheWordBefore() =>
        Assert.Equal(["我们", "一起", "走过", "春天的", "小路"], RollingLabels("我们一起走过春天的小路"));

    [Fact]
    public void ChineseSingleCharactersStayTogetherNotWithTheWordBefore()
    {
        Assert.Equal(["我爱你"], RollingLabels("我爱你"));
        Assert.Equal(["紅蓮華"], RollingLabels("紅蓮華", new TokensBreaker("紅", "蓮", "華")));
        // Windows' breaker reads 蓮華 as a word, so it stays apart from 紅.
        Assert.Equal(["紅", "蓮華"], RollingLabels("紅蓮華"));
        // The rule over the Mac's tokens (走过 小路 我 想 你): the single characters stay together, not with 小路.
        Assert.Equal(["走过", "小路", "我想你"], RollingLabels("走过小路我想你", new TokensBreaker("走过", "小路", "我", "想", "你")));
        // Windows' breaker takes 我想 as one word, so 你 stands alone; still never 小路我.
        Assert.Equal(["走过", "小路", "我想", "你"], RollingLabels("走过小路我想你"));
    }

    [Fact]
    public void ThaiSingleCharactersKeepTheirRule()
    {
        var words = Timed(["ฉัน", "รัก", "เธอ", "มาก", "กว่า", "ใคร"]);
        const string text = "ฉันรักเธอมากกว่าใคร";
        var labels = LyricRuns.Labels(words, LyricRuns.SplittingWords(words, LyricRuns.Glue(words, text), Breaker, LyricRuns.Parting.Words));
        Assert.Equal(text, string.Concat(labels));
        Assert.True(labels.Contains("มากกว่า"), string.Join(" | ", labels));
    }

    // ---- Emphasis ----

    [Fact]
    public void ReadingLengthCountsWideCharactersDouble()
    {
        Assert.Equal(4, LyricScript.ReadingLength("love"));
        Assert.Equal(4, LyricScript.ReadingLength("未来"));
        Assert.Equal(6, LyricScript.ReadingLength("사랑해"));
        Assert.Equal(6, LyricScript.ReadingLength("窓辺に、"));
        Assert.Equal(3, LyricScript.ReadingLength("เธอ"));
    }

    [Fact]
    public void LightWordsAreFunctionWordsInStagePhrasing()
    {
        foreach (var word in new[] { "我", "の", "나", "the" }) Assert.True(StagePhrases.IsFunctionWord(word), word);
        foreach (var word in new[] { "未来", "사랑", "夢" }) Assert.False(StagePhrases.IsFunctionWord(word), word);
    }

    [Fact]
    public void AStagePhraseLeansOnTheLongerUnspacedWord()
    {
        var runs = StageRun.Make(Timed(["夢", "未来"], step: 0.3), [false, false]);
        var phrasing = StagePhrases.Phrasing(runs, lineTimed: false);
        Assert.Equal(1, phrasing.Phrases[0].Focal);
    }

    // Windows' own: the same light words are minor in Scattered and fillers in Spoken.
    [Fact]
    public void LightWordsAreSetSmallInScatteredAndSpoken()
    {
        Assert.True(EditorialSetting.IsFunctionWord("の"));
        Assert.False(EditorialSetting.IsFunctionWord("夢"));
        Assert.True(RollingWords.IsFiller("나"));
        Assert.True(RollingWords.IsHero(new LyricWord("思い出", 0, 0.3)));
        Assert.False(RollingWords.IsHero(new LyricWord("未来", 0, 0.3)));
        // A single kanji held long is a word of its own; a held particle is not.
        Assert.True(EditorialSetting.Held(new LyricWord("愛", 0, 2), average: 0.5) > 0);
        Assert.Equal(0, EditorialSetting.Held(new LyricWord("の", 0, 2), average: 0.5));
    }

    // ---- Scattered and Echo part a long run ----

    [Fact]
    public void OnlyALongUnspacedRunIsParted()
    {
        var shortLine = Characters("君の名は");
        var shortGlue = LyricRuns.Glue(shortLine, "君の名は");
        Assert.Equal(shortGlue, LyricRuns.SplittingWords(shortLine, shortGlue, Breaker, LyricRuns.Parting.Words, LyricRuns.LongRun));
        var longLine = Characters("窓辺に座って海を見ていた");
        var parted = LyricRuns.SplittingWords(longLine, LyricRuns.Glue(longLine, "窓辺に座って海を見ていた"), Breaker,
                                              LyricRuns.Parting.Words, LyricRuns.LongRun);
        Assert.Equal(["窓辺に", "座って", "海を", "見ていた"], LyricRuns.Labels(longLine, parted));
    }

    [Fact]
    public void ScatteredAndEchoPartLongRunsOnly()
    {
        Assert.True(CompositionKind.Scattered.PartsLongRuns());
        Assert.True(CompositionKind.Echo.PartsLongRuns());
        Assert.True(CompositionKind.Constellation.HasConnections());
        foreach (var kind in new[] { CompositionKind.Spoken, CompositionKind.Cascade, CompositionKind.Cutout, CompositionKind.Hinge,
                                     CompositionKind.Portal, CompositionKind.Mosaic, CompositionKind.Torque, CompositionKind.Fable,
                                     CompositionKind.Constellation, CompositionKind.Road, CompositionKind.Book })
            Assert.False(kind.PartsLongRuns(), kind.ToString());
    }
}
