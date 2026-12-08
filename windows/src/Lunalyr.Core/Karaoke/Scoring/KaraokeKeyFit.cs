// Karaoke scoring, Key fit: the score, and the music it listens to. Ported from the Mac's KaraokeKeyFit.swift (310ef90,
// ed1d155; Test Builds 180–191; fbce9a6, Test Build 196; Lunalyr's own lines). Key fit asks whether the singer's held notes belong to the song's
// harmony, as heard from the PC's own audio (KaraokeHarmony):
//   • each held note Steadiness measures is folded to a pitch class from its median pitch, on the song's own tuning;
//   • at every confident moment under it (a chord, at least KeyFitMinimumConfidence), it earns 1 for a tone of that
//     chord, 0.7 for another tone of the key's scale, 0.2 otherwise; the note's fit is the mean;
//   • times an in-tune factor from its cents off the nearest semitone: 1 within ±25, falling linearly to 0.5 at ±50;
//   • notes are weighted by their confident time; under KeyFitMinimumNotes judged notes the item scales down.
// It is left out when the PC's audio wasn't available, heard nothing, or had too little clear harmony.
// The feed never opens its own capture: it asks the visualisers' system-audio controller to keep its one loopback
// session running (KaraokeSystemAudio in the Shell), and only where that capture is already known to work.

namespace Lunalyr.Core.Karaoke.Scoring;

public sealed partial class KaraokeScorer
{
    /// <summary>Key fit for <paramref name="notes"/> against <paramref name="harmony"/> over the song's sung <paramref name="span"/>: its share (0–1) and breakdown.</summary>
    public static (double Share, KaraokeKeyFitDetail Detail) KeyFit(IReadOnlyList<HeldNote> notes, KaraokeHarmony.Track? harmony,
                                                                    (double From, double To)? span)
    {
        if (harmony is null) return (0, new KaraokeKeyFitDetail { Unavailable = KaraokePitchUnavailable.NoSystemAudio });
        var detail = new KaraokeKeyFitDetail { Key = harmony.Key, KeyConfidence = harmony.KeyConfidence, Tuning = harmony.Tuning };
        const double hop = KaraokeHarmony.HopSeconds;
        static bool Confident(KaraokeHarmony.Moment m) =>
            !m.Silent && m.Chord is not null && m.ChordConfidence >= KaraokeScoring.KeyFitMinimumConfidence;

        // Was the music heard, with clear harmony, while the song was sung?
        var spanSeconds = span is { } s ? Math.Max(hop, s.To - s.From) : 0;
        int audible = 0, clear = 0;
        if (span is { } sung)
        {
            var (lo, hi) = harmony.MomentsIn(sung.From, sung.To);
            for (var i = lo; i < hi; i++)
            {
                if (!harmony.Moments[i].Silent) audible++;
                if (Confident(harmony.Moments[i])) clear++;
            }
        }
        detail = detail with
        {
            AudibleShare = spanSeconds > 0 ? Math.Min(1, audible * hop / spanSeconds) : 0,
            HarmonyShare = spanSeconds > 0 ? Math.Min(1, clear * hop / spanSeconds) : 0,
        };
        if (detail.AudibleShare < KaraokeScoring.KeyFitAudibleShare) return (0, detail with { Unavailable = KaraokePitchUnavailable.NoMusicHeard });
        if (detail.HarmonyShare < KaraokeScoring.KeyFitHarmonyShare) return (0, detail with { Unavailable = KaraokePitchUnavailable.UnclearHarmony });

        double weighted = 0, seconds = 0, chordTime = 0, scaleTime = 0, outsideTime = 0, inTuneTime = 0;
        var judged = new List<KaraokeKeyFitNote>();
        foreach (var note in notes)
        {
            if (note.Times.Count == 0 || Median(note.Hz) is not { } hz || !(hz > 0)) continue;
            double first = note.Times[0], last = note.Times[^1];
            var (lo, hi) = harmony.MomentsIn(first, last);
            var moments = new List<KaraokeHarmony.Moment>();
            for (var i = lo; i < hi; i++) if (Confident(harmony.Moments[i])) moments.Add(harmony.Moments[i]);
            if (moments.Count == 0) continue;
            var midi = KaraokePitch.Midi(hz) - harmony.Tuning / 100;
            var nearest = Math.Round(midi, MidpointRounding.AwayFromZero);
            var cents = (midi - nearest) * 100;
            var pitchClass = (((int)nearest % 12) + 12) % 12;
            var inTune = InTune(cents);
            var fit = 0.0;
            var counts = new Dictionary<KaraokeChord, int>();
            foreach (var moment in moments)
            {
                if (moment.Chord is not { } chord) continue;
                counts[chord] = counts.GetValueOrDefault(chord) + 1;
                var value = Fit(pitchClass, chord, moment.Key ?? harmony.Key);
                fit += value;
                if (value == KaraokeScoring.KeyFitChordTone) chordTime += hop;
                else if (value == KaraokeScoring.KeyFitScaleTone) scaleTime += hop;
                else outsideTime += hop;
            }
            fit /= moments.Count;
            var time = moments.Count * hop;
            weighted += fit * inTune * time;
            seconds += time;
            inTuneTime += inTune * time;
            // The chord heard most; on a tie, the lowest root.
            KaraokeChord? most = null;
            var mostCount = 0;
            foreach (var (chord, count) in counts)
                if (most is not { } m || count > mostCount || (count == mostCount && chord.Root < m.Root)) (most, mostCount) = (chord, count);
            judged.Add(new KaraokeKeyFitNote(first, last, midi, pitchClass, cents, inTune, fit, time, most));
        }
        detail = detail with { Notes = judged };
        // Held notes, none of which met a clear chord: nothing to judge them by.
        if (notes.Count > 0 && judged.Count == 0) return (0, detail with { Unavailable = KaraokePitchUnavailable.UnclearHarmony });
        if (!(seconds > 0)) return (0, detail);
        detail = detail with
        {
            ChordToneShare = chordTime / seconds,
            ScaleToneShare = scaleTime / seconds,
            OutsideShare = outsideTime / seconds,
            InTune = inTuneTime / seconds,
        };
        var coverage = Math.Min(1, (double)judged.Count / KaraokeScoring.KeyFitMinimumNotes);
        return (Clamp(weighted / seconds * coverage), detail);
    }

