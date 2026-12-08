// The Cheer pad's sounds (ported from the Mac's KaraokeCheerSynth.swift, b9f8b37 and f990254; Lunalyr's own lines).
// The pad plays four real crowd recordings, bundled as Cheer-<Title>.m4a in Assets\Cheer next to Lunalyr.exe (CC0 from
// Freesound; see THIRD-PARTY-NOTICES): trimmed, faded and levelled to the same loudness, mono at 44.1 kHz, decoded by
// Lunalyr.Platform.Windows' KaraokeCheerRecordings. The sounds made in code below are only a fallback, played if a
// recording can't be read. Each is drawn from a fixed seed, so the same sound comes out every time and the tests check
// it as plain numbers. Nothing here plays anything; the player (Lunalyr.Platform.Windows' KaraokeCheerOutput) takes the
// buffers.
//
// - Applause: sixteen clappers, each a train of short noise bursts through a band-pass of its own (900–2600 Hz),
//   clapping at 3.4–5.2 a second with a little jitter and stopping one by one.
// - Cheer: ten voices, a saw at 170–400 Hz rising 3–7 semitones, through two formants that rise ("wo" to "yeah"), over a
//   crowd of band-passed noise whose centre rises with them.
// - Laugh: three voices of short "ha" pulses: an aspirated start, then a voiced "a" (F1 780, F2 1250) on a pitch that
//   falls through the laugh.
// - Wow: four voices on a two-formant glide, "oo" to "ah" and back to "o", the pitch up then down.
//
// Every sound gets the same small room (four combs and two all-passes), short fades at both ends, and is normalised to
// Peak (−3 dBFS).

namespace Lunalyr.Core.Karaoke.CheerPad;

/// <summary>The Cheer pad's four sounds, in the pad's order.</summary>
public enum KaraokeCheerSound
{
    Applause,
    Cheer,
    Laugh,
    Wow,
}

/// <summary>The sounds' titles and the Mac's raw values.</summary>
public static class KaraokeCheerSounds
{
    public static readonly IReadOnlyList<KaraokeCheerSound> All =
        [KaraokeCheerSound.Applause, KaraokeCheerSound.Cheer, KaraokeCheerSound.Laugh, KaraokeCheerSound.Wow];

    public static string Title(KaraokeCheerSound sound) => sound switch
    {
        KaraokeCheerSound.Applause => "Applause",
        KaraokeCheerSound.Cheer => "Cheer",
        KaraokeCheerSound.Laugh => "Laugh",
        _ => "Wow",
    };

    /// <summary>The Mac's raw value ("applause", …).</summary>
    public static string Id(KaraokeCheerSound sound) => Title(sound).ToLowerInvariant();

    /// <summary>The bundled recording's name, without <c>.m4a</c> ("Cheer-Applause"; the Mac's <c>recording</c>, f990254).</summary>
    public static string Recording(KaraokeCheerSound sound) => $"Cheer-{Title(sound)}";
}

/// <summary>Seeded random numbers (SplitMix64): the same seed, the same sound.</summary>
public struct KaraokeCheerRandom(ulong seed)
{
    private ulong _state = seed;

