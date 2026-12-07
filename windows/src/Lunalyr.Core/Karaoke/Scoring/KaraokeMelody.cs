// Karaoke scoring, Melody: a reference tune from the song's own vocal. Ported from the Mac's KaraokeMelody.swift (ed1d155;
// Test Builds 180–191, Lunalyr's own lines). From the same system audio Key fit hears:
//   1. a voice separator keeps the lead voice and drops most of the band (on the Mac Apple's AUSoundIsolation; on
//      Windows SCNet behind IVoiceSeparator, the owner's choice of 7 Dec 2026, through KaraokePieceSeparator);
//   2. the app's own YIN and smoother read the isolated voice every 10 ms, as they read the mic;
//   3. a gate keeps a frame only if it is clearly pitched, the isolated voice is no more than MinimumVoiceMarginDb under
//      the mix it came from, and its pitch holds within StableCents for StableSeconds.
// Without a separator there is no reference, and Pitch is judged by Key fit alone (the Mac's fallback when isolation is
// unavailable).

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>
/// A streaming voice separator, as the melody tracker drives it (the Mac's <c>KaraokeVoiceSeparator</c>): samples in,
/// the isolated voice out in whatever blocks are complete, output sample k the voice of input sample k − latency·rate.
/// </summary>
public interface IKaraokeStreamSeparator
{
    double SampleRate { get; }
    /// <summary>Seconds the output lags the input.</summary>
    double Latency { get; }
    float[] Process(float[] input);
    void Reset();
}

/// <summary>
/// An <see cref="IVoiceSeparator"/> (SCNet) as a stream: the mix is gathered into pieces of
/// <see cref="KaraokeMelody.SeparatorPieceSeconds"/> and each whole piece separated at once, so the voice comes out a
/// piece late but sample-aligned (no latency to correct for). The last, unfinished piece of a song isn't separated.
/// </summary>
public sealed class KaraokePieceSeparator(IVoiceSeparator separator, double sampleRate) : IKaraokeStreamSeparator
{
    private readonly List<float> _pending = [];
    private readonly int _piece = Math.Max(1024, (int)(KaraokeMelody.SeparatorPieceSeconds * sampleRate));

    public double SampleRate { get; } = sampleRate;
    public double Latency => 0;

    public float[] Process(float[] input)
    {
        _pending.AddRange(input);
        if (_pending.Count < _piece) return [];
        var output = new List<float>();
        while (_pending.Count >= _piece)
        {
            var piece = System.Runtime.InteropServices.CollectionsMarshal.AsSpan(_pending)[.._piece];
            float[] voice;
            try { voice = separator.Separate(piece, (int)Math.Round(SampleRate)); }
            catch (Exception) { voice = []; }
            // A failed piece keeps the stream's length (and timing): silence for it.
            if (voice.Length != _piece) voice = new float[_piece];
            output.AddRange(voice);
            _pending.RemoveRange(0, _piece);
        }
        return [.. output];
    }

    public void Reset() => _pending.Clear();
}

/// <summary>The song's own melody, as heard (Mac <c>KaraokeMelody</c>).</summary>
public static class KaraokeMelody
{
    /// <summary>A frame of the isolated voice counts only this clear (1 − YIN's d′).</summary>
    public const double MinimumClarity = 1 - KaraokePitch.Threshold;
    /// <summary>The isolated voice's level against the mix it came from (dB), at least.</summary>
    public const double MinimumVoiceMarginDb = -15.0;
    /// <summary>The isolated voice must also be above this RMS (about −54 dBFS).</summary>
    public const double MinimumVoiceRms = 0.002;
    /// <summary>A pitch must hold within ±StableCents of the run's first frame for StableSeconds before any of it counts.</summary>
    public const double StableCents = 50.0;
    public const double StableSeconds = 0.08;
    /// <summary>Confidence: half from clarity above MinimumClarity, half from the margin, full at FullMarginDb above it.</summary>
    public const double FullMarginDb = 15.0;
    /// <summary>A gap this long (s) in the stamps starts over.</summary>
    public const double Resync = 0.25;
    /// <summary>How much reference the live board keeps (s).</summary>
    public const double LiveSeconds = 6.0;
    /// <summary>
    /// How much of the mix the separator (SCNet) is handed at once (s). The reference comes a piece late, so the live
    /// strip's guide lags by up to this much; the song's last unfinished piece goes unseparated.
    /// </summary>
    public const double SeparatorPieceSeconds = 6.0;

