// Translations under the lyrics: the Mac's LyricLayerView (currentLine, TranslationLine, LyricLayoutCache
// .hasTranslations), Lunalyr's own lines (blame-checked against a99fd65: the translation lines are clean; the one Verso
// line near them, the constellations' density scale, isn't used here). A translation that came with the lyrics (a
// bilingual LRC, a TTML's, NetEase's or QQ's, a .tr.lrc) sits under its line as a quieter second voice, in the reading
// colour, arriving and leaving with the line. A rolling stage keeps a band at its foot for it whenever the song has any,
// so its words never change size from line to line. Nothing here translates anything.

using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Parsing;

namespace Lunalyr.Core.Compositions;

/// <summary>
/// Where a line's translation sits (the Mac's <c>TranslationPlacement</c>, 5783d638): under or over its line, or at the
/// foot or head of the stage (the floating window's, in floating lyrics).
/// </summary>
public enum TranslationPlacement
{
    Below,
    Above,
    Bottom,
    Top,
}

public static class TranslationPlacements
{
    public static IReadOnlyList<TranslationPlacement> All { get; } =
        [TranslationPlacement.Below, TranslationPlacement.Above, TranslationPlacement.Bottom, TranslationPlacement.Top];

    public static string Raw(this TranslationPlacement place) => place switch
    {
        TranslationPlacement.Above => "above",
        TranslationPlacement.Bottom => "bottom",
        TranslationPlacement.Top => "top",
        _ => "below",
    };

    /// <summary>A stored value; anything unknown is <see cref="TranslationPlacement.Below"/>.</summary>
    public static TranslationPlacement Parse(string? raw) => raw switch
    {
        "above" => TranslationPlacement.Above,
        "bottom" => TranslationPlacement.Bottom,
        "top" => TranslationPlacement.Top,
        _ => TranslationPlacement.Below,
    };

    public static string Title(this TranslationPlacement place) => place switch
    {
        TranslationPlacement.Above => "Above the line",
        TranslationPlacement.Bottom => "Bottom of the screen",
        TranslationPlacement.Top => "Top of the screen",
        _ => "Under the line",
    };

    /// <summary>At an edge of the stage rather than with its line.</summary>
    public static bool AtEdge(this TranslationPlacement place) => place is TranslationPlacement.Bottom or TranslationPlacement.Top;

    /// <summary>Above the words, with its line or at the top.</summary>
    public static bool OverWords(this TranslationPlacement place) => place is TranslationPlacement.Above or TranslationPlacement.Top;
}

public static class LineTranslations
{
    /// <summary>A translation at the stage's edge sits this share of the base size in from it (the Mac's padding of 0.5).</summary>
    public const double EdgeInset = 0.5;

    /// <summary>A translation under its line: this share of the base size, times the size slider.</summary>
    public const double LineSize = 0.34;

    /// <summary>A translation over a rolling stage's foot: this share of the base size, times the size slider.</summary>
    public const double RollingSize = 0.30;

    /// <summary>How wide a translation may run, as a share of the stage's width (it wraps beyond).</summary>
    public const double Width = 0.8;

    /// <summary>How many lines a translation may take, wherever it sits (a rolling stage keeps its band for two; the Mac's
    /// 9c6468b caps the others too, so a long one cannot crowd its line).</summary>
    public const int MaxLines = 2;

    /// <summary>The gap between a line (or its reading) and its translation, as a share of the base size.</summary>
    public const double Gap = 0.2;

    /// <summary>Line <paramref name="line"/>'s translation as shown (trimmed), or null when it has none.</summary>
    public static string? Of(LyricLine line)
    {
        ArgumentNullException.ThrowIfNull(line);
        var text = line.Translation?.Trim();
        return string.IsNullOrEmpty(text) ? null : text;
    }

    /// <summary>Whether any line has a translation to show (the Mac's <c>hasTranslations</c>).</summary>
    public static bool Any(IReadOnlyList<LyricLine> lines)
    {
        ArgumentNullException.ThrowIfNull(lines);
        foreach (var line in lines)
            if (Of(line) is not null) return true;
        return false;
    }

    /// <summary>
    /// The band a rolling stage keeps clear at its foot for translations, in the units of <paramref name="baseSize"/>
    /// (the stage's base, before the rolling stages' 0.75): room for <see cref="MaxLines"/> lines of translation
    /// and a little air. Zero when translations are off or the song has none.
    /// </summary>
    public static double RollingBand(double baseSize, double userScale, bool shown) =>
        shown ? baseSize * RollingSize * userScale * 2.7 + baseSize * 0.3 : 0;
}

