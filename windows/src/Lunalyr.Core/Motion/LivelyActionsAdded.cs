// The seven action words added on 23 Nov 2026 (the Mac's Sources/UI/WordActions/WordAction{Sunlight,Rush,Glitch,Sparkle,
// Free,Stretch}.swift, 6679e45 and a247717, Lunalyr's own lines, ported exactly): their curves, shared by the whole word
// and its letters, and each one's whole-word pose. Every pose is identity before the onset and from its duration on, and
// everything is scaled by the intensity. The per-letter parts are drawn by LivelyLetters (Lunalyr.Render).
//
// Sunlight: a warm sheen sweeps across the letters, the ink warms behind it, soft rays fan up from behind the word.
// Moonlight: the same sweep in cool silver, with no rays and no motes.
// Rush: the word darts forward in reading direction (a tiny pull back, a quick dash, a brake that bunches the letters
// toward the front, a short hold ahead with speed lines streaming off its tail), then glides back.
// Glitch: in two or three short bursts some horizontal slices of the word jump sideways with a red and cyan split.
// Sparkle: small four-point twinkles pop on a few letters in turn, each letter catching a glint as it fires.
// Free: the end of the word breaks loose: its last letters fly up and away with a short trail, then glide home.
// Stretch: the word is pulled long on an elastic spring (about 30 % wider, a little thinner) and snaps back.

namespace Lunalyr.Core.Motion;

public static partial class LivelyAction
{
    // ---- Sunlight and Moonlight ----

    /// <summary>Where the sheen's centre is across the word: 0 the leading edge, 1 the far one; it crosses once, in about a second.</summary>
    public static double SunSweep(double t) => -0.35 + 1.75 * Ss5((t - 0.06) / 1.05);

    /// <summary>How lit the word is: up over half a second, held, down over the last 0.75 s.</summary>
    public static double SunLit(double t, double d)
    {
        if (!(t > 0) || !(t < d)) return 0;
        return Ss5(t / 0.5) * (1 - Ss5((t - (d - 0.8)) / 0.75));
    }

    // ---- Rush ----

    /// <summary>
    /// Rush's travel, 0…1-ish (times the dash distance): the pull back, the dash with one small overshoot, and the glide
    /// home, which ends at d − 0.1. Continuous for all t; 0 before the onset and from d on.
    /// </summary>
    public static double RushTravel(double t, double d)
    {
        if (!(t > 0) || !(t < d)) return 0;
        var pull = -0.2 * Bump(t, 0.2);
        // Eased in (no jolt at the start), fastest at ~0.21 s, a little past its mark as it brakes, settled by ~0.65 s.
        var dash = Ss5((t - 0.06) / 0.3) + 0.08 * Bump(t - 0.28, 0.38);
        var home = Ss5((t - (d - 0.62)) / 0.52);
        return (pull + dash - home) * Rest(t, d);
    }

    /// <summary>Rush's speed, in travels per second (positive is forward).</summary>
    public static double RushSpeed(double t, double d)
    {
        const double dt = 1.0 / 480;
        return (RushTravel(t + dt, d) - RushTravel(t - dt, d)) / (2 * dt);
    }

    /// <summary>0…1: how fast it is dashing forward (the glide home is slow and barely counts).</summary>
    public static double RushFast(double t, double d) => Ss(Math.Max(0, RushSpeed(t, d)) / 5);

    /// <summary>
    /// 0…1: the brake: the letters bunch toward the front as it stops, stay a little bunched while it is held ahead, and
    /// spread back out (a hair past, then even) on the way home.
    /// </summary>
    public static double RushBunch(double t, double d)
    {
        if (!(t > 0) || !(t < d)) return 0;
        var squeeze = Spring(t - 0.22, peak: 0.16, overshoot: 0.25);
        var release = Spring(t - (d - 0.66), peak: 0.3, overshoot: 0.12);
        var held = 1 - 0.45 * Ss((t - 0.5) / 0.4);
        return squeeze * held * (1 - release) * Rest(t, d, last: 0.3);
    }

    /// <summary>0…1: the speed lines: a burst with the dash, a softer stream while the word is held ahead, gone as it glides home.</summary>
    public static double RushStreak(double t, double d)
    {
        if (!(t > 0) || !(t < d)) return 0;
        var burst = Bump(t - 0.06, 0.62);
        var stream = 0.42 * Ss((t - 0.3) / 0.3);
        var gone = 1 - Ss((t - (d - 0.72)) / 0.4);
        return Math.Min(1, Math.Max(burst, stream) * gone);
    }

