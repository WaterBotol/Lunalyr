// What the tune code shares with Karaoke scoring that the scoring engine doesn't name itself. The Mac's KaraokeTune.swift
// takes KaraokeMelody.Frame and .Reference, KaraokeSteadyTrail.leap and KaraokeScoringSong straight from its scoring
// files; on Windows the tune code uses WP4's KaraokeMelody.Frame/.Reference and KaraokeScoringSong directly, and only
// the leap, the hop and the closed time span live here.

using Lunalyr.Core.Karaoke.Scoring;

namespace Lunalyr.Core.Karaoke.Tunes;

/// <summary>The constants the tune code shares with Karaoke scoring.</summary>
public static class KaraokeTuneScale
{
    /// <summary>One pitch frame (s): the Mac's <c>KaraokePitch.hopSeconds</c>.</summary>
    public const double HopSeconds = KaraokePitch.HopSeconds;

    /// <summary>Neighbouring points further apart than this (semitones) are a leap: <c>KaraokeSteadyTrail.leap</c>.</summary>
    public const double Leap = 2.5;
}

/// <summary>A closed stretch of time (s), the Mac's <c>ClosedRange&lt;Double&gt;</c>.</summary>
public readonly record struct KaraokeSpan(double From, double To)
{
    public double Length => To - From;

    public bool Contains(double time) => time >= From && time <= To;
}
