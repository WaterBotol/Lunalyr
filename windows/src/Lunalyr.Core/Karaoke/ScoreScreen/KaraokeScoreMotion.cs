// Karaoke scoring on screen: motion. Ported from the Mac's KaraokeScoreMotion.swift (0dfd93e, 76f2319; Test Builds
// 180–191, Lunalyr's own lines): the curves and timelines of the live strip, the D3 end card and the night stats.
// Everything is a pure function of an age in seconds, so a frame at a given song time (and wall time, while the song
// stands still at its end) always draws the same. Under Reduce Motion every piece is a 180 ms smoothstep fade, with no
// movement, scale, count-up, draw or bloom.

using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Karaoke.ScoreScreen;

/// <summary>The app's two timing curves as functions of a value 0–1 (the Mac's <c>LunalyrDesign.Motion.CA</c> tokens).</summary>
public static class KaraokeEasing
{
    /// <summary>cubic-bezier(0.22, 1, 0.36, 1).</summary>
    public static double EaseOut(double x) => Bezier(x, 0.22, 1, 0.36, 1);

    /// <summary>cubic-bezier(0.3, 0, 1, 1).</summary>
    public static double EaseIn(double x) => Bezier(x, 0.3, 0, 1, 1);

    /// <summary>A CSS-style cubic-bezier timing curve: x in 0–1 (clamped) to y.</summary>
    public static double Bezier(double x, double x1, double y1, double x2, double y2)
    {
        x = Math.Clamp(double.IsFinite(x) ? x : 0, 0, 1);
        if (x <= 0) return 0;
        if (x >= 1) return 1;
        double Bx(double t) => 3 * (1 - t) * (1 - t) * t * x1 + 3 * (1 - t) * t * t * x2 + t * t * t;
        double By(double t) => 3 * (1 - t) * (1 - t) * t * y1 + 3 * (1 - t) * t * t * y2 + t * t * t;
        double low = 0, high = 1;
        for (var i = 0; i < 32; i++)
        {
            var mid = (low + high) / 2;
            if (Bx(mid) < x) low = mid;
            else high = mid;
        }
        return By((low + high) / 2);
    }
}

/// <summary>One piece's progress along a timeline: <see cref="Age"/> seconds since the timeline started (null draws it settled).</summary>
public readonly record struct KaraokeMotion(double? Age = null, bool Reduced = false)
{
    public static KaraokeMotion Settled => default;

    /// <summary>Reduce Motion's fade.</summary>
    public const double ReducedFade = WallpaperMotion.ReducedDissolve;

    /// <summary>
    /// The progress (0–1) of a piece starting at <paramref name="start"/> and taking <paramref name="duration"/>:
    /// critically damped (<paramref name="settle"/>) or easeOut. Under Reduce Motion every piece fades in together over 180 ms.
    /// </summary>
    public double Progress(double start, double duration, bool settle = false)
    {
        if (Age is not { } age) return 1;
        if (Reduced) return Easing.Smoothstep(age / ReducedFade);
        var t = age - start;
        if (t <= 0) return 0;
        return settle ? Easing.Settle(t, duration) : KaraokeEasing.EaseOut(t / duration);
    }

    /// <summary>What is left to travel (px at 1080p) at progress <paramref name="k"/>; none under Reduce Motion.</summary>
    public double Rise(double k, double distance) => Reduced ? 0 : (1 - k) * distance;
}

/// <summary>
/// How an overlay leaves: the content fades and lifts, the scrim follows. <see cref="Age"/> is seconds since the exit
/// began (null: not leaving).
/// </summary>
public readonly record struct KaraokeExit(double? Age = null, bool Reduced = false)
{
    public const double ContentFade = 0.25;
    public const double ScrimDelay = 0.10;
    public const double ScrimFade = 0.35;
    public const double LiftDistance = 12.0;

    /// <summary>Clear by this long after the exit begins.</summary>
    public const double Clear = ScrimDelay + ScrimFade;

    public double Content
    {
        get
        {
            if (Age is not { } age) return 1;
            if (Reduced) return 1 - Easing.Smoothstep(age / KaraokeMotion.ReducedFade);
            return 1 - KaraokeEasing.EaseIn(age / ContentFade);
        }
    }

    public double Scrim
    {
        get
        {
            if (Age is not { } age) return 1;
            if (Reduced) return 1 - Easing.Smoothstep(age / KaraokeMotion.ReducedFade);
            return 1 - KaraokeEasing.EaseIn((age - ScrimDelay) / ScrimFade);
        }
    }

    /// <summary>px at 1080p, upwards.</summary>
    public double Lift => Age is { } age && !Reduced ? KaraokeEasing.EaseIn(age / ContentFade) * LiftDistance : 0;

    public bool Done => Age is { } age && age >= (Reduced ? KaraokeMotion.ReducedFade : Clear) - 1e-9;
}

/// <summary>A piece's start and duration on a timeline (s).</summary>
public readonly record struct KaraokeBeat(double Start, double Duration);