    // ---- Glitch ----

    /// <summary>Glitch's time steps: 24 a second, so a burst reads as a few hard cuts, like a stuttering signal, not as motion.</summary>
    public const double GlitchSteps = 24;

    /// <summary>
    /// The bursts, in steps of <see cref="GlitchSteps"/>: (first step, last step, strength). Two for a short word, three
    /// when there is room for the third to end 0.2 s before <paramref name="d"/>. The first waits for the word to have
    /// landed (most layouts bring a word in over about 0.2 s).
    /// </summary>
    public static IReadOnlyList<(int First, int Last, double Strength)> GlitchBursts(double d) =>
        21 / GlitchSteps <= d - 0.2 ? GlitchThree : GlitchTwo;

    private static readonly (int, int, double)[] GlitchTwo = [(5, 8, 1.0), (12, 14, 0.8)];
    private static readonly (int, int, double)[] GlitchThree = [(5, 8, 1.0), (12, 14, 0.8), (19, 20, 0.6)];

    /// <summary>Whether <paramref name="step"/> is the last of its burst (that one only splits the colour, as the signal comes back).</summary>
    public static bool GlitchLastStep(int step, double d)
    {
        foreach (var burst in GlitchBursts(d))
            if (burst.Last == step) return true;
        return false;
    }

    /// <summary>The step <paramref name="t"/> falls in.</summary>
    public static int GlitchStep(double t) => (int)Math.Floor(t * GlitchSteps);

    /// <summary>The burst <paramref name="t"/> is in, if any: its index and strength.</summary>
    public static (int Index, double Strength)? GlitchBurst(double t, double d)
    {
        if (!(t > 0) || !(t < d)) return null;
        var step = GlitchStep(t);
        var bursts = GlitchBursts(d);
        for (var k = 0; k < bursts.Count; k++)
            if (step >= bursts[k].First && step <= bursts[k].Last) return (k, bursts[k].Strength);
        return null;
    }

    // ---- Sparkle ----

    /// <summary>A twinkle's life, seconds: in ~0.09 s, a beat held, out by the end.</summary>
    public const double TwinkleLife = 0.56;

    /// <summary>
    /// The time the left-to-right sweep takes across a word of <paramref name="count"/> letters: 0.3 s + 0.11 s a letter,
    /// but done by about the end of the hold (d − 0.95 s; d is the hold + 0.8 s).
    /// </summary>
    public static double SparkleSpan(int count, double d) => Math.Min(0.3 + 0.11 * count, Math.Max(0.3, d - 0.95));

    /// <summary>Where letter <paramref name="i"/> is in the sweep, 0…1 (by its index, so the letters and the twinkles drawn over them agree).</summary>
    public static double SparkleAlong(int i, int count) => count > 1 ? Math.Min(1, Math.Max(0, (double)i / (count - 1))) : 0.5;

    /// <summary>When letter <paramref name="i"/> catches its glint in the first sweep.</summary>
    public static double SparkleFire(int i, int count, int seed, double d)
    {
        var jitter = 0.09 * (Rnd(seed, i, 41) - 0.5);
        return Math.Max(0.03, 0.06 + SparkleSpan(count, d) * SparkleAlong(i, count) + jitter);
    }

    /// <summary>
    /// The twinkles: one on a letter of each of a few even stretches of the word (2 to 5 of them), firing with that
    /// letter's glint; for a word held long, a second round, one fewer, 0.72× the size, on letters picked afresh (they may
    /// repeat), in a sweep of 0.8× the time.
    /// </summary>
    public static List<SparkleTwinkle> SparkleTwinkles(int count, int seed, double d)
    {
        var result = new List<SparkleTwinkle>();
        if (count <= 0) return result;
        var n = Math.Min(count, Math.Min(5, Math.Max(2, (count + 1) / 2)));
        int Pick(int k, int parts, int salt)
        {
            var lo = k * count / parts;
            var hi = Math.Max(lo + 1, (k + 1) * count / parts);
            return Math.Min(hi - 1, lo + (int)(Rnd(seed, k, salt) * (hi - lo)));
        }
        for (var k = 0; k < n; k++)
        {
            var letter = Pick(k, n, 43);
            result.Add(new SparkleTwinkle(letter, SparkleFire(letter, count, seed, d), 1, k));
        }
        // A second round, if the word is held long enough for it.
        var span = SparkleSpan(count, d);
        var start2 = 0.06 + span + 0.2;
        var room2 = d - 0.2 - TwinkleLife - start2;
        var span2 = Math.Min(0.8 * span, room2);
        if (!(span2 >= 0.15)) return result;
        var n2 = Math.Max(1, Math.Min(count, n - 1));
        for (var k = 0; k < n2; k++)
        {
            var letter = Pick(k, n2, 47);
            var jitter = 0.08 * (Rnd(seed, k, 48) - 0.5);
            var at = start2 + span2 * SparkleAlong(letter, count) + jitter;
            result.Add(new SparkleTwinkle(letter, Math.Min(at, d - 0.2 - TwinkleLife), 0.72, 20 + k));
        }
        return result;
    }