    /// <summary>One 10 ms frame of the reference.</summary>
    /// <param name="Time">Host seconds while tracking; song seconds once the feed maps it.</param>
    /// <param name="Midi">The isolated voice's pitch (fractional MIDI), null when unpitched.</param>
    /// <param name="Confidence">0–1; 0 unless <paramref name="Confident"/>.</param>
    /// <param name="Confident">Passed the gate.</param>
    /// <param name="Margin">Isolated voice against the mix (dB); −120 for silence.</param>
    public readonly record struct Frame(double Time, double? Midi, double Confidence, bool Confident, double Margin);

    /// <summary>The song's reference, in time order.</summary>
    public sealed class Reference
    {
        public Reference(IEnumerable<Frame> frames) => Frames = [.. frames.Where(f => double.IsFinite(f.Time)).OrderBy(f => f.Time)];

        public IReadOnlyList<Frame> Frames { get; }

        /// <summary>Indices [lo, hi) of the frames inside [from, to].</summary>
        public (int Lo, int Hi) FramesIn(double from, double to)
        {
            int low = 0, high = Frames.Count;
            while (low < high)
            {
                var mid = (low + high) / 2;
                if (Frames[mid].Time < from) low = mid + 1; else high = mid;
            }
            var end = low;
            while (end < Frames.Count && Frames[end].Time <= to) end++;
            return (low, end);
        }

        public IEnumerable<Frame> In(double from, double to)
        {
            var (lo, hi) = FramesIn(from, to);
            for (var i = lo; i < hi; i++) yield return Frames[i];
        }

        public int ConfidentCount => Frames.Count(f => f.Confident);
    }

    /// <summary>
    /// Mono audio in (host-stamped chunks at any rate), reference frames out on the same clock: separator → YIN →
    /// smoother → gate. A change of rate or a gap in the stamps starts over. Not thread-safe.
    /// </summary>
    public sealed class Tracker(Func<double, IKaraokeStreamSeparator?> makeSeparator)
    {
        private IKaraokeStreamSeparator? _separator;
        private double _rate;
        private readonly KaraokeFrameCutter _cutter = new();
        private readonly KaraokePitchSmoother _smoother = new();
        // Host time of input sample 0 since the last start.
        private double _anchor;
        private int _outputCount;
        private double? _expected;
        // The mix since _mixBase (input sample index), for the margin.
        private readonly List<float> _mix = [];
        private int _mixBase;
        // The run of passing frames: its first pitch and time, whether it has held long enough, and its frames held back until it has.
        private double? _runMidi;
        private double _runStart;
        private bool _runConfirmed;
        private readonly List<Frame> _held = [];

        /// <summary>Whether a separator could be made at all (null: not tried yet).</summary>
        public bool? Available { get; private set; }

        public IReadOnlyList<Frame> Push(float[] mono, double rate, double host)
        {
            if (mono.Length == 0 || !(rate >= 8_000) || !double.IsFinite(rate) || !double.IsFinite(host)) return [];
            if (rate != _rate || _expected is not { } expected || Math.Abs(host - expected) > Resync) Restart(rate, host);
            _expected = host + mono.Length / rate;
            if (_separator is null) return [];
            _mix.AddRange(mono);
            var voice = _separator.Process(mono);
            if (voice.Length == 0) return [];
            // Output sample k is the voice of input sample k − lag.
            var lag = (int)Math.Round(_separator.Latency * rate, MidpointRounding.AwayFromZero);
            var start = _anchor + (double)(_outputCount - lag) / rate;
            _outputCount += voice.Length;
            var frames = new List<Frame>();
            foreach (var input in _cutter.Push(voice, rate, start)) frames.AddRange(Gate(input));
            // Keep a few windows of mix behind the newest output.
            var keep = _outputCount - lag - 4 * KaraokePitch.FrameLength;
            if (keep - _mixBase > 8 * KaraokePitch.FrameLength)
            {
                var drop = Math.Max(0, Math.Min(_mix.Count, keep - _mixBase));
                _mix.RemoveRange(0, drop);
                _mixBase += drop;
            }
            return frames;
        }

        /// <summary>Everything still held back (the end of the stream): a run too short to count.</summary>
        public IReadOnlyList<Frame> Flush()
        {
            var output = _held.Select(f => f with { Confident = false, Confidence = 0 }).ToList();
            _held.Clear();
            _runMidi = null;
            _runConfirmed = false;
            return output;
        }

