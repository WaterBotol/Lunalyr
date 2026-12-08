// What the reference did, per line and per song, in Lunalyr's log on this PC only, so the first real nights tell how
// well it works. Numbers only, plus the song's title. Ported from the Mac's KaraokeLog (KaraokeMelody.swift, ed1d155;
// Test Builds 180–191, Lunalyr's own lines), which writes to the system log; here it goes to the App category. Each mic's
// capture over the song (KaraokeCaptureStats, CaptureText) from Mac 795eadf and fbce9a6 (Test Builds 192–203).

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

    /// <summary>
    /// One mic's input over the song: how many frames reached the scorer, how many were voiced, their level, and how its
    /// capture went. Numbers only. "0 voiced" with frames says the voice was never pitched (level or clarity); "0 frames"
    /// says the input delivered nothing.
    /// </summary>
    public static string CaptureText(int mic, KaraokeCaptureStats stats, int opens, int restarts, string? failure, bool hearMics)
    {
        ArgumentNullException.ThrowIfNull(stats);
        static string Db(double? rms) => rms is { } r && r > 0 ? Fixed0(20 * Math.Log10(r)) + " dBFS" : "-";
        static string Ms(double? seconds) => seconds is { } s ? Fixed0(s * 1000) : "-";
        var clarity = stats.MedianUnvoicedClarity is { } c ? Fixed(c, 2) : "-";
        return $"mic {mic}: {stats.Frames} frames, {stats.Voiced} voiced, {stats.Dropped} while paused; "
            + $"level median {Db(stats.MedianRms)}, loudest {Db(stats.MaxRms)}; unvoiced clarity median {clarity}; "
            + $"{stats.Dropouts} short dropouts; {Ms(stats.MedianLateness)} ms late, slowest {Ms(stats.SlowLateness)}; "
            + $"opened {opens}, restarts {restarts}, failure {(failure is null ? "none" : "yes")}; "
            + $"Hear mics {(hearMics ? "on" : "off")}";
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

    /// <summary>A whole number as the Mac's "%.0f" writes it (halfway to the even one).</summary>
    private static string Fixed0(double value) => Math.Round(value, MidpointRounding.ToEven).ToString("0", CultureInfo.InvariantCulture);

    private static int Percent(double share) => (int)Math.Round(share * 100, MidpointRounding.AwayFromZero);

    /// <summary>Fixed-point as the Mac's printf writes it: a value exactly halfway goes to the even digit (−4.25 → "-4.2").</summary>
    private static string Fixed(double value, int digits) =>
        Math.Round(value, digits, MidpointRounding.ToEven).ToString(digits == 1 ? "0.0" : "0.00", CultureInfo.InvariantCulture);
}

/// <summary>
/// What one mic's input delivered over a song, for the log: frames, voiced frames, frames dropped while the song was
/// paused, their levels, the clarity of the unvoiced ones, how late each reached the scorer, and the short dropouts
/// inside notes. Numbers only; no audio. Touched on the session's queue. Ported from the Mac's KaraokeCaptureStats
/// (KaraokeMelody.swift, 795eadf, fbce9a6).
/// </summary>
public sealed class KaraokeCaptureStats
{
    private readonly List<float> _levels = [];
    private readonly List<float> _unvoicedClarity = [];
    private readonly List<float> _lateness = [];
    private int? _sinceVoiced;

    public int Frames { get; private set; }
    public int Voiced { get; private set; }
    /// <summary>Frames that came while the song was paused or its time unknown.</summary>
    public int Dropped { get; set; }
    public IReadOnlyList<float> Levels => _levels;
    public IReadOnlyList<float> UnvoicedClarity => _unvoicedClarity;
    /// <summary>How long after it was sung each frame reached the scorer (s).</summary>
    public IReadOnlyList<float> Lateness => _lateness;
    /// <summary>Times the voice was lost and back within <see cref="KaraokeSteadyTrail.Bridge"/>.</summary>
    public int Dropouts { get; private set; }

    public void Add(KaraokePitchReading reading, double late = 0)
    {
        Frames++;
        if (reading.Hz is not null)
        {
            if (_sinceVoiced is { } gap && gap > 0 && gap * KaraokePitch.HopSeconds <= KaraokeSteadyTrail.Bridge) Dropouts++;
            _sinceVoiced = 0;
            Voiced++;
        }
        else
        {
            if (_sinceVoiced is { } since) _sinceVoiced = since + 1;
            _unvoicedClarity.Add((float)reading.Clarity);
        }
        _lateness.Add((float)late);
        _levels.Add((float)reading.Rms);
    }

    public double? MedianRms => Median(_levels);
    public double? MaxRms => _levels.Count == 0 ? null : _levels.Max();
    public double? MedianUnvoicedClarity => Median(_unvoicedClarity);
    public double? MedianLateness => Median(_lateness);
    /// <summary>The lateness 1 frame in 20 is over.</summary>
    public double? SlowLateness => _lateness.Count == 0 ? null : _lateness.Order().ElementAt(_lateness.Count * 19 / 20);

    /// <summary>A copy, to hand off the session's queue.</summary>
    public KaraokeCaptureStats Copy()
    {
        var copy = new KaraokeCaptureStats
        {
            Frames = Frames, Voiced = Voiced, Dropped = Dropped, Dropouts = Dropouts, _sinceVoiced = _sinceVoiced,
        };
        copy._levels.AddRange(_levels);
        copy._unvoicedClarity.AddRange(_unvoicedClarity);
        copy._lateness.AddRange(_lateness);
        return copy;
    }

    private static double? Median(List<float> values) => values.Count == 0 ? null : values.Order().ElementAt(values.Count / 2);
}
