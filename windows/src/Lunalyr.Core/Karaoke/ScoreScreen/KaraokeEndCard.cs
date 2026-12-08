// Karaoke scoring on screen: what the D3 end card shows, and the pure parts of the strip's and the night stats' layout.
// Ported from the Mac's KaraokeScoreCards.swift and KaraokeScoreStrip.swift (0dfd93e; Test Builds 180–191, Lunalyr's own
// lines). The drawing is the render layer's (Render/Compositions/Karaoke/KaraokeScore*.cs); these are the numbers and
// words it draws, so they are tested on their own.

using System.Globalization;
using Lunalyr.Core.Karaoke.Scoring;

namespace Lunalyr.Core.Karaoke.ScoreScreen;

/// <summary>What the end card shows (D3 Editorial): the song's one score, who sang, and the month's top five.</summary>
/// <param name="Total">The song's one score (0–100).</param>
/// <param name="Rank">This song's place in the 30 days (null: not ranked).</param>
/// <param name="Rows">The top 5 of the last 30 days.</param>
/// <param name="Melody">Some of Pitch came from the song's own melody.</param>
public sealed record KaraokeEndCard(int Total, IReadOnlyList<KaraokeEndCard.Singer> Singers, string Song, int? Rank,
                                    IReadOnlyList<KaraokeRankingRow> Rows, bool Melody)
{
    /// <summary>One singer: their name and their mic's colour.</summary>
    public readonly record struct Singer(string Name, int ColourIndex);

    /// <summary>The card for a song's result and the ranking entry it made.</summary>
    public static KaraokeEndCard Make(KaraokeSongResult result, KaraokeRankingEntry? entry, IReadOnlyList<KaraokeRankingEntry> entries,
                                      DateTimeOffset now, DateTimeOffset? tonightSince, CultureInfo? culture = null, TimeZoneInfo? timeZone = null)
    {
        ArgumentNullException.ThrowIfNull(result);
        ArgumentNullException.ThrowIfNull(entries);
        var rows = KaraokeRankingRow.Rows(entries, now, tonightSince, entry?.Id, culture: culture, timeZone: timeZone);
        var title = entry?.Title.Trim() ?? "";
        return new KaraokeEndCard(result.Total, [.. result.Singers.Select(m => new Singer(m.Name, m.Index))],
                                  title.Length == 0 ? "Unknown Song" : title,
                                  entry is null ? null : KaraokeRanking.RankOf(entry.Id, entries, now), rows,
                                  result.Singers.Any(m => m.Score.ShownLabel == KaraokeScore.MelodyLabel));
    }

    /// <summary>The small line under the score, in D3's words.</summary>
    public string Footnote => Melody ? "Performance score · melody estimated from the song" : "Performance score · no melody data";

    /// <summary>"No. 3 of the last thirty days".</summary>
    public string? PlaceLine => Rank is { } rank ? $"No. {rank.ToString(CultureInfo.InvariantCulture)} of the last thirty days" : null;

    public bool Equals(KaraokeEndCard? other) =>
        other is not null && Total == other.Total && Singers.SequenceEqual(other.Singers) && Song == other.Song && Rank == other.Rank
        && Rows.SequenceEqual(other.Rows) && Melody == other.Melody;

    public override int GetHashCode() => HashCode.Combine(Total, Singers.Count, Song, Rank, Rows.Count, Melody);
}

/// <summary>The live strip's layout and its pure pieces (B, one shared grid).</summary>
public static class KaraokeStripLayout
{
    /// <summary>The strip: <see cref="Left"/>·w to <see cref="Right"/>·w, <see cref="Top"/>·h to <see cref="Bottom"/>·h, leaning right by <see cref="Lean"/> degrees (a shear about its foot).</summary>
    public const double Left = 0.035, Right = 0.33, Top = 0.05, Bottom = 0.615, Lean = 7.0;
    /// <summary>"Now" along the strip, and the seconds shown.</summary>
    public const double Now = 0.84, Seconds = 4.0;
    /// <summary>"Now" when the notes ahead are known (<see cref="KaraokeLiveBoard.Guide"/>): the same speed, about two seconds behind and three ahead.</summary>
    public const double GuidedNow = 0.42;
    /// <summary>The notes ahead: their fill, sung past and still to come.</summary>
    public const double GuidePast = 0.16, GuideAhead = 0.42;
    /// <summary>With the notes ahead known, the head note is lifted this much (share of h), off the bar being sung.</summary>
    public const double GuidedNoteLift = 0.03;
    /// <summary>The note names' gutter (share of h).</summary>
    public const double Gutter = 0.055;
    /// <summary>Line width (share of h, at least 2 px).</summary>
    public const double Line = 0.0032;
    /// <summary>The part of a trail lit as "being sung" (s).</summary>
    public const double Fresh = 0.45;
    /// <summary>Head dot radius, in line widths.</summary>
    public const double Head = 2.3;
    /// <summary>The head note: size (share of h), gap after the head (px at 1080p), and how far apart two notes are kept (share of h).</summary>
    public const double NoteSize = 0.026, NoteGap = 10, NoteSpacing = 0.026;
    /// <summary>Bars: their height as a share of a lane.</summary>
    public const double BarShare = 0.8;
    /// <summary>The reference melody: its opacity at full confidence, its width in line widths, and the gap (s) that breaks it.</summary>
    public const double ReferenceOpacity = 0.34, ReferenceWidth = 1.1, ReferenceGap = 0.12;
    /// <summary>Pop-ups (one mic): beside the head, stepping right and up.</summary>
    public const double PopupSize = 0.04, PopupStep = 0.2, PopupLift = 0.05;

