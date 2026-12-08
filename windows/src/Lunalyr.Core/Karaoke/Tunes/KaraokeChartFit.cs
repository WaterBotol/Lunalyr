using Lunalyr.Core.Karaoke.Scoring;

namespace Lunalyr.Core.Karaoke.Tunes;

/// <summary>
/// Placing a chart on this recording. A chart is timed to whatever file its author had; its notes are slid to where
/// the lyrics' lines and words begin. Timing alone, no text: charts spell Japanese in romaji, and lyrics may be in
/// kana. Pure. Ported from the Mac's KaraokeChartFit (KaraokeTune.swift, 2388a67).
/// </summary>
public static class KaraokeChartFit
{
    /// <summary>Looked for this far either way (s), in <see cref="Coarse"/> steps, then <see cref="Fine"/>.</summary>
    public const double Reach = 30.0;
    public const double Coarse = 0.04;
    public const double Fine = 0.01;

    /// <summary>How near a start counts: e-folding widths (s) for words and lines.</summary>
    public const double WordWidth = 0.07;
    public const double LineWidth = 0.15;

    /// <summary>
    /// The least fit taken (0…1), and how much better than the best place over <see cref="Apart"/> s away it must be: a
    /// wrong song fits nowhere well, and a repeating one almost as well a bar along.
    /// </summary>
    public const double Minimum = 0.55;
    public const double Margin = 1.12;
    public const double Apart = 0.3;

    /// <summary>Fewer lyric lines than this say too little.</summary>
    public const int MinimumLines = 6;

    /// <param name="Offset">Seconds to add to the chart's times.</param>
    /// <param name="Score">How well it fits there, 0–1.</param>
    /// <param name="Rival">The best score over <see cref="Apart"/> s away.</param>
    public readonly record struct Fit(double Offset, double Score, double Rival)
    {
        public bool Accepted => Score >= Minimum && Score >= Rival * Margin;
    }

    /// <summary>The best place for <paramref name="chart"/> on <paramref name="song"/>'s lines, accepted or not.</summary>
    public static Fit? Best(KaraokeTune chart, KaraokeScoringSong song)
    {
        ArgumentNullException.ThrowIfNull(chart);
        ArgumentNullException.ThrowIfNull(song);
        if (song.Lines.Count < MinimumLines || chart.Phrases.Count < MinimumLines)
        {
            return null;
        }
        var lines = song.Lines.Select(l => l.Start).ToList();
        // Word times of line-timed lyrics are guesses: their lines only.
        var words = song.Words.Where(w => song.Lines[w.Line].WordTimed).Select(w => w.Start).ToList();
        double Score(double offset)
        {
            var byLine = Near(lines, chart.Phrases, offset, LineWidth);
            return words.Count == 0 ? byLine : 0.5 * byLine + 0.5 * Near(words, chart.Syllables, offset, WordWidth);
        }
        var count = (int)KaraokeTune.Round(Reach / Coarse);
        var scores = Enumerable.Range(-count, 2 * count + 1).Select(k => (Offset: k * Coarse, Score: Score(k * Coarse))).ToList();
        var best = scores.MaxBy(s => s.Score);
        var peak = best.Offset;
        var steps = (int)(Coarse / Fine);
        for (var k = -steps; k <= steps; k++)
        {
            var offset = peak + k * Fine;
            var value = Score(offset);
            if (value > best.Score)
            {
                best = (offset, value);
            }
        }
        var rival = scores.Where(s => Math.Abs(s.Offset - best.Offset) > Apart).Select(s => s.Score).DefaultIfEmpty(0).Max();
        return new Fit(best.Offset, best.Score, rival);
    }

    /// <summary>The mean nearness of each of <paramref name="targets"/> to the nearest of <paramref name="starts"/> moved by <paramref name="offset"/>. Both in time order.</summary>
    private static double Near(IReadOnlyList<double> targets, IReadOnlyList<double> starts, double offset, double width)
    {
        if (targets.Count == 0 || starts.Count == 0)
        {
            return 0;
        }
        var k = 0;
        var sum = 0.0;
        foreach (var target in targets)
        {
            while (k + 1 < starts.Count && Math.Abs(starts[k + 1] + offset - target) <= Math.Abs(starts[k] + offset - target))
            {
                k++;
            }
            var d = (starts[k] + offset - target) / width;
            if (Math.Abs(d) < 4)
            {
                sum += Math.Exp(-d * d);
            }
        }
        return sum / targets.Count;
    }
}
