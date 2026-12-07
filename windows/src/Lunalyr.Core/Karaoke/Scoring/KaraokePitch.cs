// Karaoke scoring, Tier 1: the singer's pitch from the microphone. Ported from the Mac's KaraokePitch.swift (a201739,
// 8819ade; Test Builds 180–191, Lunalyr's own lines, no Verso lines).
//
// YIN (de Cheveigné and Kawahara, "YIN, a fundamental frequency estimator for speech and music", JASA 2002), written
// from the paper:
//   1. the difference function d(τ) = Σ (x_j − x_{j+τ})², j < W;
//   2. its cumulative mean normalised form d′(τ) = d(τ)·τ / Σ_{k=1…τ} d(k);
//   3. the first τ whose d′ falls under an absolute threshold, walked down to the bottom of its dip;
//   4. parabolic interpolation around that dip for a fractional period.
// The cross term of step 1 is one correlation; the two energy terms come from a running sum of squares. Voicing is the
// threshold plus a level gate; KaraokePitchSmoother then takes a short median, as a light stand-in for pYIN's HMM
// smoothing (Mauch and Dixon 2014; their GPL code is not used).

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>One analysed frame: the pitch (null when unvoiced), how clear the period was (1 − d′ at the chosen dip, 0–1) and the frame's RMS level (0–1 of full scale).</summary>
public readonly record struct KaraokePitchReading(double? Hz, double Clarity, double Rms)
{
    public static KaraokePitchReading Silent => new(null, 0, 0);
}

/// <summary>YIN pitch detection and the note maths around it.</summary>
public static class KaraokePitch
{
    /// <summary>Samples per analysis frame (about 46 ms at 44.1 kHz): half of it is the integration window W.</summary>
    public const int FrameLength = 2048;
    /// <summary>Seconds between frames (the hop): 10 ms, as CREPE and pYIN use.</summary>
    public const double HopSeconds = 0.010;
    /// <summary>The lowest and highest pitch searched: a low bass E2 (82 Hz) with room below, to a soprano's C6 with a little room above.</summary>
    public const double LowestHz = 65.0;
    public const double HighestHz = 1100.0;
    /// <summary>YIN's absolute threshold on d′. The paper finds 0.10–0.15 best; the upper end keeps a singer voiced through a noisy mic channel.</summary>
    public const double Threshold = 0.15;
    /// <summary>Below this RMS (about −54 dBFS) a frame is silence, whatever its shape.</summary>
    public const double SilenceRms = 0.002;

    /// <summary>The pitch of <paramref name="frame"/> (mono samples at <paramref name="sampleRate"/>). Pure. Any frame of at least 256 samples works.</summary>
    public static KaraokePitchReading Analyse(ReadOnlySpan<float> frame, double sampleRate)
    {
        var n = frame.Length;
        if (n < 256 || !(sampleRate > 0)) return KaraokePitchReading.Silent;
        double sumSquares = 0;
        for (var i = 0; i < n; i++) sumSquares += (double)frame[i] * frame[i];
        var rms = (double)MathF.Sqrt((float)(sumSquares / n));
        if (!double.IsFinite(rms)) return KaraokePitchReading.Silent;

        var window = n / 2;
        var tauMin = Math.Max(2, (int)Math.Floor(sampleRate / HighestHz));
        var tauMax = Math.Min(window - 1, (int)Math.Ceiling(sampleRate / LowestHz));
        if (tauMax <= tauMin + 2) return new KaraokePitchReading(null, 0, rms);

        // Cross term r(τ) = Σ_{j<W} x_j·x_{j+τ}, τ = 0…tauMax (single precision, as the Mac's vDSP_conv).
        var cross = new float[tauMax + 1];
        var head = frame[..window];
        for (var tau = 0; tau <= tauMax; tau++) cross[tau] = Dot(head, frame.Slice(tau, window));
        // Energy terms from a running sum of squares (in double, so long sums don't lose the small differences).
        var squares = new double[n + 1];
        for (var i = 0; i < n; i++) squares[i + 1] = squares[i] + (double)frame[i] * frame[i];
        var e0 = squares[window];

        // d′(τ), the cumulative mean normalised difference.
        var normalised = new double[tauMax + 1];
        normalised[0] = 1;
        var running = 0.0;
        for (var tau = 1; tau <= tauMax; tau++)
        {
            var energy = squares[tau + window] - squares[tau];
            var difference = Math.Max(0, e0 + energy - 2 * (double)cross[tau]);
            running += difference;
            normalised[tau] = running > 0 ? difference * tau / running : 1;
        }

        // The first dip under the threshold, walked to its bottom; failing that, the deepest point (as clarity, unvoiced).
        int? chosen = null;
        var t = tauMin;
        while (t <= tauMax)
        {
            if (normalised[t] < Threshold)
            {
                // The lowest point while d′ stays under the threshold (noise ripples on the dip's slope would stop a plain downhill walk early).
                var bottom = t;
                while (t + 1 <= tauMax && normalised[t + 1] < Threshold)
                {
                    t++;
                    if (normalised[t] < normalised[bottom]) bottom = t;
                }
                chosen = bottom;
                break;
            }
            t++;
        }
        if (chosen is not { } best)
        {
            var deepest = 1.0;
            for (var k = tauMin; k <= tauMax; k++) deepest = Math.Min(deepest, normalised[k]);
            return new KaraokePitchReading(null, Math.Clamp(1 - deepest, 0, 1), rms);
        }
        var clarity = Math.Clamp(1 - normalised[best], 0, 1);
        if (rms < SilenceRms) return new KaraokePitchReading(null, clarity, rms);

        // Parabolic interpolation through the dip and its neighbours.
        double period = best;
        if (best > 1 && best < tauMax)
        {
            double a = normalised[best - 1], b = normalised[best], c = normalised[best + 1];
            var curve = a - 2 * b + c;
            if (curve > 1e-12) period += Math.Clamp(0.5 * (a - c) / curve, -0.5, 0.5);
        }
        var hz = sampleRate / period;
        if (hz < LowestHz * 0.97 || hz > HighestHz * 1.03) return new KaraokePitchReading(null, clarity, rms);
        return new KaraokePitchReading(hz, clarity, rms);
    }

