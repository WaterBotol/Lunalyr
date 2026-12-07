// Karaoke: hearing the mics through this PC, with echo and reverb. Ported from the Mac's KaraokeEffects.swift (b9f8b37;
// Test Builds 180–191, Lunalyr's own lines). Each picked mic can be heard through the PC's output (headphones, or speakers
// away from the mics), with its own volume, echo and reverb, as a karaoke room's mixer does. Off by default ("Hear mics
// through this PC"), and every slider starts at Off. The settings are saved in AppSettings (KaraokeMicEffects); the
// audio is KaraokeMonitor and its chain. These are the pure parts: the settings, the presets, the mapping from the
// sliders to the effects' parameters, when a mic is heard, and the level meter.

using System.Globalization;
using Lunalyr.Core.Karaoke.Scoring;

namespace Lunalyr.Core.Karaoke.HearMics;

/// <summary>A mic's effects preset, chosen in Karaoke Controls.</summary>
public enum KaraokeEffectPreset
{
    None,
    Hall,
    Room,
    Stadium,
}

/// <summary>The reverb's room (the Mac's <c>AVAudioUnitReverbPreset</c> choices), drawn by <see cref="KaraokeReverb"/>.</summary>
public enum KaraokeReverbRoom
{
    MediumRoom,
    LargeHall,
    Cathedral,
}

/// <summary>The presets' titles, values and saved names.</summary>
public static class KaraokeEffectPresets
{
    public static readonly IReadOnlyList<KaraokeEffectPreset> All =
        [KaraokeEffectPreset.None, KaraokeEffectPreset.Hall, KaraokeEffectPreset.Room, KaraokeEffectPreset.Stadium];

    public static string Title(this KaraokeEffectPreset preset) => preset switch
    {
        KaraokeEffectPreset.Hall => "Hall",
        KaraokeEffectPreset.Room => "Room",
        KaraokeEffectPreset.Stadium => "Stadium",
        _ => "None",
    };

    /// <summary>The saved name (the Mac's raw value: "none", "hall", "room", "stadium").</summary>
    public static string Id(this KaraokeEffectPreset preset) => preset.Title().ToLower(CultureInfo.InvariantCulture);

    /// <summary>A saved name read back; anything unknown is None.</summary>
    public static KaraokeEffectPreset Parse(string? id) => id switch
    {
        "hall" => KaraokeEffectPreset.Hall,
        "room" => KaraokeEffectPreset.Room,
        "stadium" => KaraokeEffectPreset.Stadium,
        _ => KaraokeEffectPreset.None,
    };

    /// <summary>The Echo (0…1) choosing the preset sets. A slider moved afterwards keeps its own value, and the preset stays chosen.</summary>
    public static double Echo(this KaraokeEffectPreset preset) => preset switch
    {
        KaraokeEffectPreset.Room => 0.10,
        KaraokeEffectPreset.Hall => 0.20,
        KaraokeEffectPreset.Stadium => 0.30,
        _ => 0,
    };

    public static double Reverb(this KaraokeEffectPreset preset) => preset switch
    {
        KaraokeEffectPreset.Room => 0.25,
        KaraokeEffectPreset.Hall => 0.35,
        KaraokeEffectPreset.Stadium => 0.50,
        _ => 0,
    };

    /// <summary>The reverb's room. None keeps a medium room for a Reverb slider moved by hand.</summary>
    public static KaraokeReverbRoom Room(this KaraokeEffectPreset preset) => preset switch
    {
        KaraokeEffectPreset.Hall => KaraokeReverbRoom.LargeHall,
        KaraokeEffectPreset.Stadium => KaraokeReverbRoom.Cathedral,
        _ => KaraokeReverbRoom.MediumRoom,
    };
}

/// <summary>
/// One mic's monitoring settings, each 0…1. A mic with nothing saved is heard at <see cref="Fresh"/> (70 %, no effects),
/// so turning Hear mics on plays it at once.
/// </summary>
public readonly record struct KaraokeMicEffects
{
    public double Volume { get; }
    public double Echo { get; }
    public double Reverb { get; }
    public KaraokeEffectPreset Preset { get; }

    public KaraokeMicEffects(double volume = 0, double echo = 0, double reverb = 0, KaraokeEffectPreset preset = KaraokeEffectPreset.None)
    {
        Volume = Unit(volume);
        Echo = Unit(echo);
        Reverb = Unit(reverb);
        Preset = preset;
    }

    public static KaraokeMicEffects Off => new();

    /// <summary>A mic that has no settings of its own yet.</summary>
    public static KaraokeMicEffects Fresh => new(volume: 0.7);

    /// <summary>The preset chosen: it sets Echo and Reverb; Volume is kept.</summary>
    public KaraokeMicEffects Choosing(KaraokeEffectPreset preset) => new(Volume, preset.Echo(), preset.Reverb(), preset);

    /// <summary>Clamped to 0…1; anything not a number is 0.</summary>
    public static double Unit(double value) => double.IsFinite(value) ? Math.Clamp(value, 0, 1) : 0;
}

