// Karaoke's K-drama compilations in YouTube's player (the Mac's KaraokeDramaPlayer, b165366, 433604e; Lunalyr's own lines,
// none from a99fd65), re-implemented for the WebView2 player that shows the music video: YouTube lets one embedded player
// play by itself at a time, so the dramas and the song's video share it (Karaoke never shows both). While Karaoke shows
// the dramas the director (KaraokeDramaDirector) drives the player twice a second: each part the reel picks is cued at
// its start (a seek within the same video), played on its own clock (never synced to the song), held while the song or
// the wallpaper is paused. The player is sized to KaraokeDramaCrop.PlayerRect, larger than the screen, so the
// compilations' burnt-in captions and YouTube's title strip fall off it. Muted as the music video is (--mute-audio, the
// WebView2's IsMuted, the page's own mute). A part that fails is reported to the reel, which rests or skips its video.
// NOT VERIFIED LIVE: the development rules forbid loading YouTube, so this has only been compiled.

using Lunalyr.Core.Karaoke.Backdrop;
using Lunalyr.Core.MusicVideo;
using Microsoft.UI.Dispatching;

namespace Lunalyr.App.MusicVideo;

internal sealed partial class YouTubeWallpaperHost : IKaraokeDramaSurface
{
    private KaraokeDramaDirector? _director;
    private DispatcherQueueTimer? _dramaTimer;
    private KaraokeDramaCut? _cut;
    private bool _dramaMode;

    /// <summary>Whether the dramas are wanted in the player now: Karaoke shows them, with motion allowed.</summary>
    private bool DramasWanted() => _app.KaraokeShowsDramas && _app.KaraokeDramas is not null && !_app.Scene.ReduceMotion;

    /// <summary>
    /// Switches the player between the song's video and the dramas when Karaoke's choice changes (from <see cref="Follow"/>).
    /// True while the dramas have it, so the music video's own following stays out.
    /// </summary>
    private bool FollowDramas()
    {
        var wanted = DramasWanted();
        if (wanted == _dramaMode) return _dramaMode;
        // Whatever the player showed goes: a song's video and a drama never share a page.
        Close();
        _dramaMode = wanted;
        if (wanted) StartDramas();
        else StopDramas();
        return _dramaMode;
    }

    private void StartDramas()
    {
        if (_app.KaraokeDramas is not { } reel) return;
        _log.Info("Karaoke: the drama compilations play in YouTube's player (muted).");
        var started = System.Diagnostics.Stopwatch.StartNew();
        _director = new KaraokeDramaDirector(reel, () => started.Elapsed.TotalSeconds) { Surface = this };
        _dramaTimer = Repeat(KaraokeDramaDirector.Interval, TickDramas);
        TickDramas();
    }

    private void StopDramas()
    {
        _dramaTimer?.Stop();
        _dramaTimer = null;
        _director?.Reset();
        _director = null;
        _cut = null;
    }

    private void TickDramas()
    {
        if (_disposed || _director is not { } director) return;
        // Held while the music is paused (Karaoke pauses it at each song's end) or the wallpaper is paused, covered or hidden.
        director.SetHold(KaraokeDramaPause.Hold(SurfacePaused(), _app.ReadSongPosition().Playing, current: true));
        director.Tick();
    }

    /// <summary>The player was closed (the idle player, a failure): the next check shows the reel's part afresh.</summary>
    private void DramaPlayerClosed() => _director?.Reset();

    /// <summary>A part failed to play: the reel rests or skips its video and picks another.</summary>
    private void DramaFailed(string videoId, MusicVideoPlaybackFailure failure)
    {
        _log.Info($"Karaoke: a drama compilation couldn't be shown ({failure}).");
        _app.KaraokeDramas?.ReportFailure(videoId,
            failure == MusicVideoPlaybackFailure.Refused ? KaraokeDramaFailure.Refused : KaraokeDramaFailure.Transient);
        _director?.Reset();
    }

    /// <summary>Where a drama's page starts: the part's start.</summary>
    private double DramaStart => _cut?.Start ?? 0;

    /// <summary>
    /// The drama player's bounds in the host window of <paramref name="width"/> × <paramref name="height"/> pixels: larger
    /// than the screen, captions below and YouTube's title strip above falling off it (the Mac's 433604e).
    /// </summary>
    private Windows.Foundation.Rect DramaBounds(int width, int height)
    {
        var scale = _surface != 0 && GetDpiForWindow(_surface) is var dpi and > 0 ? dpi / 96.0 : 1;
        var rect = KaraokeDramaCrop.PlayerRect(width, height, KaraokeDramaCrop.TitleStrip * scale);
        return new Windows.Foundation.Rect(Math.Round(rect.X), Math.Round(rect.Y), Math.Round(rect.Width), Math.Round(rect.Height));
    }

    // ---- IKaraokeDramaSurface (the director, UI thread) ----

    void IKaraokeDramaSurface.Show(KaraokeDramaCut cut, bool sameVideo)
    {
        _cut = cut;
        if (sameVideo && _session.Ready && _controller is not null && _pageVideo == cut.VideoId)
        {
            Run($"window.lunalyrSeek({cut.Start.ToString("0.###", System.Globalization.CultureInfo.InvariantCulture)})");
            return;
        }
        _videoId = cut.VideoId;
        _ = OpenAsync(cut.VideoId);
    }

    void IKaraokeDramaSurface.Sample(Action<MusicVideoDrift.Sample?, double?> done) => Sample(done);

    void IKaraokeDramaSurface.PlayVideo() => PlayVideo();

    void IKaraokeDramaSurface.PauseVideo() => SendPause();

    void IKaraokeDramaSurface.NoteHold(MusicVideoHold hold)
    {
        _hold = hold;
        _reveal.Hold = hold;
        _idle.NoteHold(hold);
    }

    [System.Runtime.InteropServices.LibraryImport("user32.dll")]
    private static partial uint GetDpiForWindow(nint hwnd);
}
