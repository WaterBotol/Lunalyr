// What the reference did, per line and per song, in Lunalyr's log on this PC only, so the first real nights tell how
// well it works. Numbers only, plus the song's title. Ported from the Mac's KaraokeLog (KaraokeMelody.swift, ed1d155;
// Test Builds 180–191, Lunalyr's own lines), which writes to the system log; here it goes to the App category.

using System.Globalization;
using Lunalyr.Core.Logging;

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>The scoring log's lines.</summary>
public static class KaraokeLog
{
    /// <summary>One sung line: the share of its frames with a confident reference, their median confidence, the median isolated-voice margin, and what its held notes were scored by.</summary>
    /// <param name="ScoredBy">"melody", "key fit", "melody + key fit" or "none".</param>
    public readonly record struct Line(int Index, double ConfidentShare, double? MedianConfidence, double? MedianMargin, string ScoredBy);

    public static string LineText(Line line)
    {
        var confidence = line.MedianConfidence is { } c ? Fixed(c, 2) : "-";
        var margin = line.MedianMargin is { } m ? Fixed(m, 1) + " dB" : "-";
        return $"line {line.Index + 1}: reference {Percent(line.ConfidentShare)} %, confidence {confidence}, voice margin {margin}, pitch by {line.ScoredBy}";
    }

    public static string SummaryText(string title, int total, KaraokeScore score, string referenceNote)
    {
        var pitch = score.PitchDetail;
        var part = pitch.Available
            ? $"pitch {score.Pitch.Shown}/{(int)Math.Round(score.Pitch.OutOf, MidpointRounding.AwayFromZero)}: melody {Percent(pitch.MelodyShare)} %, key fit {Percent(pitch.KeyFitShare)} %"
            : $"pitch left out ({pitch.Unavailable?.Reason() ?? "-"})";
        return $"song \"{title}\": {total}/100, {part}; reference over {Percent(pitch.ReferenceCoverage)} % of the singing; {referenceNote}";
    }

    /// <summary>The per-line figures from a reference and a judged score.</summary>
    public static IReadOnlyList<Line> Lines(KaraokeScoringSong song, KaraokeMelody.Reference? reference, KaraokeScore score)
    {
        var lines = new List<Line>(song.Lines.Count);
        for (var index = 0; index < song.Lines.Count; index++)
        {
            var line = song.Lines[index];
            double from = line.Start, to = line.End + KaraokeScoring.PresenceTail;
            var frames = reference?.In(from, to).ToArray() ?? [];
            var confident = frames.Where(f => f.Confident).ToArray();
            var margins = frames.Select(f => f.Margin).Where(m => m > -120).ToArray();
            var sources = score.PitchDetail.Notes.Where(n => n.Start >= from - 0.2 && n.Start <= to).Select(n => n.Source).Distinct().ToArray();
            var scoredBy = sources.Length switch
            {
                0 => "none",
                2 => "melody + key fit",
                _ => sources[0].Text(),
            };
            lines.Add(new Line(index, frames.Length == 0 ? 0 : (double)confident.Length / frames.Length,
                               KaraokeScorer.Median([.. confident.Select(f => f.Confidence)]), KaraokeScorer.Median(margins), scoredBy));
        }
        return lines;
    }

    /// <summary>A line of its own (capture events, per-mic figures, skips). Mac 795eadf.</summary>
    public static void Event(Logger log, string text) => log.App.Info("Karaoke " + text);

    /// <summary>Writes a song's lines and summary to <paramref name="log"/>.</summary>
    public static void Song(Logger log, string title, int total, KaraokeScore score, IReadOnlyList<Line> lines, string referenceNote)
    {
        var app = log.App;
        foreach (var line in lines) app.Info("Karaoke " + LineText(line));
        app.Info("Karaoke " + SummaryText(title, total, score, referenceNote));
    }

    private static int Percent(double share) => (int)Math.Round(share * 100, MidpointRounding.AwayFromZero);

    /// <summary>Fixed-point as the Mac's printf writes it: a value exactly halfway goes to the even digit (−4.25 → "-4.2").</summary>
    private static string Fixed(double value, int digits) =>
        Math.Round(value, digits, MidpointRounding.ToEven).ToString(digits == 1 ? "0.0" : "0.00", CultureInfo.InvariantCulture);
}
