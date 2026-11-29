// Karaoke mode's look "Stage" (the Mac's Test Build 178), first written from the Mac's handoff notes of 29 Nov 2026,
// then checked against the Mac's commit 39988e5 (KaraokeStage.swift's KaraokeSchedule); no Verso lines are involved (the
// feature is Lunalyr's own). Which lines are sung, when each verse starts, which of the two rows a line takes, and when
// it appears, leaves and counts in. Pure: song time in, presence out.

using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions;

/// <summary>One sung line on the karaoke stage, as <see cref="KaraokeSchedule"/> plans it.</summary>
/// <param name="Row">The line's index in the song's lines (breaks and credits included).</param>
/// <param name="Start">When its singing starts (the line's start).</param>
/// <param name="End">When its singing ends (<see cref="KaraokeSchedule.SingingEnd"/>).</param>
/// <param name="StageRow">0 for the top row, 1 for the bottom; restarts at 0 with each verse.</param>
/// <param name="VerseStart">The first line of a verse (the song's first, or after a gap of <see cref="KaraokeSchedule.VerseGap"/> or more).</param>
/// <param name="Appear">When it starts to come in.</param>
/// <param name="Leave">When it starts to go.</param>
/// <param name="Replaced">It leaves as the line after next comes into its row, quickly.</param>
/// <param name="Countdown">When its countdown dots start (four dots, one going every half second), or null for none.</param>
public readonly record struct KaraokeLine(int Row, double Start, double End, int StageRow, bool VerseStart, double Appear,
                                          double Leave, bool Replaced, double? Countdown)
{
    /// <summary>How far in the line is at <paramref name="time"/>, 0–1: eased in from <see cref="Appear"/>, out from <see cref="Leave"/>.</summary>
    public double Presence(double time) =>
        Easing.Smoothstep((time - Appear) / KaraokeSchedule.ArriveSpan)
        * (1 - Easing.Smoothstep((time - Leave) / (Replaced ? KaraokeSchedule.ReplacedSpan : KaraokeSchedule.LeaveSpan)));

    /// <summary>
    /// Whether the countdown's dots are drawn at <paramref name="time"/> (with the line's presence): a line that counts in
    /// shows them from when it comes in (all four until the countdown starts) until <see cref="KaraokeSchedule.CountdownAfter"/>
    /// past its start (the Mac's KaraokeStage, 39988e5: <c>entry.countdown != nil, time &lt; entry.start + 0.2</c>).
    /// </summary>
    public bool CountsDownAt(double time) =>
        Countdown is not null && time < Start + KaraokeSchedule.CountdownAfter;
}

/// <summary>The karaoke stage's plan for one song: every sung line, its row, and its timing.</summary>
public sealed class KaraokeSchedule
{
    /// <summary>A gap this long (from one line's singing end to the next line's start) starts a new verse.</summary>
    public const double VerseGap = 5.0;
    /// <summary>A verse's first line (and its second) appears this long before the first is sung.</summary>
    public const double VerseLead = 2.5;
    /// <summary>A later line appears this long before it is sung (DAM's measured chorus lead)…</summary>
    public const double Lead = 1.9;
    /// <summary>…but not before the line it replaces in its row has lingered this long after its singing…</summary>
    public const double Linger = 1.0;
    /// <summary>…and at the latest this long before it is sung…</summary>
    public const double LatestLead = 0.6;
    /// <summary>…and never sooner than this after the line it replaces stopped being sung.</summary>
    public const double ReplaceClearance = 0.12;
    /// <summary>The countdown's dots: how many, and how far apart in time.</summary>
    public const int CountdownDots = 4;
    public const double CountdownStep = 0.5;
    /// <summary>A verse start counts in only with at least this long since the singing before it (or the song's start).</summary>
    public const double CountdownRoom = 2.5;
    /// <summary>The dots are drawn until this long after the line starts.</summary>
    public const double CountdownAfter = 0.2;
    /// <summary>Coming in, leaving, and leaving as the line after next replaces it.</summary>
    public const double ArriveSpan = 0.18, LeaveSpan = 0.35, ReplacedSpan = 0.12;
    /// <summary>The frame clock runs from this long before anything moves.</summary>
    public const double PaceLead = 0.15;
    /// <summary>The shortest singing a line is given.</summary>
    public const double ShortestSinging = 0.1;

    private readonly (double From, double To)[] _windows;

    private KaraokeSchedule(KaraokeLine[] lines)
    {
        Lines = lines;
        var windows = new List<(double From, double To)>(lines.Length * 4);
        foreach (var line in lines)
        {
            // The wipe, the arrival, the leaving and the countdown, each from a moment before it until just after.
            windows.Add((line.Start - PaceLead, line.End + 0.05));
            windows.Add((line.Appear - PaceLead, line.Appear + ArriveSpan + 0.05));
            windows.Add((line.Leave - PaceLead, line.Leave + LeaveSpan + 0.05));
            if (line.Countdown is { } countdown) windows.Add((countdown - PaceLead, line.Start + 0.25));
        }
        windows.Sort((a, b) => a.From.CompareTo(b.From));
        _windows = [.. windows];
    }

