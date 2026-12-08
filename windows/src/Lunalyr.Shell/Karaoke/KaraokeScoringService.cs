// Karaoke scoring in the app: the model (Core's KaraokeScoringModel) on a thread of its own, fed the playing song on a
// short tick while Scoring and Karaoke are both on, its picks and 30-day ranking kept in the settings, and the tray
// panel's Microphones row. The Mac's KaraokeScoringModel.shared wiring (KaraokeScoringModel.swift, 2c4e346, 310ef90;
// MenuBarKaraoke.swift, 8235b70; Test Builds 180–191), re-wired for Windows: the Mac's model lives on the main actor and
// is fed by the lyric view's clock; here the model has its own thread and reads the controller's clock.
//
// Nothing here touches a device: the host hands in the microphone list and inputs (WASAPI) and the PC's audio (the
// visualisers' capture, as a listener), gated so that nothing opens under --demo or --no-playback.

using System.Collections.Concurrent;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Karaoke.Tunes;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Karaoke;

/// <summary>The song playing now, as scoring reads it.</summary>
/// <param name="Id">Changes with the song (its recording key); null while nothing plays.</param>
/// <param name="Lines">Its timed lines (empty without synced lyrics).</param>
/// <param name="Time">The lyric time (s), null when unknown.</param>
/// <param name="Player">The player's own track and position, for the song's end and the ranking.</param>
public readonly record struct KaraokeSongNow(string? Id, IReadOnlyList<LyricLine> Lines, double? Time, bool Playing, KaraokeNowPlaying? Player)
{
    public static KaraokeSongNow None => new(null, [], null, false, null);
}

/// <summary>Karaoke scoring's model, wired to the app. Thread-safe: everything is posted to the model's thread.</summary>
public sealed class KaraokeScoringService : IKaraokeMicrophones, IDisposable
{
    /// <summary>How often (s) the playing song is read while scoring is on.</summary>
    public const double TickInterval = 0.05;

    /// <summary>What the service is wired to.</summary>
    public sealed record Wiring
    {
        public required Func<AppSettings> Settings { get; init; }
        /// <summary>Changes the settings (picks, ranking): saved and handed back through <see cref="SettingsChanged"/>.</summary>
        public required Action<Func<AppSettings, AppSettings>> UpdateSettings { get; init; }
        public required Func<KaraokeSongNow> Song { get; init; }
        /// <summary>A pick's microphone input (opened only when the model starts it).</summary>
        public required Func<IKaraokeAudioInput> MakeInput { get; init; }
        /// <summary>The microphone list for the menu (null: none listed).</summary>
        public IKaraokeInputDevices? Devices { get; init; }
        /// <summary>The PC's audio for Pitch (null: Pitch is left out).</summary>
        public IKaraokeMusicSource? Music { get; init; }
        /// <summary>The voice separator for the reference melody (null: Key fit only).</summary>
        public IVoiceSeparator? Separator { get; init; }
        /// <summary>The UltraStar charts kept (Song Melodies; null: none are looked up).</summary>
        public KaraokeTuneStore? Guides { get; init; }
        /// <summary>The model's thread (default: one of its own). Tests pass their own.</summary>
        public IKaraokeDispatcher? Dispatcher { get; init; }
        /// <summary>Whether the timer ticks (tests drive <see cref="Tick"/> themselves).</summary>
        public bool Ticks { get; init; } = true;
        public Logger Log { get; init; } = Logger.Null;
    }

    private readonly Wiring _w;
    private readonly CategoryLogger _log;
    private readonly IKaraokeDispatcher _dispatcher;
    private readonly KaraokeThread? _thread;
    private readonly Lock _lock = new();
    private Timer? _timer;
    private int _tickQueued;
    private volatile bool _disposed;
    private volatile Func<bool> _micsAudible;
    private volatile IReadOnlyList<KaraokeMicMenu.Entry> _menu = [];
    private volatile PickCache _picks = new([], []);
    private string? _caption;

