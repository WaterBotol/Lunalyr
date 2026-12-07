// Karaoke scoring, Key fit: the song's key and chords, from its sound. Ported from the Mac's KaraokeHarmony.swift
// (310ef90; Test Builds 180–191, Lunalyr's own lines, no Verso lines). The PC plays the song, and the visualisers'
// loopback capture already hears it; from that sound this works out which notes fit: the key and the chord under each
// moment. It never reads the singer.
//   1. Mono, low-passed and resampled to AnalysisRate (11,025 Hz).
//   2. Every HopLength samples (about 100 ms), a 4096-sample Hann window and an FFT. Only spectral peaks count (local
//      maxima within PeakFloor of the strongest, placed by parabolic interpolation).
//   3. Each peak from LowestHz to HighestHz, log-compressed relative to the frame's strongest, goes into a 120-bin
//      pitch-class profile (10 cents a bin), and its tuning into a phasor.
//   4. At the song's end (Track): the song's tuning, then 12-bin chroma centred on the song's own semitones; the key
//      from Krumhansl–Kessler profiles over a two-sided exponential window; the chords from 24 triad templates plus
//      no-chord, smoothed by a Viterbi pass with a cost for changing chord.
// Pure and deterministic: tests feed it synthetic chords. Nothing is recorded: each window is reduced to 120 numbers.
// Where the Mac uses vDSP, this uses the visualisers' RealFft (vDSP's scaling) and plain loops.

using Lunalyr.Core.Visualisers;

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>The song's harmony from its sound (Mac <c>KaraokeHarmony</c>).</summary>
public static class KaraokeHarmony
{
    public const double AnalysisRate = 11_025.0;
    public const int WindowLength = 4_096;
    /// <summary>1102 samples: 99.95 ms.</summary>
    public const int HopLength = 1_102;
    public const double HopSeconds = HopLength / AnalysisRate;
    /// <summary>The low-pass taken before resampling (8th-order Butterworth).</summary>
    public const double LowPassHz = 4_500.0;
    /// <summary>The bins folded into pitch classes: C2 (65.4 Hz) to B6 (1976 Hz).</summary>
    public const double LowestHz = 65.0;
    public const double HighestHz = 2_000.0;
    /// <summary>Log compression of each peak, relative to the frame's strongest: log(1 + compression·|X|/max).</summary>
    public const double Compression = 10.0;
    /// <summary>Peaks more than 40 dB under the strongest are left out, and so are peaks under PeakProminence times the mean of the ±ProminenceBins around them.</summary>
    public const float PeakFloor = 0.01f;
    public const float PeakProminence = 3;
    public const int ProminenceBins = 16;
    /// <summary>A frame with fewer peaks than this has sound but no pitch content (no chord).</summary>
    public const int MinimumPeaks = 3;
    /// <summary>A window under this RMS (about −60 dBFS) is silence.</summary>
    public const float SilenceRms = 0.001f;
    public const int ProfileBinsPerSemitone = 10;
    public const int ProfileBins = 12 * ProfileBinsPerSemitone;
    /// <summary>The song's tuning is used when its phasor is at least this coherent; otherwise A440.</summary>
    public const double TuningMinimumStrength = 0.1;
    /// <summary>A gap this long (s) in the stamps starts the frames over.</summary>
    public const double Resync = 0.25;
    /// <summary>Time constant (s) of the key's exponential window, each side.</summary>
    public const double KeySeconds = 15.0;
    /// <summary>The share of the key's chroma taken from the chords found.</summary>
    public const double KeyChordShare = 0.75;
    /// <summary>Chord likelihoods: softmax(similarity / temperature). The no-chord template is flat, less NoChordBias.</summary>
    public const double ChordTemperature = 0.05;
    public const double NoChordBias = 0.1;
    /// <summary>Changing chord costs this many nats in the Viterbi pass.</summary>
    public const double ChordChangeCost = 8.0;
    /// <summary>A gap this long (s) between frames starts the chord path afresh.</summary>
    public const double ChordBreak = 1.0;
    /// <summary>A moment's chord confidence: the chosen chord's probability, averaged over this centred window (s).</summary>
    public const double ChordConfidenceWindow = 0.8;

    /// <summary>Krumhansl–Kessler probe-tone profiles (1982), from the tonic.</summary>
    public static IReadOnlyList<double> MajorProfile { get; } = [6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88];
    public static IReadOnlyList<double> MinorProfile { get; } = [6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17];