        private void Restart(double rate, double host)
        {
            if (rate != _rate || _separator is null)
            {
                _rate = rate;
                _separator = makeSeparator(rate);
                Available = _separator is not null;
            }
            else
            {
                _separator.Reset();
            }
            _cutter.Reset();
            _smoother.Reset();
            _anchor = host;
            _outputCount = 0;
            _mix.Clear();
            _mixBase = 0;
            _held.Clear();
            _runMidi = null;
            _runConfirmed = false;
        }

        /// <summary>The mix's RMS over the window centred at host time <paramref name="time"/>.</summary>
        private double MixRms(double time, int length)
        {
            var centre = (int)Math.Round((time - _anchor) * _rate, MidpointRounding.AwayFromZero) - _mixBase;
            int from = Math.Max(0, centre - length / 2), to = Math.Min(_mix.Count, centre + length / 2);
            if (to <= from) return 0;
            double sum = 0;
            for (var i = from; i < to; i++) sum += (double)_mix[i] * _mix[i];
            return MathF.Sqrt((float)(sum / (to - from)));
        }

        private List<Frame> Gate(KaraokeInputFrame input)
        {
            var reading = _smoother.Push(input.Reading);
            var length = KaraokePitch.FrameLength * KaraokeFrameCutter.DecimationFor(_rate);
            var mixLevel = MixRms(input.HostTime, length);
            var voice = input.Reading.Rms;
            var margin = voice > 0 && mixLevel > 0 ? 20 * Math.Log10(voice / mixLevel) : -120;
            double? midi = reading.Hz is { } hz ? KaraokePitch.Midi(hz) : null;
            var passes = midi is not null && input.Reading.Clarity >= MinimumClarity && voice >= MinimumVoiceRms && margin >= MinimumVoiceMarginDb;
            var frame = new Frame(input.HostTime, midi, 0, false, margin);
            if (passes)
            {
                var clarity = (input.Reading.Clarity - MinimumClarity) / Math.Max(1e-6, 1 - MinimumClarity);
                var level = (margin - MinimumVoiceMarginDb) / FullMarginDb;
                frame = frame with
                {
                    Confidence = Math.Clamp(0.5 * Math.Clamp(clarity, 0, 1) + 0.5 * Math.Clamp(level, 0, 1), 0.01, 1),
                    Confident = true,
                };
            }
            var output = new List<Frame>();
            // Stability: a run of passing frames within ±StableCents of its first.
            var continues = passes && _runMidi is { } first && midi is { } m && Math.Abs(m - first) * 100 <= StableCents;
            if (!continues)
            {
                output.AddRange(Flush());
                if (!passes)
                {
                    output.Add(frame);
                    return output;
                }
                _runMidi = midi;
                _runStart = frame.Time;
            }
            if (_runConfirmed)
            {
                output.Add(frame);
            }
            else
            {
                _held.Add(frame);
                if (frame.Time - _runStart + KaraokePitch.HopSeconds >= StableSeconds - 1e-6)
                {
                    _runConfirmed = true;
                    output.AddRange(_held);
                    _held.Clear();
                }
            }
            return output;
        }
    }

    /// <summary>The difference between two notes in cents, octaves folded out (−600…600): a singer an octave from the record is on the note.</summary>
    public static double FoldedCents(double midi, double reference)
    {
        var folded = (midi - reference) * 100 % 1200;
        if (folded > 600) return folded - 1200;
        if (folded < -600) return folded + 1200;
        return folded;
    }
}