/// <summary>
/// A line with its translation (and a whole-line reading) stacked over or under it, as wide as the line itself (the
/// Mac's <c>LineAndTranslations</c>, 9c6468b). A translation wrapped wider than its line reaches past it instead of
/// widening what is fitted to the stage: fitted together, a long translation made the sung words smaller.
/// </summary>
public static class LineAndTranslations
{
    /// <summary>
    /// The stack's size: as wide as the widest part that does not spill (a translation or reading spills; all of them,
    /// when every part does), as tall as all of them stacked <paramref name="spacing"/> apart.
    /// </summary>
    public static SizeD Size(ReadOnlySpan<SizeD> sizes, ReadOnlySpan<bool> spills, double spacing)
    {
        if (sizes.IsEmpty) return SizeD.Zero;
        double own = 0, all = 0, height = 0;
        var anyOwn = false;
        for (var i = 0; i < sizes.Length; i++)
        {
            all = Math.Max(all, sizes[i].Width);
            height += sizes[i].Height;
            if (i >= spills.Length || spills[i]) continue;
            own = Math.Max(own, sizes[i].Width);
            anyOwn = true;
        }
        return new SizeD(anyOwn ? own : all, height + spacing * (sizes.Length - 1));
    }
}

/// <summary>A line's translation handed to the slot at the screen's edge: its line, which edge, and its strength.</summary>
public readonly record struct EdgeTranslation(int Row, bool Top, double Opacity);

/// <summary>
/// The translation slot at the screen's top or foot (Translation sits › Top or Bottom of the screen; the Mac's
/// <c>EdgeTranslations</c>, dcd6b9a): one translation at a time per edge, the latest line's taking over.
/// </summary>
public static class EdgeTranslations
{
    /// <summary>
    /// A line's translation's strength in the slot: its own entrance and exit, the stage's hand-over between word- and
    /// line-timed lines (<see cref="LineFlow.TimingHandoffPresence"/>, which fades the line itself), and how far the next
    /// line has taken the slot over (<paramref name="handedOn"/>, <see cref="LineFlow.EdgeHandover"/>).
    /// </summary>
    public static double Presence(double own, double handoff, double handedOn) =>
        Math.Min(1, Math.Max(0, own)) * Math.Min(1, Math.Max(0, handoff)) * (1 - Math.Min(1, Math.Max(0, handedOn)));

    /// <summary>
    /// What each edge's slot shows, into <paramref name="shown"/> (as long as <paramref name="items"/>), returning how
    /// many: one translation per line (a held line drawn twice under Reduce Motion hands the same one up twice, at its
    /// strongest), the latest line's at its own strength, and an earlier line's only as much as the later ones leave room
    /// for (together never more than one translation's strength), so it fades out as they come in rather than sitting
    /// under them. Ordered oldest first. Allocation-free.
    /// </summary>
    public static int Slot(ReadOnlySpan<EdgeTranslation> items, Span<EdgeTranslation> shown)
    {
        var count = 0;
        for (var edge = 0; edge < 2; edge++)
        {
            var top = edge == 0;
            var room = 1.0;
            var below = int.MaxValue;
            while (true)
            {
                // The latest line on this edge not yet placed, at its strongest.
                var row = int.MinValue;
                var opacity = double.NegativeInfinity;
                foreach (var item in items)
                {
                    if (item.Top != top || item.Row >= below) continue;
                    if (item.Row > row) (row, opacity) = (item.Row, item.Opacity);
                    else if (item.Row == row) opacity = Math.Max(opacity, item.Opacity);
                }
                if (row == int.MinValue) break;
                below = row;
                var given = Math.Min(opacity, room);
                room -= given;
                if (given > 0.001) shown[count++] = new EdgeTranslation(row, top, given);
            }
        }
        // Oldest first.
        for (var i = 1; i < count; i++)
        {
            var item = shown[i];
            var j = i - 1;
            while (j >= 0 && shown[j].Row > item.Row)
            {
                shown[j + 1] = shown[j];
                j--;
            }
            shown[j + 1] = item;
        }
        return count;
    }
}

/// <summary>
/// A translation leans, as italics would, so it never reads as a whole-line reading set the same way (the Mac's
/// <c>TranslationSlant</c>, 6460b62). A lean rather than an italic face, which a lyric font without an italic cut would
/// ignore; and only in scripts written with italics (Latin, Cyrillic, Greek), never Chinese, Japanese or Korean.
/// </summary>
public static class TranslationSlant
{
    /// <summary>How far it leans: about 11 degrees.</summary>
    public const double Lean = 0.2;

    /// <summary>Whether <paramref name="text"/> leans: mostly Latin, Cyrillic or Greek letters.</summary>
    public static bool Leans(string text) =>
        TranslationLanguages.DominantScript(text ?? "") is TranslationLanguages.Script.Latin
            or TranslationLanguages.Script.Cyrillic or TranslationLanguages.Script.Greek;
}