    /// <summary>1 within ±<see cref="KaraokeScoring.KeyFitInTuneCents"/>, falling linearly to the out-of-tune factor at ±<see cref="KaraokeScoring.KeyFitOutOfTuneCents"/> (and beyond).</summary>
    public static double InTune(double cents)
    {
        var off = Math.Abs(cents);
        const double good = KaraokeScoring.KeyFitInTuneCents, bad = KaraokeScoring.KeyFitOutOfTuneCents;
        if (off <= good) return 1;
        const double floor = KaraokeScoring.KeyFitOutOfTuneFactor;
        return Math.Max(floor, 1 - (1 - floor) * (off - good) / (bad - good));
    }

    /// <summary>The fit of one pitch class at one moment (1, 0.7 or 0.2).</summary>
    public static double Fit(int pitchClass, KaraokeChord chord, KaraokeKey? key)
    {
        if (chord.Contains(pitchClass)) return KaraokeScoring.KeyFitChordTone;
        if (key is { } k && k.Scale.Contains(pitchClass)) return KaraokeScoring.KeyFitScaleTone;
        return KaraokeScoring.KeyFitOutside;
    }
}

/// <summary>
/// One song's music, analysed as it plays: chunks from an <see cref="IKaraokeMusicSource"/> in, harmony frames (and,
/// with a separator, reference melody frames) on the song's clock out. Thread-safe: chunks arrive on the capture's
/// thread and are analysed on the feed's own queue; <see cref="Track"/> and <see cref="Reference"/> are read at the
/// song's end. Each chunk's song time is taken as it arrives (the clock can't say it later, after the song is paused),
/// and the frames cut from it are placed through that mark.
/// </summary>
public sealed class KaraokeHarmonyFeed
{
    /// <summary>Song seconds at a host time, or null while paused (<see cref="KaraokeSongClock.SongTime"/>).</summary>
    public delegate double? SongClock(double hostTime);

