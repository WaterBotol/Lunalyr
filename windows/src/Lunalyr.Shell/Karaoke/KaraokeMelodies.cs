// Karaoke Controls › Song Melodies in the app (the Mac's KaraokeMelodiesSection.swift, 2388a67, tb203 end state): the
// UltraStar charts kept on this PC (Core's KaraokeTuneStore), added from files or folders, for the song playing, or all
// cleared; USDB's site opened in the browser when asked; and what the song being scored has of them. Windows learns no
// tune while listening (no vocal remover), so the Mac's "Learn tunes while I listen" row isn't here.
//
// Adding reads the files off the UI thread; then the scoring model looks again on its own thread (GuidesChanged).
// Nothing here opens anything until it is asked: USDB opens only from Find.

using Lunalyr.Core.Karaoke.Tunes;
using Lunalyr.Shell.Flyout;

namespace Lunalyr.Shell.Karaoke;

/// <summary>Song Melodies' store and actions, for Karaoke Controls. Thread-safe.</summary>
public sealed class KaraokeMelodies
{
    private readonly Func<KaraokeSongNow> _song;
    private readonly IUrlLauncher _launcher;
    private readonly Func<KaraokeGuideStatus> _status;
    private readonly Action _guidesChanged;

    /// <param name="store">The charts kept.</param>
    /// <param name="song">The song playing now (for Add for This Song).</param>
    /// <param name="launcher">Opens USDB's site in the browser.</param>
    /// <param name="status">What the song being scored has of them (the scoring model's).</param>
    /// <param name="guidesChanged">Tells the scoring model to look again (posted to its thread).</param>
    public KaraokeMelodies(KaraokeTuneStore store, Func<KaraokeSongNow> song, IUrlLauncher launcher, Func<KaraokeGuideStatus> status,
                           Action guidesChanged)
    {
        ArgumentNullException.ThrowIfNull(store);
        ArgumentNullException.ThrowIfNull(song);
        ArgumentNullException.ThrowIfNull(launcher);
        ArgumentNullException.ThrowIfNull(status);
        ArgumentNullException.ThrowIfNull(guidesChanged);
        Store = store;
        _song = song;
        _launcher = launcher;
        _status = status;
        _guidesChanged = guidesChanged;
    }

    /// <summary>Song Melodies wired to scoring's model (its store, its guide status, and its look again).</summary>
    public static KaraokeMelodies? For(KaraokeScoringService? scoring, Func<KaraokeSongNow> song, IUrlLauncher launcher) =>
        scoring?.Guides is { } store
            ? new KaraokeMelodies(store, song, launcher, () => scoring.Model.GuideStatus, scoring.Model.GuidesChanged)
            : null;

    public KaraokeTuneStore Store { get; }

    /// <summary>The counts changed (on the thread that changed them).</summary>
    public event EventHandler? Changed
    {
        add => Store.Changed += value;
        remove => Store.Changed -= value;
    }

    /// <summary>The header's value: "3 charts", or null with none.</summary>
    public string? Count => KaraokeMelodiesCopy.Count(Store.LearnedCount, Store.ChartCount);

    /// <summary>What the song being scored has of them, or null.</summary>
    public string? Status => KaraokeMelodiesCopy.Status(_status());

    /// <summary>Whether Clear… has anything to clear.</summary>
    public bool CanClear => Store.LearnedCount + Store.ChartCount > 0;

    /// <summary>The song playing now, for Add for This Song; null while nothing plays.</summary>
    public (string Title, string Artist)? Song() =>
        _song().Player is { Title.Length: > 0 } player ? (player.Title, player.Artist) : null;

    /// <summary>
    /// Adds the charts at <paramref name="paths"/> (files, or folders of them), as <paramref name="song"/>'s when given,
    /// off the calling thread; the model looks again. Returns what happened, in the section's words.
    /// </summary>
    public Task<string> AddAsync(IReadOnlyList<string> paths, (string Title, string Artist)? song = null)
    {
        ArgumentNullException.ThrowIfNull(paths);
        return Task.Run(() =>
        {
            var (added, problems) = Store.AddCharts(paths, song);
            _guidesChanged();
            return KaraokeMelodiesCopy.Added(added, problems);
        });
    }

    /// <summary>Removes every chart kept (the chart files chosen stay where they are); the model looks again.</summary>
    public Task ClearAsync() => Task.Run(() =>
    {
        Store.Clear();
        _guidesChanged();
    });

    /// <summary>Opens USDB's site in the browser; false if it couldn't be opened.</summary>
    public bool FindCharts() => _launcher.Launch(new Uri(KaraokeMelodiesCopy.Site));
}
