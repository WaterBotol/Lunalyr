// Karaoke night: held notes, tonight's ranges and the night stats. Ported from the Mac's KaraokeNight.swift (0dfd93e,
// 76f2319; Test Builds 180–191, Lunalyr's own lines). What the screen shows between songs (N1 · Columns): per singer,
// over the last 30 days, the best song score (and whether tonight beat it), the average and the number of songs, from
// the ranking's entries; and tonight's range on one shared scale, from the notes each mic held tonight. The ranges are
// kept in memory only, a few numbers per singer, and start over each night (when Karaoke is turned on). No audio is kept.

using System.Globalization;
using Lunalyr.Core.Karaoke.Scoring;

namespace Lunalyr.Core.Karaoke.Night;

/// <summary>Note names: "C4" is MIDI 60, sharps as "♯".</summary>
public static class KaraokeNoteName
{
    private static readonly string[] Letters = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"];

    public static int PitchClass(int note) => ((note % 12) + 12) % 12;

    public static int Octave(int note) => (int)Math.Floor(note / 12.0) - 1;

    public static bool IsSharp(int note) => PitchClass(note) is 1 or 3 or 6 or 8 or 10;

    /// <summary>"G3", "C♯5".</summary>
    public static string Name(int note) => Letters[PitchClass(note)] + Octave(note).ToString(CultureInfo.InvariantCulture);

    /// <summary>The nearest note's name for a fractional MIDI number.</summary>
    public static string Name(double midi) => Name((int)Math.Round(midi, MidpointRounding.AwayFromZero));
}

/// <summary>
/// The notes a voice held: runs of voiced frames at least <see cref="Minimum"/> long, every frame within ±<see cref="Band"/>
/// semitones of the run's median, and not wobbling (vibrato or a trill: the pitch turning back <see cref="WobbleTurns"/>
/// times by <see cref="WobbleCents"/> within <see cref="WobbleWindow"/>). A glide only goes one way, so it never wobbles.
/// The strip draws each as a bar on its note's lane; the night keeps their lowest and highest note. Pure.
/// </summary>
public static class KaraokeHeldNotes
{
    public const double Minimum = 0.12;
    /// <summary>
    /// A bar keeps the lane it was first put on (once <see cref="Minimum"/> long) until its median is this far (semitones)
    /// from it: a note held between two semitones doesn't flip from one to the other as it goes on (Mac c34b460).
    /// </summary>
    public const double LaneHold = 0.65;
    public const double Band = 0.40;
    public const double WobbleWindow = 0.25;
    public const double WobbleCents = 15.0;
    public const int WobbleTurns = 2;

    /// <summary>One held note.</summary>
    /// <param name="Lane">The note it sits on (the run's median, rounded).</param>
    /// <param name="First">Its first point in the trail it came from.</param>
    /// <param name="Last">Its last point in the trail it came from.</param>
    public readonly record struct Bar(double Start, double End, int Lane, int First, int Last);

    /// <summary>The held notes in a trail (oldest first).</summary>
    public static IReadOnlyList<Bar> Bars(IReadOnlyList<KaraokeLivePoint> trail)
    {
        ArgumentNullException.ThrowIfNull(trail);
        var count = trail.Count;
        if (count <= 1) return [];
        var wobble = Wobbling(trail);
        var bars = new List<Bar>();
        var sorted = new List<double>();
        var i = 0;
        while (i < count)
        {
            if (trail[i].Midi is not { } first || wobble[i])
            {
                i++;
                continue;
            }
            sorted.Clear();
            sorted.Add(first);
            double low = first, high = first;
            int? lane = null;
            var j = i;
            while (j + 1 < count && trail[j + 1].Midi is { } next && !wobble[j + 1])
            {
                var at = sorted.FindIndex(v => v > next);
                if (at < 0) at = sorted.Count;
                sorted.Insert(at, next);
                var median = sorted[sorted.Count / 2];
                double lo = Math.Min(low, next), hi = Math.Max(high, next);
                if (hi - median > Band || median - lo > Band)
                {
                    sorted.RemoveAt(at);
                    break;
                }
                low = lo;
                high = hi;
                j++;
                if (trail[j].Time - trail[i].Time >= Minimum && (lane is not { } held || Math.Abs(median - held) > LaneHold))
                    lane = (int)Math.Round(median, MidpointRounding.AwayFromZero);
            }
            if (trail[j].Time - trail[i].Time >= Minimum)
            {
                bars.Add(new Bar(trail[i].Time, trail[j].Time, lane ?? (int)Math.Round(sorted[sorted.Count / 2], MidpointRounding.AwayFromZero), i, j));
                i = j + 1;
            }
            else
            {
                i++;
            }
        }
        return bars;
    }

