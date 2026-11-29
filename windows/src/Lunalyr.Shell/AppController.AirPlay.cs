// Receive AirPlay (Settings › General): the controller owns the app's one AirPlay receiver, starts it while the switch is
// on and stops it when it goes off and at shutdown. Start opens a port and advertises on the network, and Stop can take
// a few seconds, so both run on one background queue, in order, each doing what the latest switch asks: never on the UI
// thread, and never from a receiver event. With playback blocked for the run (--no-playback, --demo) or the network off
// (--no-network) it is never started: it would play sound and advertise on the network.

using Lunalyr.Platform.AirPlay;

namespace Lunalyr.Shell;

public sealed partial class AppController
{
    // The receiver (null without one: tests and the demo), and its session in the source the player choice follows.
    private readonly IAirPlayReceiver? _airPlay;
    private readonly Platform.NowPlaying.AirPlaySessionSource? _airPlaySource;
    private Task _airPlayWork = Task.CompletedTask;
    private bool _airPlayWanted;
    private string? _airPlayProblem;

    /// <summary>Whether the controller has an AirPlay receiver to switch (none in tests and the demo).</summary>
    public bool HasAirPlay => _airPlay is not null;

    /// <summary>
    /// Why Receive AirPlay is on but not receiving ("Couldn't start AirPlay: …", or off for this run), for the note under
    /// the switch; null while it works or is off.
    /// </summary>
    public string? AirPlayProblem
    {
        get { lock (_gate) return _airPlayProblem; }
    }

    /// <summary>Completes when the receiver has been started or stopped as last asked (tests).</summary>
    internal Task WhenAirPlaySettledAsync()
    {
        lock (_gate) return _airPlayWork;
    }

    /// <summary>Why the receiver must not run this time, or null.</summary>
    private string? AirPlayOffReason => _guard.Reason ?? _options.AirPlayOffReason;

    /// <summary>The switch says <paramref name="on"/>: the receiver is started or stopped in the background.</summary>
    private void WantAirPlay(bool on)
    {
        if (_airPlay is null) return;
        string? blocked = null;
        var changed = false;
        lock (_gate)
        {
            if (_disposed || !_started) return;
            if (on && AirPlayOffReason is { } reason)
            {
                // Never started, so never queued: there is nothing to stop later.
                blocked = $"AirPlay is off for this run ({reason}).";
                changed = _airPlayProblem != blocked;
                _airPlayProblem = blocked;
            }
            else
            {
                // Turned off: a note about this run goes with it (the queue clears any other).
                if (!on && !_airPlayWanted && _airPlayProblem is not null)
                {
                    _airPlayProblem = null;
                    changed = true;
                }
                if (_airPlayWanted != on)
                {
                    _airPlayWanted = on;
                    _airPlayWork = _airPlayWork.ContinueWith(_ => SettleAirPlay(), CancellationToken.None,
                        TaskContinuationOptions.None, TaskScheduler.Default);
                }
            }
        }

        if (blocked is not null && changed) _player.Info($"Receive AirPlay is on, but {char.ToLowerInvariant(blocked[0])}{blocked[1..]}");
        if (changed) RaiseStatusChanged();
    }

    // On the background queue: starts or stops the receiver to match the latest wish, and says why it isn't receiving.
    private void SettleAirPlay()
    {
        var receiver = _airPlay!;
        bool wanted;
        lock (_gate) wanted = _airPlayWanted && !_disposed;
        string? problem = null;
        try
        {
            if (wanted && !receiver.IsRunning)
            {
                _player.Info("Receive AirPlay is on: starting the receiver.");
                if (!receiver.Start()) problem = $"Couldn't start AirPlay: {receiver.LastStartError ?? "see the log"}";
            }
            else if (!wanted && receiver.IsRunning)
            {
                _player.Info("Receive AirPlay is off: stopping the receiver.");
                receiver.Stop();
            }
        }
        catch (Exception ex)
        {
            _player.Warn("AirPlay: the receiver couldn't be switched.", ex);
            problem = wanted ? $"Couldn't start AirPlay: {ex.Message}" : null;
        }

        lock (_gate)
        {
            if (_airPlayProblem == problem) return;
            _airPlayProblem = problem;
        }
        RaiseStatusChanged();
    }

    /// <summary>At shutdown, after nothing listens any more: the receiver stops (on the queue) and is let go.</summary>
    private async Task DisposeAirPlayAsync()
    {
        if (_airPlay is null) return;
        _airPlaySource?.Dispose();
        Task last;
        lock (_gate)
        {
            _airPlayWork = _airPlayWork.ContinueWith(_ =>
            {
                try
                {
                    _airPlay.Dispose();
                }
                catch (Exception ex)
                {
                    _player.Warn("AirPlay: the receiver didn't close cleanly.", ex);
                }
            }, CancellationToken.None, TaskContinuationOptions.None, TaskScheduler.Default);
            last = _airPlayWork;
        }

        try
        {
            await last.WaitAsync(TimeSpan.FromSeconds(5)).ConfigureAwait(false);
        }
        catch (TimeoutException)
        {
            _player.Warn("AirPlay: the receiver was still stopping at shutdown.");
        }
    }
}