    // ---- One frame ----

    /// <summary>
    /// What one window leaves behind: its time (the window's centre), its level, the pitch-class profile (empty when
    /// silent) and the tuning phasor (Σ w·cos, Σ w·sin of each peak's offset from A440's semitones, and Σ w).
    /// </summary>
    public sealed record Frame(double Time, float Rms, float[] Profile, (double X, double Y, double W) Tuning)
    {
        public bool Silent => Profile.Length == 0;

        public bool Equals(Frame? other) =>
            other is not null && Time == other.Time && Rms == other.Rms && Tuning == other.Tuning && Profile.AsSpan().SequenceEqual(other.Profile);

        public override int GetHashCode() => HashCode.Combine(Time, Rms, Profile.Length);
    }

    /// <summary>Turns 4096-sample windows at <see cref="AnalysisRate"/> into frames. Buffers made once. Not thread-safe.</summary>
    public sealed class Analyser
    {
        private readonly RealFft _fft = new(WindowLength);
        private readonly float[] _window = new float[WindowLength];
        private readonly float[] _windowed = new float[WindowLength];
        private readonly float[] _power = new float[WindowLength / 2];
        private readonly float[] _magnitudes = new float[WindowLength / 2];
        private readonly float[] _sums = new float[WindowLength / 2];
        private readonly int _firstBin;
        private readonly int _lastBin;

        public Analyser()
        {
            const int n = WindowLength;
            // vDSP's denormalised Hann window over the whole length (periodic: N in the denominator).
            for (var i = 0; i < n; i++) _window[i] = (float)(0.5 * (1 - Math.Cos(2 * Math.PI * i / n)));
            const double binHz = AnalysisRate / n;
            const int side = ProminenceBins;
            _firstBin = Math.Max(side + 1, (int)Math.Floor(LowestHz / binHz) - 1);
            _lastBin = Math.Min(n / 2 - side - 2, (int)Math.Ceiling(HighestHz / binHz) + 1);
        }

        /// <summary>One frame from <see cref="WindowLength"/> samples at <see cref="AnalysisRate"/>.</summary>
        public Frame Analyse(ReadOnlySpan<float> samples, double time)
        {
            const int n = WindowLength;
            double squares = 0;
            for (var i = 0; i < n; i++) squares += samples[i] * samples[i];
            var rms = MathF.Sqrt((float)(squares / n));
            if (!float.IsFinite(rms) || rms < SilenceRms) return new Frame(time, float.IsFinite(rms) ? rms : 0, [], (0, 0, 0));
            for (var i = 0; i < n; i++) _windowed[i] = samples[i] * _window[i];
            _fft.PowerSpectrum(_windowed, _power);
            // Bin 0 packs DC and Nyquist; neither is used.
            for (var k = 0; k < n / 2; k++) _magnitudes[k] = MathF.Sqrt(_power[k]);
            var strongest = 0f;
            for (var k = _firstBin; k <= _lastBin; k++) strongest = Math.Max(strongest, _magnitudes[k]);
            var profile = new float[ProfileBins];
            double tx = 0, ty = 0, tw = 0;
            if (!(strongest > 0) || !float.IsFinite(strongest)) return new Frame(time, rms, profile, (0, 0, 0));
            var floor = strongest * PeakFloor;
            // sums[k − firstBin] = Σ magnitudes over k ± ProminenceBins.
            const int side = ProminenceBins, span = 2 * side + 1;
            for (var k = _firstBin; k <= _lastBin; k++)
            {
                float sum = 0;
                for (var j = k - side; j <= k + side; j++) sum += _magnitudes[j];
                _sums[k - _firstBin] = sum;
            }
            const float prominence = PeakProminence / span;
            var peaks = 0;
            const double binHz = AnalysisRate / n;
            for (var k = _firstBin + 1; k < _lastBin; k++)
            {
                var b = _magnitudes[k];
                if (!(b > floor) || !(b > _magnitudes[k - 1]) || !(b >= _magnitudes[k + 1]) || !(b >= prominence * _sums[k - _firstBin])) continue;
                // Parabolic interpolation on log magnitude.
                double la = Math.Log(Math.Max(_magnitudes[k - 1], 1e-12)), lb = Math.Log(b), lc = Math.Log(Math.Max(_magnitudes[k + 1], 1e-12));
                var curve = la - 2 * lb + lc;
                var p = curve < 0 ? Math.Clamp(0.5 * (la - lc) / curve, -0.5, 0.5) : 0;
                var hz = (k + p) * binHz;
                if (hz < LowestHz || hz > HighestHz) continue;
                var height = Math.Exp(lb - 0.25 * (la - lc) * p) / strongest;
                var weight = Math.Log(1 + Compression * height);
                var midi = 69 + 12 * Math.Log2(hz / 440);
                // Cents above C, within the octave.
                var fromC = midi * 100 % 1200;
                var cents = fromC < 0 ? fromC + 1200 : fromC;
                profile[Math.Min(ProfileBins - 1, (int)(cents / 100 * ProfileBinsPerSemitone))] += (float)weight;
                var offset = (midi - Math.Round(midi, MidpointRounding.AwayFromZero)) * 2 * Math.PI;
                tx += weight * Math.Cos(offset);
                ty += weight * Math.Sin(offset);
                tw += weight;
                peaks++;
            }
            if (peaks < MinimumPeaks) return new Frame(time, rms, new float[ProfileBins], (0, 0, 0));
            return new Frame(time, rms, profile, (tx, ty, tw));
        }

