// Karaoke scoring: the top scores of the last 30 days. Ported from the Mac's KaraokeRanking.swift (c64a988, 2c4e346,
// 929bb9e; Test Builds 180–191, Lunalyr's own lines). One entry per song card: the song's one score, its title and
// artist, the names of the mics that sang (as they were named then) and the date. Kept on this PC only, in the app's
// settings (KaraokeRanking), for a rolling 30 days: older entries drop off. No audio is ever kept. Clear Ranking empties
// it. Where the Mac keeps it in UserDefaults, the store here is handed a load and a save (the settings, or nothing).

using System.Globalization;

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>One song's place in the ranking.</summary>
/// <param name="Score">The song's one score (0–100).</param>
/// <param name="Singers">Who sang, in mic order, by the names they had then.</param>
public sealed record KaraokeRankingEntry(Guid Id, int Score, string Title, string Artist, IReadOnlyList<string> Singers, DateTimeOffset Date)
{
    /// <summary>"Lead &amp; Alto".</summary>
    public string Who => KaraokeSongResult.Joined(Singers);

    public bool Equals(KaraokeRankingEntry? other) =>
        other is not null && Id == other.Id && Score == other.Score && Title == other.Title && Artist == other.Artist
        && Date == other.Date && Singers.SequenceEqual(other.Singers);

    public override int GetHashCode() => HashCode.Combine(Id, Score, Date);
}

/// <summary>
/// The ranking: pure functions over entries, and a store that keeps them through <c>save</c> (none: in memory only, as
/// in tests). Thread-safe.
/// </summary>
public sealed class KaraokeRanking
{
    /// <summary>How long an entry is kept.</summary>
    public const int KeptDays = 30;
    public static TimeSpan Kept => TimeSpan.FromDays(KeptDays);
    /// <summary>How many the card lists.</summary>
    public const int CardCount = 5;

    private readonly Lock _lock = new();
    private readonly Action<IReadOnlyList<KaraokeRankingEntry>>? _save;
    private readonly Func<DateTimeOffset> _now;
    private IReadOnlyList<KaraokeRankingEntry> _entries;
    private DateTimeOffset? _tonightSince;

    /// <param name="stored">The entries saved before (any order; those past 30 days are dropped, saved too).</param>
    /// <param name="save">Where the entries go each time they change (null: kept in memory only).</param>
    /// <param name="now">The clock (the system's by default).</param>
    public KaraokeRanking(IEnumerable<KaraokeRankingEntry>? stored = null, Action<IReadOnlyList<KaraokeRankingEntry>>? save = null,
                          Func<DateTimeOffset>? now = null)
    {
        _save = save;
        _now = now ?? (() => DateTimeOffset.Now);
        var all = stored?.ToArray() ?? [];
        _entries = Ranked(KeptOf(all, _now()));
        // Entries past 30 days are dropped from the saved list too.
        if (_entries.Count != all.Length) _save?.Invoke(_entries);
    }

    /// <summary>Every kept entry, best first.</summary>
    public IReadOnlyList<KaraokeRankingEntry> Entries { get { lock (_lock) return _entries; } }

    /// <summary>When Karaoke was last turned on: entries since are "Tonight". Kept in memory.</summary>
    public DateTimeOffset? TonightSince { get { lock (_lock) return _tonightSince; } }

    /// <summary>The entries or tonight changed. Any thread.</summary>
    public event EventHandler? Changed;

    /// <summary>Adds a song's score, and returns its entry.</summary>
    public KaraokeRankingEntry Add(int score, string title, string artist, IReadOnlyList<string> singers, DateTimeOffset? date = null)
    {
        KaraokeRankingEntry entry;
        IReadOnlyList<KaraokeRankingEntry> saved;
        lock (_lock)
        {
            entry = new KaraokeRankingEntry(Guid.NewGuid(), score, title, artist, singers, date ?? _now());
            _entries = saved = Ranked(KeptOf([.. _entries, entry], _now()));
        }
        _save?.Invoke(saved);
        Changed?.Invoke(this, EventArgs.Empty);
        return entry;
    }

    /// <summary>Takes an entry out (a song skipped back and sung again: its new score takes the place of the first). Mac fbce9a6.</summary>
    public void Remove(Guid id)
    {
        IReadOnlyList<KaraokeRankingEntry> saved;
        lock (_lock)
        {
            if (!_entries.Any(e => e.Id == id)) return;
            _entries = saved = [.. _entries.Where(e => e.Id != id)];
        }
        _save?.Invoke(saved);
        Changed?.Invoke(this, EventArgs.Empty);
    }

    /// <summary>The best <paramref name="count"/> entries of the last 30 days.</summary>
    public IReadOnlyList<KaraokeRankingEntry> Top(int count) => Top(Entries, count, _now());

    /// <summary>The 1-based place of an entry among the last 30 days, or null.</summary>
    public int? Rank(Guid id) => RankOf(id, Entries, _now());

