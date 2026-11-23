using System.Collections.Frozen;
using System.Globalization;
using System.Text;

namespace Lunalyr.Core.Lyrics.Readings;

/// <summary>
/// One word of a Mandarin tokenizer's segmentation: its UTF-16 range in the string given, and its reading in pinyin
/// with tone marks as the Mac's <c>CFStringTokenizer</c> ("zh-Hans") gives it, unspaced (地上 dìshàng). Null when the
/// tokenizer has no reading for it.
/// </summary>
public readonly record struct MandarinToken(int Location, int Length, string? Latin);

/// <summary>
/// Segments Mandarin text into words and reads each word whole, so a character takes its reading in that word (地上
/// dìshàng, 银行 yínháng). The Mac uses <c>CFStringTokenizer</c> with the "zh-Hans" locale and its Latin
/// transcription. Windows has no such reader: ICU's word breaks find the words (地上 is one) but ICU's Han-Latin reads
/// them a character at a time (de shàng), so there is no Windows implementation and every character takes its own
/// reading.
/// </summary>
public interface IMandarinTokenizer
{
    /// <summary>The words of <paramref name="text"/>, in order. Text no word covers may be left out.</summary>
    IReadOnlyList<MandarinToken> Tokenize(string text);
}

/// <summary>
/// Mandarin pinyin read in context. A word tokenizer that knows a character's reading in its word (地上 dìshàng, 银行
/// yínháng, 了解 liǎojiě, 觉得 juéde), where reading one character at a time takes the commonest (de shàng, yín xíng),
/// gives its reading of a word unspaced, so it is cut back into one syllable per character; a word it cannot cut, or
/// reads with no Latin, falls back to the character-by-character reading, as does every character where there is no
/// such tokenizer (Windows). The tone changes of 一 and 不 are applied (一起 yìqǐ, 一个 yígè, 不是 búshì).
/// Ported from the Mac's MandarinReading.swift.
/// </summary>
public static class MandarinReading
{
    /// <summary>Pinyin for each Han character of <paramref name="text"/>, by its UTF-16 offset.</summary>
    public static Dictionary<int, string> Syllables(string text, ReadingServices services)
    {
        var result = new Dictionary<int, string>();
        if (text.Length == 0) return result;
        if (services.MandarinTokenizer is { } tokenizer)
        {
            foreach (var token in tokenizer.Tokenize(text))
            {
                if (token.Length <= 0 || token.Location < 0 || token.Location + token.Length > text.Length) continue;
                var characters = Han(text, token.Location, token.Length);
                if (characters.Count == 0) continue;
                var parts = token.Latin is { } latin ? Split(latin.ToLowerInvariant(), characters.Count) : null;
                for (var index = 0; index < characters.Count; index++)
                {
                    if ((parts?[index] ?? Single(characters[index].Text, services)) is { } part) result[characters[index].Offset] = part;
                }
            }
        }
        // Characters no word covers, and every character where there is no tokenizer, are read on their own.
        foreach (var character in Han(text, 0, text.Length))
        {
            if (!result.ContainsKey(character.Offset) && Single(character.Text, services) is { } single)
            {
                result[character.Offset] = single;
            }
        }
        ApplyToneChanges(result, text);
        return result;
    }

