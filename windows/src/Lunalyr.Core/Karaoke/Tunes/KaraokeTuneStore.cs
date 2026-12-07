using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Karaoke.Tunes;

/// <summary>
/// The tunes kept on this PC, as JSON files in one folder (the app's is <c>%LOCALAPPDATA%\Lunalyr\Melodies</c>; tests
/// use a temp folder). Thread-safe: the learner keeps its listens from a background thread. Ported from the Mac's
/// KaraokeTuneStore (KaraokeTune.swift: 2388a67, bc66551, f013f64, 9caf4d5, 73492e1, 41612ea).
/// </summary>
public sealed class KaraokeTuneStore
{
    /// <summary>A learned tune is this recording's when their lengths are this near (s).</summary>
    public const double SameLength = 2.0;

    /// <summary>
    /// The least of the old tune's length a better-heard listen replaces it with. Well under 1: one listen may hold less
    /// than four merged, and while it doesn't replace them the song is never known.
    /// </summary>
    public const double BetterShare = 0.5;

    /// <summary>The most files one Add reads (a wrong folder chosen, such as the user folder).</summary>
    public const int MaximumCharts = 5_000;

    private readonly Lock _lock = new();

    /// <summary>The charts, read at the first look-up (there are few, and their names are compared loosely).</summary>
    private Dictionary<string, KaraokeTune?>? _charts;

    public KaraokeTuneStore(string folder)
    {
        ArgumentException.ThrowIfNullOrEmpty(folder);
        Folder = folder;
        Count();
    }

    public string Folder { get; }

    /// <summary>How many songs' tunes were learned, and how many charts were added.</summary>
    public int LearnedCount { get; private set; }

    public int ChartCount { get; private set; }

    /// <summary>The counts changed (on the thread that changed them).</summary>
    public event EventHandler? Changed;

    // MARK: Finding

    /// <summary>The tune learned from this very recording, if any.</summary>
    public KaraokeTune? Learned(string title, string artist, double duration)
    {
        lock (_lock) return LearnedFile(title, artist, duration)?.Tune;
    }

    /// <summary>
    /// The learned tune of this length and the file it is in: one file a recording (another version of the song has its
    /// own), and the one Mac Test Build 194 kept for every version.
    /// </summary>
    private (string Path, KaraokeTune Tune)? LearnedFile(string title, string artist, double duration)
    {
        if (!double.IsFinite(duration) || duration <= 0 || duration >= 1_000_000)
        {
            return null;
        }
        var reach = (int)SameLength;
        var whole = (int)KaraokeTune.Round(duration);
        var lengths = Enumerable.Range(-reach, 2 * reach + 1).OrderBy(Math.Abs).Select(d => (int?)(whole + d)).Append(null);
        foreach (var length in lengths)
        {
            var path = FileFor(KaraokeTuneSource.Learned, title, artist, length);
            if (Read(path) is { Duration: { } kept } tune && Math.Abs(kept - duration) <= SameLength)
            {
                return (path, tune);
            }
        }
        return null;
    }

    /// <summary>The charts whose names match the song's, best match first.</summary>
    public IReadOnlyList<KaraokeTune> Charts(string title, string artist)
    {
        lock (_lock)
        {
            _charts ??= Files(KaraokeTuneSource.Chart).ToDictionary(path => path, Read, StringComparer.OrdinalIgnoreCase);
            return [.. _charts.Values.OfType<KaraokeTune>()
                .Select(guide => (Guide: guide, Title: LyricQuery.Similarity(guide.Title, title), Artist: LyricQuery.Similarity(guide.Artist, artist)))
                .Where(m => m.Title >= 0.95 && m.Artist >= 0.85)
                .OrderByDescending(m => m.Title + m.Artist).ThenByDescending(m => m.Guide.Seconds)
                .Select(m => m.Guide)];
        }
    }

    // MARK: Keeping

