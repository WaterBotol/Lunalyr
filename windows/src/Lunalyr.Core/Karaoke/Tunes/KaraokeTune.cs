// Karaoke: a song's tune known ahead of time. Ported from the Mac's KaraokeTune.swift (2388a67, bc66551, f013f64,
// 9caf4d5, 73492e1, 41612ea; Lunalyr's own lines, no Verso).
//
// Two sources, one form (KaraokeTune: notes, never sound), kept on this PC in %LOCALAPPDATA%\Lunalyr\Melodies:
//   - learned: what was heard of the song's own vocal, while scoring or just listening (KaraokeTuneLearner), used from
//     the next play on, also with the vocal turned down. Its notes are in the player's time, and are what its listens
//     agree on (Merged).
//   - chart: an UltraStar .txt the owner adds (KaraokeUltraStar). Its notes are in the chart's own time, for some
//     recording of the song, so they are placed by the lyrics' timing (KaraokeChartFit) and left out when they don't
//     fit this version.
// A chart that fits is used before a learned tune. The notes ahead are drawn on the strip, and Pitch is judged by them.

using Lunalyr.Core.Karaoke.Scoring;

namespace Lunalyr.Core.Karaoke.Tunes;

public enum KaraokeTuneSource
{
    Learned,
    Chart,
}

/// <summary>One listen: its notes, and the parts of the song it heard (s: from, to, from, to…).</summary>
public readonly record struct KaraokeListen(IReadOnlyList<KaraokeTuneNote> Notes, IReadOnlyList<double> Heard);

/// <summary>One listen's tune (null when too little of the singing was heard), with seconds of tune and of singing.</summary>
public readonly record struct KaraokeLearnedListen(KaraokeTune? Tune, double Heard, double Sung);

public sealed record KaraokeTune
{
    public required KaraokeTuneSource Source { get; init; }
    public required string Title { get; init; }
    public required string Artist { get; init; }

    /// <summary>The recording's length (s); null for a chart, which doesn't say.</summary>
    public double? Duration { get; init; }

    /// <summary>In time order.</summary>
    public IReadOnlyList<KaraokeTuneNote> Notes { get; init; } = [];

    /// <summary>Where the chart's phrases begin (s), for placing it. Empty for learned.</summary>
    public IReadOnlyList<double> Phrases { get; init; } = [];

    /// <summary>Every syllable's start, also those with no note (rap, freestyle).</summary>
    public IReadOnlyList<double> Syllables { get; init; } = [];

    /// <summary>
    /// A learned tune's listens, oldest first; null in a chart, and in a tune learned before they were kept (its notes
    /// are then the one listen).
    /// </summary>
    public IReadOnlyList<IReadOnlyList<KaraokeTuneNote>>? Takes { get; init; }

    /// <summary>
    /// How a learned tune's vocal was taken out of the song: 1 by SCNet (KaraokeSongVoice), null or 0 another way (on
    /// the Mac, Apple's isolation, which hears far less of it; scoring's live separation on Windows). The two aren't
    /// merged.
    /// </summary>
    public int? Hearing { get; init; }

    /// <summary>
    /// The parts of the song each of <see cref="Takes"/> heard (s, from, to, from, to…): a skip leaves a hole. Empty, or
    /// null in all, where that wasn't kept: then it is from a listen's first note to its last. In one listen's tune, its
    /// own alone.
    /// </summary>
    public IReadOnlyList<IReadOnlyList<double>>? Heard { get; init; }

    /// <summary>Seconds of tune.</summary>
    public double Seconds => Notes.Sum(n => Math.Max(0, n.End - n.Start));

    /// <summary>The middle note (by count), for choosing its octave.</summary>
    public double? Median => Notes.Count == 0 ? null : Notes.Select(n => n.Midi).Order().ElementAt(Notes.Count / 2);