    /// <summary>The sung lines, in order.</summary>
    public IReadOnlyList<KaraokeLine> Lines { get; }

    /// <summary>A song with nothing to sing.</summary>
    public static KaraokeSchedule Empty { get; } = new([]);

    /// <summary>Whether <paramref name="line"/> is sung: every line but breaks, credits and blank ones.</summary>
    public static bool IsSung(LyricLine line)
    {
        ArgumentNullException.ThrowIfNull(line);
        return !line.IsInstrumental && line.Credit != true && !string.IsNullOrWhiteSpace(line.Text);
    }

    /// <summary>
    /// When <paramref name="line"/>'s singing ends: its last word's end when word-timed, else where its estimated sweep
    /// ends (<see cref="EstimatedWords.EstimatedSweepEnd"/>); at least <see cref="ShortestSinging"/> after its start.
    /// </summary>
    public static double SingingEnd(LyricLine line)
    {
        ArgumentNullException.ThrowIfNull(line);
        var end = line.WordTimed && line.Words.Count > 0 ? line.Words[^1].End : EstimatedWords.EstimatedSweepEnd(line);
        return Math.Max(line.Start + ShortestSinging, double.IsFinite(end) ? end : line.Start);
    }

    /// <summary>The plan for <paramref name="lines"/> (a song's synced lines, breaks and credits included).</summary>
    public static KaraokeSchedule Build(IReadOnlyList<LyricLine> lines)
    {
        ArgumentNullException.ThrowIfNull(lines);
        var rows = new List<int>();
        for (var i = 0; i < lines.Count; i++)
            if (IsSung(lines[i]) && double.IsFinite(lines[i].Start)) rows.Add(i);
        var n = rows.Count;
        if (n == 0) return Empty;
        var start = new double[n];
        var end = new double[n];
        for (var k = 0; k < n; k++)
        {
            start[k] = lines[rows[k]].Start;
            end[k] = SingingEnd(lines[rows[k]]);
        }
        var verseStart = new bool[n];
        var verseFirst = new int[n];
        var stageRow = new int[n];
        var appear = new double[n];
        for (var k = 0; k < n; k++)
        {
            verseStart[k] = k == 0 || start[k] - end[k - 1] >= VerseGap;
            verseFirst[k] = verseStart[k] ? k : verseFirst[k - 1];
            stageRow[k] = (k - verseFirst[k]) % 2;
            if (verseStart[k]) appear[k] = start[k] - VerseLead;
            else if (k == verseFirst[k] + 1) appear[k] = appear[k - 1];
            else
            {
                // The line before it in its row (k − 2, same verse) lingers, then makes way.
                var shown = Math.Min(Math.Max(start[k] - Lead, end[k - 2] + Linger), start[k] - LatestLead);
                appear[k] = Math.Max(shown, end[k - 2] + ReplaceClearance);
            }
        }
        var result = new KaraokeLine[n];
        for (var k = 0; k < n; k++)
        {
            var leave = end[k] + Linger;
            var replaced = false;
            // The line after next takes this row: when it comes in by the time this one would leave, this one goes then.
            if (k + 2 < n && stageRow[k + 2] == stageRow[k] && appear[k + 2] <= leave + 0.01)
            {
                leave = appear[k + 2];
                replaced = true;
            }
            double? countdown = verseStart[k] && start[k] - Math.Max(k > 0 ? end[k - 1] : 0, 0) >= CountdownRoom
                ? start[k] - CountdownDots * CountdownStep : null;
            result[k] = new KaraokeLine(rows[k], start[k], end[k], stageRow[k], verseStart[k], appear[k], leave, replaced, countdown);
        }
        return new KaraokeSchedule(result);
    }

    /// <summary>
    /// Whether anything on the stage moves at <paramref name="time"/> (from <see cref="PaceLead"/> before until just after a
    /// wipe, an arrival, a leaving or a countdown); otherwise the frame can stay as it is.
    /// </summary>
    public bool IsActive(double time)
    {
        if (!double.IsFinite(time)) return false;
        foreach (var (from, to) in _windows)
        {
            if (from > time) break;
            if (time <= to) return true;
        }
        return false;
    }

    /// <summary>
    /// The first moment at or after <paramref name="time"/> when something moves: <paramref name="time"/> itself while
    /// <see cref="IsActive"/>, else the next window's start; infinity when nothing moves again.
    /// </summary>
    public double NextActive(double time)
    {
        if (double.IsNaN(time)) return double.PositiveInfinity;
        foreach (var (from, to) in _windows)
        {
            if (from > time) return from;
            if (time <= to) return time;
        }
        return double.PositiveInfinity;
    }
}