    /// <summary>
    /// Keeps one listen of a recording and merges it with those kept before. Past <see cref="KaraokeTune.MostTakes"/>,
    /// one is dropped: the rest still heard as much of the song twice, and have the most of its tune in common. Listens
    /// heard a better way (<see cref="KaraokeTune.Hearing"/>) replace the others, unless one is only a scrap of the
    /// tune, and then stay. Returns whether a tune of the recording is kept.
    /// </summary>
    public bool KeepLearned(KaraokeTune guide)
    {
        ArgumentNullException.ThrowIfNull(guide);
        if (guide.Source != KaraokeTuneSource.Learned || guide.Duration is not { } duration || guide.Notes.Count == 0)
        {
            return false;
        }
        bool written;
        lock (_lock)
        {
            var found = LearnedFile(guide.Title, guide.Artist, duration);
            var kept = found?.Tune;
            if (kept is not null && (kept.Hearing ?? 0) != (guide.Hearing ?? 0))
            {
                if ((kept.Hearing ?? 0) > (guide.Hearing ?? 0) || guide.Seconds < BetterShare * kept.Seconds)
                {
                    return true;
                }
                kept = null;
            }
            var own = new KaraokeListen(guide.Notes, guide.Heard is { Count: > 0 } heard ? heard[0] : []);
            var listens = (kept?.Listens ?? []).Append(own).ToList();
            if (listens.Count > KaraokeTune.MostTakes)
            {
                // The merge without each: the one whose absence leaves most goes, among those whose absence leaves as
                // much of the song heard twice (give or take `slack` s: listens begin and end apart).
                const double slack = 10.0;
                var without = listens.Select((_, index) =>
                {
                    var rest = listens.Where((_, k) => k != index).ToList();
                    return (Twice: KaraokeTune.HeardTwice(rest).Sum(r => r.Length),
                            Tune: KaraokeTune.Merged(rest).Sum(n => n.End - n.Start));
                }).ToList();
                var most = without.Max(w => w.Twice);
                var fine = Enumerable.Range(0, without.Count).Where(k => without[k].Twice >= most - slack).ToList();
                listens.RemoveAt(fine.Count == 0 ? 0 : fine.MaxBy(k => without[k].Tune));
            }
            var notes = KaraokeTune.Merged(listens);
            // Listens that agree on nothing: the new one stands alone.
            if (notes.Count == 0)
            {
                notes = [.. guide.Notes];
                listens = [own];
            }
            var merged = guide with
            {
                Duration = found?.Tune.Duration ?? duration,
                Notes = notes,
                Takes = [.. listens.Select(l => l.Notes)],
                Heard = [.. listens.Select(l => l.Heard)],
            };
            written = Write(merged, found?.Path);
        }
        if (written)
        {
            Changed?.Invoke(this, EventArgs.Empty);
        }
        return written;
    }

    /// <summary>
    /// The sung stretches of this recording still worth hearing: all of them until <see cref="KaraokeTune.MostTakes"/>
    /// listens are kept (heard as well as <paramref name="hearing"/> or better), then those fewer than two of them
    /// heard, and none once the song is known (<see cref="KaraokeTune.KnownShare"/>).
    /// </summary>
    public IReadOnlyList<KaraokeSpan> Wanting(string title, string artist, double duration, IReadOnlyList<KaraokeSpan> sung, int hearing = 0)
    {
        ArgumentNullException.ThrowIfNull(sung);
        if (Learned(title, artist, duration) is not { } tune || (tune.Hearing ?? 0) < hearing || tune.Listens.Count < KaraokeTune.MostTakes)
        {
            return sung;
        }
        var twice = KaraokeTune.HeardTwice(tune.Listens);
        var parts = sung.Select(range => (Range: range, Length: range.Length, Heard: KaraokeTune.Overlap(range, twice))).ToList();
        var all = parts.Sum(p => p.Length);
        if (parts.Sum(p => p.Heard) >= KaraokeTune.KnownShare * all)
        {
            return [];
        }
        return [.. parts.Where(p => p.Heard < 0.5 * p.Length).Select(p => p.Range)];
    }

    /// <summary>Adds a chart, under another song's name if given (a chart whose title is spelled another way). It replaces one of the same name.</summary>
    public bool AddChart(KaraokeTune chart, (string Title, string Artist)? song = null)
    {
        ArgumentNullException.ThrowIfNull(chart);
        if (song is { } named)
        {
            chart = chart with { Title = named.Title, Artist = named.Artist };
        }
        if (chart.Source != KaraokeTuneSource.Chart)
        {
            return false;
        }
        bool written;
        lock (_lock)
        {
            _charts = null;
            written = Write(chart, null);
        }
        if (written)
        {
            Changed?.Invoke(this, EventArgs.Empty);
        }
        return written;
    }

