// The song's position against the host clock, shared with the scoring threads: frames are stamped on the host clock, and
// this turns them into song seconds. Ported from the Mac's KaraokeSongClock (KaraokeScoringModel.swift, 2c4e346; Test
// Builds 180–191; fbce9a6, Test Build 196; Lunalyr's own lines). The host clock is the performance counter (Stopwatch), the clock WASAPI stamps
// its buffers with (their QPC positions, in 100 ns units).

using System.Diagnostics;

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>Song seconds at a host time. Thread-safe.</summary>
public sealed class KaraokeSongClock
{
    private readonly Lock _lock = new();
    private double _song;
    private double _host;
    private bool _playing;

    /// <summary>Seconds on the clock audio buffers are stamped with.</summary>
    public static double HostNow() => Stopwatch.GetTimestamp() / (double)Stopwatch.Frequency;

    /// <summary>A WASAPI QPC position (100 ns units) on the host clock (seconds).</summary>
    public static double HostSeconds(ulong qpcPosition) => qpcPosition * 1e-7;

    /// <summary>
    /// The stage tells the time once a frame, a few ms early or late, and later after a hitch. Taken as they come, those
    /// would shake every mic frame's time, so a small difference is eased in and only a larger one (a seek, the player's
    /// clock put right) moves the clock at once.
    /// </summary>
    public const double Jump = 0.3;
    public const double Easing = 0.15;

    public void Set(double song, double host, bool playing)
    {
        lock (_lock)
        {
            var expected = _song + (host - _host);
            var error = song - expected;
            var eased = playing && _playing && host >= _host && Math.Abs(error) < Jump && Math.Abs(error) > 1e-9;
            _song = eased ? expected + error * (1 - Math.Exp(-(host - _host) / Easing)) : song;
            _host = host;
            _playing = playing;
        }
    }

    /// <summary>The song position at host time <paramref name="time"/>, or null while paused.</summary>
    public double? SongTime(double time)
    {
        lock (_lock) return _playing ? _song + (time - _host) : null;
    }
}
