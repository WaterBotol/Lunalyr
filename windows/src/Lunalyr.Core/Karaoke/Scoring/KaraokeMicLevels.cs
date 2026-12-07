// Each picked mic's input level for Karaoke Controls' meters, from whichever is listening: scoring while a song plays,
// or Hear mics. Ported from the Mac's KaraokeMicLevels (KaraokeMonitor.swift, 929bb9e; Test Builds 180–191, Lunalyr's
// own lines). Kept with scoring so both scoring and Hear mics can report into one instance; the Controls window reads it.
// Where the Mac runs a timer on the main run loop, levels here are aged when read or reported (Expire), so the meters
// fall away at the same time.

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>Each pick's input level (RMS, 0–1). A level not reported for <see cref="StaleAfter"/> falls to 0. Thread-safe.</summary>
public sealed class KaraokeMicLevels(Func<double>? clock = null)
{
    /// <summary>Seconds after which a level not reported again falls to 0.</summary>
    public const double StaleAfter = 0.3;

    private readonly Func<double> _clock = clock ?? KaraokeSongClock.HostNow;
    private readonly Lock _lock = new();
    private readonly Dictionary<string, double> _levels = new(StringComparer.Ordinal);
    private readonly Dictionary<string, double> _reported = new(StringComparer.Ordinal);

    /// <summary>A level changed. Any thread.</summary>
    public event EventHandler? Changed;

    /// <summary>The levels now (stale ones dropped).</summary>
    public IReadOnlyDictionary<string, double> Levels
    {
        get
        {
            Expire(_clock());
            lock (_lock) return new Dictionary<string, double>(_levels, StringComparer.Ordinal);
        }
    }

    /// <summary>A pick's level now (0 when none).</summary>
    public double Level(string id)
    {
        Expire(_clock());
        lock (_lock) return _levels.GetValueOrDefault(id);
    }

    /// <summary>The newest level of a pick; the loudest wins when both scoring and hearing report within 20 ms.</summary>
    public void Report(double rms, string id, double? now = null)
    {
        var at = now ?? _clock();
        var value = double.IsFinite(rms) ? Math.Clamp(rms, 0, 1) : 0;
        bool changed;
        lock (_lock)
        {
            if (_reported.TryGetValue(id, out var last) && at - last < 0.02 && value < _levels.GetValueOrDefault(id)) return;
            _reported[id] = at;
            changed = !_levels.TryGetValue(id, out var old) || old != value;
            _levels[id] = value;
        }
        if (changed) Changed?.Invoke(this, EventArgs.Empty);
    }

    /// <summary>Levels not reported for <see cref="StaleAfter"/> fall to 0 (are dropped).</summary>
    public void Expire(double now)
    {
        var changed = false;
        lock (_lock)
        {
            foreach (var (id, time) in _reported.ToArray())
            {
                if (now - time < StaleAfter) continue;
                _reported.Remove(id);
                _levels.Remove(id);
                changed = true;
            }
        }
        if (changed) Changed?.Invoke(this, EventArgs.Empty);
    }
}