    /// <summary>
    /// Reads and adds the .txt files at <paramref name="paths"/>; a folder adds those in it and in the folders inside it.
    /// Returns how many were added and why the others weren't.
    /// </summary>
    public (int Added, IReadOnlyList<string> Problems) AddCharts(IEnumerable<string> paths, (string Title, string Artist)? song = null)
    {
        ArgumentNullException.ThrowIfNull(paths);
        var files = new List<string>();
        foreach (var path in paths)
        {
            if (Directory.Exists(path))
            {
                // UltraStar libraries keep a folder per song.
                var options = new EnumerationOptions
                {
                    RecurseSubdirectories = true,
                    IgnoreInaccessible = true,
                    AttributesToSkip = FileAttributes.Hidden | FileAttributes.System,
                };
                foreach (var file in Directory.EnumerateFiles(path, "*", options))
                {
                    if (files.Count >= MaximumCharts)
                    {
                        break;
                    }
                    var relative = Path.GetRelativePath(path, file);
                    if (Path.GetExtension(file).Equals(".txt", StringComparison.OrdinalIgnoreCase)
                        && !relative.Split(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar).Any(part => part.StartsWith('.')))
                    {
                        files.Add(file);
                    }
                }
            }
            else
            {
                files.Add(path);
            }
        }
        var added = 0;
        var problems = new List<string>();
        foreach (var file in files.Order(StringComparer.Ordinal))
        {
            var name = Path.GetFileName(file);
            try
            {
                if (new FileInfo(file).Length > KaraokeUltraStar.MaximumBytes)
                {
                    throw new KaraokeChartException(KaraokeChartFailure.NotAChart);
                }
                var chart = KaraokeUltraStar.Chart(File.ReadAllBytes(file));
                if (song is null && (chart.Title.Length == 0 || chart.Artist.Length == 0))
                {
                    problems.Add($"{name} doesn’t name its song: use Add for This Song while it plays");
                    continue;
                }
                if (AddChart(chart, song))
                {
                    added++;
                }
                else
                {
                    problems.Add($"{name} couldn’t be saved");
                }
            }
            catch (KaraokeChartException failure)
            {
                problems.Add($"{name} {failure.Message}");
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException)
            {
                problems.Add($"{name} couldn’t be read");
            }
        }
        if (files.Count == 0)
        {
            problems.Add("No .txt charts there");
        }
        return (added, problems);
    }

    /// <summary>Forgets every tune and chart kept.</summary>
    public void Clear()
    {
        lock (_lock)
        {
            foreach (var path in Files(KaraokeTuneSource.Learned).Concat(Files(KaraokeTuneSource.Chart)))
            {
                try
                {
                    File.Delete(path);
                }
                catch (Exception e) when (e is IOException or UnauthorizedAccessException)
                {
                    // Left for the next Clear.
                }
            }
            _charts = null;
            Count();
        }
        Changed?.Invoke(this, EventArgs.Empty);
    }

    // MARK: Files

    private static string Name(KaraokeTuneSource source) => source == KaraokeTuneSource.Learned ? "learned" : "chart";

