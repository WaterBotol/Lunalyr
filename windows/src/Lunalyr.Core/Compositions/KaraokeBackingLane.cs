// Backing vocals in a lane of their own (Stage, Neon, Band), ported from the Mac's KaraokeBackingLane.swift (db72d4b,
// 47c23fb; Lunalyr's own lines). The owner asked on 1 Dec 2026 for backing vocals to be "a separate line that has its own
// countdown to it too", and picked "B · own lane" from the renders. The backing words a line carries in brackets
// (KaraokeBacking) leave the line and are set together on a lane above the two rows, centred, at 0.8 of the rows' size,
// light grey wiping aqua (Band: above the line being sung, on its band, which reaches up over the lane in such a song).
// Each comes in with a 3, 2, 1 badge in aqua beside it, counting into its first word as a verse's countdown counts, so the
// backing singer knows when to come in. One backing line at a time: the next takes the lane once the one before has been
// sung. A line made only of backing words is still set in its row, where the lead would go. Band joined Stage and Neon on
// the owner's "do whatever" (it is their look); Scroll and Text messages keep theirs under the line. Pure; the renderer
// draws it (KaraokeStage.DrawLane).

using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions;

/// <summary>One line's backing words on the lane.</summary>
/// <param name="Line">The song line the backing words came from (its index in the song's lines).</param>
/// <param name="Replaced">The next backing line took the lane (a quick swap, not a fade).</param>
public sealed record KaraokeBackingLaneItem(int Line, IReadOnlyList<LyricWord> Words, string Text, double Start, double End, double Appear,
                                            double Leave, bool Replaced = false)
{
    public bool Equals(KaraokeBackingLaneItem? other) =>
        other is not null && Line == other.Line && Text == other.Text && Start.Equals(other.Start) && End.Equals(other.End)
        && Appear.Equals(other.Appear) && Leave.Equals(other.Leave) && Replaced == other.Replaced && Words.SequenceEqual(other.Words);

    public override int GetHashCode() => HashCode.Combine(Line, Text, Start, End, Appear, Leave, Replaced);
}

/// <summary>A song's backing lane: its backing lines, one at a time (the Mac's <c>KaraokeBackingLane</c>).</summary>
public sealed class KaraokeBackingLane
{
    /// <summary>The lane's type, as a share of the rows'.</summary>
    public const double Size = 0.8;
    /// <summary>A backing line comes in this long before its first word: room for the whole countdown.</summary>
    public const double Lead = KaraokeSchedule.CountFrom + 0.2;
    /// <summary>After the line before on the lane has been sung, the next takes at least this long to come in.</summary>
    public const double Swap = KaraokeSchedule.ReplaceClearance;

    private KaraokeBackingLane(IReadOnlyList<KaraokeBackingLaneItem> items) => Items = items;

    /// <summary>The backing lines, in the order they are sung.</summary>
    public IReadOnlyList<KaraokeBackingLaneItem> Items { get; }

    /// <summary>A song with no backing words on a lane.</summary>
    public static KaraokeBackingLane Empty { get; } = new([]);

    /// <summary>
    /// The lane's baseline above the top row's, in the rows' type sizes: clear of the top row's capitals. Neon's and Band's
    /// verse badges sit centred above the line, so their lane goes above the badge (Band's above the line being sung, its
    /// band reaching over the lane).
    /// </summary>
    public static double Rise(KaraokeLook look) => look is KaraokeLook.Neon or KaraokeLook.Band ? 2.6 : 1.55;

    /// <summary>The looks that set backing words on a lane of their own.</summary>
    public static bool HasLane(KaraokeLook look) => look is KaraokeLook.Stage or KaraokeLook.Neon or KaraokeLook.Band;