        /// <summary>Frames from a whole mono buffer at <see cref="AnalysisRate"/>, the first window at <paramref name="start"/> (tests).</summary>
        public IReadOnlyList<Frame> Frames(ReadOnlySpan<float> samples, double start = 0)
        {
            var frames = new List<Frame>();
            for (var offset = 0; offset + WindowLength <= samples.Length; offset += HopLength)
                frames.Add(Analyse(samples.Slice(offset, WindowLength), start + (offset + WindowLength / 2.0) / AnalysisRate));
            return frames;
        }
    }

    // ---- The live stream ----

    /// <summary>
    /// Captured audio in, frames out: downmix to mono, low-pass, resample to <see cref="AnalysisRate"/>, cut windows every
    /// <see cref="HopLength"/>, and stamp each frame at its centre on the clock the chunks are stamped with. A change of
    /// rate or a gap in the stamps starts over. Not thread-safe.
    /// </summary>
    public sealed class Stream
    {
        private readonly Analyser _analyser = new();
        private Resampler? _resampler;
        private readonly List<float> _pending = [];
        private double _pendingStart;
        private double? _expected;

        public void Reset()
        {
            _resampler = null;
            _pending.Clear();
            _expected = null;
        }

        /// <summary>Frames completed by a chunk (<paramref name="right"/> empty for mono) starting at <paramref name="start"/> (s).</summary>
        public IReadOnlyList<Frame> Push(ReadOnlySpan<float> left, ReadOnlySpan<float> right, double rate, double start)
        {
            var count = left.Length;
            if (count <= 0 || !(rate >= 8_000) || !double.IsFinite(rate) || !double.IsFinite(start)) return [];
            if (_resampler?.Rate != rate || _expected is not { } expected || Math.Abs(start - expected) > Resync)
            {
                Reset();
                _resampler = new Resampler(rate);
            }
            _expected = start + count / rate;
            var mono = new float[count];
            if (right.Length >= count) for (var i = 0; i < count; i++) mono[i] = (left[i] + right[i]) * 0.5f;
            else left.CopyTo(mono);
            var resampled = _resampler!.Push(mono);
            // Pending empties only on a reset, when the first output falls on the chunk's first sample.
            if (_pending.Count == 0) _pendingStart = start;
            _pending.AddRange(resampled);
            var frames = new List<Frame>();
            var span = System.Runtime.InteropServices.CollectionsMarshal.AsSpan(_pending);
            var consumed = 0;
            while (span.Length - consumed >= WindowLength)
            {
                frames.Add(_analyser.Analyse(span.Slice(consumed, WindowLength), _pendingStart + WindowLength / 2.0 / AnalysisRate));
                consumed += HopLength;
                _pendingStart += HopLength / AnalysisRate;
            }
            if (consumed > 0) _pending.RemoveRange(0, consumed);
            return frames;
        }
    }

    /// <summary>Low-pass (8th-order Butterworth at <see cref="LowPassHz"/>), then linear interpolation to <see cref="AnalysisRate"/>. State carries over between chunks.</summary>
    public sealed class Resampler
    {
        private readonly double _step;
        private readonly double[]? _coefficients;
        private readonly double[] _state = new double[8];
        // The next output's position, in input samples from the start of the next chunk (−1…0 reaches back to _previous).
        private double _position;
        private float _previous;