    /// <summary>Per point: whether the pitch is wobbling there.</summary>
    public static bool[] Wobbling(IReadOnlyList<KaraokeLivePoint> trail)
    {
        ArgumentNullException.ThrowIfNull(trail);
        const double step = WobbleCents / 100;
        var result = new bool[trail.Count];
        for (var k = 0; k < trail.Count; k++)
        {
            if (trail[k].Midi is null) continue;
            var from = k;
            while (from > 0 && trail[from - 1].Midi is not null && trail[k].Time - trail[from - 1].Time <= WobbleWindow) from--;
            int turns = 0, direction = 0;
            var extreme = trail[from].Midi ?? 0;
            for (var p = from; p <= k; p++)
            {
                if (trail[p].Midi is not { } v) continue;
                switch (direction)
                {
                    case 0:
                        if (v - extreme >= step) { direction = 1; extreme = v; }
                        else if (extreme - v >= step) { direction = -1; extreme = v; }
                        break;
                    case 1:
                        if (v > extreme) extreme = v;
                        else if (extreme - v >= step) { turns++; direction = -1; extreme = v; }
                        break;
                    default:
                        if (v < extreme) extreme = v;
                        else if (v - extreme >= step) { turns++; direction = 1; extreme = v; }
                        break;
                }
            }
            result[k] = turns >= WobbleTurns;
        }
        return result;
    }
}

/// <summary>A singer's range: the lowest and highest note held.</summary>
public readonly record struct KaraokeNoteRange
{
    public KaraokeNoteRange(int low, int high)
    {
        Low = Math.Min(low, high);
        High = Math.Max(low, high);
    }

    public int Low { get; }
    public int High { get; }

    /// <summary>The range of <paramref name="lanes"/>, or null for none.</summary>
    public static KaraokeNoteRange? Of(IEnumerable<int> lanes)
    {
        ArgumentNullException.ThrowIfNull(lanes);
        int? low = null, high = null;
        foreach (var lane in lanes)
        {
            low = low is { } l ? Math.Min(l, lane) : lane;
            high = high is { } h ? Math.Max(h, lane) : lane;
        }
        return low is { } a && high is { } b ? new KaraokeNoteRange(a, b) : null;
    }

    public KaraokeNoteRange Union(KaraokeNoteRange? other) =>
        other is { } o ? new KaraokeNoteRange(Math.Min(Low, o.Low), Math.Max(High, o.High)) : this;

    /// <summary>"C3–D4".</summary>
    public string Text => $"{KaraokeNoteName.Name(Low)}–{KaraokeNoteName.Name(High)}";

    /// <summary>One scale for everyone: whole octaves (C to C) round every range, at least one octave; C3–C6 when nobody has a range.</summary>
    public static KaraokeNoteRange Scale(IEnumerable<KaraokeNoteRange> ranges)
    {
        ArgumentNullException.ThrowIfNull(ranges);
        var all = ranges.ToList();
        if (all.Count == 0) return new KaraokeNoteRange(48, 84);
        var from = (int)Math.Floor(all.Min(r => r.Low) / 12.0) * 12;
        var to = (int)Math.Ceiling(all.Max(r => r.High) / 12.0) * 12;
        if (to <= from) to = from + 12;
        return new KaraokeNoteRange(from, to);
    }
}