/// <summary>a. The D3 end card's timeline (s from its call).</summary>
public static class KaraokeCardTimeline
{
    public static readonly KaraokeBeat Scrim = new(0.0, 0.40);
    public static readonly KaraokeBeat Names = new(0.15, 0.45);
    public static readonly KaraokeBeat Song = new(0.23, 0.45);
    public static readonly KaraokeBeat CountUp = new(0.30, 1.20);
    /// <summary>The score fades in over the first part of its count.</summary>
    public const double ScoreFade = 0.20;
    public static readonly KaraokeBeat Slash = new(1.45, 0.30);
    public static readonly KaraokeBeat NewRule = new(1.60, 0.40);
    public static readonly KaraokeBeat NewText = new(1.75, 0.30);
    public static readonly KaraokeBeat Footnote = new(1.90, 0.30);
    public static readonly KaraokeBeat Header = new(0.55, 0.40);
    public const double RowsStart = 0.70;
    public const double RowStagger = 0.07;
    public const double Row = 0.40;
    public const double LeaderDelay = 0.15;
    public const double Leader = 0.35;
    public static readonly KaraokeBeat Light = new(2.15, 0.30);
    /// <summary>Rise distances (px at 1080p).</summary>
    public const double NameRise = 24.0;
    public const double RowRise = 16.0;
    public const double SlashDrop = 18.0;
    public const double SlashScale = 0.12;
    public const double NewSlide = 10.0;
    /// <summary>Everything is in by then.</summary>
    public const double Settled = 2.45;
    /// <summary>Held this long once in, then it leaves.</summary>
    public const double Hold = 6.0;
    /// <summary>When the card starts to leave (s after it was called).</summary>
    public const double ExitAt = Settled + Hold;
    /// <summary>The new row's accent wash at its peak.</summary>
    public const double WashPeak = 0.22;
}

/// <summary>b. The night stats' timeline (N1 · Columns), on the card's.</summary>
public static class KaraokeStatsTimeline
{
    public static readonly KaraokeBeat Scrim = new(0.0, 0.40);
    public static readonly KaraokeBeat Header = new(0.10, 0.35);
    public static readonly KaraokeBeat Name = new(0.15, 0.45);
    public static readonly KaraokeBeat CountUp = new(0.30, 1.00);
    public static readonly KaraokeBeat Best = new(1.25, 0.30);
    public static readonly KaraokeBeat NewRule = new(1.40, 0.40);
    public static readonly KaraokeBeat NewText = new(1.55, 0.30);
    public const double RowsStart = 0.55;
    public const double RowStagger = 0.08;
    public const double Row = 0.40;
    public const double LeaderDelay = 0.15;
    public const double Leader = 0.35;
    public static readonly KaraokeBeat Span = new(0.95, 0.50);
    public static readonly KaraokeBeat Footer = new(0.50, 0.35);
    /// <summary>Columns follow each other by this much.</summary>
    public const double ColumnStagger = 0.09;
    /// <summary>A change while up: the best rolls on from the last figure, the span moves along the scale, "New" comes back.</summary>
    public const double Recount = 0.60;
    public const double SpanMove = 0.45;
    public const double NewAgain = 0.70;
    public const double NewAgainDuration = 0.40;
    public const double NameRise = 24.0;
    public const double RowRise = 16.0;
    public const double BestDrop = 18.0;
    public static double Settled => Span.Start + Span.Duration + 2 * ColumnStagger + 0.6;
}

/// <summary>c. The live strip's timeline.</summary>
public static class KaraokeStripTimeline
{
    /// <summary>It comes in this long before the first sung line.</summary>
    public const double Lead = 1.6;
    public const double AppearFade = 0.30;
    public const double AppearSlide = 0.45;
    public const double AppearFrom = -48.0;
    /// <summary>A voice entering (its first voiced frame after <see cref="Quiet"/> s without one).</summary>
    public const double Pop = 0.28;
    public const double PopFrom = 0.4;
    public const double Quiet = KaraokeViewFollow.Window;
    public const double ChevronIn = 0.12;
    public const double ChevronOut = 0.16;
    /// <summary>It leaves this long after the last line has gone.</summary>
    public const double LeaveAfter = 0.6;
    public const double Leave = 0.25;
    public const double LeaveTo = -32.0;

    /// <summary>The strip's opacity and its x offset (px at 1080p): in from <paramref name="appearAge"/> 0, out from <paramref name="leaveAge"/> 0.</summary>
    public static (double Opacity, double X) Presence(double appearAge, double leaveAge, bool reduced)
    {
        if (reduced)
            return (Easing.Smoothstep(appearAge / KaraokeMotion.ReducedFade) * (1 - Easing.Smoothstep(leaveAge / KaraokeMotion.ReducedFade)), 0);
        if (appearAge <= 0) return (0, AppearFrom);
        var opacity = KaraokeEasing.EaseOut(appearAge / AppearFade) * (1 - KaraokeEasing.EaseIn(leaveAge / Leave));
        var x = AppearFrom * (1 - Easing.Settle(appearAge, AppearSlide)) + (leaveAge > 0 ? LeaveTo * KaraokeEasing.EaseIn(leaveAge / Leave) : 0);
        return (opacity, x);
    }