    /// <summary>A glint's brightness <paramref name="x"/> seconds after it fires: up in ~0.06 s, down over ~0.35 s.</summary>
    public static double GlintCurve(double x) => Ss((x + 0.03) / 0.08) * (1 - Ss5((x - 0.05) / 0.36));

    /// <summary>How bright letter <paramref name="i"/> is lit now, 0…1: its sweep glint (0.25), or its twinkle's (1, or 0.7 in the second round).</summary>
    public static double SparkleGlint(double t, int i, int count, int seed, double d)
    {
        if (!(t > 0) || !(t < d)) return 0;
        var g = 0.25 * GlintCurve(t - SparkleFire(i, count, seed, d));
        foreach (var twinkle in SparkleTwinkles(count, seed, d))
            if (twinkle.Letter == i) g = Math.Max(g, (twinkle.Scale < 1 ? 0.7 : 1) * GlintCurve(t - twinkle.At));
        return g * Rest(t, d);
    }

    /// <summary>
    /// The whole word's glow pulses: one short pulse (0.24 s) with each twinkle of a typical six-letter word (seed 11, as
    /// the word's own pose is given), as the pose doesn't know the letter count.
    /// </summary>
    public static double SparklePulses(double t, double d)
    {
        var total = 0.0;
        foreach (var twinkle in SparkleTwinkles(6, 11, d))
            total += (twinkle.Scale < 1 ? 0.7 : 1) * Bump(t - Math.Max(0, twinkle.At - 0.09), 0.24);
        return Math.Min(1.2, total);
    }

    // ---- Free ----

    /// <summary>How many letters fly: about the last half, at least one, at most four.</summary>
    public static int FreeFlyers(int count) => count > 2 ? Math.Min(4, (int)Math.Ceiling(count / 2.0)) : 1;

    /// <summary>The whole word's lift and lean, 0…1: up over half a second as the letters leave, down as they come home.</summary>
    public static double FreeLift(double t, double d)
    {
        if (!(t > 0) || !(t < d)) return 0;
        return Ss5((t - 0.04) / 0.55) * (1 - Ss5((t - (d - 0.95)) / 0.65));
    }

    /// <summary>When letter <paramref name="r"/> (0: the last letter) takes off, and when it turns for home (it is home <see cref="FreeHomeTime"/> later).</summary>
    public static (double Start, double Home) FreeTimes(int r, double d) => (0.1 + 0.13 * r, d - 1.02 - 0.11 * r);

    public const double FreeHomeTime = 0.82;

    /// <summary>
    /// One flying letter's motion, at intensity 1: letter <paramref name="r"/> (0: the last letter) of
    /// <paramref name="flyers"/>. Off one after another, the last letter first: a quick take-off (most of the way, a touch
    /// past and back), then a slow glide on up and away for as long as it is gone; home the other way round, the innermost
    /// first, swaying down like a falling leaf.
    /// </summary>
    public static FreeFlight Flight(double t, int r, int flyers, double d, int seed)
    {
        if (!(t > 0) || !(t < d)) return new FreeFlight();
        var times = FreeTimes(r, d);
        var tau = t - times.Start;
        if (!(tau > 0)) return new FreeFlight();
        var glideTime = Math.Max(0.5, times.Home - times.Start);
        var glide = Ss(tau / glideTime);
        var climb = Spring(tau - 0.03, peak: 0.66, overshoot: 0.07);
        var outward = Spring(tau, peak: 0.6, overshoot: 0.05);
        var rise = 0.7 * climb + 0.3 * glide;
        var drift = 0.68 * outward + 0.32 * glide;
        var home = Ss5((t - times.Home) / FreeHomeTime);
        var stay = 1 - home;
        // The outermost climbs highest and drifts furthest: more out than up (1.7 em up crossed the line above).
        double outer = flyers > 1 ? 1 - (double)r / (flyers - 1) : 1;
        var height = 1.0 + 0.5 * outer + 0.1 * Rnd(seed, r, 41);
        var reach = 1.5 + 0.3 * outer + 0.08 * Rnd(seed, r, 42);
        double side = r % 2 == 0 ? 1 : -1;
        var turn = side * (22 + 12 * Rnd(seed, r, 43));
        // On the wind: a slow bob and sway, out of step letter to letter.
        var hang = Ss((tau - 0.35) / 0.6) * stay;
        var phase = 2.1 * r + 6 * Rnd(seed, r, 44);
        var bobAngle = 2 * Math.PI * 0.8 * tau + phase;
        var swayAngle = 2 * Math.PI * 0.5 * tau + 0.7 * phase;
        var bob = 0.07 * Math.Sin(bobAngle) * hang;
        var sway = 0.08 * Math.Sin(swayAngle) * hang;
        // Coming down like a leaf: a pendulum sway, the letter rocking with it.
        var fall = Bump(t - times.Home, FreeHomeTime);
        var leafAngle = 2 * Math.PI * 1.15 * (t - times.Home) + phase;
        var leaf = 0.14 * Math.Sin(leafAngle) * fall;
        var rock = 13 * Math.Cos(leafAngle) * fall;
        var up = Clamp01(rise);
        var away = up * stay;
        return new FreeFlight
        {
            Away = away,
            Dy = -(height * rise + bob) * stay,
            Dx = (reach * drift + sway) * stay + leaf,
            Deg = turn * up * stay + 7 * Math.Cos(swayAngle) * hang + rock,
            Scale = 1 - 0.12 * away,
            Flap = Bump(tau, 0.55),
        };
    }

