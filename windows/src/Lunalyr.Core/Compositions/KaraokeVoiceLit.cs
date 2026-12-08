// Voice-lit lyrics (the Mac's KaraokeVoiceLit.swift, Test Build 191's 063c541 and 193's c34b460; Lunalyr's own lines),
// the maths: while Scoring listens to a picked mic, the words light with the singer's voice as the sweep passes them: a
// glow in the line's own sung colour that only adds light, swelling with the loudest mic's level and shimmering on
// vibrato. It lights what has been swept, never ahead of it, comes in and goes out softly, and leaves the letters where
// they are. (Until 3 Dec 2026 it lit the whole word at once, swelled it 4 %, bent it with the raw pitch and dropped it in
// one frame at the next word; the owner found Karaoke's sweep "really buggy" with it.) Letter colours are never changed
// or darkened. Gaps light nothing. Reduce Motion: no shimmer.
//
// Everything drawn is a pure function of song time and the voice's samples: the level's attack and release follow a
// one-pole curve in closed form from the last sample, and the shimmer's phase is taken from time. The samples come
// through IKaraokeLiveVoice (scoring's, never a microphone opened here).

using Lunalyr.Core.Karaoke;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions;

/// <summary>The singer's voice for one frame, as the lyrics draw it (the Mac's <c>KaraokeVoiceLight</c>).</summary>
/// <param name="Level">Smoothed level, 0–1 (−40 dBFS to −10 dBFS).</param>
public sealed record KaraokeVoiceLight(double Level)
{
    /// <summary>Vibrato depth, 0–1.</summary>
    public double Vibrato { get; init; }
    /// <summary>Vibrato rate (Hz).</summary>
    public double VibratoRate { get; init; } = 5.5;
    /// <summary>False with Reduce Motion: no ripple or shimmer.</summary>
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
    /// <summary>A word's glow comes in over this long from its start...</summary>
    public const double WordAttack = 0.12;
    /// <summary>...and ends at the sweep over this much of the line (type sizes).</summary>
    public const double SweepSoftness = 0.5;
    /// <summary>Vibrato: the glow's outline ripples this much (type sizes) at this wavelength, and dims by up to <see cref="ShimmerDepth"/> between crests.</summary>
    public const double RippleAmplitude = 0.035, RippleWavelength = 0.55, ShimmerDepth = 0.6;
    public static double GlowOpacity(double level) => 0.22 + 0.58 * level;

    /// <summary>
    /// A lit word's glow opacity at <paramref name="strength"/>: <see cref="GlowOpacity"/>, from nothing at no voice, so a
    /// word's glow never starts or ends at a step.
    /// </summary>
    public static double SoftGlowOpacity(double strength) => GlowOpacity(strength) * Easing.Smoothstep(strength / 0.15);
    public static double GlowRadius(double level) => 0.07 + 0.09 * level;

    /// <summary>An RMS level (0–1) on the 0–1 scale.</summary>
    public static double LevelOf(double rms)
    {
        if (!(rms > 0)) return 0;
        var db = 20 * Math.Log10(rms);
        return Math.Clamp((db - FloorDb) / (CeilingDb - FloorDb), 0, 1);
    }

    /// <summary>The shimmer's and ripple's phase at song time <paramref name="time"/>.</summary>
    public double Phase(double time) => 2 * Math.PI * VibratoRate * time;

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
    /// The words lit at <paramref name="time"/> among <paramref name="words"/> (start and end, in singing order), each
    /// with its glow's strength (the level times its rise and its fade): the one being sung, and those before it still
    /// fading on the release. Each comes in over <see cref="WordAttack"/>, so none snaps on or off as the next begins.
    /// </summary>
    public IReadOnlyList<(int Index, double Strength)> LitWords(IReadOnlyList<(double Start, double End)> words, double time)
    {
        ArgumentNullException.ThrowIfNull(words);
        var level = Math.Clamp(Level, 0, 1);
        if (!(level > 0.01)) return [];
        var lit = new List<(int Index, double Strength)>();
        for (var index = 0; index < words.Count; index++)
        {
            var word = words[index];
            if (!(word.Start <= time)) continue;
            var rise = Easing.Smoothstep((time - word.Start) / WordAttack);
            var fade = time < word.End ? 1 : Math.Exp(-(time - word.End) / Afterglow);
            var strength = level * rise * fade;
            if (strength > 0.01) lit.Add((index, strength));
        }
        return lit;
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
/// follower, and its vibrato. Held per layer; one thread.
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
            Motion = motion,
        };
    }
}