    /// <summary>Moved <paramref name="seconds"/>.</summary>
    public KaraokeTune Shifted(double seconds) => this with
    {
        Notes = [.. Notes.Select(n => new KaraokeTuneNote(n.Start + seconds, n.End + seconds, n.Midi))],
        Phrases = [.. Phrases.Select(p => p + seconds)],
        Syllables = [.. Syllables.Select(s => s + seconds)],
    };

    internal static double Round(double value) => Math.Round(value, MidpointRounding.AwayFromZero);

    // MARK: Learning

    /// <summary>
    /// The pitch is averaged over this long (s, about one vibrato period), and a note ends where that moves
    /// <see cref="Step"/> semitones off it, or where nothing was heard for <see cref="Gap"/> s. A note lasts at least
    /// <see cref="Shortest"/>.
    /// </summary>
    public const double Smoothing = 0.18;
    public const double Step = 0.7;
    public const double Gap = 0.12;
    public const double Shortest = 0.08;

    /// <summary>The notes in a heard reference, confident frames only. <paramref name="shift"/> is what the frames' time is ahead of the notes'.</summary>
    public static List<KaraokeTuneNote> NotesOf(IReadOnlyList<KaraokeMelody.Frame> frames, double shift = 0)
    {
        ArgumentNullException.ThrowIfNull(frames);
        var heard = frames.Where(f => f.Confident && f.Midi is not null).Select(f => (Time: f.Time, Midi: f.Midi!.Value)).ToList();
        var notes = new List<KaraokeTuneNote>();
        var i = 0;
        while (i < heard.Count)
        {
            // One breath: no gap, no leap between neighbours.
            var end = i;
            while (end + 1 < heard.Count && heard[end + 1].Time - heard[end].Time <= Gap
                   && Math.Abs(heard[end + 1].Midi - heard[end].Midi) <= KaraokeTuneScale.Leap)
            {
                end++;
            }
            int low = i, high = i;
            var sum = 0.0;
            var smooth = new double[end - i + 1];
            for (var k = i; k <= end; k++)
            {
                while (high <= end && heard[high].Time <= heard[k].Time + Smoothing / 2)
                {
                    sum += heard[high].Midi;
                    high++;
                }
                while (heard[low].Time < heard[k].Time - Smoothing / 2)
                {
                    sum -= heard[low].Midi;
                    low++;
                }
                smooth[k - i] = sum / (high - low);
            }
            var first = 0;
            void Close(int last)
            {
                var from = heard[i + first].Time;
                var to = heard[i + last].Time + KaraokeTuneScale.HopSeconds;
                if (to - from < Shortest - 1e-6)
                {
                    return;
                }
                var pitches = heard.GetRange(i + first, last - first + 1).Select(h => h.Midi).Order().ToList();
                notes.Add(new KaraokeTuneNote(from - shift, to - shift, pitches[pitches.Count / 2]));
            }
            double mean = smooth[0], count = 1;
            for (var k = 1; k < smooth.Length; k++)
            {
                if (Math.Abs(smooth[k] - mean) > Step)
                {
                    Close(k - 1);
                    first = k;
                    mean = smooth[k];
                    count = 1;
                }
                else
                {
                    count++;
                    mean += (smooth[k] - mean) / count;
                }
            }
            Close(smooth.Length - 1);
            i = end + 1;
        }
        return notes;
    }

    /// <summary>A learned tune is only taken from this long (s) before a line to this long after it: a synth lead in a break is not the singer.</summary>
    public const double LineLead = 0.4;
    public const double LineTail = 0.6;

    /// <summary>Where a line from…to may be sung, in the player's time.</summary>
    public static KaraokeSpan Window(double from, double to, double shift) =>
        new(from - shift - LineLead, Math.Max(from - shift, to - shift + LineTail));

    /// <summary>
    /// A listen is kept with this much of the song's singing heard, and notes for this much of what it heard: scraps
    /// of a tune would only mislead next time.
    /// </summary>
    public const double LeastShare = 0.25;