    /// <summary>A head's scale <paramref name="age"/> s after its voice entered.</summary>
    public static double PopScale(double? age, bool reduced) =>
        age is { } a && !reduced ? PopFrom + (1 - PopFrom) * Easing.Settle(Math.Max(0, a), Pop) : 1;

    /// <summary>A chevron's opacity: <paramref name="outside"/> s since its voice left the window (null: inside), or <paramref name="back"/> s since it came back in.</summary>
    public static double Chevron(double? outside, double? back, bool reduced)
    {
        if (outside is { } o)
            return reduced ? Easing.Smoothstep(o / KaraokeMotion.ReducedFade) : KaraokeEasing.EaseOut(o / ChevronIn);
        if (back is not { } b) return 0;
        return reduced ? 1 - Easing.Smoothstep(b / KaraokeMotion.ReducedFade) : 1 - KaraokeEasing.EaseIn(b / ChevronOut);
    }
}

/// <summary>
/// When the card and the night stats show, on one clock: song seconds since the card was called, plus the wall seconds
/// song time stood still since (Karaoke pauses each song just before its end, so song time stops while the card and
/// stats play). Pure.
/// </summary>
public static class KaraokeInterlude
{
    /// <summary>The stats come in once the card has cleared.</summary>
    public const double StatsStart = KaraokeCardTimeline.ExitAt + KaraokeExit.Clear;

    /// <summary>The card's motion at card clock <paramref name="clock"/> (null: not called yet, or gone).</summary>
    public static (KaraokeMotion Motion, KaraokeExit Exit)? Card(double? clock, bool reduced)
    {
        if (clock is not { } c || c < 0) return null;
        var exitAge = c - KaraokeCardTimeline.ExitAt;
        var exit = new KaraokeExit(exitAge >= 0 ? exitAge : null, reduced);
        if (exit.Done) return null;
        return (new KaraokeMotion(c, reduced), exit);
    }

    /// <summary>Whether the night stats may show: Scoring on and more than one song sung tonight.</summary>
    public static bool StatsAllowed(bool scoring, int songsTonight) => scoring && songsTonight > 1;

    /// <summary>The stats' own clock (null: not up).</summary>
    public static double? StatsAge(double? clock, bool allowed)
    {
        if (!allowed || clock is not { } c) return null;
        var age = c - StatsStart;
        return age >= 0 ? age : null;
    }

    /// <summary>
    /// How present the card's scrim is <c>time − cardStart</c> song seconds after it was called (song time running
    /// throughout). The Mac's <c>KaraokeScoreView.cardOpacity</c>.
    /// </summary>
    public static double CardOpacity(double time, double? cardStart, bool hasResult)
    {
        if (!hasResult || cardStart is not { } start || Card(time - start, false) is not { } card) return 0;
        return card.Motion.Progress(KaraokeCardTimeline.Scrim.Start, KaraokeCardTimeline.Scrim.Duration) * card.Exit.Scrim;
    }
}

/// <summary>
/// The song clock that keeps going while song time stands still: the overlays feed it the song, whether it plays and the
/// wall time (seconds), each time one of them changes. A value type, so its rules are tested on their own.
/// </summary>
public record struct KaraokeInterludeClock
{
    public string? Song { get; private set; }
    /// <summary>Wall seconds song time stood still, this song, before <see cref="PausedSince"/>.</summary>
    public double PausedTotal { get; private set; }
    /// <summary>Wall time the song last stopped at, while stopped.</summary>
    public double? PausedSince { get; private set; }
    /// <summary>The wall time the song last changed at…</summary>
    public double? ChangedAt { get; private set; }
    /// <summary>…and the card clock the last song had reached then (for the card or stats to leave).</summary>
    public double? LastClockAtChange { get; private set; }

    /// <summary>The song and its play state now. <paramref name="clock"/> is the card clock the song had just before (its card's exit starts from it).</summary>
    public void Update(string? song, bool playing, double wall, double? clock = null)
    {
        if (song != Song)
        {
            if (Song is not null)
            {
                ChangedAt = wall;
                LastClockAtChange = clock;
            }
            Song = song;
            PausedTotal = 0;
            PausedSince = playing ? null : wall;
            return;
        }
        if (playing && PausedSince is { } since)
        {
            PausedTotal += Math.Max(0, wall - since);
            PausedSince = null;
        }
        else if (!playing && PausedSince is null)
        {
            PausedSince = wall;
        }
    }

    /// <summary>The card went (the song skipped back): its time starts over. Mac fbce9a6.</summary>
    public void RestartHold()
    {
        PausedTotal = 0;
        PausedSince = null;
    }

    /// <summary>Wall seconds song time has stood still this song, at <paramref name="wall"/>.</summary>
    public readonly double Held(double wall) => PausedTotal + (PausedSince is { } since ? Math.Max(0, wall - since) : 0);

    /// <summary>Seconds since the song changed (the last song's card or stats leave on this), or null.</summary>
    public readonly double? SinceChange(double wall) => ChangedAt is { } at ? Math.Max(0, wall - at) : null;
}