public sealed partial class KaraokeScorer
{
    /// <summary>
    /// Pitch for the held <paramref name="notes"/>: each against the reference melody where a confident reference covers
    /// it, else against the harmony (Key fit), else left out. Its share (0–1), breakdown, and Key fit's own breakdown.
    /// <paramref name="offset"/> is the singer's steady lag behind the lyrics, which the song's own vocal doesn't have.
    /// </summary>
    public static (double Share, KaraokePitchDetail Detail, KaraokeKeyFitDetail KeyFit) Pitch(IReadOnlyList<HeldNote> notes, KaraokeHarmony.Track? harmony,
                                                                                            KaraokeMelody.Reference? reference, (double From, double To)? span, double offset)
    {
        var key = KeyFit(notes, harmony, span);
        var coverageOfReference = 0.0;
        if (reference is not null && span is { } s && s.To > s.From)
        {
            var heard = reference.In(s.From - offset, s.To - offset).Count(f => f.Confident);
            coverageOfReference = Math.Min(1, heard * KaraokePitch.HopSeconds / (s.To - s.From));
        }
        var detail = new KaraokePitchDetail { MelodyTracked = reference is not null, ReferenceCoverage = coverageOfReference };
        var tuning = harmony?.Tuning ?? 0;
        double weighted = 0, seconds = 0, melodySeconds = 0, keySeconds = 0;
        var judged = new List<KaraokePitchNote>();
        foreach (var note in notes)
        {
            KaraokePitchNote added;
            if (reference is not null && MelodyNote(note, reference, offset, tuning) is { } byMelody)
            {
                added = byMelody;
                melodySeconds += added.Seconds;
            }
            else if (key.Detail.Available && note.Times.Count > 0
                     && key.Detail.Notes.Cast<KaraokeKeyFitNote?>().FirstOrDefault(n => n!.Value.Start == note.Times[0]) is { } byKey)
            {
                added = new KaraokePitchNote(byKey.Start, byKey.End, byKey.Midi, KaraokePitchSource.KeyFit, byKey.Fit * byKey.InTune, byKey.Cents,
                                             byKey.InTune, byKey.Seconds);
                keySeconds += added.Seconds;
            }
            else
            {
                continue;
            }
            judged.Add(added);
            weighted += added.Score * added.Seconds;
            seconds += added.Seconds;
        }
        detail = detail with { Notes = judged };
        if (!(seconds > 0))
        {
            // Nothing judged. No held notes, with something to judge by: judged, at nothing (as Steadiness is). Otherwise left out.
            var couldJudge = key.Detail.Available || detail.ReferenceCoverage > 0;
            if (notes.Count == 0 && couldJudge) return (0, detail, key.Detail);
            var why = couldJudge ? KaraokePitchUnavailable.NothingToJudge : key.Detail.Unavailable ?? KaraokePitchUnavailable.NoSystemAudio;
            return (0, detail with { Unavailable = why }, key.Detail);
        }
        detail = detail with { MelodyShare = melodySeconds / seconds, KeyFitShare = keySeconds / seconds };
        var coverage = Math.Min(1, (double)judged.Count / KaraokeScoring.PitchMinimumNotes);
        return (Clamp(weighted / seconds * coverage), detail, key.Detail);
    }

    /// <summary>One held note against the reference, or null when under <see cref="KaraokeScoring.MelodyCoverage"/> of its frames met a confident reference frame.</summary>
    public static KaraokePitchNote? MelodyNote(HeldNote note, KaraokeMelody.Reference reference, double offset, double tuning)
    {
        if (note.Times.Count == 0 || note.Times.Count != note.Hz.Count) return null;
        double first = note.Times[0], last = note.Times[^1];
        const double slack = KaraokeScoring.MelodySlack;
        var candidates = reference.In(first - offset - slack, last - offset + slack).Where(f => f.Confident && f.Midi is not null).ToArray();
        if (candidates.Length == 0) return null;
        var credits = new List<double>();
        var differences = new List<double>();
        var low = 0;
        for (var k = 0; k < note.Times.Count; k++)
        {
            var hz = note.Hz[k];
            if (!(hz > 0)) continue;
            var at = note.Times[k] - offset;
            while (low < candidates.Length && candidates[low].Time < at - slack) low++;
            double? best = null;
            for (var index = low; index < candidates.Length && candidates[index].Time <= at + slack; index++)
            {
                var d = KaraokeMelody.FoldedCents(KaraokePitch.Midi(hz), candidates[index].Midi!.Value);
                if (best is not { } b || Math.Abs(d) < Math.Abs(b)) best = d;
            }
            if (best is not { } found) continue;
            differences.Add(found);
            credits.Add(MelodyCredit(found));
        }
        if (credits.Count == 0 || credits.Count < KaraokeScoring.MelodyCoverage * note.Times.Count || Median(note.Hz) is not { } median || !(median > 0))
            return null;
        var midi = KaraokePitch.Midi(median) - tuning / 100;
        var inTune = InTune((midi - Math.Round(midi, MidpointRounding.AwayFromZero)) * 100);
        var mean = credits.Average();
        return new KaraokePitchNote(first, last, midi, KaraokePitchSource.Melody, mean * inTune, Median(differences) ?? 0, inTune,
                                    credits.Count * KaraokePitch.HopSeconds);
    }

    /// <summary>1 within ±<see cref="KaraokeScoring.MelodyFullCents"/> (octave-folded), falling linearly to 0 at ±<see cref="KaraokeScoring.MelodyZeroCents"/>.</summary>
    public static double MelodyCredit(double cents)
    {
        var off = Math.Abs(cents);
        const double full = KaraokeScoring.MelodyFullCents, zero = KaraokeScoring.MelodyZeroCents;
        return off <= full ? 1 : Math.Max(0, 1 - (off - full) / (zero - full));
    }
}