    private string FileFor(KaraokeTuneSource source, string title, string artist, int? length)
    {
        // Symbols-only names have nothing left once normalised.
        static string Plain(string text)
        {
            var normal = LyricQuery.Normalize(text);
            return normal.Length == 0 ? text : normal;
        }
        var hash = Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes($"{Plain(artist)}\n{Plain(title)}")));
        return Path.Combine(Folder, $"{Name(source)}-{hash}{(length is { } l ? $"-{l}" : "")}.json");
    }

    private IEnumerable<string> Files(KaraokeTuneSource source)
    {
        if (!Directory.Exists(Folder))
        {
            return [];
        }
        try
        {
            var prefix = Name(source) + "-";
            return [.. Directory.EnumerateFiles(Folder, "*.json")
                .Where(path => Path.GetFileName(path).StartsWith(prefix, StringComparison.Ordinal))];
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            return [];
        }
    }

    private static KaraokeTune? Read(string path)
    {
        try
        {
            var info = new FileInfo(path);
            if (!info.Exists || info.Length > 8_000_000)
            {
                return null;
            }
            return KaraokeTuneJson.Decode(File.ReadAllBytes(path));
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException)
        {
            return null;
        }
    }

    private bool Write(KaraokeTune guide, string? path)
    {
        path ??= FileFor(guide.Source, guide.Title, guide.Artist,
                         guide.Source == KaraokeTuneSource.Learned && guide.Duration is { } d ? (int)KaraokeTune.Round(d) : null);
        try
        {
            Directory.CreateDirectory(Folder);
            var temporary = path + ".tmp";
            File.WriteAllBytes(temporary, KaraokeTuneJson.Encode(guide));
            File.Move(temporary, path, overwrite: true);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            return false;
        }
        Count();
        return true;
    }

    private void Count()
    {
        LearnedCount = Files(KaraokeTuneSource.Learned).Count();
        ChartCount = Files(KaraokeTuneSource.Chart).Count();
    }
}

/// <summary>A tune's file: the Mac's field names, notes as rows, nothing written for what is missing.</summary>
public static class KaraokeTuneJson
{
    public static byte[] Encode(KaraokeTune tune)
    {
        ArgumentNullException.ThrowIfNull(tune);
        var file = new KaraokeTuneFile
        {
            Source = tune.Source == KaraokeTuneSource.Learned ? "learned" : "chart",
            Title = tune.Title,
            Artist = tune.Artist,
            Duration = tune.Duration,
            Notes = [.. tune.Notes],
            Phrases = [.. tune.Phrases],
            Syllables = [.. tune.Syllables],
            Takes = tune.Takes?.Select(t => t.ToList()).ToList(),
            Hearing = tune.Hearing,
            Heard = tune.Heard?.Select(h => h.ToList()).ToList(),
        };
        return JsonSerializer.SerializeToUtf8Bytes(file, KaraokeTuneJsonContext.Default.KaraokeTuneFile);
    }

    /// <summary>The tune in <paramref name="json"/>; throws <see cref="JsonException"/> for anything else.</summary>
    public static KaraokeTune Decode(ReadOnlySpan<byte> json)
    {
        var file = JsonSerializer.Deserialize(json, KaraokeTuneJsonContext.Default.KaraokeTuneFile)
                   ?? throw new JsonException("No tune.");
        var source = file.Source switch
        {
            "learned" => KaraokeTuneSource.Learned,
            "chart" => KaraokeTuneSource.Chart,
            _ => throw new JsonException("Not a tune's source."),
        };
        return new KaraokeTune
        {
            Source = source,
            Title = file.Title ?? throw new JsonException("No title."),
            Artist = file.Artist ?? throw new JsonException("No artist."),
            Duration = file.Duration,
            Notes = file.Notes ?? throw new JsonException("No notes."),
            Phrases = file.Phrases ?? [],
            Syllables = file.Syllables ?? [],
            Takes = file.Takes?.Select(t => (IReadOnlyList<KaraokeTuneNote>)t).ToList(),
            Hearing = file.Hearing,
            Heard = file.Heard?.Select(h => (IReadOnlyList<double>)h).ToList(),
        };
    }
}

internal sealed class KaraokeTuneFile
{
    [JsonPropertyName("source")] public string? Source { get; set; }
    [JsonPropertyName("title")] public string? Title { get; set; }
    [JsonPropertyName("artist")] public string? Artist { get; set; }
    [JsonPropertyName("duration")] public double? Duration { get; set; }
    [JsonPropertyName("notes")] public List<KaraokeTuneNote>? Notes { get; set; }
    [JsonPropertyName("phrases")] public List<double>? Phrases { get; set; }
    [JsonPropertyName("syllables")] public List<double>? Syllables { get; set; }
    [JsonPropertyName("takes")] public List<List<KaraokeTuneNote>>? Takes { get; set; }
    [JsonPropertyName("hearing")] public int? Hearing { get; set; }
    [JsonPropertyName("heard")] public List<List<double>>? Heard { get; set; }
}

[JsonSourceGenerationOptions(DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull)]
[JsonSerializable(typeof(KaraokeTuneFile))]
internal sealed partial class KaraokeTuneJsonContext : JsonSerializerContext;
