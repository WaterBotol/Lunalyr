// Road's projection, rush and crest, the words' plan and poses, their light, and the road under them: ported from the
// Mac's StageLayouts/RoadLayout.swift (RoadGeometry, StageLyricView.roadPlan/roadPose/roadSize, RoadWordLight.lanes;
// d075554, cad61a9) and StageLayouts/RoadLayer.swift (RoadProjection, RoadMarkings, the road's reach; d075554). Lunalyr's
// own code, no line from the Verso import (git blame -w -M -C at port/mac-tb203), ported as it is. Units are whatever
// the caller measures in (pixels on Windows); the Mac's are points.
//
// The lyrics drive down a road that runs into the screen towards a vanishing point a little above the middle. Each word
// is sung in by rushing up from below the stage, trailing streaks of light like headlights, and lands big at the front
// with a soft pool of its own light on the road under it. As the next word lands the words before it slide back along
// the road, shrinking and rising towards the vanishing point, so the last four or five stay in view behind the one being
// sung. A held word creeps a little towards the viewer while it is held. A new line goes over a crest: the line before
// runs away over it and fades. Every move is a pure function of playback time; every word is a flat billboard.

using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions;

/// <summary>A line's duet part as Road reads it (the Mac's <c>LyricsFetcher.Line.Part</c>): the main singer, the second, or both.</summary>
public enum LyricLinePart { Main, Duet, Both }

/// <summary>
/// What Road draws under its words (the Mac's <c>RoadMarkings</c>, hidden key <c>custom.roadMarkings</c>): nothing (the
/// default: "the roadlike bit is only how it animates"), star streaks flying past all round, or lane dashes streaming
/// past under a faint sheen of road.
/// </summary>
public enum RoadMarkings { None, Stars, Lanes }

/// <summary>Where a Road word is on the road and how it looks there (the Mac's <c>RoadPose</c>).</summary>
/// <param name="Slot">Depth along the road, in word steps: 0 at the front, 1 a step back, negative below the stage (rushing in).</param>
/// <param name="Opacity">How visible it is.</param>
/// <param name="Streak">The headlight streak behind a word rushing in, 0…1.</param>
/// <param name="Pool">Its light pooled on the road, 0…1 (strongest at the front).</param>
public readonly record struct RoadPose(double Slot = 0, double Opacity = 1, double Streak = 0, double Pool = 0)
{
    public static RoadPose Hidden => new(Opacity: 0);
}

/// <summary>A line's Road plan, made once per line (the Mac's <c>RoadPlan</c>). Every array is by run id.</summary>
public sealed class RoadPlan
{
    /// <summary>Each run's role (its size).</summary>
    public required TorqueRole[] Roles { get; init; }
    /// <summary>When each run starts to arrive: its own onset (unlike Torque, a quick run is not grouped).</summary>
    public required double[] Clocks { get; init; }
    /// <summary>How long a held word is sung (0 for the rest).</summary>
    public required double[] Held { get; init; }
    public bool LineTimed { get; init; }
    /// <summary>A line-timed line's words laid along the road at once.</summary>
    public required double[] LineSlots { get; init; }
    /// <summary>Where each word lands across the road, in half road widths (<see cref="RoadGeometry.Lateral"/>).</summary>
    public double[] Lateral { get; init; } = [];

    public static RoadPlan Empty { get; } = new() { Roles = [], Clocks = [], Held = [], LineSlots = [] };
}

/// <summary>
/// Road's projection, in the stage's own coordinates (origin at the stage's top-left, y down). A word step back along the
/// road (slot + 1) is <see cref="DepthRatio"/> times as far away, so it is drawn that much smaller and that much nearer the
/// horizon: y = horizon + (front − horizon) / ratio^slot. The road under the words (<see cref="RoadProjection"/>) uses the
/// same projection by distance, so its dashes and the words move along one road.
/// </summary>
public static class RoadGeometry
{
    /// <summary>The road on a stage: the horizon and the front line (where a word lands, its foot) as y, the middle, and half the road's width at the front.</summary>
    public readonly record struct Frame(SizeD Stage, double Horizon, double Front, double Centre, double HalfRoad)
    {
        public static Frame Of(SizeD stage) =>
            new(stage, stage.Height * HorizonShare, stage.Height * FrontShare, stage.Width / 2, stage.Width * HalfRoadShare);

        public PointD VanishingPoint => new(Centre, Horizon);
    }

