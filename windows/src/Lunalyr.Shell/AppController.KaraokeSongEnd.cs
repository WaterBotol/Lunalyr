// Karaoke's "stop after each song" in the controller (the Mac's KaraokeSongEnd.start/karaokeChanged/tick, 1cd5dc6): while
// Karaoke is on, KaraokeSongEnd checks the followed player five times a second and pauses it just before a song ends.
// The pause is the monitor's pause-only command (a plain Pause, never a toggle, through the playback guard); over
// AirPlay it is the receiver session's own pause. Nothing here runs with Karaoke off, and tests never turn it on with a
// real player.

using Lunalyr.Core.NowPlaying;
using Lunalyr.Shell.Extras;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell;

public sealed partial class AppController
{
    private readonly Lock _songEndGate = new();
    private KaraokeSongEnd? _songEnd;
    private ITimer? _songEndTimer;
    private string? _songEndKey;
    private double _songEndDuration;
    private bool _songEndReached;

    partial void KaraokeSongEndSettingsChanged(AppSettings old, AppSettings settings)
    {
        if (old.Karaoke == settings.Karaoke) return;
        RunKaraokeSongEnd(settings.Karaoke);
    }

    partial void KaraokeSongEndTrackChanging(bool nothingPlaying) => EnsureKaraokeSongEnd();

    partial void KaraokeSongEndSongKnown(MediaTrackInfo track, double duration)
    {
        lock (_songEndGate)
        {
            _songEndKey = track.TrackKey;
            _songEndDuration = duration;
        }
        EnsureKaraokeSongEnd();
    }

    /// <summary>
    /// Karaoke's pause reached a song's end (not the pause of a song that followed one which slipped past): scoring
    /// takes it as the song's end. Implemented by the scoring part (WP4); declared here so this part builds without it.
    /// </summary>
    partial void KaraokeScoringSongReachedEnd();

    /// <summary>Karaoke was already on when the app started: the first track starts the checks.</summary>
    private void EnsureKaraokeSongEnd()
    {
        bool karaoke;
        lock (_gate)
        {
            if (_disposed) return;
            karaoke = _settings.Karaoke;
        }
        if (!karaoke) return;
        lock (_songEndGate)
            if (_songEndTimer is not null) return;
        RunKaraokeSongEnd(true);
    }

    /// <summary>Karaoke turned on or off: starts afresh, checking only while it is on (the Mac's karaokeChanged).</summary>
    private void RunKaraokeSongEnd(bool on)
    {
        lock (_songEndGate)
        {
            _songEndTimer?.Dispose();
            _songEndTimer = null;
            _songEnd?.Reset();
            if (!on) return;
            if (_songEnd is null)
            {
                _songEnd = new KaraokeSongEnd(KaraokeSongEndTrackNow, KaraokeSongEndPosition, PauseAtSongEnd);
                _songEnd.PausedAtEnd += () => _songEndReached = true;
            }
            var interval = TimeSpan.FromSeconds(KaraokeSongEnd.Interval);
            _songEndTimer = _options.TimeProvider.CreateTimer(_ => KaraokeSongEndTick(), null, interval, interval);
        }
    }

    private void KaraokeSongEndTick()
    {
        bool stop;
        lock (_gate) stop = _disposed || !_settings.Karaoke;
        if (stop)
        {
            lock (_songEndGate)
            {
                _songEndTimer?.Dispose();
                _songEndTimer = null;
            }
            return;
        }
        bool reached;
        lock (_songEndGate)
        {
            _songEndReached = false;
            if (_songEndTimer is not null) _songEnd?.Tick();
            reached = _songEndReached;
        }
        // Outside the lock: scoring may take its time.
        if (reached) KaraokeScoringSongReachedEnd();
    }

    /// <summary>
    /// The song playing, as the monitor follows it (the Mac's <c>monitor.current</c>): its length once known, 0 until
    /// then (left alone: shorter than <see cref="KaraokeSongEndRule.Shortest"/>), so a new track is seen as one at once.
    /// A stream never gets a length, so it is never paused.
    /// </summary>
    private KaraokeSongEndTrack? KaraokeSongEndTrackNow()
    {
        if (Monitor.Track is not { IsEmpty: false } track) return null;
        var key = track.TrackKey;
        return new KaraokeSongEndTrack(key, key == _songEndKey ? _songEndDuration : 0, false);
    }

    /// <summary>The player's own position (no lyric offsets, no scrub preview) and whether it plays.</summary>
    private (double Time, bool Playing) KaraokeSongEndPosition()
    {
        var reading = Monitor.Clock.Read();
        return (reading.HasTimeline ? reading.Position.TotalSeconds : double.NaN, reading.IsPlaying);
    }

    private void PauseAtSongEnd()
    {
        _player.Info("Karaoke: pausing at the song's end.");
        _ = Monitor.TryPauseForKaraokeAsync(_guard);
    }
}