    /// <summary>The lane for a song's lifted backing words, by line (a line made only of backing words stays in its row).</summary>
    public static KaraokeBackingLane For(IReadOnlyDictionary<int, KaraokeBacking> backing)
    {
        ArgumentNullException.ThrowIfNull(backing);
        var items = new List<KaraokeBackingLaneItem>();
        foreach (var line in backing.Keys.Order())
        {
            var lifted = backing[line];
            if (lifted.Lead.Words.Count == 0) continue;
            var words = lifted.Groups.SelectMany(g => g.Words).ToList();
            if (words.Count == 0) continue;
            var end = Math.Max(words[^1].End, words[0].Start + 0.1);
            items.Add(new KaraokeBackingLaneItem(line, words, string.Join(' ', lifted.Groups.Select(g => g.Text)), words[0].Start, end,
                                                 words[0].Start - Lead, end + KaraokeSchedule.Linger));
        }
        // In the order they are sung (the order given on a tie).
        items = [.. items.Select((item, index) => (item, index)).OrderBy(p => p.item.Start).ThenBy(p => p.index).Select(p => p.item)];
        for (var index = 1; index < items.Count; index++)
        {
            var before = items[index - 1];
            var item = items[index];
            // As the rows take turns: once the line before has been sung and has lingered, sooner when that would leave too
            // little notice, but never over it while it is still being sung.
            var appear = Math.Max(item.Appear, before.End + KaraokeSchedule.Linger);
            appear = Math.Min(appear, item.Start - KaraokeSchedule.LatestLead);
            item = item with { Appear = Math.Min(Math.Max(appear, before.End + Swap), item.Start) };
            items[index] = item;
            if (item.Appear < before.Leave) items[index - 1] = before with { Leave = item.Appear, Replaced = true };
        }
        return new KaraokeBackingLane(items);
    }

    /// <summary>How present <paramref name="item"/> is at <paramref name="time"/>, 0–1.</summary>
    public static double Presence(KaraokeBackingLaneItem item, double time)
    {
        ArgumentNullException.ThrowIfNull(item);
        return Easing.Smoothstep((time - item.Appear) / KaraokeSchedule.ArriveSpan)
               * (1 - Easing.Smoothstep((time - item.Leave) / (item.Replaced ? KaraokeSchedule.ReplacedSpan : KaraokeSchedule.LeaveSpan)));
    }

    /// <summary>
    /// The countdown into <paramref name="item"/> at <paramref name="time"/>: 3, 2, 1, one a second, as far as its notice
    /// allows (none under a second), each popping in, the last fading as the line starts.
    /// </summary>
    public static KaraokeCount? Count(KaraokeBackingLaneItem item, double time)
    {
        ArgumentNullException.ThrowIfNull(item);
        var remaining = item.Start - time;
        if (!(remaining <= KaraokeSchedule.CountFrom && remaining > -KaraokeCountdown.Fade) || time < item.Appear) return null;
        var room = item.Start - item.Appear;
        if (room < 1) return null;
        var number = Math.Max(1, (int)Math.Ceiling(remaining));
        if (number > room + 0.01) return null;
        var into = number - remaining;
        var scale = 1 + KaraokeCountdown.Overshoot * (1 - Easing.Smoothstep(into / KaraokeCountdown.Pop));
        var opacity = remaining <= 0 ? 1 - Easing.Smoothstep(-remaining / KaraokeCountdown.Fade) : 1;
        return new KaraokeCount(number, scale, opacity);
    }

    /// <summary>
    /// The windows the lane moves in: a line coming in or going, or a count ticking (the wipe is the schedule's: backing
    /// words count in its lines' singing). The Mac's <c>moves(at:)</c>.
    /// </summary>
    internal void AddWindows(List<(double From, double To)> windows)
    {
        const double early = 0.15;
        foreach (var item in Items)
        {
            windows.Add((item.Appear - early, item.Appear + KaraokeSchedule.ArriveSpan + 0.05));
            windows.Add((item.Leave - early, item.Leave + KaraokeSchedule.LeaveSpan + 0.05));
            if (item.Start - item.Appear >= 1) windows.Add((item.Start - KaraokeSchedule.CountFrom - early, item.Start + 0.25));
        }
    }

    /// <summary>
    /// Whether <paramref name="schedule"/>'s line <paramref name="row"/> has its backing words set under it in
    /// <paramref name="look"/> (Scroll, and a line made only of backing words), rather than on the lane.
    /// </summary>
    public static bool UnderLine(KaraokeSchedule schedule, int row, KaraokeLook look)
    {
        ArgumentNullException.ThrowIfNull(schedule);
        return schedule.Backing.TryGetValue(row, out var backing) && (!HasLane(look) || backing.Lead.Words.Count == 0);
    }
}
