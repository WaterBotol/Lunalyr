// Hearing the mics through this PC (ported from the Mac's KaraokeMonitor.swift, b9f8b37; Lunalyr's own lines). The
// monitor plays each picked mic through the PC's output (input → gain → echo → reverb → the default output) while all of
// these hold: "Hear mics through this PC" is on (off by default), Karaoke is on, and the mic is picked with its Volume
// above Off. Scoring plays no part: the mics can be heard with Scoring off, and scoring never hears the effects.
//
// Each heard pick gets a chain of its own (its own capture of the device and its own render stream), separate from
// scoring's capture, so a change of output never closes scoring's input. Nothing is recorded or saved: the samples pass
// from the input to the output, and a level is read for the meters. Tests never use the real chain
// (Lunalyr.Platform.Windows' KaraokeMonitorOutput): they give the monitor a fake chain, and wherever audio isn't allowed
// the app's monitor gets KaraokeSilentChain, which plays nothing.

using Lunalyr.Core.Karaoke.Scoring;

namespace Lunalyr.Core.Karaoke.HearMics;

/// <summary>One heard mic's audio: the real chain, or a test's fake.</summary>
public interface IKaraokeMonitorChain
{
    bool IsRunning { get; }

    /// <summary>Whether the mic may be opened (Windows: microphone access for desktop apps isn't off). <paramref name="done"/> may run on any thread.</summary>
    void Authorize(Action<bool> done);

    /// <summary>
    /// Opens the pick's device (or its one input) and plays it with <paramref name="parameters"/>. <paramref name="level"/>
    /// gets the input's RMS (0…1) a few dozen times a second and <paramref name="stopped"/> runs if it stops by itself (the
    /// device went away, the output changed), both on any thread. Throws <see cref="KaraokeMicrophoneException"/> when the
    /// device isn't connected or has no such input.
    /// </summary>
    void Start(KaraokeMicPick pick, KaraokeEffectParameters parameters, Action<double> level, Action stopped);

    /// <summary>New slider values, while running.</summary>
    void Apply(KaraokeEffectParameters parameters);

    void Stop();
}

/// <summary>The chain wherever audio isn't allowed (tests, --demo, --no-playback): never opens anything, never plays.</summary>
public sealed class KaraokeSilentChain : IKaraokeMonitorChain
{
    public bool IsRunning => false;

    public void Authorize(Action<bool> done)
    {
        ArgumentNullException.ThrowIfNull(done);
        done(false);
    }

    public void Start(KaraokeMicPick pick, KaraokeEffectParameters parameters, Action<double> level, Action stopped) =>
        throw new KaraokeMicrophoneException("Not in tests.");

    public void Apply(KaraokeEffectParameters parameters) { }

    public void Stop() { }
}

/// <summary>What the monitor is doing.</summary>
public abstract record KaraokeMonitorStatus
{
    private KaraokeMonitorStatus() { }

    /// <summary>Hearing off, Karaoke off, or no mic above Off.</summary>
    public sealed record Off : KaraokeMonitorStatus;
    /// <summary>Waiting for the answer on microphone access.</summary>
    public sealed record Asking : KaraokeMonitorStatus;
    /// <summary>This many mics are playing through the PC.</summary>
    public sealed record Hearing(int Count) : KaraokeMonitorStatus;
    /// <summary>Microphone access is off in Windows Settings.</summary>
    public sealed record Denied : KaraokeMonitorStatus;
    /// <summary>Every heard mic failed; the first one's reason.</summary>
    public sealed record Failed(string Message) : KaraokeMonitorStatus;

    /// <summary>A line under the Hear mics switch, or null.</summary>
    public string? Caption => this switch
    {
        Asking => "Waiting for microphone access…",
        Denied => "Microphone access is off in Windows Settings › Privacy & security › Microphone.",
        Failed failed => failed.Message,
        _ => null,
    };
}

/// <summary>
/// Opens, retunes and closes a chain per heard mic for the current settings. Used on one thread (the UI's): chain
/// callbacks are brought back to it through <see cref="Options.Post"/>.
/// </summary>
public sealed class KaraokeMonitor
{
    /// <summary>Restarts after a mic's chain stopped by itself, in a row: a run of <see cref="StableRun"/> seconds or more starts the count again.</summary>
    public const int MaximumRestarts = 3;
    public const double StableRun = 60;

    public sealed record Options
    {
        public required Func<bool> HearMics { get; init; }
        public required Func<bool> Karaoke { get; init; }
        public required Func<IReadOnlyList<KaraokeMicPick>> Picks { get; init; }
        public required Func<IReadOnlyDictionary<string, KaraokeMicEffects>> Effects { get; init; }
        public required Func<KaraokeMicPick, IKaraokeMonitorChain> MakeChain { get; init; }
        public KaraokeMicLevels? Levels { get; init; }
        /// <summary>Seconds, for the restart count.</summary>
        public Func<double> Clock { get; init; } = () => Environment.TickCount64 / 1000.0;
        /// <summary>Runs a chain's callback on the monitor's thread (inline by default, as the tests' fakes call back there).</summary>
        public Action<Action> Post { get; init; } = action => action();
    }

    private sealed class Heard(IKaraokeMonitorChain chain)
    {
        public IKaraokeMonitorChain Chain { get; } = chain;
        public KaraokeEffectParameters? Applied { get; set; }
        public int Restarts { get; set; }
        public double StartedAt { get; set; }
    }

    private readonly Options _o;
    private readonly Dictionary<string, Heard> _heard = new(StringComparer.Ordinal);
    private readonly Dictionary<string, string> _failures = new(StringComparer.Ordinal);
    private bool? _access;
    private bool _asking;