        public Resampler(double rate)
        {
            Rate = rate;
            _step = rate / AnalysisRate;
            // Butterworth Q values for four 2nd-order sections (8th order).
            double[] qs = [0.50980, 0.60134, 0.89998, 2.56292];
            var w0 = 2 * Math.PI * Math.Min(LowPassHz, rate * 0.45) / rate;
            if (_step > 1.0001)
            {
                _coefficients = new double[20];
                for (var s = 0; s < 4; s++)
                {
                    double alpha = Math.Sin(w0) / (2 * qs[s]), c = Math.Cos(w0), a0 = 1 + alpha;
                    _coefficients[s * 5 + 0] = (1 - c) / 2 / a0;
                    _coefficients[s * 5 + 1] = (1 - c) / a0;
                    _coefficients[s * 5 + 2] = (1 - c) / 2 / a0;
                    _coefficients[s * 5 + 3] = -2 * c / a0;
                    _coefficients[s * 5 + 4] = (1 - alpha) / a0;
                }
            }
        }

        public double Rate { get; }

        public float[] Push(float[] input)
        {
            if (input.Length == 0) return [];
            var filtered = input;
            if (_coefficients is { } k)
            {
                filtered = new float[input.Length];
                for (var i = 0; i < input.Length; i++)
                {
                    double x = input[i];
                    for (var s = 0; s < 4; s++)
                    {
                        // Direct form II transposed.
                        var y = k[s * 5] * x + _state[s * 2];
                        _state[s * 2] = k[s * 5 + 1] * x - k[s * 5 + 3] * y + _state[s * 2 + 1];
                        _state[s * 2 + 1] = k[s * 5 + 2] * x - k[s * 5 + 4] * y;
                        x = y;
                    }
                    filtered[i] = (float)x;
                }
            }
            var output = new List<float>((int)(filtered.Length / _step) + 2);
            double last = filtered.Length - 1;
            while (_position <= last)
            {
                var index = (int)Math.Floor(_position);
                var fraction = (float)(_position - index);
                var a = index < 0 ? _previous : filtered[index];
                var b = index + 1 <= filtered.Length - 1 ? filtered[index + 1] : a;
                output.Add(a + (b - a) * fraction);
                _position += _step;
            }
            _position -= filtered.Length;
            _previous = filtered[^1];
            return [.. output];
        }
    }

    // ---- The song ----

    /// <summary>One moment of the song: its key and chord, each with a confidence.</summary>
    /// <param name="Chord">Null for silence or no chord.</param>
    /// <param name="ChordConfidence">0–1: the chord's probability, averaged over <see cref="ChordConfidenceWindow"/>.</param>
    /// <param name="KeyConfidence">The key profile's correlation with the accumulated chroma (−1…1).</param>
    public readonly record struct Moment(double Time, KaraokeChord? Chord, double ChordConfidence, KaraokeKey? Key, double KeyConfidence, bool Silent);

    /// <summary>The song's harmony, worked out from all its frames at once (so the chord smoothing and the key window are centred).</summary>
    public sealed class Track
    {
        public Track(IEnumerable<Frame> source)
        {
            var frames = source.Where(f => double.IsFinite(f.Time)).OrderBy(f => f.Time).ToArray();
            double sx = 0, sy = 0, sw = 0;
            foreach (var f in frames)
            {
                sx += f.Tuning.X;
                sy += f.Tuning.Y;
                sw += f.Tuning.W;
            }
            var strength = sw > 0 ? Math.Sqrt(sx * sx + sy * sy) / sw : 0;
            Tuning = strength >= TuningMinimumStrength ? Math.Atan2(sy, sx) / (2 * Math.PI) * 100 : 0;
            var chroma = frames.Select(f => Chroma(f, Tuning)).ToArray();
            Chroma = chroma;
            var times = frames.Select(f => f.Time).ToArray();
            var chords = Chords(chroma, times);
            var keyChroma = chroma.Select((c, i) => KeyChroma(c, chords[i].Chord, chords[i].Confidence)).ToArray();
            var keys = Keys(keyChroma, times);
            var total = new double[12];
            foreach (var c in keyChroma) for (var i = 0; i < 12; i++) total[i] += c[i];
            var whole = KeyOf(total);
            Key = whole?.Key;
            KeyConfidence = whole?.Correlation ?? 0;
            Moments = [.. frames.Select((f, i) => new Moment(f.Time, chords[i].Chord, chords[i].Confidence, keys[i]?.Key, keys[i]?.Correlation ?? 0, f.Silent))];
        }

