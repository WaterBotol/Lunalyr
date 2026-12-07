// Steering the drama player, ported from the Mac's KaraokeDramaSurface and KaraokeDramaDirector (KaraokeDramaPlayer.swift,
// b165366; Lunalyr's own lines): twice a second it shows the reel's new part, plays the video while the music plays on a
// live wallpaper and holds it still otherwise, and tells the reel how long the part has played (so it cuts every 20–30 s
// of play, never while held). No song clock: the video goes its own way. The player itself is platform code (WebView2,
// Lunalyr.App's YouTubeWallpaperHost.Dramas.cs); tests steer a fake.

using Lunalyr.Core.MusicVideo;

namespace Lunalyr.Core.Karaoke.Backdrop;

/// <summary>A drama player the director steers: YouTube's, or a fake in tests (Mac <c>KaraokeDramaSurface</c>).</summary>
public interface IKaraokeDramaSurface
{
    /// <summary>
    /// Shows <paramref name="cut"/>: a seek, in the video loaded already (<paramref name="sameVideo"/>); else that video,
    /// cued at the part's start.
    /// </summary>
    void Show(KaraokeDramaCut cut, bool sameVideo);

    /// <summary>The video's position and state, and its length once known; null when there is nothing to sample.</summary>
    void Sample(Action<MusicVideoDrift.Sample?, double?> done);

    void PlayVideo();

    void PauseVideo();

    /// <summary>Told on every check, before the sample.</summary>
    void NoteHold(MusicVideoHold hold);
}

/// <summary>Not thread-safe: one thread (the player's) drives it.</summary>
public sealed class KaraokeDramaDirector(KaraokeDramaReel reel, Func<double> uptime)
{
    /// <summary>Seconds between checks.</summary>
    public const double Interval = 0.5;

    private double? _lastPlayedAt;
    private bool _inFlight;

    public IKaraokeDramaSurface? Surface { get; set; }

    public KaraokeDramaReel Reel { get; } = reel;

    public MusicVideoHold Hold { get; private set; } = MusicVideoHold.Live;

    /// <summary>The part last handed to the surface.</summary>
    public KaraokeDramaCut? Shown { get; private set; }

    /// <summary>Where the video was at the last sample.</summary>
    public double? Position { get; private set; }

    public void SetHold(MusicVideoHold hold)
    {
        if (hold == Hold) return;
        Hold = hold;
        _lastPlayedAt = null;
        Tick();
    }

    /// <summary>Forgets the part shown (the player was closed): the next check shows the reel's part afresh.</summary>
    public void Reset()
    {
        Shown = null;
        Position = null;
        _lastPlayedAt = null;
        _inFlight = false;
    }

    /// <summary>One check.</summary>
    public void Tick()
    {
        if (Surface is not { } surface) return;
        surface.NoteHold(Hold);
        // The first part shows at once; later ones only while live, so a held picture is never swapped for another part.
        if (Reel.Cut is { } cut && cut != Shown && (Shown is null || Hold == MusicVideoHold.Live))
        {
            surface.Show(cut, Shown?.VideoId == cut.VideoId);
            Shown = cut;
            Position = cut.Start;
            _lastPlayedAt = null;
        }
        if (_inFlight) return;
        _inFlight = true;
        surface.Sample((sample, duration) =>
        {
            _inFlight = false;
            if (sample is not { } read || Shown is not { } shown)
            {
                _lastPlayedAt = null;
                return;
            }
            if (duration is { } length) Reel.NoteLength(length, shown.VideoId);
            Position = read.VideoTime;
            if (Hold != MusicVideoHold.Live)
            {
                _lastPlayedAt = null;
                if (read.VideoPlaying || read.Buffering) surface.PauseVideo();
                return;
            }
            if (!read.VideoPlaying || read.Buffering)
            {
                _lastPlayedAt = null;
                // Nothing to play once the reel has dropped the part (a failure).
                if (!read.VideoPlaying && !read.Buffering && Reel.Cut is not null) surface.PlayVideo();
                return;
            }
            Reel.NotePlaying(shown.VideoId);
            var now = uptime();
            if (_lastPlayedAt is { } last) Reel.NotePlayed(now - last, read.VideoTime);
            _lastPlayedAt = now;
        });
    }
}