/// <summary>
/// What a mic's sliders set on its effects: input → gain → echo (a delay) → reverb → the PC's output. The Mac's
/// AVAudioUnit parameters, kept in their units (percent, Hz) so the mapping reads the same.
/// </summary>
public readonly record struct KaraokeEffectParameters
{
    /// <summary>The echo's repeat (s): a slap-back long enough to hear as an echo, short enough to stay with the words.</summary>
    public const double EchoTime = 0.28;
    /// <summary>Feedback (%) at full Echo: each repeat at 40 %, fading in about four.</summary>
    public const double EchoFeedbackAtFull = 40;
    /// <summary>
    /// Wet share (%) at full Echo and full Reverb. The mix crossfades, so 100 % would leave no dry voice: at most half and
    /// half, the voice always at least as loud as its effect.
    /// </summary>
    public const double EchoMixAtFull = 50, ReverbMixAtFull = 50;
    /// <summary>The repeats are darkened, as a karaoke echo's are (Hz).</summary>
    public const double EchoLowPass = 6_000;
    /// <summary>Volume's taper: gain = volume², so the slider's middle is −12 dB and its top the mic as it is (0 dB). Never louder than the mic.</summary>
    public const double VolumeExponent = 2.0;

    /// <summary>The gain (0…1).</summary>
    public double Gain { get; }
    public double DelayTime { get; }
    /// <summary>Percent.</summary>
    public double DelayFeedback { get; }
    /// <summary>Percent wet.</summary>
    public double DelayMix { get; }
    public double DelayLowPass { get; }
    /// <summary>No echo: the delay is bypassed (no colouring, no cost).</summary>
    public bool DelayBypass { get; }
    public KaraokeReverbRoom ReverbRoom { get; }
    /// <summary>Percent wet.</summary>
    public double ReverbMix { get; }
    public bool ReverbBypass { get; }

    public KaraokeEffectParameters(KaraokeMicEffects effects)
    {
        var volume = KaraokeMicEffects.Unit(effects.Volume);
        var echo = KaraokeMicEffects.Unit(effects.Echo);
        var reverb = KaraokeMicEffects.Unit(effects.Reverb);
        Gain = Math.Pow(volume, VolumeExponent);
        DelayTime = EchoTime;
        DelayFeedback = echo * EchoFeedbackAtFull;
        DelayMix = echo * EchoMixAtFull;
        DelayLowPass = EchoLowPass;
        DelayBypass = echo <= 0;
        ReverbRoom = effects.Preset.Room();
        ReverbMix = reverb * ReverbMixAtFull;
        ReverbBypass = reverb <= 0;
    }
}

/// <summary>When the mics are heard.</summary>
public static class KaraokeMonitorRule
{
    /// <summary>
    /// The picks heard through the PC: none unless Hear mics and Karaoke are both on; then each pick whose Volume is above
    /// Off (a mic at Off isn't opened just to play silence), in pick order. Scoring plays no part: the mics can be heard
    /// with Scoring off.
    /// </summary>
    public static IReadOnlyList<KaraokeMicPick> Heard(bool hearMics, bool karaoke, IEnumerable<KaraokeMicPick> picks,
                                                      IReadOnlyDictionary<string, KaraokeMicEffects> effects)
    {
        ArgumentNullException.ThrowIfNull(picks);
        ArgumentNullException.ThrowIfNull(effects);
        if (!hearMics || !karaoke) return [];
        return [.. KaraokeMicPick.Unique(picks).Where(p => (effects.TryGetValue(p.Id, out var e) ? e : KaraokeMicEffects.Fresh).Volume > 0)];
    }
}

/// <summary>A live input level for the meters: 16 segments over −60…0 dBFS, green, then amber from −12 dB, red from −3 dB.</summary>
public static class KaraokeLevelMeter
{
    public const int Segments = 16;
    public const double Floor = -60.0, AmberFrom = -12.0, RedFrom = -3.0;

    public enum Colour { Green, Amber, Red }

    /// <summary>The level in dBFS of an RMS amplitude (0…1), at least <see cref="Floor"/>.</summary>
    public static double Decibels(double rms) =>
        double.IsFinite(rms) && rms > 0 ? Math.Max(Floor, Math.Min(0, 20 * Math.Log10(rms))) : Floor;

    /// <summary>How many segments are lit for an RMS amplitude.</summary>
    public static int Lit(double rms)
    {
        var share = (Decibels(rms) - Floor) / -Floor;
        return (int)Math.Round(share * Segments, MidpointRounding.AwayFromZero);
    }

    /// <summary>The colour of the 0-based segment <paramref name="index"/>, by the level at its top.</summary>
    public static Colour ColourOf(int index)
    {
        var top = Floor + (double)(index + 1) / Segments * -Floor;
        if (top > RedFrom) return Colour.Red;
        return top > AmberFrom ? Colour.Amber : Colour.Green;
    }
}