    public KaraokeScoringService(Wiring wiring)
    {
        ArgumentNullException.ThrowIfNull(wiring);
        _w = wiring;
        _log = wiring.Log.App;
        if (wiring.Dispatcher is { } dispatcher) _dispatcher = dispatcher;
        else _dispatcher = _thread = new KaraokeThread(_log);
        _micsAudible = () => HearsMics(_w.Settings());
        var saved = wiring.Settings().KaraokeRanking ?? [];
        Ranking = new KaraokeRanking(saved.Select(ToEntry), entries =>
            _w.UpdateSettings(s => s with { KaraokeRanking = [.. entries.Select(ToSetting)] }));
        Model = new KaraokeScoringModel(new KaraokeScoringModel.Options
        {
            Enabled = () => Enabled(_w.Settings()),
            Picks = Picks,
            MakeInput = _ => _w.MakeInput(),
            Dispatcher = _dispatcher,
            NowPlaying = () => _w.Song().Player,
            Ranking = Ranking,
            Levels = Levels,
            Music = wiring.Music,
            MakeSeparator = wiring.Separator is { } separator ? rate => new KaraokePieceSeparator(separator, rate) : null,
            MicsAudible = () => _micsAudible(),
            Guides = wiring.Guides,
            Log = wiring.Log,
        });
        Model.Changed += (_, _) => Announce();
    }

    /// <summary>The model: its status, live board, result and card time (for the stage and the end card).</summary>
    public KaraokeScoringModel Model { get; }

    /// <summary>The 30-day ranking (Karaoke Controls' Top Scores and Clear Ranking), saved in the settings.</summary>
    public KaraokeRanking Ranking { get; }

    /// <summary>The UltraStar charts kept, the model's notes ahead (Song Melodies), or null.</summary>
    public KaraokeTuneStore? Guides => _w.Guides;

    /// <summary>Each mic's level, for Karaoke Controls' meters.</summary>
    public KaraokeMicLevels Levels { get; } = new();

    /// <summary>Whether Scoring and Karaoke are both on: the model listens only then.</summary>
    public static bool Enabled(AppSettings settings) => settings.Karaoke && settings.KaraokeScoring;

    /// <summary>
    /// Hear mics plays the singers through the PC, so its audio isn't listened to for Pitch. Until Hear mics' monitor
    /// says whether it really hears (<see cref="UseHearMics"/>), the switch with Karaoke on counts.
    /// </summary>
    private static bool HearsMics(AppSettings settings) => settings.Karaoke && settings.KaraokeHearMics;

    /// <summary>Hear mics' own answer to whether the singers are playing through the PC now (Karaoke Controls' monitor).</summary>
    public void UseHearMics(Func<bool> audible)
    {
        ArgumentNullException.ThrowIfNull(audible);
        _micsAudible = audible;
        Post(Model.Refresh);
    }

    /// <summary>Starts following the settings and the song (Karaoke on at launch starts tonight, as turning it on does).</summary>
    public void Start()
    {
        var karaoke = _w.Settings().Karaoke;
        Post(() =>
        {
            if (karaoke) Model.KaraokeTurnedOn();
            Tick();
        });
        Announce();
    }

    /// <summary>The settings changed: Karaoke turning on starts tonight; anything may open or close the mics.</summary>
    public void SettingsChanged(AppSettings old, AppSettings now)
    {
        ArgumentNullException.ThrowIfNull(old);
        ArgumentNullException.ThrowIfNull(now);
        var turnedOn = !old.Karaoke && now.Karaoke;
        Post(() =>
        {
            if (turnedOn) Model.KaraokeTurnedOn();
            Tick();
        });
        Announce();
    }

    /// <summary>The song changed, or its length or lyrics became known.</summary>
    public void SongChanged() => QueueTick();

    /// <summary>Karaoke paused the song at its end (Stop after each song): the singing is over.</summary>
    public void SongReachedEnd() => Post(Model.SongReachedEnd);