    /// <summary>What the feed heard this song, for the log.</summary>
    public readonly record struct FeedStatus(bool Connected, int HarmonyFrames, int AudibleFrames, bool? SeparatorMade, int ReferenceFrames,
                                             int ConfidentFrames);

    private readonly SongClock _songTime;
    private readonly KaraokeWorkQueue _queue = new();
    private readonly KaraokeHarmony.Stream _stream = new();
    private readonly KaraokeMelody.Tracker? _tracker;
    private readonly Lock _lock = new();
    // Under _lock.
    private double _latency;
    private readonly List<KaraokeReferencePoint> _recent = [];
    // On the queue.
    private readonly List<KaraokeHarmony.Frame> _frames = [];
    private readonly List<KaraokeMelody.Frame> _melody = [];
    private readonly List<(double Host, double End, double? Song)> _marks = [];
    private bool _connected;

    /// <param name="songTime">The song's clock.</param>
    /// <param name="separator">The voice separator for the reference melody (null: no Melody, Key fit only).</param>
    public KaraokeHarmonyFeed(SongClock songTime, Func<double, IKaraokeStreamSeparator?>? separator = null)
    {
        _songTime = songTime;
        _tracker = separator is null ? null : new KaraokeMelody.Tracker(separator);
    }

    /// <summary>The output latency to add to every stamp (any thread).</summary>
    public void SetLatency(double seconds)
    {
        lock (_lock) _latency = double.IsFinite(seconds) ? Math.Clamp(seconds, 0, 5) : 0;
    }

    /// <summary>The capture was asked for, with its permission known.</summary>
    public void MarkConnected() => _queue.Post(() => _connected = true);

    /// <summary>A decoded chunk (the source's thread): copied now, analysed on the feed's queue.</summary>
    public void Push(ReadOnlySpan<float> left, ReadOnlySpan<float> right, double rate, double host)
    {
        if (left.IsEmpty) return;
        var l = left.ToArray();
        var r = right.Length >= left.Length ? right[..left.Length].ToArray() : null;
        double latency;
        lock (_lock) latency = _latency;
        // Heard from the speakers `latency` after the loopback had it.
        var song = _songTime(host + latency);
        var end = host + l.Length / rate;
        _queue.Post(() => Analyse(l, r, rate, host, end, song));
    }

    private void Analyse(float[] l, float[]? r, double rate, double host, double end, double? song)
    {
        _marks.Add((host, end, song));
        foreach (var made in _stream.Push(l, r ?? [], rate, host))
            if (SongAt(made.Time) is { } time) _frames.Add(made with { Time = time });
        if (_tracker is null) return;
        var mono = l;
        if (r is not null)
        {
            mono = new float[l.Length];
            for (var i = 0; i < l.Length; i++) mono[i] = (l[i] + r[i]) * 0.5f;
        }
        var points = new List<KaraokeReferencePoint>();
        foreach (var frame in _tracker.Push(mono, rate, host))
        {
            if (SongAt(frame.Time) is not { } time) continue;
            var placed = frame with { Time = time };
            _melody.Add(placed);
            if (placed.Confident && placed.Midi is { } midi) points.Add(new KaraokeReferencePoint(time, midi, placed.Confidence));
        }
        // Marks older than any frame still to come (a separator piece, plus room) are let go.
        var oldest = host - 60;
        var keep = _marks.FindIndex(m => m.End >= oldest);
        if (keep > 0) _marks.RemoveRange(0, keep);
        if (points.Count == 0) return;
        var newest = points[^1].Time;
        lock (_lock)
        {
            // After a skip back the later ones are heard again.
            var first = points[0].Time;
            _recent.RemoveAll(p => p.Time >= first);
            _recent.AddRange(points);
            var drop = _recent.FindIndex(p => p.Time >= newest - KaraokeMelody.LiveSeconds);
            if (drop > 0) _recent.RemoveRange(0, drop);
        }
    }

