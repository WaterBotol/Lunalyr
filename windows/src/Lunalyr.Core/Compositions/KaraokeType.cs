// Karaoke type, in one place: ported from the Mac's KaraokeType.swift (bcd5dcc, 6d50ea5, f108514; Lunalyr's own lines).
// Every text style karaoke draws comes from these tokens: the faces (by role, cascaded by the song's script), the sizes
// (shares of the layer's height, or of a line's size), and the finish every karaoke line is painted with. The owner
// picked option A, "Rounded, soft shadow" (30 Nov 2026): no outline, the letters lifted by a soft drop shadow alone.
//
// Faces on Windows (the owner, 7 Dec 2026: "Bundle a free rounded font"): SF Pro Rounded and Hiragino Maru Gothic are
// Apple's, so the bundled M PLUS Rounded 1c (SIL OFL 1.1) sets both Latin and Japanese, as the two did; Korean takes
// Malgun Gothic and Chinese Microsoft YaHei or JhengHei, Windows' own, each first in the cascade for a song in that
// language. M PLUS Rounded 1c ships heavy cuts, so nothing is thickened (the Mac thickened Hiragino Maru's one weight).
// Without the bundled file the faces fall back to Segoe UI Variable Display with Yu Gothic UI.

using Lunalyr.Core.Lyrics.Ranking;

namespace Lunalyr.Core.Compositions;

/// <summary>Karaoke's type tokens (the Mac's <c>KaraokeType</c>).</summary>
public static class KaraokeType
{
    /// <summary>What a piece of text is, which decides its face.</summary>
    public enum Role
    {
        /// <summary>The line being sung (and its backing words, the countdown's numbers and the title).</summary>
        Lyric,
        /// <summary>A romanisation under its line.</summary>
        Reading,
        /// <summary>A translation under its line.</summary>
        Translation,
    }

    /// <summary>The script a song is written in, which decides which East Asian face comes first in the cascade.</summary>
    public enum Script
    {
        Latin,
        Japanese,
        Korean,
        SimplifiedChinese,
        TraditionalChinese,
    }

    /// <summary>A face: its family and weight (DirectWrite's 100–950), and the families cascaded after it, in order.</summary>
    public sealed record Face(string Family, int Weight, IReadOnlyList<string> Cascade);

    /// <summary>
    /// The bundled rounded family (M PLUS Rounded 1c), standing in for SF Pro Rounded and Hiragino Maru Gothic: the name its
    /// files give their family, which Google Fonts lists as "M PLUS Rounded 1c".
    /// </summary>
    public const string RoundedFamily = "Rounded Mplus 1c";

    /// <summary>The faces used when the bundled family is missing.</summary>
    public const string FallbackFamily = "Segoe UI Variable Display", FallbackJapanese = "Yu Gothic UI";

    public const string Korean = "Malgun Gothic", SimplifiedChinese = "Microsoft YaHei", TraditionalChinese = "Microsoft JhengHei";

    /// <summary>Each role's weight: Heavy (800) for the lines, Bold for the romanisation and the translation (the Mac's Rounded Heavy, Bold, Semibold; the bundle has no Semibold).</summary>
    public static int Weight(Role role) => role == Role.Lyric ? 800 : 700;

    /// <summary>
    /// <paramref name="role"/>'s face for a song in <paramref name="script"/>: the rounded family (or its stand-in when
    /// <paramref name="bundled"/> is false), with the East Asian faces after it, the song's own language first.
    /// </summary>
    public static Face FaceFor(Role role, Script script, bool bundled = true)
    {
        var japanese = bundled ? RoundedFamily : FallbackJapanese;
        string[] cascade = script switch
        {
            Script.Korean => [Korean, japanese, SimplifiedChinese],
            Script.SimplifiedChinese => [SimplifiedChinese, japanese, Korean],
            Script.TraditionalChinese => [TraditionalChinese, japanese, Korean],
            _ => [japanese, Korean, SimplifiedChinese],
        };
        return new Face(bundled ? RoundedFamily : FallbackFamily, Weight(role), cascade);
    }