    /// <summary>The horizon at 34% of the stage's height: on a stage of 72% of the screen, centred, 38% down the screen.</summary>
    public const double HorizonShare = 0.34;
    /// <summary>The front line at 82% of the stage's height.</summary>
    public const double FrontShare = 0.82;
    public const double HalfRoadShare = 0.46;
    /// <summary>How much further away each step back is.</summary>
    public const double DepthRatio = 1.6;
    /// <summary>Where a word starts its rush: this many steps in front of the front line, below the stage.</summary>
    public const double ArrivalSlot = -1.5;
    /// <summary>How long a rush takes at an ordinary pace (s); a fast line divides it by its speed (up to 3).</summary>
    public const double Rush = 0.46;
    /// <summary>How far a held word creeps towards the viewer, in steps.</summary>
    public const double HeldCreep = 0.16;
    /// <summary>How far a line runs on over the crest as it leaves, in steps.</summary>
    public const double CrestRun = 2.6;
    /// <summary>The crest's length (s).</summary>
    public const double CrestTime = 0.55;
    /// <summary>Inside a run, how long after the next line's first word sets off the line before goes over the crest (s).</summary>
    public const double CrestDelay = 0.12;
    /// <summary>Steps of road a word stays visible on: fully to <see cref="ClearSlots"/>, gone by <see cref="VisibleSlots"/>.</summary>
    public const double ClearSlots = 3.4, VisibleSlots = 4.8;
    /// <summary>How far a word's box reaches below its baseline, as a share of its size.</summary>
    public const double Descent = 0.24;
    /// <summary>Lanes for a duet, as a share of the road's half width.</summary>
    public const double LaneShare = 0.5;
    /// <summary>A duet part's words vary less, staying on their side.</summary>
    public const double DuetSpread = 0.35;
    /// <summary>How far a word lands from the middle, in half road widths.</summary>
    public const double LateralMin = 0.1, LateralMax = 0.5;

    /// <summary>A Road word's size at the front, by its role: size carries the hierarchy.</summary>
    public static double Size(TorqueRole role, double unit) => role switch
    {
        TorqueRole.Focal => unit * 2.5,
        TorqueRole.Content => unit * 2.1,
        _ => unit * 1.55,
    };

    /// <summary>How much smaller a word <paramref name="slot"/> steps back is drawn than at the front.</summary>
    public static double Scale(double slot) => Math.Pow(DepthRatio, -slot);

    /// <summary>The foot of a word <paramref name="slot"/> steps back, <paramref name="across"/> half road widths from the middle (negative to the left).</summary>
    public static PointD Point(double slot, double across, in Frame frame)
    {
        var k = Scale(slot);
        return new PointD(frame.Centre + across * frame.HalfRoad * k, frame.Horizon + (frame.Front - frame.Horizon) * k);
    }

    /// <summary>
    /// A word's rush, 0…1, <paramref name="age"/> seconds after it starts: fast off the mark and landing softly (an
    /// out-ease with no overshoot, so the words behind slide back as smoothly as it lands).
    /// </summary>
    public static double Arrival(double age, double speed = 1)
    {
        if (!(age > 0)) return 0;
        var p = Math.Min(1, age / (Rush / Math.Min(3, Math.Max(1, speed))));
        var u = 1 - p;
        return 1 - u * u * u * u;
    }

    /// <summary>How visible a word <paramref name="slot"/> steps back is: fading into the distance.</summary>
    public static double Fog(double slot) => 1 - Easing.Smoothstep((slot - ClearSlots) / (VisibleSlots - ClearSlots));

    /// <summary>How far the line has gone over the crest, 0…1: an in-ease from its exit start.</summary>
    public static double Crest(double time, double exitStart) =>
        double.IsFinite(exitStart) ? Easing.Smoothstep((time - exitStart) / CrestTime) : 0;

    /// <summary>Where a word lands across the road: its own place (<paramref name="lateral"/>), kept to its duet part's side.</summary>
    public static double Across(double lane, double lateral) => lane == 0 ? lateral : lane * LaneShare + lateral * DuetSpread;

    /// <summary>The widest a word may be at the front, <paramref name="across"/> from the middle, to stay on the stage.</summary>
    public static double Widest(double across, in Frame frame) =>
        Math.Min(frame.Stage.Width * 0.86, frame.Stage.Width - 2 * Math.Abs(across) * frame.HalfRoad);

    /// <summary>A duet's lanes: the main singer left, the second right; a line with no part (no duet in the song) is centred.</summary>
    public static double Lane(LyricLinePart? part) => part switch
    {
        LyricLinePart.Main => -1,
        LyricLinePart.Duet => 1,
        _ => 0,
    };

