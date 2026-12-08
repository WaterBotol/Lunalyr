// Karaoke mode's wipe (the Mac's Test Build 178, from its handoff notes of 29 Nov 2026, checked against the Mac's commit
// 39988e5: KaraokeText.wipe). Where the colour change stands across a line at a moment. Pure: the renderer measures the
// letters, this says where the edge is. (The countdown's dots gave way to numbers: KaraokeCountdown.cs.)

using Lunalyr.Core.Lyrics;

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
    /// own letters from its start to its end, resting at its last letter until the next word starts. A word timed over
    /// the next (a few sources) is through by the time the next begins, so the wipe never leaps into the middle of the
    /// next (the Mac's c34b460). Before the first word it stands <paramref name="typeSize"/> left of the first letter;
    /// after the last word, <paramref name="typeSize"/> right of the last, so no edge is left on a letter. Negative
    /// infinity for a line with no words.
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
            var end = span.End;
            if (i + 1 < spans.Length && spans[i + 1].Start > span.Start) end = Math.Min(end, spans[i + 1].Start);
            if (time >= end || !(end > span.Start)) return Trail(span);
            return Lead(span) + (Trail(span) - Lead(span)) * ((time - span.Start) / (end - span.Start));
        }
        return Lead(spans[0]) - ahead;
    }
}