    // ---- Stretch ----

    /// <summary>
    /// How far the word is pulled long, 0 at rest, about 1 while held: opened on a spring (first peak at 0.45 s, 8 % past),
    /// a slow creep (+8 %) and a faint (±6 %) ~1 Hz give while held, and let go from d − 0.82 s on a soft spring that
    /// closes ~16 % past (a touch tighter than at rest) and settles.
    /// </summary>
    public static double StretchOpen(double t, double d)
    {
        if (!(t > 0) || !(t < d)) return 0;
        var letGo = d - 0.82;
        var open = Spring(t - 0.03, peak: 0.45, overshoot: 0.08);
        // While held: a slow creep a little further, and a faint give.
        var heldIn = Ss5((t - 0.6) / 0.5);
        var heldOut = 1 - Ss5((t - (letGo - 0.3)) / 0.3);
        var creep = 0.08 * Ss5((t - 0.7) / 1.4) * heldOut;
        var give = 0.06 * Math.Sin(2 * Math.PI * 0.95 * (t - 0.6)) * heldIn * heldOut;
        var close = Spring(t - letGo, peak: 0.4, overshoot: 0.16);
        return open * (1 + creep + give) * (1 - close) * Rest(t, d);
    }

    /// <summary>The whole word's horizontal widen, as a share.</summary>
    public static double StretchWiden(double open, double a) => 0.3 * a * open;

    /// <summary>Each letter's own horizontal stretch at full pull, as a share.</summary>
    public static double StretchLetter(double open, double a) => 0.1 * a * open;
}

/// <summary>One twinkle: on which letter, when it fires, how big (1 the first round), and a key for its own random place, size and turn.</summary>
public readonly record struct SparkleTwinkle(int Letter, double At, double Scale, int Key);

/// <summary>One flying letter's motion, in ems (x outward, past the word's end; y negative is up) and degrees, at intensity 1.</summary>
public readonly record struct FreeFlight
{
    public FreeFlight() { }
    public double Dx { get; init; }
    public double Dy { get; init; }
    public double Deg { get; init; }
    public double Scale { get; init; } = 1;
    /// <summary>0…1: how far from home (for the fade and the ghost).</summary>
    public double Away { get; init; }
    /// <summary>0…1: the wing beat squeezing the letter as it takes off.</summary>
    public double Flap { get; init; }
}