    /// <summary>The second singer's colour: a soft peach, told apart by colour only.</summary>
    public static Colour.SrgbColour? DuetTint(LyricLinePart? part) =>
        part == LyricLinePart.Duet ? new Colour.SrgbColour(1.0, 0.80, 0.70) : null;

    /// <summary>
    /// Each word's place across the road, in half road widths: a zig-zag of varied reach, so neighbouring words land apart
    /// (mostly on opposite sides, now and then twice on one side), little words near the middle. Steady for a line (from
    /// <paramref name="seed"/>), so a seek lands on the same picture.
    /// </summary>
    public static double[] Lateral(IReadOnlyList<TorqueRole> roles, ulong seed)
    {
        ArgumentNullException.ThrowIfNull(roles);
        var side = Hash(seed, 0) < 0.5 ? -1.0 : 1.0;
        var places = new double[roles.Count];
        for (var index = 0; index < places.Length; index++)
        {
            if (index > 0 && Hash(seed, index * 3 + 1) > 0.22) side = -side;
            var reach = LateralMin + (LateralMax - LateralMin) * Hash(seed, index * 3 + 2);
            places[index] = side * reach * (roles[index] == TorqueRole.Function ? 0.55 : 1);
        }
        return places;
    }

    /// <summary>A steady random number, 0…1 (the Mac's <c>RoadGeometry.hash</c>, bit for bit).</summary>
    public static double Hash(ulong seed, int salt)
    {
        unchecked
        {
            var value = seed * 0x9E3779B97F4A7C15UL + (ulong)(long)salt * 0xBF58476D1CE4E5B9UL;
            value ^= value >> 31;
            value *= 0x94D049BB133111EBUL;
            value ^= value >> 29;
            return value % 10_000 / 10_000.0;
        }
    }

    // ---- The plan and the poses (pure functions of time) ------------------------------------------------------

    /// <summary>A line's plan from its (cached) phrasing.</summary>
    public static RoadPlan Plan(IReadOnlyList<StageRun> runs) => MakePlan(runs, StagePhrases.Phrasing(runs));

    public static RoadPlan MakePlan(IReadOnlyList<StageRun> runs, StagePhrasing phrasing)
    {
        ArgumentNullException.ThrowIfNull(runs);
        ArgumentNullException.ThrowIfNull(phrasing);
        if (runs.Count == 0 || phrasing.Words.Count != runs.Count) return RoadPlan.Empty;
        var infos = phrasing.Words;
        var roles = infos.Select(info => info.IsFocal ? TorqueRole.Focal : info.IsFunction ? TorqueRole.Function : TorqueRole.Content).ToArray();
        var held = infos.Select(info => info.IsHeld ? info.Duration : 0).ToArray();
        var count = runs.Count;
        // Read from the back of the road to the front, packed into the visible stretch of road.
        var step = count > 1 ? Math.Min(1, VisibleSlots / (count - 1)) : 0;
        var lineSlots = new double[count];
        for (var i = 0; i < count; i++) lineSlots[i] = (count - 1 - i) * step;
        var seed = unchecked((ulong)(long)Math.Round(runs[0].Start * 1000, MidpointRounding.AwayFromZero));
        return new RoadPlan
        {
            Roles = roles, Clocks = [.. runs.Select(run => run.Start)], Held = held, LineTimed = phrasing.LineTimed,
            LineSlots = lineSlots, Lateral = Lateral(roles, seed),
        };
    }

    /// <summary>
    /// A word's pose at <paramref name="time"/> (the Mac's <c>roadPose</c>). Every word that has started arrives on its own
    /// clock (from <see cref="ArrivalSlot"/> to the front) and is pushed one step back by each later word's arrival, on
    /// that word's clock, so the road moves as one. Under Reduce Motion (<paramref name="arrivedCount"/> given) the
    /// arrivals are steps, and the shared dissolve cross-fades them. <paramref name="handover"/> (inside a run): when the
    /// next line's first word starts its rush; the whole line steps back with it, then goes over the crest. Otherwise the
    /// crest starts at <paramref name="exitStart"/>. Allocates.
    /// </summary>
    public static RoadPose Pose(int id, RoadPlan plan, IReadOnlyList<StageRun> runs, double time, double speed, double exitStart,
                                double? handover = null, int? arrivedCount = null)
    {
        ArgumentNullException.ThrowIfNull(plan);
        ArgumentNullException.ThrowIfNull(runs);
        if (id < 0 || id >= runs.Count || id >= plan.Clocks.Length) return RoadPose.Hidden;
        var poses = new RoadPose[runs.Count];
        Poses(plan, runs, time, speed, exitStart, handover, arrivedCount, new double[runs.Count], poses);
        return poses[id];
    }

