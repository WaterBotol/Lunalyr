// Karaoke's two sounds through the PC (U7): Hear mics (the singers through the PC's output, with echo and reverb) and the
// Cheer pad (short sounds made in code, emoji up the TV, and the automatic cheer). The Mac's KaraokeMonitor.shared and
// KaraokeCheer.shared, wired to the settings and to scoring. Both play only through what the host hands in, chosen by
// KaraokeAudio: anything but a real output while the app may not make sound (the demo, a test, PlaybackGuard blocked),
// so a test can never open an output through them. Later builds (PK-E) swap the synthesised cheers for recordings: the
// player is the seam, the board and the automatic cheer stay as they are.

using System.Collections.Concurrent;
using Lunalyr.Core.Karaoke.CheerPad;
using Lunalyr.Core.Karaoke.HearMics;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Logging;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Karaoke;

/// <summary>Picks the outputs (the Mac's <c>KaraokeCheer.livePlayer</c> and the monitor's chain maker).</summary>
public static class KaraokeAudio
{
    /// <summary>The Cheer pad's player: <paramref name="real"/>'s only while <paramref name="allowed"/>; else one that plays nothing.</summary>
    public static Func<IKaraokeCheerPlayer> Players(Func<bool> allowed, Func<IKaraokeCheerPlayer>? real)
    {
        ArgumentNullException.ThrowIfNull(allowed);
        return () => real is not null && allowed() ? real() : new KaraokeCheerSilentPlayer();
    }

    /// <summary>Hear mics' chains: <paramref name="real"/>'s only while <paramref name="allowed"/>; else one that never plays.</summary>
    public static Func<KaraokeMicPick, IKaraokeMonitorChain> Chains(Func<bool> allowed, Func<KaraokeMicPick, IKaraokeMonitorChain>? real)
    {
        ArgumentNullException.ThrowIfNull(allowed);
        return pick => real is not null && allowed() ? real(pick) : new KaraokeSilentChain();
    }
}

/// <summary>
/// Hear mics, following the settings: the picks heard while Hear mics and Karaoke are on, each with its effects. Scoring
/// is told whether the singers really play through the PC (<see cref="Audible"/>), so it doesn't hear them back as
/// the song. The monitor runs on a queue of its own.
/// </summary>
public sealed class KaraokeMonitorService : IDisposable
{
    private readonly Func<AppSettings> _settings;
    private readonly SerialQueue _queue;
    private EffectsCache _effects = new(null, new Dictionary<string, KaraokeMicEffects>());
    private volatile bool _disposed;

    /// <param name="settings">The settings now.</param>
    /// <param name="makeChain">Makes a pick's chain (<see cref="KaraokeAudio.Chains"/>).</param>
    /// <param name="levels">Where the chains report each mic's level (Karaoke Controls' meters).</param>
    /// <param name="inline">Runs the monitor on the caller's thread (tests).</param>
    public KaraokeMonitorService(Func<AppSettings> settings, Func<KaraokeMicPick, IKaraokeMonitorChain> makeChain, KaraokeMicLevels? levels = null,
                                 Logger? log = null, bool inline = false)
    {
        _settings = settings ?? throw new ArgumentNullException(nameof(settings));
        ArgumentNullException.ThrowIfNull(makeChain);
        _queue = new SerialQueue((log ?? Logger.Null).App, inline);
        Monitor = new KaraokeMonitor(new KaraokeMonitor.Options
        {
            HearMics = () => _settings().KaraokeHearMics,
            Karaoke = () => _settings().Karaoke,
            Picks = () => KaraokeMicEdits.Picks(_settings()),
            Effects = Effects,
            MakeChain = makeChain,
            Levels = levels,
            Clock = KaraokeSongClock.HostNow,
            Post = _queue.Post,
        });
        Monitor.Changed += () => Changed?.Invoke(this, EventArgs.Empty);
    }

    /// <summary>The monitor. Run only on its queue (<see cref="Post"/>).</summary>
    public KaraokeMonitor Monitor { get; }

    /// <summary>What Hear mics is doing, for the window's warning.</summary>
    public KaraokeMonitorStatus Status => Monitor.Status;

    /// <summary>The singers are playing through the PC now (for scoring's <c>UseHearMics</c>). Any thread.</summary>
    public bool Audible => Monitor.Audible;

    /// <summary>The status changed. On the monitor's queue.</summary>
    public event EventHandler? Changed;

    /// <summary>Opens what the settings ask for.</summary>
    public void Start() => Post(Monitor.Refresh);

