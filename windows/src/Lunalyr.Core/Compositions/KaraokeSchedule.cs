// Karaoke mode's schedule (the Mac's KaraokeStage.swift KaraokeSchedule: Test Build 178's 39988e5, then 9787454 and
// 96abb8e for the numbered countdown and the backing words, and cf423e4 for the verse times Band and Scroll roll by;
// Lunalyr's own lines). Which lines are sung, when each verse starts, which of the two rows a line takes, and when it
// appears, leaves and counts in. Backing words in brackets are lifted out of their line (KaraokeBacking): the lead's
// words time the line, and the line lingers after the last of either; Stage, Neon and Band set them on a lane of their
// own (KaraokeBackingLane, the Mac's db72d4b and 47c23fb). Pure: song time in, presence out.

using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions;

/// <summary>One sung line on the karaoke stage, as <see cref="KaraokeSchedule"/> plans it.</summary>
/// <param name="Row">The line's index in the song's lines (breaks and credits included).</param>
/// <param name="Start">When its lead's singing starts (backing words lifted out of it are not counted).</param>
/// <param name="End">When its lead's singing ends (<see cref="KaraokeSchedule.SingingEnd"/>).</param>
/// <param name="StageRow">0 for the top row, 1 for the bottom; restarts at 0 with each verse.</param>
/// <param name="VerseStart">The first line of a verse (the song's first, or after a gap of <see cref="KaraokeSchedule.VerseGap"/> or more).</param>
/// <param name="Appear">When it starts to come in.</param>
/// <param name="Leave">When it starts to go.</param>
/// <param name="Replaced">It leaves as the line after next comes into its row, quickly.</param>
/// <param name="Countdown">When its countdown starts (<see cref="KaraokeSchedule.CountFrom"/> seconds before it), or null for none.</param>
public readonly record struct KaraokeLine(int Row, double Start, double End, int StageRow, bool VerseStart, double Appear,
                                          double Leave, bool Replaced, double? Countdown)
{
    /// <summary>When its singing ends, backing words included: what it lingers after.</summary>
    public double SungUntil { get; init; } = End;

    /// <summary>When its first wipe starts, backing words included.</summary>
    public double WipeFrom { get; init; } = Start;

    /// <summary>When its verse comes in (Band and Scroll keep a verse's lines up, rolling, from then)…</summary>
    public double VerseAppear { get; init; }

    /// <summary>…and when the verse's last line has gone (its singing end plus <see cref="KaraokeSchedule.Linger"/>).</summary>
    public double VerseLeave { get; init; }

    /// <summary>How far in the line is at <paramref name="time"/>, 0–1: eased in from <see cref="Appear"/>, out from <see cref="Leave"/>.</summary>
    public double Presence(double time) =>
        Easing.Smoothstep((time - Appear) / KaraokeSchedule.ArriveSpan)
        * (1 - Easing.Smoothstep((time - Leave) / (Replaced ? KaraokeSchedule.ReplacedSpan : KaraokeSchedule.LeaveSpan)));
}