    /// <summary>
    /// Every word's pose at <paramref name="time"/> into <paramref name="poses"/> (as <see cref="Pose"/> gives each), with
    /// <paramref name="arrivals"/> as scratch: each word's arrival is worked out once and summed from the back. Allocates
    /// nothing.
    /// </summary>
    public static void Poses(RoadPlan plan, IReadOnlyList<StageRun> runs, double time, double speed, double exitStart,
                             double? handover, int? arrivedCount, Span<double> arrivals, Span<RoadPose> poses)
    {
        ArgumentNullException.ThrowIfNull(plan);
        ArgumentNullException.ThrowIfNull(runs);
        var count = Math.Min(Math.Min(runs.Count, plan.Clocks.Length), Math.Min(arrivals.Length, poses.Length));
        for (var i = 0; i < count; i++)
            arrivals[i] = arrivedCount is { } arrived ? (i < arrived ? 1 : 0) : Arrival(time - (plan.Clocks[i] - StageMotion.Lead), speed);
        var reduced = arrivedCount is not null;
        // The next line's first word arriving pushes the line a step back, and the line crests a moment after.
        var push = 0.0;
        var leaveAt = exitStart;
        if (handover is { } hand && !reduced)
        {
            push = Arrival(time - hand, speed);
            leaveAt = Math.Min(exitStart, hand + CrestDelay);
        }
        // The line going over the crest: it runs away up the road and fades.
        var crest = reduced ? 0 : Crest(time, leaveAt);
        var leaving = reduced ? 1 - Easing.Smoothstep((time - exitStart) / WallpaperMotion.ReducedDissolve) : 1 - crest;
        var behind = 0.0;
        for (var id = count - 1; id >= 0; id--)
        {
            var own = arrivals[id];
            var later = behind;
            behind += own;
            if (!(own > 0 || (!reduced && time >= plan.Clocks[id] - StageMotion.Lead)))
            {
                poses[id] = RoadPose.Hidden;
                continue;
            }
            var slot = ArrivalSlot * (1 - own);
            // No word timing: the line arrives as one, already laid along the road.
            if (plan.LineTimed) slot += id < plan.LineSlots.Length ? plan.LineSlots[id] : 0;
            else slot += later;
            // A held word creeps towards the viewer while it is held, and lets go as the next word lands.
            if (!reduced && id < plan.Held.Length && plan.Held[id] > 0)
            {
                var held = Math.Min(1, Math.Max(0, (time - runs[id].Start) / plan.Held[id]));
                var release = id + 1 < count ? arrivals[id + 1] : 0;
                slot -= HeldCreep * Easing.Smoothstep(held) * (1 - release);
            }
            slot += push;
            slot += CrestRun * crest * crest;
            var appear = reduced ? 1 : Easing.Smoothstep(own / 0.35);
            poses[id] = new RoadPose(
                Slot: slot,
                Opacity: appear * Fog(slot) * leaving,
                Streak: reduced ? 0 : Math.Pow(1 - own, 0.7) * Easing.Smoothstep(own / 0.08),
                Pool: Math.Max(0, 1 - Math.Abs(slot)) * leaving);
        }
    }

    // ---- The light a word carries ---------------------------------------------------------------------------------

    /// <summary>
    /// Nearest two headlight streaks may sit, in word sizes: about two letters apart, so they read as separate beams rather
    /// than a curtain (owner, Test Build 201: "can they be a bit more spaced out").
    /// </summary>
    public const double StreakGap = 0.9;

    /// <summary>
    /// Where the streaks run across a word <paramref name="width"/> wide, into <paramref name="lanes"/> (room for four):
    /// two to four, set in from the edges, at least <see cref="StreakGap"/> sizes apart where the word is wide enough (a
    /// short word gets two). Returns how many.
    /// </summary>
    public static int StreakLanes(double width, double size, Span<double> lanes)
    {
        var inset = width * 0.1;
        var span = width - inset * 2;
        var fit = (int)(span / Math.Max(size * StreakGap, 1)) + 1;
        var count = Math.Min(Math.Min(4, Math.Max(2, fit)), lanes.Length);
        for (var i = 0; i < count; i++) lanes[i] = count > 1 ? inset + span * i / (count - 1) : inset;
        return count;
    }

    // ---- The road's motion ---------------------------------------------------------------------------------------

