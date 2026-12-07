// The countdown into a verse, ported from the Mac's KaraokeCountdown.swift (9787454, 96abb8e; Lunalyr's own lines). The
// owner picked "A · Numbers" over the four dots: before each verse that counts in, one round badge a second, 3, 2, 1, in
// the look's sung colour with a white ring, each number popping in. With less room since the stage cleared it starts
// from the largest number that fits, and with under a second, none. The badge's geometry is here; the renderer draws it.

using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions;

/// <summary>The number showing before a verse, how far it has popped (1.18 coming in, settling to 1) and its opacity.</summary>
public readonly record struct KaraokeCount(int Number, double Scale, double Opacity);

/// <summary>The countdown into each verse that counts in.</summary>
public static class KaraokeCountdown
{
    /// <summary>How long each number pops for, and how long the last fades after the line starts.</summary>
    public const double Pop = 0.16, Fade = 0.15;
    /// <summary>How far a number pops over its size as it comes in.</summary>
    public const double Overshoot = 0.18;

    /// <summary>The badge: a disc this many type sizes in radius, its white ring this wide.</summary>
    public const double Radius = 0.68, Ring = 0.07;
    /// <summary>The badge's centre above its line's baseline, in type sizes (1.12 + 0.5).</summary>
    public const double Rise = 1.62;
    /// <summary>The badge's soft shadow: black at 45 %, a radius of 0.08 type, 0.02 type down.</summary>
    public const double ShadowOpacity = 0.45, ShadowRadius = 0.08, ShadowDrop = 0.02;
    /// <summary>Neon's glow round the badge: a stroke this wide, blurred this much (type sizes).</summary>
    public const double GlowWidth = 0.14, GlowBlur = 0.16;

    /// <summary>
    /// What shows before <paramref name="schedule"/>'s line <paramref name="ordinal"/> at <paramref name="time"/>, or null.
    /// </summary>
    public static KaraokeCount? Count(KaraokeSchedule schedule, int ordinal, double time)
    {
        ArgumentNullException.ThrowIfNull(schedule);
        var lines = schedule.Lines;
        if (ordinal < 0 || ordinal >= lines.Count) return null;
        var line = lines[ordinal];
        if (line.Countdown is null) return null;
        var remaining = line.Start - time;
        if (!(remaining <= KaraokeSchedule.CountFrom && remaining > -Fade)) return null;
        // Room since the stage cleared (or the song began).
        var clear = ordinal == 0 ? 0 : lines[ordinal - 1].Leave + KaraokeSchedule.LeaveSpan;
        var room = line.Start - clear;
        if (room < 1) return null;
        var number = Math.Max(1, (int)Math.Ceiling(remaining));
        if (number > room + 0.01) return null;
        var into = number - remaining;
        var scale = 1 + Overshoot * (1 - Easing.Smoothstep(into / Pop));
        var opacity = remaining <= 0 ? 1 - Easing.Smoothstep(-remaining / Fade) : 1;
        return new KaraokeCount(number, scale, opacity);
    }

    /// <summary>
    /// Where a badge sits for a line starting at <paramref name="x"/> (left-aligned looks) with its baseline at
    /// <paramref name="baseline"/>: its centre 0.68 type in and 1.62 type up. Centred looks give the stage's middle less
    /// 0.68 type for <paramref name="x"/>.
    /// </summary>
    public static (double X, double Y) BadgeCentre(double x, double baseline, double type) =>
        (x + type * Radius, baseline - type * Rise);
}
