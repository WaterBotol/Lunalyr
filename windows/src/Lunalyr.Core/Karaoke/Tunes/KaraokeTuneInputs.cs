// What the tune code reads from Karaoke scoring, in shapes of its own. The Mac's KaraokeTune.swift takes
// KaraokeMelody.Frame and .Reference, KaraokeSteadyTrail.leap and KaraokeScoringSong straight from its scoring files; on
// Windows those are WP4's engine (C/Karaoke/Scoring: KaraokeMelody.cs, KaraokeScorer.cs), which isn't in this branch's
// base (only its model types, f49cbad, are), so these mirror them field for field. Whoever joins the two (PK-E) maps
// KaraokeMelody.Frame to KaraokeTuneFrame one to one, or swaps these for WP4's types.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Timing;

namespace Lunalyr.Core.Karaoke.Tunes;

/// <summary>The constants the tune code shares with Karaoke scoring.</summary>
public static class KaraokeTuneScale
{
    /// <summary>One pitch frame (s): the Mac's <c>KaraokePitch.hopSeconds</c>.</summary>
    public const double HopSeconds = KaraokePitch.HopSeconds;

    /// <summary>Neighbouring points further apart than this (semitones) are a leap: <c>KaraokeSteadyTrail.leap</c>.</summary>
    public const double Leap = 2.5;
}

/// <summary>A closed stretch of time (s), the Mac's <c>ClosedRange&lt;Double&gt;</c>.</summary>
public readonly record struct KaraokeSpan(double From, double To)
{
    public double Length => To - From;

    public bool Contains(double time) => time >= From && time <= To;
}

/// <summary>
/// One 10 ms frame of a song's vocal as heard (the Mac's <c>KaraokeMelody.Frame</c>): its time, its pitch as fractional
/// MIDI (null when unpitched), a 0–1 confidence, whether it passed the gate, and the voice against the mix (dB; −120 for
/// silence).
/// </summary>
public readonly record struct KaraokeTuneFrame(double Time, double? Midi, double Confidence, bool Confident, double Margin);

/// <summary>A song's reference frames in time order (the Mac's <c>KaraokeMelody.Reference</c>).</summary>
public sealed class KaraokeTuneReference
{
    public KaraokeTuneReference(IEnumerable<KaraokeTuneFrame> frames)
    {
        ArgumentNullException.ThrowIfNull(frames);
        Frames = [.. frames.Where(f => double.IsFinite(f.Time)).OrderBy(f => f.Time)];
    }

    public IReadOnlyList<KaraokeTuneFrame> Frames { get; }

    public int ConfidentCount => Frames.Count(f => f.Confident);

    /// <summary>The frames inside <paramref name="from"/>…<paramref name="to"/>, by binary search.</summary>
    public IEnumerable<KaraokeTuneFrame> FramesIn(double from, double to)
    {
        int low = 0, high = Frames.Count;
        while (low < high)
        {
            var mid = (low + high) / 2;
            if (Frames[mid].Time < from)
            {
                low = mid + 1;
            }
            else
            {
                high = mid;
            }
        }
        for (var end = low; end < Frames.Count && Frames[end].Time <= to; end++)
        {
            yield return Frames[end];
        }
    }
}

/// <summary>
/// The song's sung lines and their words, as the tune code reads them (the Mac's <c>KaraokeScoringSong</c>): estimated
/// word times for line-timed lyrics, each line ending where its singing does.
/// </summary>
public sealed class KaraokeTuneSong
{
    public readonly record struct Word(double Start, double End, int Line);

    public readonly record struct Line(double Start, double End, bool WordTimed, int FirstWord, int WordCount);

    public KaraokeTuneSong(IReadOnlyList<Line> lines, IReadOnlyList<Word> words)
    {
        Lines = lines;
        Words = words;
    }

    public IReadOnlyList<Line> Lines { get; }

    public IReadOnlyList<Word> Words { get; }

    public static KaraokeTuneSong Empty { get; } = new([], []);

    /// <summary>The sung lines of <paramref name="source"/> (breaks, credits and blank lines left out).</summary>
    public static KaraokeTuneSong From(IReadOnlyList<LyricLine> source)
    {
        ArgumentNullException.ThrowIfNull(source);
        var lines = new List<Line>();
        var words = new List<Word>();
        foreach (var line in source)
        {
            if (!KaraokeSchedule.IsSung(line))
            {
                continue;
            }
            var end = KaraokeSchedule.SingingEnd(line);
            IReadOnlyList<LyricWord> timed = [.. line.Words.Where(w => w.End > w.Start || line.WordTimed)];
            if (timed.Count == 0)
            {
                timed = EstimatedWords.Distribute(line.Text, line.Start, end);
            }
            var first = words.Count;
            foreach (var word in timed)
            {
                words.Add(new Word(word.Start, Math.Max(word.End, word.Start + 0.05), lines.Count));
            }
            lines.Add(new Line(line.Start, end, line.WordTimed, first, words.Count - first));
        }
        return new KaraokeTuneSong(lines, words);
    }
}
