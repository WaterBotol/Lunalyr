// What Karaoke's score is made of: the frames the scorer is fed, the live state the screen draws while the song plays,
// and the breakdown at its end. Ported from the Mac's KaraokeScorer.swift (a201739, 2c4e346, 310ef90, ed1d155; Test
// Builds 180–191, Lunalyr's own lines). Out of 100:
//   Presence    20  voiced share of the lyric words' time; quiet in the gaps
//   Timing      20  onsets against word starts, after the song's own median offset is taken out
//   Steadiness  15  pitch spread on held words with vibrato removed, and a bonus for clean 4–8 Hz vibrato
//   Expression  15  loudness contrast between lines, and the pitch range used
//   Pitch       30  each held note against the song's own vocal where a confident reference covers it (Melody), else
//                   against the song's chord and key (Key fit), both heard from the PC's own audio. With nothing to
//                   judge by it is left out and the other four are scaled up to 100.

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>One analysed frame on the song's clock: the song position (s) of its centre, its smoothed pitch (null = unvoiced) and its level (0–1).</summary>
public readonly record struct KaraokeFrame(double Time, double? Hz, double Rms);

/// <summary>A singing technique noticed live.</summary>
public enum KaraokeTechnique
{
    /// <summary>A note held steady for <see cref="KaraokeScoring.LongToneSeconds"/>.</summary>
    LongTone,
    /// <summary>A regular 4–8 Hz pitch undulation on a held note.</summary>
    Vibrato,
}

public static class KaraokeTechniqueText
{
    /// <summary>"Long tone" or "Vibrato".</summary>
    public static string Title(this KaraokeTechnique technique) => technique == KaraokeTechnique.LongTone ? "Long tone" : "Vibrato";
}

/// <summary>A technique noticed: when (song s), when its held note began, and for vibrato its rate (Hz) and extent (± cents).</summary>
public readonly record struct KaraokeTechniqueEvent(KaraokeTechnique Kind, double Time, double NoteStart, double? Rate = null, double? Extent = null);

/// <summary>One point of a live trail: song time, cents from the singer's own median (null while unvoiced) and the absolute note as fractional MIDI (null while unvoiced).</summary>
public readonly record struct KaraokeLivePoint(double Time, double? Cents, double? Midi = null);

/// <summary>What the score shows of one mic while the song plays (Mac <c>KaraokeLiveState</c>). Immutable.</summary>
public sealed record KaraokeLiveState
{
    public static KaraokeLiveState Empty { get; } = new();

    public double Time { get; init; }
    public bool Voiced { get; init; }
    /// <summary>The newest frame's loudness (RMS, 0–1): the mic's level meter.</summary>
    public double Level { get; init; }
    /// <summary>The newest pitch, in cents from the singer's median.</summary>
    public double? Cents { get; init; }
    /// <summary>The newest pitch as a fractional MIDI note (null while unvoiced).</summary>
    public double? Midi { get; init; }
    /// <summary>The singer's median pitch so far (Hz), the trail's zero line.</summary>
    public double? Reference { get; init; }
    /// <summary>The last <see cref="KaraokeScoring.TrailSeconds"/> of pitch, oldest first.</summary>
    public IReadOnlyList<KaraokeLivePoint> Trail { get; init; } = [];
    /// <summary>Every technique noticed so far, oldest first.</summary>
    public IReadOnlyList<KaraokeTechniqueEvent> Events { get; init; } = [];

    public bool Equals(KaraokeLiveState? other) =>
        other is not null && Time == other.Time && Voiced == other.Voiced && Level == other.Level && Cents == other.Cents
        && Midi == other.Midi && Reference == other.Reference && Trail.SequenceEqual(other.Trail) && Events.SequenceEqual(other.Events);

    public override int GetHashCode() => HashCode.Combine(Time, Voiced, Level, Trail.Count, Events.Count);
}

/// <summary>A part of the score: points out of a maximum.</summary>
public readonly record struct KaraokeScoreItem(double Points, double OutOf)
{
    public double Share => OutOf > 0 ? Points / OutOf : 0;
    /// <summary>Rounded for display (half away from zero, as Swift's <c>rounded()</c>).</summary>
    public int Shown => (int)Math.Round(Points, MidpointRounding.AwayFromZero);
}

/// <summary>Why Pitch (or Key fit) was left out of the song (Mac <c>KaraokeScore.KeyFit.Unavailable</c>).</summary>
public enum KaraokePitchUnavailable
{
    /// <summary>System audio wasn't available: never allowed, capture failed, or no source was wired.</summary>
    NoSystemAudio,
    /// <summary>The capture ran but heard (almost) nothing: the music plays on another device.</summary>
    NoMusicHeard,
    /// <summary>Sound, but too little of it had a clear chord, or no held note met a clear chord.</summary>
    UnclearHarmony,
    /// <summary>Pitch: held notes, but neither the song's vocal nor its chords were clear under any of them.</summary>
    NothingToJudge,
}