/// <summary>
/// Tonight's ranges: each mic's held notes this song (by <see cref="KaraokeMicPick.Id"/>), and, once a song's result
/// says who sang, each singer's range tonight (by name, as the ranking keeps them) and the mic they last sang on (their
/// colour). A few numbers per singer.
/// </summary>
public sealed class KaraokeNightRanges : IEquatable<KaraokeNightRanges>
{
    private readonly Dictionary<string, KaraokeNoteRange> _song = new(StringComparer.Ordinal);
    private readonly Dictionary<string, KaraokeNoteRange> _tonight = new(StringComparer.Ordinal);
    private readonly Dictionary<string, int> _micIndex = new(StringComparer.Ordinal);

    public IReadOnlyDictionary<string, KaraokeNoteRange> Song => _song;
    public IReadOnlyDictionary<string, KaraokeNoteRange> Tonight => _tonight;
    public IReadOnlyDictionary<string, int> MicIndex => _micIndex;

    /// <summary>Takes the held notes in every mic's trail (each trail is the last few seconds, so seeing the same note twice changes nothing).</summary>
    public void Observe(KaraokeLiveBoard board)
    {
        ArgumentNullException.ThrowIfNull(board);
        foreach (var mic in board.Mics)
        {
            if (KaraokeNoteRange.Of(KaraokeHeldNotes.Bars(mic.State.Trail).Select(b => b.Lane)) is not { } held) continue;
            _song[mic.Id] = held.Union(_song.TryGetValue(mic.Id, out var was) ? was : null);
        }
    }

    /// <summary>The song's result: each mic that sang adds this song's range to its singer's. Committing the same result again changes nothing.</summary>
    public void Commit(KaraokeSongResult result)
    {
        ArgumentNullException.ThrowIfNull(result);
        foreach (var mic in result.Singers)
        {
            _micIndex[mic.Name] = mic.Index;
            if (_song.TryGetValue(mic.Id, out var held))
                _tonight[mic.Name] = held.Union(_tonight.TryGetValue(mic.Name, out var was) ? was : null);
        }
    }

    /// <summary>A new song: its mics start with no notes.</summary>
    public void BeginSong() => _song.Clear();

    /// <summary>A new night: everything starts over.</summary>
    public void StartNight()
    {
        _song.Clear();
        _tonight.Clear();
        _micIndex.Clear();
    }

    public bool Equals(KaraokeNightRanges? other) =>
        other is not null && Same(_song, other._song) && Same(_tonight, other._tonight) && Same(_micIndex, other._micIndex);

    public override bool Equals(object? obj) => Equals(obj as KaraokeNightRanges);

    public override int GetHashCode() => HashCode.Combine(_song.Count, _tonight.Count, _micIndex.Count);

    private static bool Same<T>(Dictionary<string, T> a, Dictionary<string, T> b) =>
        a.Count == b.Count && a.All(pair => b.TryGetValue(pair.Key, out var value) && EqualityComparer<T>.Default.Equals(pair.Value, value));
}

/// <summary>One singer's column.</summary>
/// <param name="ColourIndex">The mic they sang on (its colour).</param>
/// <param name="Songs">Songs they sang in the last 30 days.</param>
/// <param name="Tonight">Songs they sang tonight.</param>
/// <param name="Best">Their best song score of the 30 days.</param>
/// <param name="BestDate">When it was set.</param>
/// <param name="BestTonight">Set tonight.</param>
/// <param name="UpFrom">Tonight beat their best from before tonight: that best.</param>
/// <param name="Average">The rounded mean of their song scores.</param>
/// <param name="Range">Tonight's range (null: no held notes seen).</param>
public sealed record KaraokeSingerNight(string Name, int ColourIndex, int Songs, int Tonight, int Best, DateTimeOffset BestDate,
                                        bool BestTonight, int? UpFrom, int Average, KaraokeNoteRange? Range);

