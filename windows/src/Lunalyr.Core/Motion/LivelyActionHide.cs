// Hide, a candidate action (WordAccents.CandidateActions; the owner's idea of 25 Nov 2026, the Mac's
// Sources/UI/WordActions/WordActionHide.swift, a512435, Lunalyr's own lines, ported exactly): a hole opens in the ground
// under the word; the word crouches, hops and drops into it, cut off at the hole's near rim; a beat later it pops back up
// on a spring (a little past its place, then settles) and the hole closes behind it. The whole word moves as one. Not Sink
// (a slow sink through water with bubbles) nor Dip (a fall and recovery in place). The hole is drawn by LivelyLetters
// (Lunalyr.Render).

namespace Lunalyr.Core.Motion;

public static partial class LivelyAction
{
    /// <summary>How open the hole is, 0…1: opens over the first 0.3 s, closes over the last 0.28 s.</summary>
    public static double HideHole(double t, double d)
    {
        if (!(t > 0) || !(t < d)) return 0;
        return Ss5(t / 0.3) * (1 - Ss5((t - (d - 0.3)) / 0.28));
    }

    /// <summary>
    /// How far down the word is, in ems (negative is up): a hop, a fall that gathers speed, hidden, then a springy return
    /// from <c>d − 0.85</c>.
    /// </summary>
    public static double HideDepth(double t, double d, double a)
    {
        if (!(t > 0) || !(t < d)) return 0;
        var depth = 1.75 * Math.Max(0.6, a);
        var hop = -0.22 * Math.Max(0.6, a) * Bump(t - 0.16, 0.32);
        var u = Clamp01((t - 0.34) / 0.3);
        var fall = u * u;
        var rise = Spring(t - (d - 0.85), peak: 0.32, overshoot: 0.14);
        var down = depth * fall * (1 - rise);
        return (hop + down) * Rest(t, d);
    }
}

public readonly partial record struct LivelyPose
{
    /// <summary>Hide's whole-word part (all of it): the drop and return, a crouch before the hop and a squash as it pops up.</summary>
    public static LivelyPose Hide(double t, double d, double a)
    {
        if (!(t > 0) || !(t < d)) return Identity;
        var crouch = LivelyAction.Bump(t - 0.02, 0.24);
        var land = LivelyAction.Bump(t - (d - 0.5), 0.34);
        return Identity with
        {
            Dy = LivelyAction.HideDepth(t, d, a),
            Sy = 1 - 0.12 * a * crouch + 0.06 * a * land,
            Sx = 1 + 0.06 * a * crouch - 0.03 * a * land,
            AnchorY = 1,
        };
    }
}