    /// <summary>Σ a·b over two spans of the same length, in SIMD lanes (single precision).</summary>
    private static float Dot(ReadOnlySpan<float> a, ReadOnlySpan<float> b)
    {
        var width = System.Numerics.Vector<float>.Count;
        var lanes = System.Numerics.Vector<float>.Zero;
        var i = 0;
        for (; i <= a.Length - width; i += width)
            lanes += new System.Numerics.Vector<float>(a[i..]) * new System.Numerics.Vector<float>(b[i..]);
        var sum = System.Numerics.Vector.Sum(lanes);
        for (; i < a.Length; i++) sum += a[i] * b[i];
        return sum;
    }

    /// <summary>Cents from <paramref name="reference"/> to <paramref name="hz"/> (1200 per octave).</summary>
    public static double Cents(double hz, double reference) => 1200 * Math.Log2(hz / reference);

    /// <summary>The fractional MIDI note of <paramref name="hz"/>: A4 = 440 Hz = 69, C4 = 261.63 Hz = 60.</summary>
    public static double Midi(double hz) => 69 + 12 * Math.Log2(hz / 440);

    /// <summary>The pitch (Hz) of a fractional MIDI note.</summary>
    public static double Hz(double midi) => 440 * Math.Pow(2, (midi - 69) / 12);
}

/// <summary>
/// A short running median over the raw readings' pitch, with octave slips folded back (YIN's typical slip is to twice
/// or half the period, for one or two frames). A new octave that lasts <see cref="OctaveAccept"/> frames in a row is
/// taken as sung, not a slip: the frames folded on the way are unfolded, so a legato octave leap shows as a leap. It
/// also holds voicing back until two frames in a row agree. Not thread-safe: one per stream.
/// </summary>
public sealed class KaraokePitchSmoother
{
    /// <summary>Frames in the median (50 ms at the 10 ms hop).</summary>
    public const int Window = 5;
    /// <summary>A new pitch this close (cents) to an octave of the recent median is taken as an octave slip and folded back…</summary>
    public const double OctaveTolerance = 60.0;
    /// <summary>…unless the octave lasts this many frames in a row (30 ms).</summary>
    public const int OctaveAccept = 3;

    // The window's pitches as used (folded) and as read (raw).
    private readonly List<(double? Used, double? Raw)> _recent = [];
    private int _voicedRun;
    // Frames in a row an octave off the median, and which way (+1 up, −1 down).
    private int _octaveRun;
    private int _octaveSide;

    public void Reset()
    {
        _recent.Clear();
        _voicedRun = 0;
        _octaveRun = 0;
        _octaveSide = 0;
    }

    /// <summary>The smoothed reading for <paramref name="reading"/>, the newest frame.</summary>
    public KaraokePitchReading Push(KaraokePitchReading reading)
    {
        var hz = reading.Hz;
        var history = new List<double>(_recent.Count);
        foreach (var entry in _recent) if (entry.Used is { } used) history.Add(used);
        var side = 0;
        if (hz is { } raw && history.Count >= 3)
        {
            var away = KaraokePitch.Cents(raw, Median(history));
            if (Math.Abs(away - 1200) < OctaveTolerance) side = 1;
            else if (Math.Abs(away + 1200) < OctaveTolerance) side = -1;
        }
        if (side != 0 && hz is { } slipped)
        {
            _octaveRun = side == _octaveSide ? _octaveRun + 1 : 1;
            _octaveSide = side;
            if (_octaveRun >= OctaveAccept)
            {
                // The new octave has lasted: it was sung. Unfold the frames folded on the way, so the median moves with it.
                for (var index = Math.Max(0, _recent.Count - (_octaveRun - 1)); index < _recent.Count; index++)
                    _recent[index] = (_recent[index].Raw, _recent[index].Raw);
                _octaveRun = 0;
                _octaveSide = 0;
            }
            else
            {
                hz = side > 0 ? slipped / 2 : slipped * 2;
            }
        }
        else
        {
            _octaveRun = 0;
            _octaveSide = 0;
        }
        _recent.Add((hz, reading.Hz));
        if (_recent.Count > Window) _recent.RemoveRange(0, _recent.Count - Window);
        _voicedRun = hz is null ? 0 : _voicedRun + 1;
        if (hz is null || _voicedRun < 2) return reading with { Hz = null };
        var voiced = new List<double>(_recent.Count);
        foreach (var entry in _recent) if (entry.Used is { } used) voiced.Add(used);
        return reading with { Hz = Median(voiced) };
    }

    /// <summary>The median of <paramref name="values"/> (the mean of the middle two for an even count; 0 for none).</summary>
    public static double Median(IReadOnlyList<double> values)
    {
        if (values.Count == 0) return 0;
        var sorted = values.ToArray();
        Array.Sort(sorted);
        var mid = sorted.Length / 2;
        return sorted.Length % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
    }
}