/// <summary>The night stats (N1 · Columns): what the screen shows between songs.</summary>
public sealed record KaraokeNightStats(DateTimeOffset Date, int SongsTonight, IReadOnlyList<KaraokeSingerNight> Singers, string? UpNext,
                                       KaraokeNoteRange Scale)
{
    /// <summary>Up to this many singers get a column.</summary>
    public const int MaxSingers = 4;

    public bool Equals(KaraokeNightStats? other) =>
        other is not null && Date == other.Date && SongsTonight == other.SongsTonight && Singers.SequenceEqual(other.Singers)
        && UpNext == other.UpNext && Scale == other.Scale;

    public override int GetHashCode() => HashCode.Combine(Date, SongsTonight, Singers.Count, UpNext, Scale);

    /// <summary>
    /// The stats at <paramref name="now"/>, or null before the night's second song: from the ranking's entries (one per
    /// song, its one score and who sang) and tonight's ranges.
    /// </summary>
    public static KaraokeNightStats? Make(IEnumerable<KaraokeRankingEntry> entries, DateTimeOffset now, DateTimeOffset? tonightSince,
                                          KaraokeNightRanges ranges, string? upNext)
    {
        ArgumentNullException.ThrowIfNull(entries);
        ArgumentNullException.ThrowIfNull(ranges);
        var kept = KaraokeRanking.Ranked(KaraokeRanking.KeptOf(entries, now));
        var tonight = kept.Where(e => KaraokeRanking.IsTonight(e, tonightSince)).ToList();
        if (tonight.Count <= 1) return null;
        // Tonight's singers, by the mic they sang on, then by first song.
        var names = new List<string>();
        foreach (var entry in tonight.OrderBy(e => e.Date))
            foreach (var name in entry.Singers)
                if (name.Length > 0 && !names.Contains(name)) names.Add(name);
        var order = names.Select((name, offset) => (name, offset))
                         .OrderBy(x => ranges.MicIndex.TryGetValue(x.name, out var i) ? i : int.MaxValue)
                         .ThenBy(x => x.offset)
                         .Select(x => x.name).ToList();
        // Each singer in their mic's colour; one not seen on a mic takes the next colour no one else has.
        var shown = order.Take(MaxSingers).ToList();
        var used = new HashSet<int>(shown.Where(ranges.MicIndex.ContainsKey).Select(n => ranges.MicIndex[n]));
        var singers = new List<KaraokeSingerNight>();
        foreach (var name in shown)
        {
            if (!ranges.MicIndex.TryGetValue(name, out var colour))
            {
                colour = 0;
                while (used.Contains(colour)) colour++;
                used.Add(colour);
            }
            if (Singer(name, kept, tonightSince, ranges.Tonight.TryGetValue(name, out var range) ? range : null, colour) is { } singer)
                singers.Add(singer);
        }
        var trimmed = upNext?.Trim();
        return new KaraokeNightStats(now, tonight.Count, singers, string.IsNullOrEmpty(trimmed) ? null : trimmed,
                                     KaraokeNoteRange.Scale(singers.Where(s => s.Range is not null).Select(s => s.Range!.Value)));
    }

    /// <summary>One singer's figures from <paramref name="entries"/> (kept, best first).</summary>
    public static KaraokeSingerNight? Singer(string name, IReadOnlyList<KaraokeRankingEntry> entries, DateTimeOffset? tonightSince,
                                             KaraokeNoteRange? range, int colourIndex)
    {
        ArgumentNullException.ThrowIfNull(entries);
        var theirs = entries.Where(e => e.Singers.Contains(name)).ToList();
        if (theirs.Count == 0) return null;
        var best = theirs[0];
        var tonight = theirs.Count(e => KaraokeRanking.IsTonight(e, tonightSince));
        var before = theirs.Where(e => !KaraokeRanking.IsTonight(e, tonightSince)).ToList();
        var bestTonight = KaraokeRanking.IsTonight(best, tonightSince);
        int? upFrom = null;
        if (bestTonight && before.Count > 0 && before.Max(e => e.Score) is var earlier && best.Score > earlier) upFrom = earlier;
        var mean = (double)theirs.Sum(e => e.Score) / theirs.Count;
        return new KaraokeSingerNight(name, colourIndex, theirs.Count, tonight, best.Score, best.Date,
                                      bestTonight && (before.Count == 0 || upFrom is not null), upFrom,
                                      (int)Math.Round(mean, MidpointRounding.AwayFromZero), range);
    }

    // ---- Words ----

    /// <summary>"Sunday 30 November" (the weekday, the day and the month, in the culture's order).</summary>
    public static string Day(DateTimeOffset date, CultureInfo? culture = null, TimeZoneInfo? timeZone = null)
    {
        culture ??= CultureInfo.CurrentCulture;
        var local = TimeZoneInfo.ConvertTime(date, timeZone ?? TimeZoneInfo.Local);
        var pattern = culture.DateTimeFormat.MonthDayPattern;
        var monthFirst = pattern.IndexOf('M', StringComparison.Ordinal) < pattern.IndexOf('d', StringComparison.Ordinal);
        return local.ToString(monthFirst ? "dddd MMMM d" : "dddd d MMMM", culture);
    }

    /// <summary>"Sat 22 Nov", as the ranking's rows date theirs.</summary>
    public static string ShortDay(DateTimeOffset date, CultureInfo? culture = null, TimeZoneInfo? timeZone = null) =>
        KaraokeRankingRow.ShortDate(TimeZoneInfo.ConvertTime(date, timeZone ?? TimeZoneInfo.Local), culture ?? CultureInfo.CurrentCulture);

    private static readonly string[] Words =
    [
        "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen",
        "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty",
    ];

    /// <summary>"seven songs so far" (numbers spelled out to twenty).</summary>
    public static string SoFar(int count)
    {
        var words = count is >= 0 and <= 20 ? Words[count] : count.ToString(CultureInfo.InvariantCulture);
        return $"{words} {(count == 1 ? "song" : "songs")} so far";
    }

    /// <summary>"3 songs tonight".</summary>
    public static string TonightLine(int count) =>
        $"{count.ToString(CultureInfo.InvariantCulture)} {(count == 1 ? "song" : "songs")} tonight";
}