    /// <summary>Letter spacing, as a share of the size.</summary>
    public const double Tracking = 0.01;

    /// <summary>
    /// The script of a song's lines: Japanese with any kana, Korean with Hangul (as much as Han), Chinese with Han alone,
    /// else Latin. Simplified or traditional is told by how many of its Han characters have a simplified form other than
    /// themselves (the Mac asks NLLanguageRecognizer; Windows uses ChineseScripts' table): a tenth or more is traditional.
    /// </summary>
    public static Script ScriptOf(IEnumerable<string> lines)
    {
        ArgumentNullException.ThrowIfNull(lines);
        int kana = 0, hangul = 0, han = 0, traditional = 0;
        foreach (var line in lines)
        {
            if (line is null) continue;
            foreach (var rune in line.EnumerateRunes())
            {
                switch (rune.Value)
                {
                    case >= 0x3040 and <= 0x30FF:
                    case >= 0x31F0 and <= 0x31FF:
                    case >= 0xFF66 and <= 0xFF9F:
                        kana++;
                        break;
                    case >= 0xAC00 and <= 0xD7AF:
                    case >= 0x1100 and <= 0x11FF:
                    case >= 0x3130 and <= 0x318F:
                        hangul++;
                        break;
                    case >= 0x4E00 and <= 0x9FFF:
                    case >= 0x3400 and <= 0x4DBF:
                    case >= 0xF900 and <= 0xFAFF:
                        han++;
                        if (rune.IsBmp && ChineseScripts.ToSimplified(rune.ToString()) != rune.ToString()) traditional++;
                        break;
                }
            }
        }
        if (kana > 0) return Script.Japanese;
        if (hangul > 0 && hangul >= han) return Script.Korean;
        if (han == 0) return Script.Latin;
        return traditional * 10 >= han ? Script.TraditionalChinese : Script.SimplifiedChinese;
    }

    // ---- Sizes ----

    /// <summary>Line sizes as a share of the layer's height (the machines use about 10 % on a TV; a desk is closer).</summary>
    public static class Size
    {
        /// <summary>Stage's and Neon's lines.</summary>
        public const double Stage = 0.085;
        /// <summary>Band's lines.</summary>
        public const double Band = 0.07;
        /// <summary>Scroll's line in focus.</summary>
        public const double Scroll = 0.075;
        /// <summary>The title card's title and artist, and the corner title.</summary>
        public const double Title = 0.085, Artist = 0.045, Corner = 0.032;
    }

    /// <summary>Sub-lines' sizes against their line's.</summary>
    public static class Share
    {
        /// <summary>A romanisation (DAM ruby 0.45×, JOYSOUND 0.51×).</summary>
        public const double Reading = 0.5;
        /// <summary>A translation, under the line.</summary>
        public const double Translation = 0.4;
        /// <summary>Backing words on their own line.</summary>
        public const double Backing = 0.6;
    }

    /// <summary>Where sub-lines sit under Stage's and Neon's lines (type sizes), set for these faces' descenders.</summary>
    public static class Drop
    {
        /// <summary>The romanisation's baseline under the line's.</summary>
        public const double Reading = 0.64;
        /// <summary>The translation's below the romanisation's.</summary>
        public const double TranslationGap = 0.48;
    }

    // ---- Finish ----

    /// <summary>The edge around each letter, on each side, as a share of the type size: none (option A; 0.085 before).</summary>
    public const double Edge = 0;
    /// <summary>The drop shadow under the letters: its opacity, and its blur and drop as shares of the size. Shadow-only.</summary>
    public const double ShadowOpacity = 0.65, ShadowRadius = 0.07, ShadowDrop = 0.04;
    /// <summary>Sung letters are filled out by a stroke this wide (em) in their own colour, so the wipe never tears.</summary>
    public const double SungWeight = 0.012;
}