    /// <summary>The settings changed: Hear mics, Karaoke, the picks or their effects may open, retune or close a mic.</summary>
    public void SettingsChanged(AppSettings old, AppSettings now)
    {
        ArgumentNullException.ThrowIfNull(old);
        ArgumentNullException.ThrowIfNull(now);
        if (old.KaraokeHearMics == now.KaraokeHearMics && old.Karaoke == now.Karaoke
            && ReferenceEquals(old.KaraokeMicrophones, now.KaraokeMicrophones) && ReferenceEquals(old.KaraokeMicEffects, now.KaraokeMicEffects)) return;
        Post(Monitor.Refresh);
    }

    private void Post(Action action)
    {
        if (!_disposed) _queue.Post(action);
    }

    private IReadOnlyDictionary<string, KaraokeMicEffects> Effects()
    {
        var saved = _settings().KaraokeMicEffects;
        var cached = _effects;
        if (ReferenceEquals(cached.Saved, saved)) return cached.Effects;
        var effects = KaraokeMicEdits.Effects(saved);
        _effects = new EffectsCache(saved, effects);
        return effects;
    }

    private sealed record EffectsCache(IReadOnlyDictionary<string, KaraokeMicEffectsSetting>? Saved, IReadOnlyDictionary<string, KaraokeMicEffects> Effects);

    /// <summary>Closes every mic (Karaoke Controls' part stopping, quit), waiting a little for it.</summary>
    public void Dispose()
    {
        if (_disposed) return;
        // Not disposed: after a timed-out wait the queued stop still sets it.
        var done = new ManualResetEventSlim();
        _queue.Post(() =>
        {
            Monitor.Stop();
            done.Set();
        });
        _disposed = true;
        done.Wait(TimeSpan.FromSeconds(3));
    }

    /// <summary>Runs what is posted one at a time, in order, on the thread pool; a failure is logged, never fatal.</summary>
    private sealed class SerialQueue(CategoryLogger log, bool inline)
    {
        private readonly ConcurrentQueue<Action> _actions = new();
        private int _running;

        public void Post(Action action)
        {
            if (inline)
            {
                Run(action);
                return;
            }
            _actions.Enqueue(action);
            if (Interlocked.CompareExchange(ref _running, 1, 0) == 0) ThreadPool.UnsafeQueueUserWorkItem(_ => Drain(), null);
        }

        private void Drain()
        {
            while (true)
            {
                while (_actions.TryDequeue(out var action)) Run(action);
                Volatile.Write(ref _running, 0);
                if (_actions.IsEmpty || Interlocked.CompareExchange(ref _running, 1, 0) != 0) return;
            }
        }

        private void Run(Action action)
        {
            try
            {
                action();
            }
            catch (Exception ex)
            {
                log.Warn("Karaoke: Hear mics failed.", ex);
            }
        }
    }
}

/// <summary>
/// The Cheer pad, wired to the settings (Sound volume, the automatic cheer) and to scoring's results: a score of 90 or
/// more, as the end card shows it, cheers once (the Mac's <c>KaraokeCheer.follow</c>). Any thread.
/// </summary>
public sealed class KaraokeCheerService : IDisposable
{
    private readonly Lock _lock = new();
    private readonly IKaraokeScoring? _scoring;

    /// <param name="makePlayer">Makes the player at the first sound (<see cref="KaraokeAudio.Players"/>).</param>
    /// <param name="scoring">Scoring's results to cheer, or null.</param>
    /// <param name="now">The wall clock the floats are stamped with (the lyric layer's: <see cref="KaraokeSongClock.HostNow"/>).</param>
    public KaraokeCheerService(Func<AppSettings> settings, Func<IKaraokeCheerPlayer> makePlayer, IKaraokeScoring? scoring = null,
                               Func<double>? now = null, KaraokeCheerBoard? board = null)
    {
        ArgumentNullException.ThrowIfNull(settings);
        Cheer = new KaraokeCheer(() => settings().KaraokeCheerVolume, () => settings().KaraokeCheerAuto, now ?? KaraokeSongClock.HostNow,
                                 makePlayer, board);
        _scoring = scoring;
        if (scoring is null) return;
        scoring.Changed += Follow;
        Follow(null, EventArgs.Empty);
    }

    public KaraokeCheer Cheer { get; }

    /// <summary>The emoji in the air, drawn by every karaoke surface.</summary>
    public KaraokeCheerBoard Board => Cheer.Board;

    /// <summary>A sound tile.</summary>
    public void Play(KaraokeCheerSound sound)
    {
        lock (_lock) Cheer.Play(sound);
    }

    /// <summary>An emoji button.</summary>
    public void Float(string emoji)
    {
        lock (_lock) Cheer.Float(emoji);
    }

    private void Follow(object? sender, EventArgs e)
    {
        var total = _scoring?.Result?.Total;
        lock (_lock) Cheer.Scored(total);
    }

    public void Dispose()
    {
        if (_scoring is not null) _scoring.Changed -= Follow;
    }
}