public static class KaraokePitchUnavailableText
{
    public static string Reason(this KaraokePitchUnavailable value) => value switch
    {
        KaraokePitchUnavailable.NoSystemAudio => "System audio wasn’t available",
        KaraokePitchUnavailable.NoMusicHeard => "The music wasn’t heard on this PC",
        KaraokePitchUnavailable.UnclearHarmony => "The song’s chords weren’t clear enough",
        _ => "Neither the song’s vocal nor its chords were clear under the held notes",
    };
}

/// <summary>What judged a held note's pitch.</summary>
public enum KaraokePitchSource
{
    /// <summary>The song's own vocal (Melody).</summary>
    Melody,
    /// <summary>The song's chord and key (Key fit).</summary>
    KeyFit,
}

public static class KaraokePitchSourceText
{
    /// <summary>"melody" or "key fit" (the log's words).</summary>
    public static string Text(this KaraokePitchSource source) => source == KaraokePitchSource.Melody ? "melody" : "key fit";
}

/// <summary>One held note Pitch judged.</summary>
/// <param name="Midi">The singer's median pitch (fractional MIDI).</param>
/// <param name="Score">0–1, the in-tune factor included.</param>
/// <param name="Cents">Melody: the median octave-folded cents from the reference; Key fit: cents from the nearest semitone.</param>
/// <param name="Seconds">Its weight: seconds compared.</param>
public readonly record struct KaraokePitchNote(double Start, double End, double Midi, KaraokePitchSource Source, double Score,
                                               double Cents, double InTune, double Seconds);

/// <summary>Pitch's breakdown: why it was left out, or each judged note, what judged it, and how much came from each source.</summary>
public sealed record KaraokePitchDetail
{
    /// <summary>Null when judged.</summary>
    public KaraokePitchUnavailable? Unavailable { get; init; }
    public bool Available => Unavailable is null;
    public IReadOnlyList<KaraokePitchNote> Notes { get; init; } = [];
    /// <summary>Shares of the judged time scored by the melody and by Key fit.</summary>
    public double MelodyShare { get; init; }
    public double KeyFitShare { get; init; }
    /// <summary>Whether a reference melody was tracked at all, and the share of the sung span it covered with confidence.</summary>
    public bool MelodyTracked { get; init; }
    public double ReferenceCoverage { get; init; }

    public bool Equals(KaraokePitchDetail? other) =>
        other is not null && Unavailable == other.Unavailable && Notes.SequenceEqual(other.Notes) && MelodyShare == other.MelodyShare
        && KeyFitShare == other.KeyFitShare && MelodyTracked == other.MelodyTracked && ReferenceCoverage == other.ReferenceCoverage;

    public override int GetHashCode() => HashCode.Combine(Unavailable, Notes.Count, MelodyShare, KeyFitShare);
}

/// <summary>One held note Key fit judged.</summary>
/// <param name="Midi">Its median pitch as a fractional MIDI note, on the song's tuning.</param>
/// <param name="Cents">Cents from the nearest semitone (−50…50).</param>
/// <param name="Fit">The mean of 1 (chord tone), 0.7 (scale tone), 0.2 (outside) over the confident moments under it.</param>
/// <param name="Seconds">Seconds of confident harmony under it (its weight).</param>
/// <param name="Chord">The chord heard most under it.</param>
public readonly record struct KaraokeKeyFitNote(double Start, double End, double Midi, int PitchClass, double Cents, double InTune,
                                                double Fit, double Seconds, KaraokeChord? Chord);

/// <summary>Key fit's breakdown: why it was left out, or each judged note and what it fitted.</summary>
public sealed record KaraokeKeyFitDetail
{
    public KaraokePitchUnavailable? Unavailable { get; init; }
    public bool Available => Unavailable is null;
    public IReadOnlyList<KaraokeKeyFitNote> Notes { get; init; } = [];
    /// <summary>Shares of the judged time on chord tones, other scale tones and outside notes, and the time-weighted in-tune factor.</summary>
    public double ChordToneShare { get; init; }
    public double ScaleToneShare { get; init; }
    public double OutsideShare { get; init; }
    public double InTune { get; init; }
    /// <summary>The song's key (whole song), its correlation, and its tuning (cents from A440).</summary>
    public KaraokeKey? Key { get; init; }
    public double KeyConfidence { get; init; }
    public double Tuning { get; init; }
    /// <summary>Shares of the sung span with sound, and with a clear chord.</summary>
    public double AudibleShare { get; init; }
    public double HarmonyShare { get; init; }