    public ulong Next()
    {
        unchecked
        {
            _state += 0x9E37_79B9_7F4A_7C15;
            var z = _state;
            z = (z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9;
            z = (z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB;
            return z ^ (z >> 31);
        }
    }

    /// <summary>0 ..&lt; 1.</summary>
    public double Unit() => (Next() >> 11) * (1.0 / (1UL << 53));

    public double Range(double low, double high) => low + (high - low) * Unit();

    /// <summary>White noise, −1 ..&lt; 1.</summary>
    public double Noise() => Unit() * 2 - 1;
}

/// <summary>A second-order filter (RBJ's cookbook), transposed direct form II.</summary>
public struct KaraokeCheerFilter
{
    private double _b0, _b1, _b2, _a1, _a2;
    private double _z1, _z2;

    public KaraokeCheerFilter() => _b0 = 1;

    /// <summary>A band-pass with 0 dB at <paramref name="frequency"/>.</summary>
    public void BandPass(double frequency, double q, double rate)
    {
        var (cosine, alpha) = Terms(frequency, q, rate);
        Set(alpha, 0, -alpha, 1 + alpha, -2 * cosine, 1 - alpha);
    }

    public void HighPass(double frequency, double q, double rate)
    {
        var (cosine, alpha) = Terms(frequency, q, rate);
        Set((1 + cosine) / 2, -(1 + cosine), (1 + cosine) / 2, 1 + alpha, -2 * cosine, 1 - alpha);
    }

    public double Process(double x)
    {
        var y = _b0 * x + _z1;
        _z1 = _b1 * x - _a1 * y + _z2;
        _z2 = _b2 * x - _a2 * y;
        return y;
    }

    private static (double Cosine, double Alpha) Terms(double frequency, double q, double rate)
    {
        var f = Math.Min(Math.Max(frequency, 20), rate * 0.45);
        var w = 2 * Math.PI * f / rate;
        return (Math.Cos(w), Math.Sin(w) / (2 * Math.Max(q, 0.1)));
    }

    private void Set(double n0, double n1, double n2, double d0, double d1, double d2)
    {
        _b0 = n0 / d0;
        _b1 = n1 / d0;
        _b2 = n2 / d0;
        _a1 = d1 / d0;
        _a2 = d2 / d0;
    }
}

/// <summary>The four sounds as mono float buffers at <see cref="SampleRate"/>.</summary>
public static class KaraokeCheerSynth
{
    public const double SampleRate = 44_100.0;
    /// <summary>Every sound's highest sample (−3 dBFS): well clear of clipping, and mixed with the song by the Cheer volume on top.</summary>
    public const float Peak = 0.708f;

    /// <summary>How long each sound lasts (s).</summary>
    public static double Duration(KaraokeCheerSound sound) => sound switch
    {
        KaraokeCheerSound.Applause => 2.8,
        KaraokeCheerSound.Cheer => 2.4,
        KaraokeCheerSound.Laugh => 1.9,
        _ => 1.5,
    };

    public static int Frames(KaraokeCheerSound sound) => (int)(Duration(sound) * SampleRate);

    /// <summary>The sound, mono at <see cref="SampleRate"/>, ready to play.</summary>
    public static float[] Samples(KaraokeCheerSound sound)
    {
        var raw = sound switch
        {
            KaraokeCheerSound.Applause => Applause(),
            KaraokeCheerSound.Cheer => Cheer(),
            KaraokeCheerSound.Laugh => Laugh(),
            _ => Wow(),
        };
        return Finish(raw, sound is KaraokeCheerSound.Applause or KaraokeCheerSound.Cheer ? 0.2 : 0.12);
    }

    // ---- The four sounds ----

    public static double[] Applause(ulong seed = 0xC1A9)
    {
        var random = new KaraokeCheerRandom(seed);
        var count = Frames(KaraokeCheerSound.Applause);
        const double rate = SampleRate;
        var output = new double[count];
        var excite = new double[count];
        for (var clapper = 0; clapper < 16; clapper++)
        {
            KaraokeCheerFilter body = new(), snap = new();
            body.BandPass(random.Range(900, 2600), random.Range(0.9, 2.0), rate);
            snap.HighPass(400, 0.7, rate);
            var pace = random.Range(3.4, 5.2);
            var level = random.Range(0.45, 1.0);
            var stop = random.Range(1.5, 2.6);
            Array.Clear(excite);
            var t = random.Range(0, 0.22);
            while (t < stop)
            {
                var start = (int)(t * rate);
                var decay = random.Range(0.005, 0.012);
                var length = (int)(decay * 6 * rate);
                // Each clapper tires over its last 0.6 s.
                var amplitude = level * random.Range(0.6, 1.0) * Math.Min(1, (stop - t) / 0.6);
                for (var k = 0; k < length; k++)
                {
                    if (start + k >= count) continue;
                    var age = k / rate;
                    excite[start + k] += amplitude * (1 - Math.Exp(-age / 0.0007)) * Math.Exp(-age / decay) * random.Noise();
                }
                t += random.Range(0.88, 1.12) / pace;
            }
            for (var i = 0; i < count; i++)
            {
                var x = snap.Process(excite[i]);
                output[i] += body.Process(x) * 0.85 + x * 0.15;
            }
        }
        return output;
    }

    public static double[] Cheer(ulong seed = 0xC4EE)
    {
        var random = new KaraokeCheerRandom(seed);
        var count = Frames(KaraokeCheerSound.Cheer);
        const double rate = SampleRate;
        var output = new double[count];
        for (var v = 0; v < 10; v++)
        {
            var @base = random.Range(170, 400);
            var rise = random.Range(3, 7);
            var onset = random.Range(0, 0.18);
            var release = random.Range(1.3, 1.85);
            var vibratoRate = random.Range(5, 6.5);
            var vibratoPhase = random.Range(0, 2 * Math.PI);
            var formants = random.Range(0.92, 1.1);
            var level = random.Range(0.6, 1.0);
            Voice(output, onset, Duration(KaraokeCheerSound.Cheer) - onset, ref random,
                  pitch: t =>
                  {
                      var up = rise * Ease(t / 0.35);
                      var vibrato = 0.35 * Smooth((t - 0.35) / 0.3) * Math.Sin(2 * Math.PI * vibratoRate * t + vibratoPhase);
                      var fall = -2 * Smooth((t - release) / 0.5);
                      return @base * Semitones(up + vibrato + fall);
                  },
                  f1: t => formants * (420 + 380 * Ease(t / 0.5)),
                  f2: t => formants * (1100 + 700 * Ease(t / 0.6)),
                  breath: _ => 0.12,
                  gain: t => level * Smooth(t / 0.06) * (1 - Smooth((t - release) / 0.5)));
        }
        // The crowd under the voices: noise whose band rises with them.
        var band = new KaraokeCheerFilter();
        for (var i = 0; i < count; i++)
        {
            var t = i / rate;
            if (i % 32 == 0) band.BandPass(700 + 1000 * Ease(t / 0.6), 1.1, rate);
            var envelope = Smooth(t / 0.1) * (1 - Smooth((t - 1.7) / 0.6));
            output[i] += band.Process(random.Noise()) * 0.55 * envelope;
        }
        return output;
    }

    public static double[] Laugh(ulong seed = 0x1A6F)
    {
        var random = new KaraokeCheerRandom(seed);
        var output = new double[Frames(KaraokeCheerSound.Laugh)];
        (double Pitch, double Offset, int Syllables, double Level)[] voices = [(250, 0, 7, 1.0), (330, 0.06, 6, 0.75), (175, 0.16, 6, 0.85)];
        foreach (var voice in voices)
        {
            var period = random.Range(0.165, 0.2);
            var formants = random.Range(0.94, 1.08);
            var start = voice.Offset;
            for (var syllable = 0; syllable < voice.Syllables; syllable++)
            {
                var j = (double)syllable;
                var length = random.Range(0.085, 0.1) + 0.035;
                var pitch = voice.Pitch * (1 - 0.03 * j);
                var level = voice.Level * (1 - 0.09 * j);
                Voice(output, start, length, ref random,
                      pitch: t => pitch * (1.06 - 0.12 * Math.Min(1, t / length)),
                      f1: _ => formants * 780,
                      f2: _ => formants * 1250,
                      // "h", then the voiced "a".
                      breath: t => t < 0.022 ? 0.9 : 0.1,
                      gain: t => level * Smooth(t / 0.008) * (1 - Smooth((t - (length - 0.05)) / 0.05)));
                start += period * (1 + 0.04 * j);
            }
        }
        return output;
    }

    public static double[] Wow(ulong seed = 0x3A0F)
    {
        var random = new KaraokeCheerRandom(seed);
        var output = new double[Frames(KaraokeCheerSound.Wow)];
        var total = Duration(KaraokeCheerSound.Wow);
        for (var v = 0; v < 4; v++)
        {
            var @base = random.Range(140, 300);
            var onset = random.Range(0, 0.1);
            var formants = random.Range(0.94, 1.08);
            var level = random.Range(0.7, 1.0);
            var length = total - onset;
            Voice(output, onset, length, ref random,
                  pitch: t => @base * Semitones(4 * Ease(t / 0.4) - 7 * Smooth((t - 0.45) / 0.85)),
                  f1: t => formants * (320 + 400 * Ease(t / 0.45) - 120 * Smooth((t - 0.5) / 0.8)),
                  f2: t => formants * (750 + 400 * Ease(t / 0.45) - 250 * Smooth((t - 0.5) / 0.8)),
                  breath: _ => 0.08,
                  gain: t => level * Smooth(t / 0.07) * (1 - Smooth((t - (length - 0.45)) / 0.45)));
        }
        return output;
    }

    // ---- Parts ----

    /// <summary>
    /// One voice added into <paramref name="output"/> from <paramref name="from"/> (s) for <paramref name="length"/> (s): a
    /// saw (band-limited with polyBLEP) at <paramref name="pitch"/>, mixed with breath noise, through two formants plus a
    /// fixed one at 2.7 kHz for presence. Each function takes the time since the voice began.
    /// </summary>
    public static void Voice(double[] output, double from, double length, ref KaraokeCheerRandom random,
                             Func<double, double> pitch, Func<double, double> f1, Func<double, double> f2,
                             Func<double, double> breath, Func<double, double> gain)
    {
        ArgumentNullException.ThrowIfNull(output);
        const double rate = SampleRate;
        var first = Math.Max(0, (int)(from * rate));
        var last = Math.Min(output.Length, (int)((from + length) * rate));
        if (first >= last) return;
        KaraokeCheerFilter one = new(), two = new(), presence = new();
        presence.BandPass(2700, 8, rate);
        var smoothing = 1 - Math.Exp(-2 * Math.PI * 3500 / rate);
        var phase = random.Unit();
        var soft = 0.0;
        for (var i = first; i < last; i++)
        {
            var t = (i - first) / rate;
            if ((i - first) % 32 == 0)
            {
                var a = f1(t);
                var b = f2(t);
                one.BandPass(a, a / 90, rate);
                two.BandPass(b, b / 120, rate);
            }
            var step = Math.Min(0.45, pitch(t) / rate);
            phase += step;
            if (phase >= 1) phase -= 1;
            var saw = 2 * phase - 1 - PolyBlep(phase, step);
            var air = breath(t);
            soft += (saw * (1 - air) + random.Noise() * air - soft) * smoothing;
            var y = one.Process(soft) + 0.7 * two.Process(soft) + 0.25 * presence.Process(soft);
            output[i] += y * gain(t);
        }
    }

    /// <summary>A little room, short fades at both ends, then normalised to <see cref="Peak"/>.</summary>
    public static float[] Finish(double[] dry, double wet)
    {
        var signal = Room(dry, wet);
        const double rate = SampleRate;
        var fadeIn = (int)(0.004 * rate);
        var fadeOut = (int)(0.06 * rate);
        for (var i = 0; i < signal.Length; i++)
        {
            if (i < fadeIn) signal[i] *= (double)i / fadeIn;
            var left = signal.Length - 1 - i;
            if (left < fadeOut) signal[i] *= (double)left / fadeOut;
        }
        var top = 0.0;
        foreach (var x in signal) top = Math.Max(top, Math.Abs(x));
        var result = new float[signal.Length];
        if (!(top > 0) || !double.IsFinite(top)) return result;
        var scale = Peak / top;
        for (var i = 0; i < signal.Length; i++) result[i] = (float)(signal[i] * scale);
        return result;
    }

    /// <summary>Schroeder's room: four damped combs in parallel, two all-passes after.</summary>
    public static double[] Room(double[] dry, double wet)
    {
        ArgumentNullException.ThrowIfNull(dry);
        const double rate = SampleRate;
        var reverb = new double[dry.Length];
        foreach (var seconds in (double[])[0.0297, 0.0371, 0.0411, 0.0437])
        {
            var delay = (int)(seconds * rate);
            var line = new double[delay];
            var at = 0;
            var damp = 0.0;
            for (var i = 0; i < dry.Length; i++)
            {
                var y = line[at];
                damp += (y - damp) * 0.6;
                line[at] = dry[i] + damp * 0.72;
                at = (at + 1) % delay;
                reverb[i] += y * 0.25;
            }
        }
        foreach (var delay in (int[])[(int)(0.005 * rate), (int)(0.0017 * rate)])
        {
            var line = new double[delay];
            var at = 0;
            for (var i = 0; i < reverb.Length; i++)
            {
                var buffered = line[at];
                var x = reverb[i];
                var y = -0.7 * x + buffered;
                line[at] = x + 0.7 * y;
                at = (at + 1) % delay;
                reverb[i] = y;
            }
        }
        var output = new double[dry.Length];
        for (var i = 0; i < dry.Length; i++) output[i] = dry[i] * (1 - wet) + reverb[i] * wet;
        return output;
    }

    public static double PolyBlep(double t, double dt)
    {
        if (!(dt > 0)) return 0;
        if (t < dt)
        {
            var x = t / dt;
            return x + x - x * x - 1;
        }
        if (t > 1 - dt)
        {
            var x = (t - 1) / dt;
            return x * x + x + x + 1;
        }
        return 0;
    }

    public static double Semitones(double n) => Math.Pow(2, n / 12);

    /// <summary>0 → 1, fast then settling (clamped).</summary>
    public static double Ease(double x)
    {
        var u = Math.Clamp(x, 0, 1);
        return 1 - (1 - u) * (1 - u);
    }

    /// <summary>0 → 1, smoothstep (clamped).</summary>
    public static double Smooth(double x)
    {
        var u = Math.Clamp(x, 0, 1);
        return u * u * (3 - 2 * u);
    }
}