    /// <summary>Reads the song into the model, and keeps the tick running while scoring is on. The model's thread.</summary>
    public void Tick()
    {
        Interlocked.Exchange(ref _tickQueued, 0);
        if (_disposed) return;
        var song = _w.Song();
        Model.Update(song.Id, song.Lines, song.Time, song.Playing);
        Follow(Enabled(_w.Settings()));
    }

    private void QueueTick()
    {
        if (Interlocked.Exchange(ref _tickQueued, 1) == 0) Post(Tick);
    }

    private void Follow(bool on)
    {
        if (!_w.Ticks) return;
        lock (_lock)
        {
            if (_disposed) return;
            if (on && _timer is null)
            {
                var period = TimeSpan.FromSeconds(TickInterval);
                _timer = new Timer(_ => QueueTick(), null, period, period);
            }
            else if (!on && _timer is not null)
            {
                _timer.Dispose();
                _timer = null;
            }
        }
    }

    private void Post(Action action)
    {
        if (!_disposed) _dispatcher.Post(action);
    }

    // ---- Picks and ranking in the settings ----

    /// <summary>The picked microphones in Mic order (mapped once per settings change).</summary>
    public IReadOnlyList<KaraokeMicPick> Picks()
    {
        var saved = _w.Settings().KaraokeMicrophones ?? [];
        var cached = _picks;
        if (ReferenceEquals(cached.Saved, saved)) return cached.Picks;
        IReadOnlyList<KaraokeMicPick> picks = [.. saved.Select(p => new KaraokeMicPick(p.Uid, p.Channel, p.Name, p.Device))];
        _picks = new PickCache(saved, picks);
        return picks;
    }

    private sealed record PickCache(IReadOnlyList<KaraokeMicPickSetting> Saved, IReadOnlyList<KaraokeMicPick> Picks);

    private static KaraokeMicPickSetting ToSetting(KaraokeMicPick pick) => new(pick.Uid, pick.Channel, pick.Name, pick.Device);

    internal static KaraokeRankingEntry ToEntry(KaraokeRankingSetting saved) =>
        new(Guid.TryParse(saved.Id, out var id) ? id : Guid.NewGuid(), saved.Score, saved.Title ?? "", saved.Artist ?? "",
            saved.Singers ?? [], saved.Date);

    internal static KaraokeRankingSetting ToSetting(KaraokeRankingEntry entry) =>
        new(entry.Id.ToString("D"), entry.Score, entry.Title, entry.Artist, entry.Singers, entry.Date);

    // ---- The Microphones row ----

    public string Value => KaraokeMicMenu.MicrophonesValue(Picks());

    public string? ScoringCaption => Volatile.Read(ref _caption);

    public event EventHandler? Changed;

    /// <summary>The menu, listing the devices as it opens: a pick carries its badge ("Mic 2"), and is greyed while its device is away.</summary>
    public IReadOnlyList<KaraokeMenuItem> MenuItems()
    {
        IReadOnlyList<KaraokeInputDevice> devices;
        try
        {
            devices = _w.Devices?.InputDevices() ?? [];
        }
        catch (Exception ex)
        {
            _log.Warn("Karaoke: couldn't list the microphones.", ex);
            devices = [];
        }
        var entries = KaraokeMicMenu.Entries(devices, Picks(), KaraokeMicMenu.Mode.Toggle);
        _menu = entries;
        return [.. entries.Select(MenuItem)];
    }

    internal static KaraokeMenuItem MenuItem(KaraokeMicMenu.Entry entry) => entry.Kind switch
    {
        KaraokeMicMenu.EntryKind.Header => KaraokeMenuItem.Header(entry.Title, entry.Id),
        KaraokeMicMenu.EntryKind.Separator => KaraokeMenuItem.Separator(entry.Id),
        _ => new KaraokeMenuItem(entry.Id, entry.Title, entry.Checked, entry.Enabled, Badge: entry.Badge, Greyed: entry.Greyed),
    };