    public bool Equals(KaraokeKeyFitDetail? other) =>
        other is not null && Unavailable == other.Unavailable && Notes.SequenceEqual(other.Notes) && ChordToneShare == other.ChordToneShare
        && ScaleToneShare == other.ScaleToneShare && OutsideShare == other.OutsideShare && InTune == other.InTune && Key == other.Key
        && KeyConfidence == other.KeyConfidence && Tuning == other.Tuning && AudibleShare == other.AudibleShare
        && HarmonyShare == other.HarmonyShare;

    public override int GetHashCode() => HashCode.Combine(Unavailable, Notes.Count, Key, Tuning);
}

/// <summary>What was measured, for a "why" line or a log (Mac <c>KaraokeScore.Details</c>).</summary>
public sealed record KaraokeScoreDetails
{
    /// <summary>Share of the lyric words' time with voiced singing (0–1).</summary>
    public double VoicedShare { get; init; }
    /// <summary>Share of the instrumental gaps with voiced singing (0–1).</summary>
    public double GapShare { get; init; }
    /// <summary>The singer's steady lag behind the lyric times (s, + = late).</summary>
    public double Offset { get; init; }
    public double OnTimeShare { get; init; }
    public int OnsetsMatched { get; init; }
    public int OnsetsExpected { get; init; }
    /// <summary>True when every sung line had word timing.</summary>
    public bool WordTimed { get; init; } = true;
    public double HeldSpread { get; init; }
    public int HeldMeasured { get; init; }
    public int HeldExpected { get; init; }
    public int VibratoNotes { get; init; }
    public int LongTones { get; init; }
    /// <summary>Loudness range across lines (dB) and pitch range (semitones).</summary>
    public double LoudnessRange { get; init; }
    public double PitchRange { get; init; }
    public int LinesSung { get; init; }
}

/// <summary>The end-of-song breakdown (Mac <c>KaraokeScore</c>).</summary>
public sealed record KaraokeScore
{
    /// <summary>The honest label to show with it.</summary>
    public const string Label = "Performance score (no melody data)";
    public const string MelodyLabel = "Performance score (melody estimated from the song)";

    public KaraokeScoreItem Presence { get; init; }
    public KaraokeScoreItem Timing { get; init; }
    public KaraokeScoreItem Steadiness { get; init; }
    public KaraokeScoreItem Expression { get; init; }
    /// <summary>Out of <see cref="KaraokeScoring.PitchPoints"/> when judged; 0 of 0 when left out.</summary>
    public KaraokeScoreItem Pitch { get; init; } = new(0, KaraokeScoring.PitchPoints);
    public KaraokePitchDetail PitchDetail { get; init; } = new();
    /// <summary>The harmony heard and the held notes Key fit judged, whether or not Pitch used them.</summary>
    public KaraokeKeyFitDetail KeyFitDetail { get; init; } = new();
    public KaraokeScoreDetails Details { get; init; } = new();

    public static KaraokeScore Zero { get; } = new()
    {
        Presence = new(0, KaraokeScoring.PresencePoints),
        Timing = new(0, KaraokeScoring.TimingPoints),
        Steadiness = new(0, KaraokeScoring.SteadinessPoints),
        Expression = new(0, KaraokeScoring.ExpressionPoints),
    };

    /// <summary>The parts that count, in card order: Pitch only when it was judged.</summary>
    public IReadOnlyList<(string Name, KaraokeScoreItem Item)> Items
    {
        get
        {
            List<(string, KaraokeScoreItem)> items = [("Presence", Presence), ("Timing", Timing), ("Steadiness", Steadiness), ("Expression", Expression)];
            if (PitchDetail.Available) items.Add(("Pitch", Pitch));
            return items;
        }
    }

    /// <summary>The total: the shown points added up.</summary>
    public int Total
    {
        get
        {
            var total = 0;
            foreach (var (_, item) in Items) total += item.Shown;
            return total;
        }
    }

    /// <summary>"no melody data" unless some of Pitch came from the song's own vocal.</summary>
    public string ShownLabel => PitchDetail.Available && PitchDetail.MelodyShare > 0 ? MelodyLabel : Label;

    /// <summary>Leaves Pitch out: the other four parts' points and maxima scaled by 100 / (100 − Pitch's).</summary>
    public KaraokeScore LeaveOutPitch(KaraokePitchUnavailable reason)
    {
        const double scale = 100 / (100 - KaraokeScoring.PitchPoints);
        static KaraokeScoreItem Scaled(KaraokeScoreItem item) => new(item.Points * scale, item.OutOf * scale);
        return this with
        {
            Presence = Scaled(Presence),
            Timing = Scaled(Timing),
            Steadiness = Scaled(Steadiness),
            Expression = Scaled(Expression),
            Pitch = new(0, 0),
            PitchDetail = PitchDetail with { Unavailable = reason },
        };
    }
}