public readonly partial record struct LivelyPose
{
    /// <summary>Sunlight (Moonlight when <paramref name="cool"/>): the word warms (cools) and lifts a hair toward the light.</summary>
    public static LivelyPose Sunlight(double t, double d, double a, bool cool)
    {
        var lit = LivelyAction.SunLit(t, d);
        var s = 0.025 * a * lit;
        var pose = Identity with { Glow = 0.3 * lit * a, Dy = -0.03 * a * lit, Sx = 1 + s, Sy = 1 + s, AnchorY = 1 };
        return cool ? pose with { Cool = 0.3 * a * lit } : pose with { Warm = 0.3 * a * lit };
    }

    /// <summary>Rush: the dash and glide home, stretched long and leaning forward while fast, a short squash as it brakes.</summary>
    public static LivelyPose Rush(double t, double d, double a)
    {
        if (!(t > 0) || !(t < d)) return Identity;
        var r = LivelyAction.Rest(t, d);
        var fast = LivelyAction.RushFast(t, d);
        // The brake: a short squash as it stops (kept small; the letters bunch on top of it).
        var brake = LivelyAction.Bump(t - 0.27, 0.26);
        // Held ahead: a slight forward lean, as if still pressing on.
        var pressing = LivelyAction.Ss((t - 0.3) / 0.3) * (1 - LivelyAction.Ss((t - (d - 0.66)) / 0.45));
        var pullLean = LivelyAction.Bump(t, 0.2);
        return Identity with
        {
            Dx = 0.36 * a * LivelyAction.RushTravel(t, d),
            Sx = 1 + a * (0.12 * fast - 0.035 * brake + 0.025 * pullLean) * r,
            Sy = 1 + a * (-0.05 * fast + 0.02 * brake) * r,
            AnchorY = 1,
            Tilt = a * (3 * fast + 1.2 * pressing - 1.2 * brake - 1 * pullLean) * r,
            Glow = 0.3 * Math.Max(fast, 0.5 * LivelyAction.RushStreak(t, d)) * r,
        };
    }

    /// <summary>Glitch: on each burst a smooth sideways kick (alternating sides) and a slight horizontal smear.</summary>
    public static LivelyPose Glitch(double t, double d, double a)
    {
        if (!(t > 0) || !(t < d)) return Identity;
        double kick = 0, smear = 0;
        var bursts = LivelyAction.GlitchBursts(d);
        for (var k = 0; k < bursts.Count; k++)
        {
            var (first, last, strength) = bursts[k];
            var start = first / LivelyAction.GlitchSteps - 0.02;
            var width = (last + 1 - first) / LivelyAction.GlitchSteps + 0.06;
            var b = LivelyAction.Bump(t - start, width) * strength;
            kick += (k % 2 == 0 ? 1 : -1) * b;
            smear += b;
        }
        var rest = LivelyAction.Rest(t, d);
        return Identity with
        {
            Dx = 0.04 * a * kick * rest, Sx = 1 + 0.05 * a * smear * rest, Sy = 1 - 0.02 * a * smear * rest, AnchorY = 0.5,
        };
    }

    /// <summary>Sparkle: a little glow pulse and the slightest swell with each twinkle, nothing steady.</summary>
    public static LivelyPose Sparkle(double t, double d, double a)
    {
        if (!(t > 0) || !(t < d)) return Identity;
        var pulses = LivelyAction.SparklePulses(t, d) * LivelyAction.Rest(t, d);
        var s = 0.02 * a * pulses;
        return Identity with { Glow = 0.5 * a * pulses, Warm = 0.15 * a * pulses, Sx = 1 + s, Sy = 1 + s, AnchorY = 1 };
    }

    /// <summary>
    /// Free: the word lifts a little and leans up toward its end as the letters leave, holds, and comes down with a soft
    /// dip as their weight comes home.
    /// </summary>
    public static LivelyPose Free(double t, double d, double a)
    {
        if (!(t > 0) || !(t < d)) return Identity;
        var lift = LivelyAction.FreeLift(t, d);
        var breatheIn = LivelyAction.Ss((t - 0.6) / 0.5) * lift;
        var breathe = 0.018 * Math.Sin(2 * Math.PI * 0.6 * (t - 0.6)) * breatheIn;
        var land = 0.04 * LivelyAction.Bump(t - (d - 0.55), 0.45);
        var settle = 0.03 * a * LivelyAction.Bump(t - (d - 0.5), 0.4);
        return Identity with
        {
            Dy = a * (-0.26 * lift + breathe + land),
            Dx = a * 0.06 * lift,
            Tilt = -4.5 * a * lift,
            Sy = 1 - settle,
            Sx = 1 + 0.5 * settle,
            AnchorY = 1,
            Glow = 0.3 * lift * a,
        };
    }

    /// <summary>Stretch: the word widened by about 30 % on an elastic pull and thinned a little.</summary>
    public static LivelyPose Stretch(double t, double d, double a)
    {
        if (!(t > 0) || !(t < d)) return Identity;
        var open = LivelyAction.StretchOpen(t, d);
        return Identity with
        {
            Sx = 1 + LivelyAction.StretchWiden(open, a), Sy = 1 - 0.07 * a * open, Glow = 0.2 * a * LivelyAction.Clamp01(open),
        };
    }
}