    /// <summary><paramref name="word"/>, found at <paramref name="location"/> in the line, with each Han character
    /// replaced by its syllable and the syllables spaced apart.</summary>
    public static string Reading(string word, int location, IReadOnlyDictionary<int, string> syllables, ReadingServices services)
    {
        // Syllables are spaced apart. Punctuation sits against the syllable before it, and full-width punctuation, which
        // carries its own space in Chinese, is followed by one ("我爱你，你爱我" reads "wǒ ài nǐ, nǐ ài wǒ", "你好，Baby"
        // "nǐ hǎo, Baby"), as the whole-line reading read before (Windows' own: the Mac's spaced every syllable). An
        // opening bracket or quote sits against what follows it ("我说「你好」，好" reads "wǒ shuō nǐ hǎo, hǎo" once 「」 are
        // dropped; the Mac's 9bff35f2).
        var result = new StringBuilder();
        var offset = location;
        var spaceNext = false;
        var opened = false;
        foreach (var grapheme in ReadingText.Graphemes(word))
        {
            if (ReadingText.IsIdeographic(grapheme.First)
                && (syllables.TryGetValue(offset, out var known) ? known : Single(grapheme.Text, services)) is { } syllable)
            {
                if (result.Length > 0 && result[^1] != ' ' && !opened) result.Append(' ');
                result.Append(syllable);
                spaceNext = true;
                opened = false;
            }
            else if (char.IsWhiteSpace(grapheme.Text[0]))
            {
                result.Append(grapheme.Text);
                spaceNext = false;
                opened = false;
            }
            else if (char.GetUnicodeCategory(grapheme.Text, 0) is UnicodeCategory.OpenPunctuation or UnicodeCategory.InitialQuotePunctuation)
            {
                if (result.Length > 0 && result[^1] != ' ' && !opened) result.Append(' ');
                result.Append(grapheme.Text);
                spaceNext = false;
                opened = true;
            }
            else
            {
                var punctuation = !char.IsLetterOrDigit(grapheme.Text, 0);
                if (spaceNext && !punctuation && !opened) result.Append(' ');
                result.Append(grapheme.Text);
                spaceNext = punctuation && grapheme.First.Value > 0x2E7F; // CJK and full-width punctuation
                opened = false;
            }
            offset += grapheme.Length;
        }
        return result.ToString().Trim().Replace("  ", " ", StringComparison.Ordinal);
    }

    private readonly record struct Character(int Offset, string Text);

    private static List<Character> Han(string text, int start, int length)
    {
        var found = new List<Character>();
        foreach (var grapheme in ReadingText.Graphemes(text.Substring(start, length)))
        {
            if (ReadingText.IsIdeographic(grapheme.First)) found.Add(new Character(start + grapheme.Offset, grapheme.Text));
        }
        return found;
    }

    /// <summary>A character's own reading; null without a transliterator (<see cref="ReadingServices.Basic"/>), where
    /// Han is not read and stays as written (the Mac always has one).</summary>
    private static string? Single(string character, ReadingServices services) =>
        services.MandarinToLatin(character)?.ToLowerInvariant();

    /// <summary><paramref name="reading"/> cut into exactly <paramref name="count"/> pinyin syllables, keeping its tone
    /// marks; null when it cannot be.</summary>
    public static List<string>? Split(string reading, int count)
    {
        var letters = ReadingText.Graphemes(reading.Normalize(NormalizationForm.FormC))
            .Select(grapheme => grapheme.Text)
            .Where(letter => !(letter.Length == 1 && (char.IsWhiteSpace(letter[0]) || letter[0] is '\'' or '’')))
            .ToList();
        if (count <= 0 || letters.Count == 0) return null;
        if (count == 1) return [string.Concat(letters)];
        var plain = letters.Select(letter => ReadingText.StripDiacritics(letter).ToLowerInvariant()).ToList();
        var memo = new Dictionary<(int From, int Left), List<string>?>();
        List<string>? Cut(int from, int left)
        {
            if (left == 0) return from == letters.Count ? [] : null;
            if (memo.TryGetValue((from, left), out var known)) return known;
            List<string>? answer = null;
            // Longest syllable first: xian before xi + an.
            for (var end = Math.Min(letters.Count, from + 6); end > from; end--)
            {
                if (!Inventory.Contains(string.Concat(plain.Skip(from).Take(end - from)))) continue;
                if (Cut(end, left - 1) is not { } rest) continue;
                answer = [string.Concat(letters.Skip(from).Take(end - from)), .. rest];
                break;
            }
            memo[(from, left)] = answer;
            return answer;
        }
        return Cut(0, count);
    }

    private static readonly FrozenSet<char> Numerals = "〇零一二三四五六七八九十百千万亿两第".ToFrozenSet();