    /// <summary>The song time of a host time, through the mark of the chunk it fell in (null: that chunk came while paused).</summary>
    private double? SongAt(double hostTime)
    {
        for (var i = _marks.Count - 1; i >= 0; i--)
        {
            var mark = _marks[i];
            if (hostTime < mark.Host - 1e-6 && i > 0) continue;
            return mark.Song is { } song ? song + (hostTime - mark.Host) : null;
        }
        return null;
    }

    /// <summary>The song's harmony so far, or null when the capture never ran or delivered nothing this song.</summary>
    public KaraokeHarmony.Track? Track()
    {
        var (connected, frames) = _queue.Sync(() => (_connected, _frames.ToArray()));
        // Wanted but nothing ever arrived: the capture didn't run.
        return connected && frames.Length > 0 ? new KaraokeHarmony.Track(Latest(frames, f => f.Time)) : null;
    }

    /// <summary>The song's reference melody so far, or null when there is no separator or the capture never ran.</summary>
    public KaraokeMelody.Reference? Reference()
    {
        var (connected, frames, made) = _queue.Sync(() => (_connected, _melody.ToArray(), _tracker?.Available));
        return connected && made == true && frames.Length > 0 ? new KaraokeMelody.Reference(Latest(frames, f => f.Time)) : null;
    }

    /// <summary>
    /// Frames in the order heard, in song order, each part of the song once: what a skip back played again replaces what
    /// was heard there before.
    /// </summary>
    public static T[] Latest<T>(IReadOnlyList<T> frames, Func<T, double> time)
    {
        var passes = new List<(int Start, int End)>();
        var start = 0;
        for (var k = 1; k < frames.Count; k++)
        {
            if (time(frames[k]) >= time(frames[k - 1]) - KaraokeSongClock.Jump) continue;
            passes.Add((start, k));
            start = k;
        }
        if (passes.Count == 0) return [.. frames];
        passes.Add((start, frames.Count));
        var kept = new List<T>();
        var covered = new List<(double Low, double High)>();
        for (var p = passes.Count - 1; p >= 0; p--)
        {
            var (from, to) = passes[p];
            for (var k = from; k < to; k++)
            {
                var t = time(frames[k]);
                if (!covered.Any(c => t >= c.Low && t <= c.High)) kept.Add(frames[k]);
            }
            if (to > from)
            {
                double low = double.PositiveInfinity, high = double.NegativeInfinity;
                for (var k = from; k < to; k++) { low = Math.Min(low, time(frames[k])); high = Math.Max(high, time(frames[k])); }
                covered.Add((low, high));
            }
        }
        return [.. kept.OrderBy(time)];
    }

    /// <summary>The confident reference inside [from, to] (song s), for the live strip. Any thread; never waits for the analysis.</summary>
    public IReadOnlyList<KaraokeReferencePoint> RecentReference(double from, double to)
    {
        lock (_lock) return [.. _recent.Where(p => p.Time >= from && p.Time <= to)];
    }

    public FeedStatus Status => _queue.Sync(() => new FeedStatus(_connected, _frames.Count, _frames.Count(f => !f.Silent), _tracker?.Available,
                                                                   _melody.Count, _melody.Count(f => f.Confident)));

    /// <summary>Waits for chunks already handed over (tests).</summary>
    public void Drain() => _queue.Drain();
}