    /// <summary>An item of the menu last read was chosen: it is picked, or unpicked (its Hear mics effects go with it).</summary>
    public void Choose(string id)
    {
        var entry = _menu.FirstOrDefault(e => e.Id == id && e.Kind == KaraokeMicMenu.EntryKind.Item);
        if (entry?.Pick is null) return;
        _w.UpdateSettings(settings =>
        {
            var saved = settings.KaraokeMicrophones ?? [];
            IReadOnlyList<KaraokeMicPick> picks = [.. saved.Select(p => new KaraokeMicPick(p.Uid, p.Channel, p.Name, p.Device))];
            var next = KaraokeMicMenu.Choose(entry, picks, out var removed);
            if (ReferenceEquals(next, picks)) return settings;
            var effects = settings.KaraokeMicEffects ?? new Dictionary<string, KaraokeMicEffectsSetting>();
            if (removed is not null && effects.ContainsKey(removed))
                effects = effects.Where(e => e.Key != removed).ToDictionary(e => e.Key, e => e.Value, StringComparer.Ordinal);
            return settings with { KaraokeMicrophones = [.. next.Select(ToSetting)], KaraokeMicEffects = effects };
        });
    }

    /// <summary>The caption follows the model's status while Scoring is on; the value, the picks.</summary>
    private void Announce()
    {
        var caption = _w.Settings().KaraokeScoring ? Model.Status.Caption : null;
        Volatile.Write(ref _caption, caption);
        Changed?.Invoke(this, EventArgs.Empty);
    }

    /// <summary>Closes the microphones, stops listening to the PC's audio and ends the model's thread.</summary>
    public void Dispose()
    {
        if (_disposed) return;
        lock (_lock)
        {
            _timer?.Dispose();
            _timer = null;
        }
        if (_thread is { } thread)
        {
            if (!thread.Invoke(Model.Stop, TimeSpan.FromSeconds(3))) _log.Warn("Karaoke: scoring didn't stop in time.");
            _disposed = true;
            thread.Dispose();
        }
        else
        {
            _dispatcher.Post(Model.Stop);
            _disposed = true;
        }
    }

    /// <summary>The model's own thread: runs what is posted in order; a failure is logged, never fatal.</summary>
    private sealed class KaraokeThread : IKaraokeDispatcher, IDisposable
    {
        private readonly BlockingCollection<Action> _queue = [];
        private readonly CategoryLogger _log;
        private readonly Thread _thread;

        public KaraokeThread(CategoryLogger log)
        {
            _log = log;
            _thread = new Thread(Run) { IsBackground = true, Name = "Lunalyr karaoke scoring" };
            _thread.Start();
        }

        public void Post(Action action)
        {
            try
            {
                _queue.Add(action);
            }
            catch (InvalidOperationException)
            {
                // Closed: the app is quitting.
            }
        }

        public void PostAfter(double seconds, Action action)
        {
            if (!(seconds > 0))
            {
                Post(action);
                return;
            }
            _ = Task.Delay(TimeSpan.FromSeconds(seconds)).ContinueWith(_ => Post(action), TaskScheduler.Default);
        }

        /// <summary>Runs <paramref name="action"/> on the thread and waits for it, up to <paramref name="timeout"/>.</summary>
        public bool Invoke(Action action, TimeSpan timeout)
        {
            using var done = new ManualResetEventSlim();
            Post(() =>
            {
                try
                {
                    action();
                }
                finally
                {
                    done.Set();
                }
            });
            return done.Wait(timeout);
        }

        private void Run()
        {
            foreach (var action in _queue.GetConsumingEnumerable())
            {
                try
                {
                    action();
                }
                catch (Exception ex)
                {
                    _log.Warn("Karaoke scoring: a step failed.", ex);
                }
            }
        }

        public void Dispose()
        {
            _queue.CompleteAdding();
            if (Thread.CurrentThread != _thread) _thread.Join(3000);
            if (!_thread.IsAlive) _queue.Dispose();
        }
    }
}