    /// <summary>一 reads yí before a fourth tone and yì before the others, except in numbers; 不 reads bú before a
    /// fourth tone. Each change follows the next character's own tone (the Mac reads the syllables as it changes them,
    /// in no set order; here they are read from a copy, in order, so the result never depends on the order).</summary>
    private static void ApplyToneChanges(Dictionary<int, string> syllables, string text)
    {
        char? CharacterAt(int offset) => offset >= 0 && offset < text.Length ? text[offset] : null;
        var original = new Dictionary<int, string>(syllables);
        foreach (var (offset, syllable) in original.OrderBy(pair => pair.Key))
        {
            if (CharacterAt(offset) is not ('一' or '不') || !original.TryGetValue(offset + 1, out var next)) continue;
            if (text[offset] == '一')
            {
                var around = new[] { CharacterAt(offset - 1), CharacterAt(offset + 1) };
                if (syllable != "yī" || around.Any(character => character is { } c && Numerals.Contains(c))) continue;
                switch (Tone(next))
                {
                    case 4: syllables[offset] = "yí"; break;
                    case 1 or 2 or 3: syllables[offset] = "yì"; break;
                }
            }
            else if (syllable == "bù" && Tone(next) == 4)
            {
                syllables[offset] = "bú";
            }
        }
    }

    public static int Tone(string syllable)
    {
        foreach (var character in syllable.Normalize(NormalizationForm.FormC))
        {
            if ("āēīōūǖ".Contains(character)) return 1;
            if ("áéíóúǘ".Contains(character)) return 2;
            if ("ǎěǐǒǔǚ".Contains(character)) return 3;
            if ("àèìòùǜ".Contains(character)) return 4;
        }
        return 0;
    }

    /// <summary>Every pinyin syllable, without tone marks (ü written u), as ICU's Han-Latin gives them.</summary>
    public static readonly FrozenSet<string> Inventory = (
        "a ai an ang ao ba bai ban bang bao bei ben beng bi bian biao bie bin bing bo bu ca cai can cang cao " +
        "ce cen ceng cha chai chan chang chao che chen cheng chi chong chou chu chua chuai chuan chuang chui " +
        "chun chuo ci cong cou cu cuan cui cun cuo da dai dan dang dao de den deng di dia dian diao die ding " +
        "diu dong dou du duan dui dun duo e ei en eng er fa fan fang fei fen feng fiao fo fou fu ga gai gan " +
        "gang gao ge gei gen geng gong gou gu gua guai guan guang gui gun guo ha hai han hang hao he hei hen " +
        "heng hm hong hou hu hua huai huan huang hui hun huo ji jia jian jiang jiao jie jin jing jiong jiu ju " +
        "juan jue jun ka kai kan kang kao ke kei ken keng kong kou ku kua kuai kuan kuang kui kun kuo la lai " +
        "lan lang lao le lei leng li lia lian liang liao lie lin ling liu lo long lou lu luan lue lun luo m " +
        "ma mai man mang mao me mei men meng mi mian miao mie min ming miu mo mou mu na nai nan nang nao ne " +
        "nei nen neng ng ni nian niang niao nie nin ning niu nong nou nu nuan nue nun nuo o ou pa pai pan " +
        "pang pao pei pen peng pi pian piao pie pin ping po pou pu qi qia qian qiang qiao qie qin qing qiong " +
        "qiu qu quan que qun ran rang rao re ren reng ri rong rou ru rua ruan rui run ruo sa sai san sang sao " +
        "se sen seng sha shai shan shang shao she shei shen sheng shi shou shu shua shuai shuan shuang shui " +
        "shun shuo si song sou su suan sui sun suo ta tai tan tang tao te teng ti tian tiao tie ting tong tou " +
        "tu tuan tui tun tuo wa wai wan wang wei wen weng wo wu xi xia xian xiang xiao xie xin xing xiong xiu " +
        "xu xuan xue xun ya yan yang yao ye yi yin ying yo yong you yu yuan yue yun za zai zan zang zao ze " +
        "zei zen zeng zha zhai zhan zhang zhao zhe zhen zheng zhi zhong zhou zhu zhua zhuai zhuan zhuang zhui " +
        "zhun zhuo zi zong zou zu zuan zui zun zuo "
    ).Split(' ', StringSplitOptions.RemoveEmptyEntries).ToFrozenSet(StringComparer.Ordinal);
}
