// Karaoke stops after each song, ported from the Mac's KaraokeSongEnd.swift (Test Build 189, 1cd5dc6, 2c4e346; Lunalyr's
// own lines, none from a99fd65). Karaoke rooms play one song and stop: the next singer chooses theirs. So while Karaoke is
// on, Lunalyr pauses the music just before a song ends, before the player can start the next one. Play goes on from there
// as usual: pressing play lets the song finish and the next one start. The pause goes to the followed player as a plain
// Pause, never a toggle (AppController.KaraokeSongEnd.cs); over AirPlay it reaches the iPhone through the receiver's DACP.

namespace Lunalyr.Shell.Extras;

/// <summary>The rules on their own (the Mac's <c>KaraokeSongEndRule</c>).</summary>
public static class KaraokeSongEndRule
{
    /// <summary>
    /// Paused this long (seconds) before the end: room for the command to reach the player (over AirPlay, the iPhone)
    /// before it moves on. A song's last moment is nearly always its fade or silence.
    /// </summary>
    public const double Lead = 0.75;

    /// <summary>Shorter tracks (jingles, intros, bad lengths) are left alone.</summary>
    public const double Shortest = 30.0;

    /// <summary>Moved back this far from the end (seeked, or played again), a song already stopped once stops again.</summary>
    public const double Rearm = 5.0;

    /// <summary>A song that moved on within this much of its end, without being stopped, ended by itself: the next one is paused as it starts.</summary>
    public const double EndedWithin = 1.5;

    /// <summary>Whether to pause now: <paramref name="position"/> (seconds) of a playing song of <paramref name="duration"/>, not stopped already.</summary>
    public static bool PausesNow(double position, double duration, bool playing, bool isStream, bool stopped)
    {
        if (!playing || stopped || isStream || !(duration >= Shortest) || !double.IsFinite(position)) return false;
        return position >= duration - Lead;
    }

    /// <summary>Whether a song stopped already is to stop again (played from earlier).</summary>
    public static bool Rearms(double position, double duration) => position < duration - Rearm;

    /// <summary>
    /// The song changed: whether the old one ended by itself (last seen within <see cref="EndedWithin"/> of its end and not
    /// stopped by Karaoke), so the one that just started is paused. A song that Karaoke stopped and someone played on is
    /// left to move on.
    /// </summary>
    public static bool EndedUnstopped(double? lastPosition, double duration, bool stopped)
    {
        if (stopped || lastPosition is not { } last || !(duration >= Shortest)) return false;
        return last >= duration - EndedWithin;
    }
}

/// <summary>The song playing as the song-end rule reads it.</summary>
/// <param name="Key">Tells songs apart (the track key).</param>
/// <param name="Duration">Seconds; 0 when unknown.</param>
/// <param name="IsStream">A stream or radio, which has no end.</param>
public readonly record struct KaraokeSongEndTrack(string Key, double Duration, bool IsStream);

/// <summary>
/// Applies <see cref="KaraokeSongEndRule"/> while Karaoke is on, five times a second (the position is read from the
/// player's own clock, so nothing is asked of the player until it is time to pause). Not thread-safe: one timer drives it.
/// </summary>
/// <param name="track">The song playing, or null between songs.</param>
/// <param name="position">The player's own position and whether it plays (no lyric offsets, no scrub preview).</param>
/// <param name="pause">Sends the player a Pause; never called in tests but by a stand-in.</param>
public sealed class KaraokeSongEnd(Func<KaraokeSongEndTrack?> track, Func<(double Time, bool Playing)> position, Action pause)
{
    /// <summary>Seconds between checks.</summary>
    public const double Interval = 0.2;

    private KaraokeSongEndTrack? _song;
    private double? _lastPosition;
    private bool _stopped;

    /// <summary>Each time a song is paused at its end (once per play of it): Karaoke scoring takes it as the song's end.</summary>
    public event Action? PausedAtEnd;

    /// <summary>Karaoke turned on or off: starts afresh.</summary>
    public void Reset()
    {
        _song = null;
        _lastPosition = null;
        _stopped = false;
    }

    /// <summary>One check.</summary>
    public void Tick()
    {
        // Between songs nothing may show for a moment: the last song is kept, so the next one is still seen as following it.
        if (track() is not { } now) return;
        var (time, playing) = position();
        if (_song is not { } song || song.Key != now.Key)
        {
            var ended = _song is { } old && KaraokeSongEndRule.EndedUnstopped(_lastPosition, old.Duration, _stopped);
            _song = now;
            _stopped = false;
            _lastPosition = double.IsFinite(time) ? time : null;
            if (ended && playing)
            {
                pause();
                _stopped = true;
            }
            return;
        }
        if (_stopped && KaraokeSongEndRule.Rearms(time, now.Duration)) _stopped = false;
        if (KaraokeSongEndRule.PausesNow(time, now.Duration, playing, now.IsStream, _stopped))
        {
            pause();
            _stopped = true;
            PausedAtEnd?.Invoke();
        }
        if (playing && double.IsFinite(time)) _lastPosition = time;
        // The length may arrive after the song started.
        _song = now;
    }
}
