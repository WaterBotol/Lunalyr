// Voice-lit lyrics (the Mac's KaraokeVoiceLit.swift, Test Build 191's 063c541; Lunalyr's own lines), the maths: while
// Scoring listens to a picked mic, the word being sung lights with the singer's voice: a glow in the line's own sung
// colour that only adds light, swelling with the loudest mic's level, shimmering on vibrato, the word swelling up to
// 4 % and its baseline bending up to 0.065 of the type size with the singer's own pitch shape. Letter colours are never
// changed or darkened. Gaps light nothing. Reduce Motion: glow only.
//
// Everything drawn is a pure function of song time and the voice's samples: the level's attack and release follow a
// one-pole curve in closed form from the last sample, and the shimmer's phase is taken from time. The samples come
// through IKaraokeLiveVoice (scoring's, never a microphone opened here).

using Lunalyr.Core.Karaoke;

namespace Lunalyr.Core.Compositions;

/// <summary>The singer's voice for one frame, as the lyrics draw it (the Mac's <c>KaraokeVoiceLight</c>).</summary>
/// <param name="Level">Smoothed level, 0–1 (−40 dBFS to −10 dBFS).</param>
public sealed record KaraokeVoiceLight(double Level)
{
    /// <summary>Vibrato depth, 0–1.</summary>
    public double Vibrato { get; init; }
    /// <summary>Vibrato rate (Hz).</summary>
    public double VibratoRate { get; init; } = 5.5;
    /// <summary>The singer's recent pitch (absolute, fractional MIDI), oldest first.</summary>
    public IReadOnlyList<KaraokeVoicePoint> Trail { get; init; } = [];
    /// <summary>False with Reduce Motion: glow only, no swell, bend, ripple or shimmer.</summary>
    public bool Motion { get; init; } = true;

    // ---- Constants (the features README §3) ----

    /// <summary>The level's range: −40 dBFS is 0, −10 dBFS is 1.</summary>
    public const double FloorDb = -40, CeilingDb = -10;
    /// <summary>The level follower's attack and release (s).</summary>
    public const double Attack = 0.06, Release = 0.25;
    /// <summary>A word's glow fades on the release after the word ends.</summary>
    public const double Afterglow = 0.25;
    /// <summary>Outer glow: a stroke this wide (type sizes) and the fill, at <see cref="GlowOpacity"/>, blurred by <see cref="GlowRadius"/>.</summary>
    public const double GlowWidth = 0.34;
    /// <summary>Core: white at this times the level, this wide, this blurred (type sizes).</summary>
    public const double CoreOpacity = 0.35, CoreWidth = 0.12, CoreRadius = 0.035;
    /// <summary>The word swells by up to this share about its centre on the baseline.</summary>
    public const double SwellCap = 0.04;
    /// <summary>Bend: this share of the size per 100 cents from the singer's median of the last <see cref="MedianWindow"/> s, at most <see cref="BendCap"/>.</summary>
    public const double BendPer100 = 0.05, BendCap = 0.065, MedianWindow = 1.5;
    /// <summary>Vibrato: the glow's outline ripples this much (type sizes) at this wavelength, and dims by up to <see cref="ShimmerDepth"/> between crests.</summary>
    public const double RippleAmplitude = 0.035, RippleWavelength = 0.55, ShimmerDepth = 0.6;
    /// <summary>Contour samples across a word.</summary>
    public const int ContourSamples = 16;

    public static double GlowOpacity(double level) => 0.22 + 0.58 * level;
    public static double GlowRadius(double level) => 0.07 + 0.09 * level;

    /// <summary>An RMS level (0–1) on the 0–1 scale.</summary>
    public static double LevelOf(double rms)
    {
        if (!(rms > 0)) return 0;
        var db = 20 * Math.Log10(rms);
        return Math.Clamp((db - FloorDb) / (CeilingDb - FloorDb), 0, 1);
    }

    /// <summary>The bend (type sizes, + is up) for <paramref name="cents"/> from the median.</summary>
    public static double Bend(double cents) => Math.Clamp(cents / 100 * BendPer100, -BendCap, BendCap);

    /// <summary>The shimmer's and ripple's phase at song time <paramref name="time"/>.</summary>
    public double Phase(double time) => 2 * Math.PI * VibratoRate * time;

    /// <summary>
    /// The pitch across a word sung from <paramref name="start"/> to <paramref name="end"/>, sampled evenly, in cents
    /// from the singer's median of the last <see cref="MedianWindow"/> s; held at the latest value past
    /// <paramref name="time"/>. Empty without pitch.
    /// </summary>
    public IReadOnlyList<double> Contour(double start, double end, double time)
    {
        var recent = Trail.Where(p => p.Time > time - MedianWindow && p.Time <= time + 1e-9).Select(p => p.Midi).Order().ToList();
        if (recent.Count == 0 || !(end > start)) return [];
        var median = recent[recent.Count / 2];
        var contour = new double[ContourSamples];
        var last = 0.0;
        for (var k = 0; k < ContourSamples; k++)
        {
            var t = start + (end - start) * k / (ContourSamples - 1);
            if (t <= time)
            {
                for (var i = Trail.Count - 1; i >= 0; i--)
                {
                    var p = Trail[i];
                    if (!(p.Time <= t + 1e-6 && p.Time >= start - 0.05)) continue;
                    last = (p.Midi - median) * 100;
                    break;
                }
            }
            contour[k] = last;
        }
        return contour;
    }