    /// <summary>The stretches of song these frame times (in time order) cover.</summary>
    public static List<KaraokeSpan> Stretches(IEnumerable<double> times, double shift = 0)
    {
        ArgumentNullException.ThrowIfNull(times);
        var found = new List<KaraokeSpan>();
        foreach (var raw in times)
        {
            var time = raw - shift;
            if (found.Count > 0 && time - found[^1].To <= 0.5)
            {
                found[^1] = new KaraokeSpan(found[^1].From, Math.Max(found[^1].To, time));
            }
            else
            {
                found.Add(new KaraokeSpan(time, time));
            }
        }
        return found;
    }

    private static List<double> Flat(IEnumerable<KaraokeSpan> ranges) =>
        [.. ranges.Where(r => r.To > r.From).SelectMany(r => new[] { Round(r.From * 100) / 100, Round(r.To * 100) / 100 })];

    /// <summary>The parts of the song one listen heard.</summary>
    private static List<KaraokeSpan> HeardBy(IReadOnlyList<KaraokeTuneNote> take, IReadOnlyList<double> kept)
    {
        var pairs = new List<KaraokeSpan>();
        for (var k = 0; k < kept.Count - 1; k += 2)
        {
            if (kept[k] <= kept[k + 1])
            {
                pairs.Add(new KaraokeSpan(kept[k], kept[k + 1]));
            }
        }
        if (pairs.Count > 0)
        {
            return pairs;
        }
        if (take.Count == 0)
        {
            return [];
        }
        var first = take[0].Start;
        var last = take.Max(n => n.End);
        return last >= first ? [new KaraokeSpan(first, last)] : [];
    }

    /// <summary>The listens and what each heard, the kept ones first.</summary>
    public IReadOnlyList<KaraokeListen> Listens
    {
        get
        {
            var takes = Takes ?? [Notes];
            var kept = Heard is { } heard && heard.Count == takes.Count ? heard : [.. takes.Select(_ => (IReadOnlyList<double>)[])];
            return [.. takes.Select((take, k) => new KaraokeListen(take, kept[k]))];
        }
    }

    /// <summary>Where at least two listens heard the song.</summary>
    public static List<KaraokeSpan> HeardTwice(IReadOnlyList<KaraokeListen> listens)
    {
        ArgumentNullException.ThrowIfNull(listens);
        var edges = new List<(double At, int Step)>();
        foreach (var range in listens.SelectMany(l => HeardBy(l.Notes, l.Heard)))
        {
            edges.Add((range.From, 1));
            edges.Add((range.To, -1));
        }
        edges.Sort((a, b) => a.At == b.At ? b.Step.CompareTo(a.Step) : a.At.CompareTo(b.At));
        var found = new List<KaraokeSpan>();
        int depth = 0;
        var from = 0.0;
        foreach (var edge in edges)
        {
            var before = depth;
            depth += edge.Step;
            if (before < 2 && depth >= 2)
            {
                from = edge.At;
            }
            if (before >= 2 && depth < 2 && edge.At > from)
            {
                found.Add(new KaraokeSpan(from, edge.At));
            }
        }
        return found;
    }

    public static double Overlap(KaraokeSpan a, IEnumerable<KaraokeSpan> ranges) =>
        ranges.Sum(r => Math.Max(0, Math.Min(a.To, r.To) - Math.Max(a.From, r.From)));

