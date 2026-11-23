using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Platform.Readings;

namespace Lunalyr.Platform.Windows.Tests.Readings;

/// <summary>
/// The Mac's MandarinReadingTests: pinyin read in context, not one character at a time. The Mac reads a character in
/// its word with Apple's word tokenizer, which has no Windows counterpart; those tests run here over a stub giving the
/// Mac's words and their readings (reconstructed from the Mac's expected outputs), with Windows' ICU for the rest.
/// What Windows itself gives is pinned below them.
/// </summary>
public class MandarinReadingTests
{
    /// <summary>Apple's tokenizer as the Mac's tests see it: each word with its unspaced reading.</summary>
    private sealed class MacTokens(params (string Word, string Latin)[] words) : IMandarinTokenizer
    {
        public IReadOnlyList<MandarinToken> Tokenize(string text)
        {
            var result = new List<MandarinToken>();
            var at = 0;
            foreach (var (word, latin) in words)
            {
                var found = text.IndexOf(word, at, StringComparison.Ordinal);
                if (found < 0) continue;
                result.Add(new MandarinToken(found, word.Length, latin));
                at = found + word.Length;
            }
            return result;
        }
    }

    private static readonly ReadingServices Mac = TestReadingServices.Windows with
    {
        MandarinTokenizer = new MacTokens(
            ("躺", "tǎng"), ("在", "zài"), ("地上", "dìshàng"), ("银行", "yínháng"), ("我", "wǒ"), ("了解", "liǎojiě"),
            ("长大", "zhǎngdà"), ("了", "le"), ("一起", "yīqǐ"), ("一个", "yīgè"), ("人", "rén"), ("不是", "bùshì"),
            ("不要", "bùyào"), ("统一", "tǒngyī"), ("十一", "shíyī"), ("爱", "ài"), ("你", "nǐ")),
    };

    private static string Read(string text, ReadingServices services) =>
        new LyricRomanizer(services).Romanize(text, RomanizationLanguage.Mandarin, toneMarks: true);

    private static string Read(string text) => Read(text, Mac);

    private static string ReadOnWindows(string text) => Read(text, TestReadingServices.Windows);

    // Ported from MandarinReadingTests.swift: testACharacterTakesItsWordsReading
    [Fact]
    public void ACharacterTakesItsWordsReading()
    {
        Assert.Equal("tǎng zài dì shàng", Read("躺在地上")); // not de shàng
        Assert.Equal("yín háng", Read("银行"));
        Assert.Equal("wǒ liǎo jiě", Read("我了解"));
        Assert.Equal("zhǎng dà le", Read("长大了"));
    }

    // Ported from MandarinReadingTests.swift: testOneAndNotChangeTone
    [Fact]
    public void OneAndNotChangeTone()
    {
        Assert.Equal("yì qǐ", Read("一起"));
        Assert.Equal("yí gè rén", Read("一个人"));
        Assert.Equal("bú shì", Read("不是"));
        Assert.Equal("bú yào", Read("不要"));
        Assert.Equal("tǒng yī", Read("统一")); // last in its word, 一 keeps its tone
        Assert.Equal("shí yī", Read("十一")); // a number keeps it
    }

    // Ported from MandarinReadingTests.swift: testPunctuationAndLatinStay
    [Fact]
    public void PunctuationAndLatinStay() => Assert.Equal("Baby, wǒ ài nǐ", Read("Baby，我爱你"));

    // Ported from MandarinReadingTests.swift: testAWordsReadingIsCutIntoOneSyllablePerCharacter
    [Fact]
    public void AWordsReadingIsCutIntoOneSyllablePerCharacter()
    {
        Assert.Equal(["dì", "shàng"], MandarinReading.Split("dìshàng", 2));
        Assert.Equal(["xī", "an"], MandarinReading.Split("xīan", 2));
        Assert.Equal(["xiān"], MandarinReading.Split("xiān", 1));
        Assert.Equal(["zhōng", "guó"], MandarinReading.Split("zhōngguó", 2));
        Assert.Null(MandarinReading.Split("dìshàng", 6));
    }