        /// <summary>In time order.</summary>
        public IReadOnlyList<Moment> Moments { get; }
        /// <summary>The chroma of each moment (unit length; zero when silent).</summary>
        public IReadOnlyList<double[]> Chroma { get; }
        /// <summary>The song's tuning (cents from A440).</summary>
        public double Tuning { get; }
        /// <summary>The key of the whole song, and its correlation.</summary>
        public KaraokeKey? Key { get; }
        public double KeyConfidence { get; }
        /// <summary>Frames that heard sound.</summary>
        public int AudibleCount => Moments.Count(m => !m.Silent);

        /// <summary>Indices [lo, hi) of the moments inside [from, to].</summary>
        public (int Lo, int Hi) MomentsIn(double from, double to)
        {
            int low = 0, high = Moments.Count;
            while (low < high)
            {
                var mid = (low + high) / 2;
                if (Moments[mid].Time < from) low = mid + 1; else high = mid;
            }
            var end = low;
            while (end < Moments.Count && Moments[end].Time <= to) end++;
            return (low, end);
        }
    }

    /// <summary>12-bin chroma from a frame's profile, centred on the song's own semitones, unit length (zeros when silent).</summary>
    public static double[] Chroma(Frame frame, double tuning)
    {
        var chroma = new double[12];
        if (frame.Silent) return chroma;
        const double width = 100.0 / ProfileBinsPerSemitone;
        for (var bin = 0; bin < frame.Profile.Length; bin++)
        {
            var cents = (bin + 0.5) * width - tuning;
            var semitone = (int)Math.Round(cents / 100, MidpointRounding.AwayFromZero);
            chroma[((semitone % 12) + 12) % 12] += frame.Profile[bin];
        }
        var length = Math.Sqrt(chroma.Sum(c => c * c));
        if (length > 0) for (var i = 0; i < 12; i++) chroma[i] /= length;
        return chroma;
    }

    /// <summary>The chroma the key is judged on: <see cref="KeyChordShare"/> of it the found chord's tones (by its confidence), the rest the frame's own chroma.</summary>
    public static double[] KeyChroma(IReadOnlyList<double> chroma, KaraokeChord? chord, double confidence)
    {
        var result = chroma.Select(c => c * (1 - KeyChordShare)).ToArray();
        if (chord is not { } found) return result;
        var weight = KeyChordShare * Math.Clamp(confidence, 0, 1) / Math.Sqrt(3);
        foreach (var tone in found.Tones) result[tone] += weight;
        return result;
    }

    /// <summary>The best of the 24 keys for <paramref name="chroma"/>, with its Pearson correlation; null when there is nothing to judge.</summary>
    public static (KaraokeKey Key, double Correlation)? KeyOf(IReadOnlyList<double> chroma)
    {
        if (chroma.Count != 12 || !chroma.Any(c => c > 0)) return null;
        (KaraokeKey Key, double Correlation)? best = null;
        var rotated = new double[12];
        foreach (var key in KaraokeKey.All)
        {
            var profile = key.Minor ? MinorProfile : MajorProfile;
            for (var i = 0; i < 12; i++) rotated[i] = profile[((i - key.Tonic) % 12 + 12) % 12];
            var r = Pearson(chroma, rotated);
            if (best is null || r > best.Value.Correlation) best = (key, r);
        }
        return best;
    }

    /// <summary>Each frame's key over a two-sided exponential window (<see cref="KeySeconds"/> each side).</summary>
    public static IReadOnlyList<(KaraokeKey Key, double Correlation)?> Keys(IReadOnlyList<double[]> chroma, IReadOnlyList<double> times)
    {
        var n = chroma.Count;
        if (n == 0) return [];
        var forward = new double[n, 12];
        var backward = new double[n, 12];
        for (var i = 0; i < n; i++)
        {
            var decay = i > 0 ? Math.Exp(-Math.Max(0, times[i] - times[i - 1]) / KeySeconds) : 0;
            for (var p = 0; p < 12; p++) forward[i, p] = (i > 0 ? forward[i - 1, p] * decay : 0) + chroma[i][p];
        }
        for (var i = n - 1; i >= 0; i--)
        {
            var decay = i < n - 1 ? Math.Exp(-Math.Max(0, times[i + 1] - times[i]) / KeySeconds) : 0;
            for (var p = 0; p < 12; p++) backward[i, p] = (i < n - 1 ? backward[i + 1, p] * decay : 0) + chroma[i][p];
        }
        var result = new (KaraokeKey, double)?[n];
        var sum = new double[12];
        for (var i = 0; i < n; i++)
        {
            for (var p = 0; p < 12; p++) sum[p] = forward[i, p] + backward[i, p] - chroma[i][p];
            result[i] = KeyOf(sum);
        }
        return result;
    }