    /// <summary>
    /// One listen's tune, or null when too little of the singing was heard. <paramref name="shift"/> is what the
    /// lyrics' time is ahead of the player's, and <paramref name="framesShift"/> what the frames' is.
    /// </summary>
    public static KaraokeLearnedListen Learned(string title, string artist, double duration, IReadOnlyList<KaraokeMelody.Frame> frames,
                                               KaraokeScoringSong song, double shift, double framesShift)
    {
        ArgumentNullException.ThrowIfNull(frames);
        ArgumentNullException.ThrowIfNull(song);
        var lines = song.Lines.Select(l => Window(l.Start, l.End, shift)).ToList();
        var next = 0;
        var sungFrames = new List<KaraokeMelody.Frame>();
        foreach (var frame in frames)
        {
            var time = frame.Time - framesShift;
            // Frames are in time order; a line may start before the last one ended.
            while (next < lines.Count && lines[next].To < time)
            {
                next++;
            }
            for (var k = next; k < Math.Min(lines.Count, next + 4); k++)
            {
                if (lines[k].Contains(time))
                {
                    sungFrames.Add(frame);
                    break;
                }
            }
        }
        var parts = Stretches(frames.Select(f => f.Time), framesShift);
        var tune = new KaraokeTune
        {
            Source = KaraokeTuneSource.Learned,
            Title = title,
            Artist = artist,
            Duration = duration,
            Notes = NotesOf(sungFrames, framesShift),
            Heard = [Flat(parts)],
        };
        var sung = song.Words.Sum(w => w.End - w.Start);
        var there = song.Words.Sum(w => Overlap(new KaraokeSpan(w.Start - shift, Math.Max(w.Start - shift, w.End - shift)), parts));
        var enough = sung > 0 && tune.Notes.Count > 0 && there >= LeastShare * sung && tune.Seconds >= LeastShare * there;
        return new KaraokeLearnedListen(enough ? tune : null, tune.Seconds, sung);
    }

    // MARK: Several listens

    /// <summary>How many listens are kept; with that many, only what fewer than two of them heard is listened to again.</summary>
    public const int MostTakes = 4;

    /// <summary>A song is known once this much of its sung time was heard twice. What is left is too little for a listen to it alone (<see cref="LeastShare"/>).</summary>
    public const double KnownShare = 0.75;

    /// <summary>Two listens agree on a moment when their notes are this near (semitones).</summary>
    public const double Agreement = 0.6;

    /// <summary>A listen is moved by at most this (s) to line up with the others (the outputs' delays differ).</summary>
    public const double MostNudge = 0.3;

    /// <summary>
    /// What several listens agree on: each moment's note is the one most of them heard. With three or more, a note only
    /// one of them heard is left out; with two, one listen fills in what the other missed, and nothing is kept where
    /// they disagree.
    /// </summary>
    public static List<KaraokeTuneNote> Merged(IEnumerable<IReadOnlyList<KaraokeTuneNote>> takes) =>
        Merged([.. takes.Select(t => new KaraokeListen(t, []))]);