    // Ported from MandarinReadingTests.swift: testEachTimedCharacterGetsItsSyllable
    [Fact]
    public void EachTimedCharacterGetsItsSyllable()
    {
        var syllables = MandarinReading.Syllables("躺在地上", Mac);
        Assert.Equal("dì", MandarinReading.Reading("地", 2, syllables, Mac));
        Assert.Equal("shàng", MandarinReading.Reading("上", 3, syllables, Mac));
    }

    /// <summary>Windows has no reader of words in context: ICU finds the words but reads each character on its own,
    /// so only the tone changes of 一 and 不 come through.</summary>
    [Fact]
    public void WindowsReadsEachCharacterOnItsOwnButChangesTheToneOfOneAndNot()
    {
        Assert.Null(TestReadingServices.Windows.MandarinTokenizer);
        // ICU's breaks find 地上 as one word (and 我想, which Apple's tokenizer parts) ...
        var breaker = IcuWordBreaker.TryCreate()!;
        Assert.Equal([(0, 2), (2, 2)], breaker.Words("躺在地上"));
        Assert.Equal([(0, 2), (2, 2), (4, 2), (6, 1)], breaker.Words("走过小路我想你"));
        // ... but its Han-Latin reads the word a character at a time.
        Assert.Equal("de shàng", IcuTransliterator.TryCreate()!.MandarinToLatin("地上"));
        // Mac: tǎng zài dì shàng, yín háng, wǒ liǎo jiě.
        Assert.Equal("tǎng zài de shàng", ReadOnWindows("躺在地上"));
        Assert.Equal("yín xíng", ReadOnWindows("银行"));
        Assert.Equal("wǒ le jiě", ReadOnWindows("我了解"));
        var syllables = MandarinReading.Syllables("躺在地上", TestReadingServices.Windows);
        Assert.Equal("de", MandarinReading.Reading("地", 2, syllables, TestReadingServices.Windows)); // Mac: dì
        // The rest is as on the Mac.
        Assert.Equal("zhǎng dà le", ReadOnWindows("长大了"));
        Assert.Equal("yì qǐ", ReadOnWindows("一起"));
        Assert.Equal("yí gè rén", ReadOnWindows("一个人"));
        Assert.Equal("bú shì", ReadOnWindows("不是"));
        Assert.Equal("bú yào", ReadOnWindows("不要"));
        Assert.Equal("tǒng yī", ReadOnWindows("统一"));
        Assert.Equal("shí yī", ReadOnWindows("十一"));
        Assert.Equal("Baby, wǒ ài nǐ", ReadOnWindows("Baby，我爱你"));
    }

    // Windows' own: punctuation after a syllable sits against it, and full-width punctuation is followed by a space, as
    // the whole-line reading read before (the Mac's reading spaces every syllable: "nǐ hǎo ,Baby").
    [Fact]
    public void PunctuationSitsAgainstTheSyllableBeforeIt()
    {
        Assert.Equal("wǒ ài nǐ, nǐ ài wǒ", ReadOnWindows("我爱你，你爱我"));
        Assert.Equal("nǐ hǎo, Baby", ReadOnWindows("你好，Baby"));
        Assert.Equal("nǐ hǎo!", ReadOnWindows("你好！"));
        Assert.Equal("nǐ Baby", ReadOnWindows("你Baby"));
        Assert.Equal("nǐ hǎo, wǒ", ReadOnWindows("你好, 我"));
        // An opening bracket or quote sits against what follows it (the Mac's 9bff35f2).
        Assert.Equal("wǒ shuō nǐ hǎo, hǎo", ReadOnWindows("我说「你好」，好"));
        Assert.Equal("wǒ shuō (nǐ hǎo)", ReadOnWindows("我说(你好)"));
    }
}