    /// <summary>
    /// How far along the strip (px from its left) song time <paramref name="t"/> is drawn at song time
    /// <paramref name="time"/>, in a strip <paramref name="width"/> wide with a gutter <paramref name="gutter"/> wide:
    /// <see cref="Seconds"/> from the gutter to <see cref="Now"/> always, so "now" moving to <see cref="GuidedNow"/> keeps
    /// the speed.
    /// </summary>
    public static double X(double t, double time, double width, double gutter, bool guided) =>
        width * (guided ? GuidedNow : Now) - (time - t) * (width * Now - gutter) / Seconds;

    /// <summary>The strip's rectangle (x, y, width, height) in a layer <paramref name="width"/> by <paramref name="height"/> (before its lean).</summary>
    public static (double X, double Y, double Width, double Height) Rect(double width, double height) =>
        (width * Left, height * Top, width * (Right - Left), height * (Bottom - Top));

    /// <summary>When the newest voiced run of <paramref name="trail"/> began, if the voice was quiet for <see cref="KaraokeStripTimeline.Quiet"/> s before it (a voice entering).</summary>
    public static double? Entered(IReadOnlyList<KaraokeLivePoint> trail)
    {
        ArgumentNullException.ThrowIfNull(trail);
        var lastVoiced = -1;
        for (var i = trail.Count - 1; i >= 0; i--)
            if (trail[i].Midi is not null) { lastVoiced = i; break; }
        if (lastVoiced < 0) return null;
        var start = lastVoiced;
        while (start > 0 && trail[start - 1].Midi is not null) start--;
        var began = trail[start].Time;
        for (var i = start - 1; i >= 0; i--)
            if (trail[i].Midi is not null) return began - trail[i].Time < KaraokeStripTimeline.Quiet ? null : began;
        return began;
    }

    /// <summary>
    /// For a head outside <paramref name="low"/>–<paramref name="high"/>: seconds it has been outside; for one back
    /// inside: seconds since it came back. From the trail, at <paramref name="now"/>.
    /// </summary>
    public static (double? Outside, double? Back) Outside(IReadOnlyList<KaraokeLivePoint> trail, double low, double high, double now)
    {
        ArgumentNullException.ThrowIfNull(trail);
        bool Out(double midi) => midi > high || midi < low;
        var voiced = trail.Where(p => p.Midi is not null).ToList();
        if (voiced.Count == 0) return (null, null);
        var newest = voiced[^1];
        if (Out(newest.Midi!.Value))
        {
            var since = newest.Time;
            for (var i = voiced.Count - 1; i >= 0; i--)
            {
                if (!Out(voiced[i].Midi!.Value)) break;
                since = voiced[i].Time;
            }
            return (Math.Max(0, now - since), null);
        }
        for (var i = voiced.Count - 1; i >= 0; i--)
            if (Out(voiced[i].Midi!.Value)) return (null, Math.Max(0, now - voiced[i].Time));
        return (null, null);
    }

    /// <summary>
    /// Where a mic's dot sits: on its newest note, and there still through a breath (clamped inside
    /// <paramref name="minY"/>–<paramref name="maxY"/>); the middle before it has sung. Mac 8959e8d.
    /// </summary>
    public static double RestingY(IReadOnlyList<KaraokeLivePoint> trail, double minY, double maxY, Func<double, double> y)
    {
        ArgumentNullException.ThrowIfNull(trail);
        ArgumentNullException.ThrowIfNull(y);
        for (var i = trail.Count - 1; i >= 0; i--)
            if (trail[i].Midi is { } note) return Math.Min(maxY, Math.Max(minY, y(note)));
        return (minY + maxY) / 2;
    }

    /// <summary>Whether the strip is to show this song: Scoring on with a mic picked. The corner title moves to the top right for it.</summary>
    public static bool StripShows(bool scoring, IReadOnlyCollection<KaraokeMicPick> microphones)
    {
        ArgumentNullException.ThrowIfNull(microphones);
        return scoring && microphones.Count > 0;
    }
}

/// <summary>The night stats' columns (N1 · Columns), in 1080p px.</summary>
public static class KaraokeNightStatsLayout
{
    public const double HeaderBaseline = 155, SubBaseline = 205;
    public const double Width = 1620, Gap = 96;
    /// <summary>The widest a column gets (two singers), and the width its type is set for (three); narrower columns scale their type down.</summary>
    public const double Widest = 762, DesignWidth = 476;
    public const double LeaderWidth = 500;
    public const double NameBaseline = 305, TonightBaseline = 368, BestBaseline = 520, BestSize = 160, AccentBaseline = 580;
    public static readonly double[] Rows = [655, 718, 780];
    public const double RangeY = 818, RangeLabels = 852, FooterBaseline = 982;

    /// <summary>The columns' x (px at 1080p, from the left margin) and width, for <paramref name="count"/> singers across <paramref name="width"/> px: equal columns <see cref="Gap"/> apart, none wider than <see cref="Widest"/>.</summary>
    public static IReadOnlyList<(double X, double Width)> Columns(int count, double width = Width)
    {
        if (count <= 0) return [];
        var each = Math.Min(Widest, (width - Gap * (count - 1)) / count);
        return [.. Enumerable.Range(0, count).Select(i => (i * (each + Gap), each))];
    }

    /// <summary>Type scale for a column <paramref name="width"/> px wide.</summary>
    public static double TypeScale(double width) => Math.Min(1, width / DesignWidth);
}