/// <summary>The karaoke stage's plan for one song: every sung line, its row, and its timing.</summary>
public sealed partial class KaraokeSchedule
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
    /// <summary>The countdown: a number a second, 3, 2, 1, into each verse (KaraokeCountdown).</summary>
    public const int CountFrom = 3;
    /// <summary>A verse start counts in only with at least this long since the singing before it (or the song's start).</summary>
    public const double CountdownRoom = 2.5;
    /// <summary>Coming in, leaving, and leaving as the line after next replaces it.</summary>
    public const double ArriveSpan = 0.18, LeaveSpan = 0.35, ReplacedSpan = 0.12;
    /// <summary>A line's romanisation comes in this long after it, its translation twice that (KaraokeStack).</summary>
    public const double SubStagger = 0.06;
    /// <summary>The frame clock runs from this long before anything moves.</summary>
    public const double PaceLead = 0.15;
    /// <summary>The shortest singing a line is given.</summary>
    public const double ShortestSinging = 0.1;

    private readonly Dictionary<KaraokeLook, (double From, double To)[]> _windows = [];

    private KaraokeSchedule(KaraokeLine[] lines, IReadOnlyDictionary<int, KaraokeBacking> backing)
    {
        Lines = lines;
        Backing = backing;
        Lane = KaraokeBackingLane.For(backing);
    }

    /// <summary>The sung lines, in order.</summary>
    public IReadOnlyList<KaraokeLine> Lines { get; }

    /// <summary>The lines that had backing words, by their index in the song's lines: their lead and the backing lifted out.</summary>
    public IReadOnlyDictionary<int, KaraokeBacking> Backing { get; }

    /// <summary>Those backing words on a lane of their own (Stage, Neon, Band; <see cref="KaraokeBackingLane"/>).</summary>
    public KaraokeBackingLane Lane { get; }

    /// <summary>A song with nothing to sing.</summary>
    public static KaraokeSchedule Empty { get; } = new([], new Dictionary<int, KaraokeBacking>());

    /// <summary>The line <paramref name="line"/> sets: its lead, without the backing words lifted out.</summary>
    public LyricLine LeadOf(in KaraokeLine line, IReadOnlyList<LyricLine> lines) =>
        Backing.TryGetValue(line.Row, out var backing) ? backing.Lead : lines[line.Row];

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
        var backing = new Dictionary<int, KaraokeBacking>();
        var start = new double[n];
        var end = new double[n];
        var sungUntil = new double[n];
        var wipeFrom = new double[n];
        for (var k = 0; k < n; k++)
        {
            // Backing words are lifted out: the lead's words time the line, and the line lingers after the last of either.
            var lifted = KaraokeBacking.Lift(lines[rows[k]]);
            if (lifted is not null) backing[rows[k]] = lifted;
            var lead = lifted?.Lead ?? lines[rows[k]];
            start[k] = lead.Start;
            end[k] = lifted is null ? SingingEnd(lead) : lifted.Lead.Words.Count == 0 ? lifted.End : SingingEnd(lifted.Lead);
            sungUntil[k] = Math.Max(end[k], lifted?.End ?? end[k]);
            wipeFrom[k] = Math.Min(lead.Start, lifted?.Start ?? lead.Start);
        }
        var verseStart = new bool[n];
        var verseFirst = new int[n];
        var stageRow = new int[n];
        var appear = new double[n];
        for (var k = 0; k < n; k++)
        {
            verseStart[k] = k == 0 || start[k] - sungUntil[k - 1] >= VerseGap;
            verseFirst[k] = verseStart[k] ? k : verseFirst[k - 1];
            stageRow[k] = (k - verseFirst[k]) % 2;
            if (verseStart[k]) appear[k] = start[k] - VerseLead;
            else if (k == verseFirst[k] + 1) appear[k] = appear[k - 1];
            else
            {
                // The line before it in its row (k − 2, same verse) lingers, then makes way.
                var shown = Math.Min(Math.Max(start[k] - Lead, sungUntil[k - 2] + Linger), start[k] - LatestLead);
                appear[k] = Math.Max(shown, sungUntil[k - 2] + ReplaceClearance);
            }
        }
        var result = new KaraokeLine[n];
        for (var k = 0; k < n; k++)
        {
            var leave = sungUntil[k] + Linger;
            var replaced = false;
            // The line after next takes this row: when it comes in by the time this one would leave, this one goes then.
            if (k + 2 < n && stageRow[k + 2] == stageRow[k] && appear[k + 2] <= leave + 0.01)
            {
                leave = appear[k + 2];
                replaced = true;
            }
            // The song's first line counts down only with room to (2.5 s).
            double? countdown = verseStart[k] && start[k] - Math.Max(k > 0 ? sungUntil[k - 1] : 0, 0) >= CountdownRoom
                ? start[k] - CountFrom : null;
            result[k] = new KaraokeLine(rows[k], start[k], end[k], stageRow[k], verseStart[k], appear[k], leave, replaced, countdown)
            {
                SungUntil = sungUntil[k],
                WipeFrom = wipeFrom[k],
            };
        }
        // Each verse's first line's arrival, and its last line's end and linger.
        var verseAppear = 0.0;
        for (var k = 0; k < n; k++)
        {
            if (verseStart[k]) verseAppear = result[k].Appear;
            result[k] = result[k] with { VerseAppear = verseAppear };
        }
        var verseLeave = 0.0;
        for (var k = n - 1; k >= 0; k--)
        {
            if (k + 1 == n || verseStart[k + 1]) verseLeave = result[k].SungUntil + Linger;
            result[k] = result[k] with { VerseLeave = verseLeave };
        }
        return new KaraokeSchedule(result, backing);
    }

    /// <summary>
    /// Whether anything on the stage moves at <paramref name="time"/> in Stage and Neon: a line coming in or going (its
    /// romanisation and translation up to 0.12 s after it), a wipe (backing words' included), or a countdown; from
    /// <see cref="PaceLead"/> before. Otherwise the frame can stay as it is (the Mac's <c>moves(at:)</c>).
    /// </summary>
    public bool IsActive(double time) => IsActive(time, KaraokeLook.Stage);

    /// <summary>
    /// The first moment at or after <paramref name="time"/> when something moves in Stage and Neon: <paramref name="time"/>
    /// itself while <see cref="IsActive(double)"/>, else the next window's start; infinity when nothing moves again.
    /// </summary>
    public double NextActive(double time) => NextActive(time, KaraokeLook.Stage);

    /// <summary>Whether anything moves at <paramref name="time"/> in <paramref name="look"/> (KaraokeLooks.cs).</summary>
    public bool IsActive(double time, KaraokeLook look)
    {
        if (!double.IsFinite(time)) return false;
        foreach (var (from, to) in Windows(look))
        {
            if (from > time) break;
            if (time <= to) return true;
        }
        return false;
    }

    /// <summary>The first moment at or after <paramref name="time"/> when something moves in <paramref name="look"/>.</summary>
    public double NextActive(double time, KaraokeLook look)
    {
        if (double.IsNaN(time)) return double.PositiveInfinity;
        foreach (var (from, to) in Windows(look))
        {
            if (from > time) return from;
            if (time <= to) return time;
        }
        return double.PositiveInfinity;
    }

    private (double From, double To)[] Windows(KaraokeLook look)
    {
        var key = look is KaraokeLook.Band or KaraokeLook.Scroll ? look : KaraokeLook.Stage;
        lock (_windows)
        {
            if (_windows.TryGetValue(key, out var known)) return known;
            var windows = new List<(double From, double To)>(Lines.Count * 5);
            AddWindows(windows, key);
            windows.Sort((a, b) => a.From.CompareTo(b.From));
            return _windows[key] = [.. windows];
        }
    }

    /// <summary>Stage and Neon's windows (the Mac's <c>moves(at:)</c>), each from a moment before it until just after; the backing lane's too.</summary>
    private void AddStageWindows(List<(double From, double To)> windows)
    {
        Lane.AddWindows(windows);
        foreach (var line in Lines)
        {
            windows.Add((line.WipeFrom - PaceLead, line.SungUntil + 0.05));
            windows.Add((line.Appear - PaceLead, line.Appear + ArriveSpan + 2 * SubStagger + 0.05));
            windows.Add((line.Leave - PaceLead, line.Leave + LeaveSpan + 0.05));
            if (line.Countdown is not null) windows.Add((line.Countdown.Value - PaceLead, line.Start + 0.25));
        }
    }
}