    /// <summary>The 24 triads' similarities (cosine, 0–1) and no-chord's, for one chroma.</summary>
    public static double[] Similarities(IReadOnlyList<double> chroma)
    {
        var result = new double[25];
        var length = Math.Sqrt(chroma.Sum(c => c * c));
        if (!(length > 0))
        {
            result[24] = 1;
            return result;
        }
        for (var c = 0; c < 24; c++)
        {
            var chord = KaraokeChord.All[c];
            var third = (chord.Root + (chord.Minor ? 3 : 4)) % 12;
            result[c] = (chroma[chord.Root] + chroma[third] + chroma[(chord.Root + 7) % 12]) / (Math.Sqrt(3) * length);
        }
        result[24] = chroma.Sum() / (Math.Sqrt(12) * length) - NoChordBias;
        return result;
    }

    /// <summary>The chord of each frame (null = no chord) and its confidence: a Viterbi path over the 25 states.</summary>
    public static IReadOnlyList<(KaraokeChord? Chord, double Confidence)> Chords(IReadOnlyList<double[]> chroma, IReadOnlyList<double> times)
    {
        var n = chroma.Count;
        const int states = 25;
        if (n == 0) return [];
        var emissions = new double[n][];
        var probabilities = new double[n][];
        for (var i = 0; i < n; i++)
        {
            var e = Similarities(chroma[i]);
            for (var s = 0; s < states; s++) e[s] /= ChordTemperature;
            emissions[i] = e;
            var top = e.Max();
            var exps = e.Select(v => Math.Exp(v - top)).ToArray();
            var total = exps.Sum();
            probabilities[i] = [.. exps.Select(v => v / total)];
        }
        var score = (double[])emissions[0].Clone();
        var back = new int[n, states];
        var next = new double[states];
        for (var i = 1; i < n; i++)
        {
            var fresh = times[i] - times[i - 1] > ChordBreak;
            var best = ArgMax(score);
            for (var s = 0; s < states; s++)
            {
                double stay = score[s], change = score[best] - (fresh ? 0 : ChordChangeCost);
                if (stay >= change)
                {
                    next[s] = stay + emissions[i][s];
                    back[i, s] = s;
                }
                else
                {
                    next[s] = change + emissions[i][s];
                    back[i, s] = best;
                }
            }
            // Keep the numbers small.
            var top = next.Max();
            for (var s = 0; s < states; s++) score[s] = next[s] - top;
        }
        var path = new int[n];
        path[n - 1] = ArgMax(score);
        for (var i = n - 1; i > 0; i--) path[i - 1] = back[i, path[i]];
        const double half = ChordConfidenceWindow / 2;
        int low = 0, high = 0;
        var result = new (KaraokeChord?, double)[n];
        for (var i = 0; i < n; i++)
        {
            while (times[low] < times[i] - half) low++;
            while (high + 1 < n && times[high + 1] <= times[i] + half) high++;
            var state = path[i];
            var confidence = 0.0;
            for (var j = low; j <= high; j++) confidence += probabilities[j][state];
            result[i] = (state < 24 ? KaraokeChord.All[state] : null, confidence / (high - low + 1));
        }
        return result;
    }

    // Swift's `indices.max { a[$0] < a[$1] }`: the first of equal maxima.
    private static int ArgMax(double[] values)
    {
        var best = 0;
        for (var i = 1; i < values.Length; i++) if (values[best] < values[i]) best = i;
        return best;
    }

    public static double Pearson(IReadOnlyList<double> a, IReadOnlyList<double> b)
    {
        double n = a.Count, ma = a.Sum() / n, mb = b.Sum() / n;
        double ab = 0, aa = 0, bb = 0;
        for (var i = 0; i < a.Count; i++)
        {
            ab += (a[i] - ma) * (b[i] - mb);
            aa += (a[i] - ma) * (a[i] - ma);
            bb += (b[i] - mb) * (b[i] - mb);
        }
        return aa > 0 && bb > 0 ? ab / Math.Sqrt(aa * bb) : 0;
    }
}