    public static List<KaraokeTuneNote> Merged(IReadOnlyList<KaraokeListen> all)
    {
        ArgumentNullException.ThrowIfNull(all);
        var listens = all.Where(l => l.Notes.Count > 0).ToList();
        var takes = listens.Select(l => l.Notes).ToList();
        if (takes.Count <= 1)
        {
            return takes.Count == 0 ? [] : [.. takes[0]];
        }
        const double hop = KaraokeTuneScale.HopSeconds;
        var length = (int)((takes.SelectMany(t => t).Max(n => n.End) + MostNudge) / hop) + 2;
        if (length <= 2 || length >= 2_000_000)
        {
            return [.. takes[0]];
        }
        double?[] Lane(IReadOnlyList<KaraokeTuneNote> notes)
        {
            var lane = new double?[length];
            foreach (var note in notes)
            {
                var from = Math.Max(0, (int)Round(note.Start / hop));
                var to = Math.Min(length, (int)Round(note.End / hop));
                for (var k = from; k < to; k++)
                {
                    lane[k] = note.Midi;
                }
            }
            return lane;
        }
        var lanes = takes.Select(Lane).ToList();
        var fullest = Enumerable.Range(0, lanes.Count).MaxBy(index => lanes[index].Count(v => v is not null));
        var reach = (int)Round(MostNudge / hop);
        var order = Enumerable.Range(-reach, 2 * reach + 1).OrderBy(Math.Abs).ToList();
        // How far each listen is behind the fullest one.
        var nudges = new int[lanes.Count];
        for (var index = 0; index < lanes.Count; index++)
        {
            if (index == fullest)
            {
                continue;
            }
            int bestMatches = 0, bestNudge = 0;
            foreach (var nudge in order)
            {
                var matches = 0;
                // Every 4th frame is plenty to line two listens up by.
                for (var k = Math.Max(0, -nudge); k < Math.Min(length, length - nudge); k += 4)
                {
                    if (lanes[fullest][k] is { } a && lanes[index][k + nudge] is { } b && Math.Abs(a - b) <= Agreement)
                    {
                        matches++;
                    }
                }
                if (matches > bestMatches)
                {
                    bestMatches = matches;
                    bestNudge = nudge;
                }
            }
            nudges[index] = bestNudge;
        }
        // Onto the middle one's time, not whichever heard most.
        var middle = nudges.Order().ElementAt(nudges.Length / 2);
        // A listen that began late, stopped early or skipped a part has no say outside what it heard.
        var spans = listens.Select(listen =>
        {
            var span = new bool[length];
            foreach (var range in HeardBy(listen.Notes, listen.Heard))
            {
                var from = Math.Max(0, (int)Round(Math.Min(range.From, 1e6) / hop));
                var to = Math.Min(length - 1, (int)Round(Math.Min(range.To, 1e6) / hop));
                for (var k = from; k <= to; k++)
                {
                    span[k] = true;
                }
            }
            return span;
        }).ToList();
        var frames = new List<KaraokeMelody.Frame>();
        var pitches = new List<double>();
        for (var k = 0; k < length; k++)
        {
            pitches.Clear();
            var listened = 0;
            for (var index = 0; index < lanes.Count; index++)
            {
                var at = k + nudges[index] - middle;
                if (at < 0 || at >= length)
                {
                    continue;
                }
                if (spans[index][at])
                {
                    listened++;
                }
                if (lanes[index][at] is { } midi)
                {
                    pitches.Add(midi);
                }
            }
            if (pitches.Count == 0)
            {
                continue;
            }
            List<double>? best = null;
            foreach (var centre in pitches)
            {
                var group = pitches.Where(p => Math.Abs(p - centre) <= Agreement).ToList();
                if (best is null || group.Count > best.Count)
                {
                    best = group;
                }
            }
            // A tie between two different notes settles nothing.
            var rivals = pitches.Count - best!.Count;
            if (best.Count <= rivals || best.Count < (listened >= 3 ? 2 : 1))
            {
                continue;
            }
            frames.Add(new KaraokeMelody.Frame(k * hop, best.Sum() / best.Count, 1, true, -120));
        }
        return NotesOf(frames);
    }

    // MARK: Judging

    /// <summary>The guide as the reference Pitch judges by: a frame each 10 ms.</summary>
    public IEnumerable<KaraokeMelody.Frame> Frames => Notes.SelectMany(note =>
    {
        var count = Math.Max(1, (int)Round((note.End - note.Start) / KaraokeTuneScale.HopSeconds));
        return Enumerable.Range(0, count)
            .Select(j => new KaraokeMelody.Frame(note.Start + j * KaraokeTuneScale.HopSeconds, note.Midi, 1, true, -120));
    });

    /// <summary>What Pitch judges a play by: a chart on its own; else what was heard this time, with the learned notes where nothing confident was.</summary>
    public KaraokeMelody.Reference Reference(KaraokeMelody.Reference? heard)
    {
        if (Source != KaraokeTuneSource.Learned || heard is null)
        {
            return new KaraokeMelody.Reference(Frames);
        }
        var confident = new KaraokeMelody.Reference(heard.Frames.Where(f => f.Confident));
        var missing = Frames.Where(f => !confident.In(f.Time - 0.05, f.Time + 0.05).Any());
        return new KaraokeMelody.Reference(heard.Frames.Concat(missing));
    }
}
