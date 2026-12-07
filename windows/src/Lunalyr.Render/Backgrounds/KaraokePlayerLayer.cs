// Karaoke's YouTube backgrounds (the song's music video, the K-drama compilations) as wallpaper layers. YouTube lets one
// embedded player play by itself at a time, so only one display plays it (the Mac's KaraokeBackdrop.showsDramas): on
// Windows the main display, where the player's window lies beneath the wallpaper. Every other display shows the karaoke
// scene, as the Mac's do. The dramas show the scene on the main display too while their player is covered (loading,
// between cuts, paused), where the Mac holds the player's last frame: Windows has no frozen frame of YouTube's player.
// NOT VERIFIED LIVE (no YouTube page is ever opened in development): compiled and tested with fakes only.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Logging;
using Lunalyr.Render.Pacing;
using Lunalyr.Render.Scene;
using Vortice.Direct2D1;
using Vortice.DirectWrite;

namespace Lunalyr.Render.Backgrounds;

/// <summary>
/// Creates <see cref="KaraokePlayerLayer"/>s: <paramref name="player"/> (YouTube's see-through layer) on the main display,
/// the scene elsewhere. Ids <c>karaoke.video.&lt;scene&gt;</c> (the song's music video) and <c>karaoke.dramas.&lt;scene&gt;</c>.
/// </summary>
public sealed class KaraokePlayerLayerFactory(bool dramas, KaraokeScene scene, IRenderLayerFactory player, IMusicVideoFeed feed,
    BackgroundOptions? options = null, Logger? log = null) : IRenderLayerFactory
{
    public static string VideoIdFor(KaraokeScene scene) => "karaoke.video." + scene.Raw();

    public static string DramasIdFor(KaraokeScene scene) => "karaoke.dramas." + scene.Raw();

    public string Id => dramas ? DramasIdFor(scene) : VideoIdFor(scene);

    public IRenderLayer Create() => new KaraokePlayerLayer(dramas, player.Create(),
        new KaraokeSceneLayer(scene, options ?? BackgroundOptions.Default, log ?? Logger.Null), feed);
}

/// <summary>YouTube's player where it plays (the main desktop surface), the karaoke scene everywhere else.</summary>
public sealed class KaraokePlayerLayer : IRenderLayer, ISeeThroughLayer, IFirstFrameLayer, IMeasuredStage
{
    private readonly bool _dramas;
    private readonly IRenderLayer _player;
    private readonly KaraokeSceneLayer _scene;
    private readonly IMusicVideoFeed _feed;
    private bool _drewPlayer;

    internal KaraokePlayerLayer(bool dramas, IRenderLayer player, KaraokeSceneLayer scene, IMusicVideoFeed feed)
    {
        _dramas = dramas;
        _player = player;
        _scene = scene;
        _feed = feed;
    }

    /// <summary>Whether the last frame drew the player's layer (else the scene).</summary>
    public bool DrewPlayer => _drewPlayer;

    public bool IsAnimating => true;

    /// <summary>A video: the fade into it waits for its first picture (the Mac's WallpaperTransition, dramas <c>.video</c>).</summary>
    public TransitionGate Gate => TransitionGate.Video;

    public bool HasFirstFrame => !_drewPlayer || _player is not IFirstFrameLayer first || first.HasFirstFrame;

    public double? StageUnbacked => _drewPlayer && _player is IMeasuredStage measured ? measured.StageUnbacked : null;

    public void CreateResources(ID2D1DeviceContext dc, IDWriteFactory dwrite, Vector2 size, float scale)
    {
        _player.CreateResources(dc, dwrite, size, scale);
        _scene.CreateResources(dc, dwrite, size, scale);
    }

    public void Resize(Vector2 size, float scale)
    {
        _player.Resize(size, scale);
        _scene.Resize(size, scale);
    }

    public void Render(in FrameContext frame)
    {
        _drewPlayer = DrawsPlayer(_dramas, frame.AheadWork is not null, frame.IsMainDisplay, _dramas && _feed.Read().PlayerVisible);
        if (_drewPlayer) _player.Render(frame);
        else _scene.Render(frame);
    }

    /// <summary>
    /// Whether a surface draws the player's layer: the main desktop surface (or an offscreen one, the settings preview),
    /// for the dramas only while their player is uncovered; every other surface draws the scene.
    /// </summary>
    public static bool DrawsPlayer(bool dramas, bool desktop, bool mainDisplay, bool playerVisible)
    {
        if (desktop && !mainDisplay) return false;
        return !dramas || (desktop && playerVisible);
    }

    public void ReleaseResources()
    {
        _player.ReleaseResources();
        _scene.ReleaseResources();
    }

    public void Dispose()
    {
        _player.Dispose();
        _scene.Dispose();
    }
}

/// <summary>
/// The music video feed as the dramas' player layer reads it: always filled (the dramas' player is sized to crop the
/// compilations' captions and title, KaraokeDramaCrop), with no song's still or glow (they are the song's video's).
/// </summary>
public sealed class KaraokeDramaFeed(IMusicVideoFeed feed) : IMusicVideoFeed
{
    public MusicVideoInputs Read() => feed.Read() with { YouTubeFraming = Core.MusicVideo.MusicVideoFraming.Fill, Still = null, Glow = null };

    // The dramas play no file: nothing to report.
    public void Report(string path, double? duration, double videoTime, bool playing)
    {
    }

    public void Failed(string path, string reason)
    {
    }
}