/// <summary>
/// Tonight's ranges for the app: fed the live board and each song's result by the karaoke overlays, started over when a
/// new night starts (Karaoke turned on). In memory only. Thread-safe (every surface's overlays feed the one night).
/// </summary>
public sealed class KaraokeNight
{
    /// <summary>The live board is looked at this often (song s): each mic's trail holds 4 s, so nothing held is missed.</summary>
    public const double ObserveEvery = 0.5;

    private readonly Lock _lock = new();
    private readonly KaraokeNightRanges _ranges = new();
    private DateTimeOffset? _since;
    private double? _observedAt;
    private KaraokeSongResult? _committed;

    /// <summary>The ranges as they stand (read under the night's lock; don't keep it across frames).</summary>
    public KaraokeNightRanges Ranges
    {
        get { lock (_lock) return _ranges; }
    }

    public void Sync(DateTimeOffset? tonightSince)
    {
        lock (_lock)
        {
            if (tonightSince == _since) return;
            _since = tonightSince;
            _ranges.StartNight();
            _observedAt = null;
            _committed = null;
        }
    }

    public void BeginSong()
    {
        lock (_lock)
        {
            _ranges.BeginSong();
            _observedAt = null;
            _committed = null;
        }
    }

    public void Observe(KaraokeLiveBoard board)
    {
        ArgumentNullException.ThrowIfNull(board);
        lock (_lock)
        {
            var now = board.Time;
            if (_observedAt is { } last && now >= last && now - last < ObserveEvery) return;
            _observedAt = now;
            _ranges.Observe(board);
        }
    }

    /// <summary>The song's result, with the board as it stood at the end (its last held notes count too).</summary>
    public void Commit(KaraokeSongResult? result, KaraokeLiveBoard board)
    {
        ArgumentNullException.ThrowIfNull(board);
        lock (_lock)
        {
            if (result is null || Equals(result, _committed)) return;
            _committed = result;
            _ranges.Observe(board);
            _ranges.Commit(result);
        }
    }
}