    /// <summary>
    /// The vibrato noticed on the note still being held: an event at <paramref name="eventTime"/> counts from just
    /// before it to 1.5 s after, while the singer is voiced; its depth is its extent (cents, 30 when unknown) over 60.
    /// For scoring's <see cref="IKaraokeLiveVoice"/> (the Mac's <c>KaraokeVoiceMeter.light</c>).
    /// </summary>
    public static (double Depth, double? Rate) HeldVibrato(bool voiced, double? eventTime, double? extent, double? rate, double time)
    {
        if (!voiced || eventTime is not { } at || !(at <= time + 0.05) || !(time - at < 1.5)) return (0, null);
        return (Math.Clamp((extent ?? 30) / 60, 0, 1), rate);
    }

    /// <summary>
    /// The word lit at <paramref name="time"/> among <paramref name="words"/> (start and end, in singing order): the one
    /// being sung or, after it ends and before the next begins, the one fading on the release; with its glow strength
    /// (the level times that fade). Null for none.
    /// </summary>
    public (int Index, double Strength)? LitWord(IReadOnlyList<(double Start, double End)> words, double time)
    {
        ArgumentNullException.ThrowIfNull(words);
        var index = -1;
        for (var i = 0; i < words.Count; i++)
            if (words[i].Start <= time) index = i;
        if (index < 0) return null;
        var word = words[index];
        var fade = time < word.End ? 1 : Math.Exp(-(time - word.End) / Afterglow);
        var strength = Math.Clamp(Level, 0, 1) * fade;
        return strength > 0.01 ? (index, strength) : null;
    }

    /// <summary>
    /// How the lit word's shape follows the voice with motion: its swell (a scale about its centre on the baseline) and
    /// its bend across it as a straight line, the least-squares fit of the contour (type sizes up at its left and right).
    /// The Mac bends each point of the word's outline by the contour under it; Windows tilts the word along the fit.
    /// </summary>
    public (double Swell, double BendLeft, double BendRight) Shape(double strength, double start, double end, double time)
    {
        if (!Motion) return (1, 0, 0);
        var swell = 1 + SwellCap * Math.Clamp(strength, 0, 1);
        var contour = Contour(start, end, time);
        if (contour.Count < 2) return (swell, 0, 0);
        var n = contour.Count;
        double meanU = (n - 1) / 2.0, meanB = contour.Average(Bend), num = 0, den = 0;
        for (var k = 0; k < n; k++)
        {
            num += (k - meanU) * (Bend(contour[k]) - meanB);
            den += (k - meanU) * (k - meanU);
        }
        var slope = den > 0 ? num / den : 0;
        double At(double u) => Math.Clamp(meanB + slope * (u - meanU), -BendCap, BendCap);
        return (swell, At(0), At(n - 1));
    }
}

/// <summary>
/// The level's attack and release (the Mac's <c>KaraokeLevelFollower</c>): a one-pole follower,
/// y += (x − y)(1 − e^(−dt/τ)), τ the attack rising and the release falling. Stepped with each sample; read at any
/// later time in closed form.
/// </summary>
public sealed class KaraokeLevelFollower
{
    private double _value, _target;
    private double? _time;

    /// <summary>The level <paramref name="dt"/> after a sample at <paramref name="value"/>, heading for <paramref name="target"/>.</summary>
    public static double Approach(double value, double target, double dt)
    {
        var tau = target > value ? KaraokeVoiceLight.Attack : KaraokeVoiceLight.Release;
        return target + (value - target) * Math.Exp(-Math.Max(0, dt) / tau);
    }

    /// <summary>A new sample: the level <paramref name="level"/> at song time <paramref name="now"/>.</summary>
    public void Step(double level, double now)
    {
        if (_time is { } time && now > time) _value = Approach(_value, _target, now - time);
        // Song time went back (a seek): start again.
        else if (_time is { } earlier && now < earlier - 1) _value = 0;
        _target = level;
        _time = now;
    }

    /// <summary>The level at song time <paramref name="now"/>.</summary>
    public double LevelAt(double now) => _time is { } time ? Approach(_value, _target, now - time) : 0;
}

/// <summary>
/// Reads the singer's voice for the lyrics (the Mac's <c>KaraokeVoiceMeter</c>): the newest sample's level through the
/// follower, its pitch trail and its vibrato. Held per layer; one thread.
/// </summary>
public sealed class KaraokeVoiceMeter
{
    private readonly KaraokeLevelFollower _follower = new();
    private double? _lastSample;

    /// <summary>The voice for a frame at song time <paramref name="time"/>, or null while nothing listens.</summary>
    public KaraokeVoiceLight? Light(IKaraokeLiveVoice? voice, double time, bool motion)
    {
        if (voice?.Latest is not { } sample) return null;
        if (_lastSample != sample.Time)
        {
            _follower.Step(KaraokeVoiceLight.LevelOf(sample.Rms), sample.Time);
            _lastSample = sample.Time;
        }
        return Light(sample, _follower.LevelAt(time), motion);
    }

    /// <summary>The voice from one sample and a smoothed level.</summary>
    public static KaraokeVoiceLight Light(KaraokeVoiceSample sample, double level, bool motion)
    {
        ArgumentNullException.ThrowIfNull(sample);
        return new KaraokeVoiceLight(level)
        {
            Vibrato = Math.Clamp(sample.Vibrato, 0, 1),
            VibratoRate = sample.VibratoRate > 0 ? sample.VibratoRate : 5.5,
            Trail = sample.Trail,
            Motion = motion,
        };
    }
}
