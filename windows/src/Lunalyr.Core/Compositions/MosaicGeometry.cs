// Mosaic's geometry: the original Mosaic, as the Mac shipped it up to 2.0.2 (StageLyricStyles.swift; Lunalyr's own
// code, no line from the Verso import, ported as it is). The owner preferred it to the Build 88/90 rework (14 Nov 2026),
// so this is Windows' Mosaic from before that rework, unchanged.

using System.Globalization;
using System.Text;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions;

/// <summary>Mosaic: each word set a different way as it arrives, shrinking into a small stack above.</summary>
public static class MosaicGeometry
{
    /// <summary>The word is set huge, cut off by the stage's edge, with a star beside it.</summary>
    public const int Huge = 0;
    /// <summary>The word is set on a colour bar across a pale panel.</summary>
    public const int Bar = 1;
    /// <summary>The word is set letter by letter on jumping baselines.</summary>
    public const int Letters = 2;

    /// <summary>
    /// How run <paramref name="run"/> of a line seeded <paramref name="seed"/> is set: the Mac's chance. Letter by letter
    /// is the third kind, for the standing alphabets only (<see cref="SetsLetters"/>); a word of any other script is set
    /// huge or on a bar (the Mac's Test Build 149). A word whose glyphs still can't be drawn one at a time (combining
    /// marks) is set huge.
    /// </summary>
    public static int Kind(long seed, int run, string text)
    {
        var count = SetsLetters(text) ? 3 : 2;
        var kind = (int)(StageShared.Chance(seed, run, 20) * count) % count;
        return kind == Letters && (ScriptDirection.IsRightToLeft(text) || !ScriptDirection.AllowsGlyphMotion(text)) ? Huge : kind;
    }

    /// <summary>
    /// Whether Mosaic may set a word letter by letter on jumping baselines. Only an alphabet whose letters stand on their
    /// own, left to right (Latin, Greek, Cyrillic): a kanji, kana or Hangul block is not a letter of a word, and tilting
    /// each one apart on its own beat, with no regard for when it is sung, reads as noise to a native reader. Thai, Lao,
    /// Myanmar, Khmer and the Indic scripts stack vowels and marks on their consonants, Arabic and Hebrew join and run
    /// right to left: set one character to a view, each would be broken (the Mac's mosaicSetsLetters). Swift's
    /// isAlphabetic is read here as a letter, a letter number or a combining mark.
    /// </summary>
    public static bool SetsLetters(string text)
    {
        foreach (var rune in (text ?? "").EnumerateRunes())
        {
            var alphabetic = Rune.IsLetter(rune) || Rune.GetUnicodeCategory(rune) is UnicodeCategory.LetterNumber
                or UnicodeCategory.NonSpacingMark or UnicodeCategory.SpacingCombiningMark;
            if (alphabetic && !IsStandingLetter(rune.Value)) return false;
        }
        return true;
    }

    /// <summary>Latin, Greek and Cyrillic, with their extensions (Vietnamese's stacked vowels are precomposed in Latin
    /// Extended Additional).</summary>
    private static bool IsStandingLetter(int v) =>
        v is <= 0x052F or >= 0x1D00 and <= 0x1FFF or >= 0x2C60 and <= 0x2C7F or >= 0xA720 and <= 0xA7FF or >= 0xAB30 and <= 0xAB6F;

    /// <summary>
    /// How wide, in stage widths, the huge setting may run. A word of the alphabets may run off the edge: its letters
    /// still read. A whole word of the other scripts would lose a character that way, so it stays inside the frame
    /// wherever its sway (the place's <c>Chance(seed, run, 21)</c>) set it down (the Mac's mosaicHugeWidth).
    /// </summary>
    public static double HugeWidth(string text, double sway) =>
        SetsLetters(text) ? 1.1 : 0.94 - 2 * Math.Abs(sway - 0.5) * 0.24;

    /// <summary>The huge setting's smallest scale: a whole word of the other scripts may shrink further to fit.</summary>
    public static double HugeMinimumScale(string text) => SetsLetters(text) ? 0.5 : StageWordFit.Floor;

    /// <summary>The size the small stack sets its words at.</summary>
    public static double SmallSize(double unit) => unit * 0.6;

    /// <summary>How far apart the stack sets its rows: a word, and its reading when the line has readings.</summary>
    public static double StackStep(double unit, bool readings, double point = 1) =>
        unit * 0.85 + (readings ? StageShared.ReadingSlot(SmallSize(unit), point: point) : 0);

    /// <summary>One continuous path for word <paramref name="index"/>: where it landed, gliding into the stack by its rank.</summary>
    public static PointD Place(int index, double rank, long seed, double step, StageRect bounds)
    {
        var settle = StageShared.Glide(Math.Min(rank, 1.2) / 1.2);
        var sway = (StageShared.Chance(seed, index, 21) - 0.5) * 0.24 * bounds.Width;
        var home = new PointD(bounds.MidX + sway, bounds.MidY + (StageShared.Chance(seed, index, 22) - 0.5) * 0.16 * bounds.Height);
        var slot = Math.Min(3, Math.Max(rank, 1));
        var stack = new PointD(bounds.MidX - bounds.Width * 0.2 + index % 2 * bounds.Width * 0.04,
                               bounds.MinY + bounds.Height * 0.12 + (slot - 1) * step);
        return new PointD(home.X + (stack.X - home.X) * settle, home.Y + (stack.Y - home.Y) * settle);
    }
}