    /// <summary>Drops entries past 30 days (when Karaoke turns on; adding and reading also leave them out).</summary>
    public void Prune()
    {
        IReadOnlyList<KaraokeRankingEntry> kept;
        lock (_lock)
        {
            kept = Ranked(KeptOf(_entries, _now()));
            if (kept.SequenceEqual(_entries)) return;
            _entries = kept;
        }
        _save?.Invoke(kept);
        Changed?.Invoke(this, EventArgs.Empty);
    }

    /// <summary>Karaoke turned on: a new night starts now.</summary>
    public void StartTonight()
    {
        lock (_lock) _tonightSince = _now();
        Changed?.Invoke(this, EventArgs.Empty);
    }

    /// <summary>Clear Ranking: empties it, saved too.</summary>
    public void Clear()
    {
        lock (_lock) _entries = [];
        _save?.Invoke([]);
        Changed?.Invoke(this, EventArgs.Empty);
    }

    // ---- Pure ----

    /// <summary>The entries no older than 30 days at <paramref name="now"/> (and none from the future by more than a day, a clock set wrong).</summary>
    public static IReadOnlyList<KaraokeRankingEntry> KeptOf(IEnumerable<KaraokeRankingEntry> entries, DateTimeOffset now) =>
        [.. entries.Where(e => now - e.Date <= Kept && e.Date - now <= TimeSpan.FromDays(1))];

    /// <summary>Best first; on a tie, the earlier entry first, then the order given.</summary>
    public static IReadOnlyList<KaraokeRankingEntry> Ranked(IEnumerable<KaraokeRankingEntry> entries) =>
        [.. entries.Select((e, i) => (e, i)).OrderByDescending(x => x.e.Score).ThenBy(x => x.e.Date).ThenBy(x => x.i).Select(x => x.e)];

    public static IReadOnlyList<KaraokeRankingEntry> Top(IEnumerable<KaraokeRankingEntry> entries, int count, DateTimeOffset now) =>
        [.. Ranked(KeptOf(entries, now)).Take(Math.Max(0, count))];

    public static int? RankOf(Guid id, IEnumerable<KaraokeRankingEntry> entries, DateTimeOffset now)
    {
        var ranked = Ranked(KeptOf(entries, now));
        for (var i = 0; i < ranked.Count; i++) if (ranked[i].Id == id) return i + 1;
        return null;
    }

    /// <summary>Whether an entry is from tonight: since Karaoke was last turned on.</summary>
    public static bool IsTonight(KaraokeRankingEntry entry, DateTimeOffset? since) => since is { } s && entry.Date >= s;
}

/// <summary>
/// One row of "Top Scores · last 30 days": rank, score, song, and under it who sang, with the date for rows before
/// tonight ("Alto · Sat 22 Nov"); tonight's rows carry a "Tonight" tag instead.
/// </summary>
/// <param name="Detail">"Lead &amp; Alto" tonight; "Lead &amp; Alto · Sat 22 Nov" before.</param>
/// <param name="IsNew">The song just sung (the score card's entry), highlighted.</param>
public sealed record KaraokeRankingRow(Guid Id, int Rank, int Score, string Title, string Detail, bool Tonight, bool IsNew)
{
    /// <summary>The best <paramref name="count"/> of the last 30 days at <paramref name="now"/>, as rows.</summary>
    public static IReadOnlyList<KaraokeRankingRow> Rows(IEnumerable<KaraokeRankingEntry> entries, DateTimeOffset now, DateTimeOffset? tonightSince,
                                                        Guid? newest, int count = KaraokeRanking.CardCount, CultureInfo? culture = null,
                                                        TimeZoneInfo? timeZone = null)
    {
        culture ??= CultureInfo.CurrentCulture;
        timeZone ??= TimeZoneInfo.Local;
        var top = KaraokeRanking.Top(entries, count, now);
        var rows = new List<KaraokeRankingRow>(top.Count);
        for (var index = 0; index < top.Count; index++)
        {
            var entry = top[index];
            var tonight = KaraokeRanking.IsTonight(entry, tonightSince);
            var who = entry.Who;
            var title = entry.Title.Trim();
            var detail = who;
            if (!tonight)
            {
                var date = ShortDate(TimeZoneInfo.ConvertTime(entry.Date, timeZone), culture);
                detail = who.Length == 0 ? date : $"{who} · {date}";
            }
            rows.Add(new KaraokeRankingRow(entry.Id, index + 1, entry.Score, title.Length == 0 ? "Unknown Song" : title, detail,
                                           tonight, entry.Id == newest));
        }
        return rows;
    }

    /// <summary>The weekday, day and month ("Sat 22 Nov"), in the culture's order (the Mac's "EEEdMMM" template).</summary>
    public static string ShortDate(DateTimeOffset date, CultureInfo culture)
    {
        // Month before day where the culture writes it so (en-US "Sat, Nov 22" on the Mac; here "Sat Nov 22").
        var pattern = culture.DateTimeFormat.MonthDayPattern;
        var monthFirst = pattern.IndexOf('M', StringComparison.Ordinal) < pattern.IndexOf('d', StringComparison.Ordinal);
        return date.ToString(monthFirst ? "ddd MMM d" : "ddd d MMM", culture);
    }
}
