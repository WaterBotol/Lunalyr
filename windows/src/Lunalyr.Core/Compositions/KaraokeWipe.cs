// Karaoke mode's wipe and countdown (the Mac's Test Build 178, from its handoff notes of 29 Nov 2026, checked against
// the Mac's commit 39988e5: KaraokeText.wipe and KaraokePainter.countdown). Where the colour change stands across a
// line at a moment, and how the countdown's dots shrink away. Pure: the renderer measures the letters, this says where
// the edge is.

using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions;

/// <summary>One word of a karaoke line: when it is sung and where its letters run, from its first letter's left to its last letter's right.</summary>
public readonly record struct KaraokeWordSpan(double Start, double End, double Left, double Right);

/// <summary>The karaoke wipe: letters left of it are sung (blue), right of it still to come (white).</summary>
public static class KaraokeWipe
{
    /// <summary>
    /// Where each of <paramref name="words"/> sits in <paramref name="text"/>, found in order as
    /// <see cref="Lyrics.Readings.LyricRuns.Glue(IReadOnlyList{LyricWord}, string)"/> finds them: the trimmed word's first
    /// character and length, or null for a word that is blank or cannot be found after the one before it.
    /// </summary>
    public static (int Start, int Length)?[] Find(IReadOnlyList<LyricWord> words, string text)
    {
        ArgumentNullException.ThrowIfNull(words);
        ArgumentNullException.ThrowIfNull(text);
        var result = new (int Start, int Length)?[words.Count];
        var cursor = 0;
        for (var i = 0; i < words.Count; i++)
        {
            var token = words[i].Text.Trim();
            if (token.Length == 0) continue;
            var found = text.IndexOf(token, cursor, StringComparison.Ordinal);
            if (found < 0) continue;
            result[i] = (found, token.Length);
            cursor = found + token.Length;
        }
        return result;
    }

    /// <summary>
    /// The stretches of <paramref name="text"/> the wipe crosses, in singing order: each of <paramref name="words"/> found
    /// in it (<see cref="Find"/>), sung over its own time; with none found, the whole line as one word sung from
    /// <paramref name="start"/> to <paramref name="end"/> (the Mac's KaraokeText, 39988e5). A word lasts at least 0.01 s.
    /// </summary>
    public static IReadOnlyList<(int From, int Length, double Start, double End)> Ranges(IReadOnlyList<LyricWord> words, string text,
                                                                                         double start, double end)
    {
        ArgumentNullException.ThrowIfNull(words);
        ArgumentNullException.ThrowIfNull(text);
        var found = Find(words, text);
        var ranges = new List<(int From, int Length, double Start, double End)>(words.Count);
        for (var i = 0; i < words.Count; i++)
            if (found[i] is var (from, length))
                ranges.Add((from, length, words[i].Start, Math.Max(words[i].End, words[i].Start + 0.01)));
        if (ranges.Count == 0 && text.Length > 0 && double.IsFinite(start) && double.IsFinite(end))
            ranges.Add((0, text.Length, start, Math.Max(end, start + 0.01)));
        return ranges;
    }

    /// <summary>
    /// The wipe's x at <paramref name="time"/> over <paramref name="spans"/> (in singing order): linear across a word's
    /// own letters from its start to its end, resting at its last letter until the next word starts. Before the first
    /// word it stands <paramref name="typeSize"/> left of the first letter; after the last word, <paramref name="typeSize"/>
    /// right of the last, so no edge is left on a letter. Negative infinity for a line with no words.
    /// </summary>
    /// <param name="rightToLeft">
    /// A line in a right-to-left script (Arabic, Hebrew; not in the Mac's notes): the wipe runs the other way, from each
    /// word's right to its left, and what is sung is right of it. Mirrored, the rule is the same.
    /// </param>
    public static double X(ReadOnlySpan<KaraokeWordSpan> spans, double time, double typeSize, bool rightToLeft = false)
    {
        if (spans.Length == 0) return rightToLeft ? double.PositiveInfinity : double.NegativeInfinity;
        // Reading order: the leading edge and the trailing edge of a word, and the direction the wipe runs.
        double Lead(in KaraokeWordSpan span) => rightToLeft ? span.Right : span.Left;
        double Trail(in KaraokeWordSpan span) => rightToLeft ? span.Left : span.Right;
        var ahead = rightToLeft ? -typeSize : typeSize;
        if (!(time > spans[0].Start)) return Lead(spans[0]) - ahead;
        var last = spans[^1];
        if (time >= last.End) return Trail(last) + ahead;
        for (var i = spans.Length - 1; i >= 0; i--)
        {
            var span = spans[i];
            if (time < span.Start) continue;
            if (time >= span.End || !(span.End > span.Start)) return Trail(span);
            return Lead(span) + (Trail(span) - Lead(span)) * ((time - span.Start) / (span.End - span.Start));
        }
        return Lead(spans[0]) - ahead;
    }
}

/// <summary>The countdown before a verse: four dots over the line's start, the rightmost going first, the last as the line starts.</summary>
public static class KaraokeCountdown
{
    /// <summary>The first dot's left edge, from the line's x, in ems.</summary>
    public const double Inset = 0.1;
    /// <summary>The dots' centres above the line's baseline, in ems.</summary>
    public const double Rise = 1.05;
    /// <summary>A dot's diameter, the distance between dot centres, and its white ring, in ems.</summary>
    public const double Diameter = 0.3, Pitch = 0.5, Ring = 0.05;
    /// <summary>How long a dot takes to shrink away, and how small it gets.</summary>
    public const double ShrinkSpan = 0.12, Shrunk = 0.4;

    /// <summary>The centre of dot <paramref name="index"/> (0 = left) from the line's x, in ems.</summary>
    public static double CentreX(int index) => Inset + Diameter / 2 + index * Pitch;

    /// <summary>
    /// Dot <paramref name="index"/>'s scale and opacity at <paramref name="time"/> for a line starting at
    /// <paramref name="start"/>: whole until 0.12 s before <c>index × 0.5 s</c> before the start, then shrinking to 40 % as
    /// it fades, gone at <c>index × 0.5 s</c> before the start (the Mac's countdown: shown = smoothstep((remaining − index ×
    /// 0.5) / 0.12), so the last dot is gone as the line starts).
    /// </summary>
    public static (double Scale, double Opacity) Dot(int index, double time, double start)
    {
        var shown = Easing.Smoothstep((start - time - index * KaraokeSchedule.CountdownStep) / ShrinkSpan);
        var gone = 1 - shown;
        return (1 - (1 - Shrunk) * gone, 1 - gone);
    }
}