    public KaraokeMonitor(Options options) => _o = options ?? throw new ArgumentNullException(nameof(options));

    public KaraokeMonitorStatus Status { get; private set; } = new KaraokeMonitorStatus.Off();

    /// <summary>Why a heard mic isn't playing, by <see cref="KaraokeMicPick.Id"/>.</summary>
    public IReadOnlyDictionary<string, string> Failures => _failures;

    /// <summary>The status or failures changed.</summary>
    public event Action? Changed;

    /// <summary>The mics playing now, sorted.</summary>
    public IReadOnlyList<string> HeardIds => [.. _heard.Where(h => h.Value.Chain.IsRunning).Select(h => h.Key).Order(StringComparer.Ordinal)];

    /// <summary>Whether the singers are playing through the PC now (scoring's <c>UseHearMics</c>).</summary>
    public bool Audible => Status is KaraokeMonitorStatus.Hearing;

    /// <summary>Opens, retunes or closes each mic for the current settings.</summary>
    public void Refresh()
    {
        var wanted = KaraokeMonitorRule.Heard(_o.HearMics(), _o.Karaoke(), _o.Picks(), _o.Effects());
        var ids = wanted.Select(p => p.Id).ToHashSet(StringComparer.Ordinal);
        foreach (var (id, mic) in _heard.Where(h => !ids.Contains(h.Key)).ToList()) Close(id, mic);
        foreach (var id in _failures.Keys.Where(k => !ids.Contains(k)).ToList()) _failures.Remove(id);
        if (wanted.Count == 0)
        {
            // Asked again the next time hearing starts.
            _access = null;
            Settle(0);
            return;
        }
        if (_access is not { } access)
        {
            Ask(wanted[0]);
            return;
        }
        if (!access)
        {
            SetStatus(new KaraokeMonitorStatus.Denied());
            return;
        }
        var effects = _o.Effects();
        var playing = 0;
        foreach (var pick in wanted)
        {
            var parameters = new KaraokeEffectParameters(effects.TryGetValue(pick.Id, out var e) ? e : KaraokeMicEffects.Fresh);
            if (_heard.TryGetValue(pick.Id, out var running) && running.Chain.IsRunning)
            {
                if (running.Applied != parameters)
                {
                    running.Chain.Apply(parameters);
                    running.Applied = parameters;
                }
                playing++;
                continue;
            }
            if (_failures.ContainsKey(pick.Id)) continue;
            if (!_heard.TryGetValue(pick.Id, out var mic))
            {
                mic = new Heard(_o.MakeChain(pick));
                _heard[pick.Id] = mic;
            }
            if (mic.Restarts > MaximumRestarts)
            {
                _failures[pick.Id] = $"{Name(pick)}: the microphone stopped. Check it is connected, then turn Hear mics off and on.";
                continue;
            }
            var id = pick.Id;
            try
            {
                mic.Chain.Start(pick, parameters,
                                level: rms => _o.Levels?.Report(rms, id),
                                stopped: () => _o.Post(() => StoppedByItself(id)));
                mic.Applied = parameters;
                mic.StartedAt = _o.Clock();
                playing++;
            }
            catch (KaraokeMicrophoneException error)
            {
                mic.Chain.Stop();
                _heard.Remove(pick.Id);
                _failures[pick.Id] = $"{Name(pick)}: {error.Message}";
            }
        }
        Settle(playing);
    }

    /// <summary>Closes every mic (Karaoke turned off, quit).</summary>
    public void Stop()
    {
        foreach (var (id, mic) in _heard.ToList()) Close(id, mic);
        _failures.Clear();
        _access = null;
        Settle(0);
    }

    private string Name(KaraokeMicPick pick)
    {
        var picks = KaraokeMicPick.Unique(_o.Picks());
        var index = 0;
        for (var i = 0; i < picks.Count; i++)
            if (picks[i].Id == pick.Id) { index = i; break; }
        return pick.DisplayName(index);
    }

    private void Ask(KaraokeMicPick pick)
    {
        if (_asking) return;
        _asking = true;
        SetStatus(new KaraokeMonitorStatus.Asking());
        if (!_heard.TryGetValue(pick.Id, out var mic))
        {
            mic = new Heard(_o.MakeChain(pick));
            _heard[pick.Id] = mic;
        }
        mic.Chain.Authorize(granted => _o.Post(() =>
        {
            _asking = false;
            _access = granted;
            Refresh();
        }));
    }

    private void Close(string id, Heard mic)
    {
        mic.Chain.Stop();
        _heard.Remove(id);
    }

    /// <summary>A chain stopped by itself (device unplugged, output changed): it is opened again, up to <see cref="MaximumRestarts"/> times.</summary>
    private void StoppedByItself(string id)
    {
        if (!_heard.TryGetValue(id, out var mic)) return;
        if (_o.Clock() - mic.StartedAt >= StableRun) mic.Restarts = 0;
        mic.Restarts++;
        mic.Applied = null;
        Refresh();
    }

    private void Settle(int playing)
    {
        if (playing > 0) SetStatus(new KaraokeMonitorStatus.Hearing(playing));
        else if (_failures.Count > 0) SetStatus(new KaraokeMonitorStatus.Failed(_failures.Values.Order(StringComparer.Ordinal).First()));
        else SetStatus(new KaraokeMonitorStatus.Off());
    }

    private void SetStatus(KaraokeMonitorStatus status)
    {
        Status = status;
        Changed?.Invoke();
    }
}