    /// <summary>
    /// How far the road has streamed past by <paramref name="time"/>, in road units (a dash and its gap is one): a steady
    /// drive whose speed follows the song's energy, plus a short surge at every sung word and a longer one over each crest.
    /// A pure function of time, so a seek or a dropped frame never jumps it.
    /// </summary>
    public static double Travel(double time, double energy, ReadOnlySpan<double> onsets, ReadOnlySpan<double> crests)
    {
        var distance = Cruise(energy) * time;
        foreach (var onset in onsets)
            if (time > onset) distance += WordSurge * Easing.Smoothstep((time - onset) / 0.32);
        foreach (var crest in crests)
            if (time > crest) distance += CrestSurge * Easing.Smoothstep((time - crest) / CrestTime);
        return distance;
    }

    /// <summary>Road units a second at a steady drive: calm songs cruise, lively ones race.</summary>
    public static double Cruise(double energy) => 1.1 + 1.6 * Math.Min(1, Math.Max(0, energy));

    public const double WordSurge = 0.22, CrestSurge = 0.9;

    /// <summary>The horizon's lift going over a crest, as a share of the stage's height: up and back down as the road drops away beyond it.</summary>
    public static double CrestLift(double time, ReadOnlySpan<double> crests)
    {
        var lift = 0.0;
        foreach (var crest in crests)
        {
            var p = (time - crest) / (CrestTime * 1.6);
            if (!(p > 0 && p < 1)) continue;
            var s = Math.Sin(p * Math.PI);
            lift += s * s;
        }
        return Math.Min(1, lift) * 0.035;
    }

    // ---- The road's markings --------------------------------------------------------------------------------------

    /// <summary>How far down the road is drawn, as a share of the stage's height (to the screen's foot).</summary>
    public const double Reach = 1.19;
    /// <summary>How far past each side of the stage, as a share of its width.</summary>
    public const double SideReach = 0.125;
    /// <summary>A lane dash's share of a road unit.</summary>
    public const double DashLength = 0.42;
    public const int StarCount = 240;
    /// <summary>Star streaks fly past faster than the road: they are nearer the eye.</summary>
    public const double StarPace = 1.6;
    public const double StarLength = 0.9;

    /// <summary>The hidden setting's value (<c>none</c>, <c>stars</c>, <c>lanes</c>); anything else is none.</summary>
    public static RoadMarkings ParseMarkings(string? id) => id?.Trim().ToLowerInvariant() switch
    {
        "stars" => RoadMarkings.Stars,
        "lanes" => RoadMarkings.Lanes,
        _ => RoadMarkings.None,
    };

    /// <summary>A steady random number, 0…1, for star streak <paramref name="index"/> (the Mac's <c>RoadLayer.hash</c>, bit for bit).</summary>
    public static double StarHash(int index, int salt)
    {
        unchecked
        {
            var value = (ulong)((long)index * 2654435761L + (long)salt * 40503L + 977L);
            value ^= value >> 33;
            value *= 0xff51afd7ed558ccdUL;
            value ^= value >> 33;
            value *= 0xc4ceb9fe1a85ec53UL;
            value ^= value >> 33;
            return value % 10_000 / 10_000.0;
        }
    }
}

/// <summary>
/// The road's projection by distance (the Mac's <c>RoadProjection</c>): <c>z</c> is 1 at the front line (where a word
/// lands) and grows into the distance; <c>x</c> is across the road (±1 its edges at the front), <c>y</c> up from the road
/// (1 on it, 0 at the horizon's height). The same projection as a word's slot: z = depthRatio^slot.
/// </summary>
/// <param name="Frame">The road on the stage.</param>
/// <param name="Bottom">The lowest y drawn (the screen's foot), in the stage.</param>
public readonly record struct RoadProjection(RoadGeometry.Frame Frame, double Bottom)
{
    public PointD VanishingPoint => Frame.VanishingPoint;

    /// <summary>Nearest drawn: where the road meets <see cref="Bottom"/>.</summary>
    public double Nearest => (Frame.Front - Frame.Horizon) / Math.Max(1, Bottom - Frame.Horizon);

    public double Farthest => 26;

    public static double K(double z) => 1 / Math.Max(0.05, z);

    public PointD Point(double x, double z, double y = 1)
    {
        var k = K(z);
        return new PointD(Frame.Centre + x * Frame.HalfRoad * k, Frame.Horizon + (Frame.Front - Frame.Horizon) * k * y);
    }

    /// <summary>How brightly the road is lit at <paramref name="z"/>: fading into the distance and out at the screen's foot.</summary>
    public double Light(double z)
    {
        var k = K(z);
        var distance = Easing.Smoothstep((k - 0.04) / 0.3);
        var foot = 1 - Easing.Smoothstep((k - 1.15) / Math.Max(0.05, 1 / Nearest - 1.15));
        return distance * foot;
    }
}
