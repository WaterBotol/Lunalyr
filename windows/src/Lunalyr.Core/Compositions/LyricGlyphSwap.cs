// Accented letters a pixel face lacks, written plainly: the Mac's LyricGlyphSwap (f90d10d), Lunalyr's own lines. A face
// with only A–Z and a–z (Minecrafter) drew the "é" of "Supré" from a fallback face, a thin system letter beside the pixel
// capitals (the owner, 21 Nov 2026). The renderer asks DirectWrite which characters the lyric face covers.

using System.Globalization;
using System.Text;
using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Compositions;

/// <summary>
/// Accented letters the lyric face has no glyph for, written as the plain letters it has. The face's own letters are
/// always kept; a letter whose plain form it lacks too keeps its fallback, as does everything that is not a letter.
/// </summary>
/// <param name="covers">Whether every face of the lyric type (its regular and heavy cuts) has a glyph for a code point.</param>
public sealed class LyricGlyphSwap(Func<int, bool> covers)
{
    /// <summary>
    /// Accented Latin letters: Western, Central European and Turkish ones, romaji's macrons, Vietnamese's commonest.
    /// </summary>
    public const string Accented = "àáâãäåçèéêëìíîïñòóôõöøùúûüýÿßæœāăąćčďđēęěğīıłńňőřśşšťūůűźżž"
        + "ÀÁÂÃÄÅÇÈÉÊËÌÍÎÏÑÒÓÔÕÖØÙÚÛÜÝŸÆŒĀĂĄĆČĎĐĒĘĚĞĪİŁŃŇŐŘŚŞŠŤŪŮŰŹŻŽ";

    /// <summary>Letters with no accent to drop that are still written out plainly.</summary>
    private static readonly Dictionary<string, string> Spelled = new(StringComparer.Ordinal)
    {
        ["ß"] = "ss", ["ẞ"] = "SS", ["æ"] = "ae", ["Æ"] = "AE", ["œ"] = "oe", ["Œ"] = "OE", ["ı"] = "i", ["İ"] = "I",
        ["ø"] = "o", ["Ø"] = "O", ["đ"] = "d", ["Đ"] = "D", ["ł"] = "l", ["Ł"] = "L",
    };

    /// <summary>
    /// The swap for <paramref name="faces"/> (the regular and heavy cuts, each as whether it covers a code point), or null
    /// for a face with accents: one that has most of the accented Latin letters a lyric is likely to hold. A text face
    /// missing a rare one keeps the fallback for it; only a face without accents, such as a pixel face, has its letters
    /// written plainly.
    /// </summary>
    public static LyricGlyphSwap? Make(IReadOnlyList<Func<int, bool>> faces)
    {
        ArgumentNullException.ThrowIfNull(faces);
        if (faces.Count == 0) return null;
        bool Covered(int code)
        {
            foreach (var face in faces)
                if (!face(code)) return false;
            return true;
        }
        int has = 0, count = 0;
        foreach (var rune in Accented.EnumerateRunes())
        {
            count++;
            if (Covered(rune.Value)) has++;
        }
        return has < count * 0.5 ? new LyricGlyphSwap(Covered) : null;
    }

    private bool AllCovered(string text)
    {
        foreach (var rune in text.EnumerateRunes())
            if (!covers(rune.Value)) return false;
        return true;
    }

    /// <summary><paramref name="text"/> with each letter the face lacks written as its plain form, when the face has that.</summary>
    public string Text(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        if (AllCovered(text)) return text;
        var result = new StringBuilder(text.Length);
        var elements = StringInfo.GetTextElementEnumerator(text);
        while (elements.MoveNext()) result.Append(Swapped(elements.GetTextElement()));
        return result.ToString();
    }

    /// <summary>One character (a grapheme cluster, as Swift's <c>Character</c>), swapped when it can be.</summary>
    private string Swapped(string own)
    {
        if (!Rune.TryGetRuneAt(own, 0, out var first) || !Rune.IsLetter(first) || AllCovered(own)) return own;
        var plain = Spelled.TryGetValue(own, out var spelled) ? spelled : Folded(own);
        if (plain == own || plain.Length == 0 || !AllCovered(plain)) return own;
        return plain;
    }

    /// <summary>
    /// <paramref name="text"/> without its diacritics (Foundation's diacritic-insensitive folding): decomposed, its
    /// non-spacing marks dropped, composed again.
    /// </summary>
    private static string Folded(string text)
    {
        var decomposed = text.Normalize(NormalizationForm.FormD);
        var kept = new StringBuilder(decomposed.Length);
        foreach (var c in decomposed)
            if (CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark) kept.Append(c);
        return kept.ToString().Normalize(NormalizationForm.FormC);
    }

    /// <summary>The words with their text swapped; each word's timing is kept.</summary>
    public IReadOnlyList<LyricWord> Words(IReadOnlyList<LyricWord> words)
    {
        ArgumentNullException.ThrowIfNull(words);
        var swapped = new LyricWord[words.Count];
        var changed = false;
        for (var i = 0; i < words.Count; i++)
        {
            var text = Text(words[i].Text);
            changed |= !ReferenceEquals(text, words[i].Text);
            swapped[i] = ReferenceEquals(text, words[i].Text) ? words[i] : words[i] with { Text = text };
        }
        return changed ? swapped : words;
    }

    /// <summary>The line's text, words, reading and translation swapped; its timing is kept.</summary>
    public LyricLine Line(LyricLine line)
    {
        ArgumentNullException.ThrowIfNull(line);
        var text = Text(line.Text);
        var words = Words(line.Words);
        var reading = line.Romanization is { } r ? Text(r) : null;
        var translation = line.Translation is { } t ? Text(t) : null;
        if (ReferenceEquals(text, line.Text) && ReferenceEquals(words, line.Words) && ReferenceEquals(reading, line.Romanization)
            && ReferenceEquals(translation, line.Translation))
            return line;
        return line with { Text = text, Words = words, Romanization = reading, Translation = translation };
    }
}
