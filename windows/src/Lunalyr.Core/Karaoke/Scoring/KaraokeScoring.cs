// Every weight and threshold of Karaoke's score, named. Ported from the Mac's KaraokeScorer.swift (enum KaraokeScoring;
// a201739, ed1d155; Test Builds 180–191, Lunalyr's own lines).

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>Every weight and threshold of the score (Mac <c>KaraokeScoring</c>).</summary>
public static class KaraokeScoring
{
    // Weights (sum 100). Without Pitch the other four are scaled by 100/70 (KaraokeScore.LeaveOutPitch).
    public const double PresencePoints = 20.0;
    public const double TimingPoints = 20.0;
    public const double SteadinessPoints = 15.0;
    public const double ExpressionPoints = 15.0;
    public const double PitchPoints = 30.0;

    // Activity: a frame counts as singing when it is pitched and no more than this far (dB) under the singer's median
    // voiced level (so pitched room bleed between lines doesn't count), and above ActiveFloorRms.
    public const double ActiveBelowMedianDb = 24.0;
    public const double ActiveFloorRms = 0.003;

    // Presence.
    /// <summary>Voiced share of word time that earns all the points: consonants, breaths and word ends are unvoiced even in good singing.</summary>
    public const double PresenceFull = 0.75;
    /// <summary>Each word's window runs on this long past its end.</summary>
    public const double PresenceTail = 0.15;
    /// <summary>Gaps: breaks of at least GapMinimum between lines, GapMargin trimmed off each side; singing in up to GapAllowance of them is free, each extra share costs GapWeight of the item.</summary>
    public const double GapMinimum = 2.0;
    public const double GapMargin = 0.5;
    public const double GapAllowance = 0.2;
    public const double GapWeight = 0.3;

    // Timing.
    /// <summary>Tolerance on an onset after the median offset is removed: words, and line starts of line-timed lyrics.</summary>
    public const double WordTolerance = 0.15;
    public const double LineTolerance = 0.30;
    /// <summary>Search windows: the first pass (finding the offset) and the second (around each start moved by the offset).</summary>
    public const double OffsetSearch = 0.8;
    public const double MatchSearch = 0.45;
    /// <summary>The largest steady offset taken out.</summary>
    public const double MaxOffset = 0.8;
    /// <summary>Matching this share of the expected onsets with full credit earns all the points.</summary>
    public const double MatchExpected = 0.6;
    /// <summary>Onset detection: voicing after OnsetGap of silence; a rise of OnsetRiseDb within OnsetRiseWindow; or a pitch step of OnsetStepCents holding OnsetHold. Onsets at least OnsetSpacing apart.</summary>
    public const double OnsetGap = 0.03;
    public const double OnsetRiseDb = 6.0;
    public const double OnsetRiseWindow = 0.08;
    public const double OnsetStepCents = 80.0;
    public const double OnsetHold = 0.04;
    public const double OnsetSpacing = 0.12;

    // Steadiness.
    /// <summary>A word at least this long is a held note; with fewer than MinimumHeldWords the singer's own held runs are measured instead.</summary>
    public const double HeldWord = 0.6;
    public const int MinimumHeldWords = 3;
    /// <summary>The note's first HeldOnsetSkip is left out (the scoop into it).</summary>
    public const double HeldOnsetSkip = 0.08;
    /// <summary>A held note is measured when at least this share of it is voiced.</summary>
    public const double HeldVoicedShare = 0.6;
    /// <summary>A pitch step this large (cents, frame to frame) ends a held run.</summary>
    public const double RunBreakCents = 80.0;
    /// <summary>Spread: RMS of per-window standard deviations over SpreadWindow windows SpreadHop apart, after vibrato is removed.</summary>
    public const double SpreadWindow = 0.4;
    public const double SpreadHop = 0.1;
    public const double JitterSmoothing = 0.05;
    /// <summary>Spread (cents) at or under SteadyGood earns full credit, at or over SteadyBad none.</summary>
    public const double SteadyGood = 8.0;
    public const double SteadyBad = 45.0;
    /// <summary>Measuring this share of the expected held notes gives full coverage.</summary>
    public const double HeldCoverage = 0.5;
    /// <summary>Clean vibrato on VibratoShareFull of the measured notes adds VibratoBonus of the item.</summary>
    public const double VibratoBonus = 0.12;
    public const double VibratoShareFull = 0.25;

    // Vibrato.
    public const double VibratoLowHz = 4.0;
    public const double VibratoHighHz = 8.0;
    /// <summary>Extent, as ± cents of the undulation.</summary>
    public const double VibratoMinExtent = 15.0;
    public const double VibratoMaxExtent = 150.0;
    /// <summary>The undulation's autocorrelation at its period, and at the half period.</summary>
    public const double VibratoMinStrength = 0.45;
    public const double VibratoMaxTrough = -0.2;
    /// <summary>The window it is looked for in, and the high-pass taken first.</summary>
    public const double VibratoWindow = 0.8;
    public const double VibratoHighPass = 0.25;

    // Live events.
    /// <summary>A long tone: voiced this long, its last LongToneSeconds spreading no more than LongToneSpread cents once vibrato is removed.</summary>
    public const double LongToneSeconds = 1.0;
    public const double LongToneSpread = 25.0;
    /// <summary>Gaps of up to this long don't break a held note's voicing.</summary>
    public const double VoicingBridge = 0.03;
    /// <summary>How much pitch the live trail keeps.</summary>
    public const double TrailSeconds = 4.0;
    /// <summary>
    /// The trail is cut only where the voice paused, up to this much (s) further back: the strip finds its held notes from a
    /// phrase's first point on, so a phrase cut in the middle would split anew, and its notes jump, as each point left.
    /// </summary>
    public const double TrailPhrase = 8.0;

    // Expression.
    public const double LineVoicedShare = 0.3;
    public const double DynamicsFull = 6.0;
    public const double RangeNone = 3.0;
    public const double RangeFull = 12.0;
    public const double DynamicsWeight = 0.6;
    public const double RangeWeight = 0.4;
    public const int MinimumLines = 3;
    public const double LineCoverage = 0.5;

    // Key fit.
    public const double KeyFitChordTone = 1.0;
    public const double KeyFitScaleTone = 0.7;
    public const double KeyFitOutside = 0.2;
    public const double KeyFitInTuneCents = 25.0;
    public const double KeyFitOutOfTuneCents = 50.0;
    public const double KeyFitOutOfTuneFactor = 0.5;
    public const double KeyFitMinimumConfidence = 0.5;
    public const int KeyFitMinimumNotes = 3;
    public const double KeyFitAudibleShare = 0.25;
    public const double KeyFitHarmonyShare = 0.2;

    // Pitch against the reference melody.
    public const double MelodySlack = 0.15;
    public const double MelodyFullCents = 50.0;
    public const double MelodyZeroCents = 300.0;
    public const double MelodyCoverage = 0.5;
    public const int PitchMinimumNotes = 3;
}
