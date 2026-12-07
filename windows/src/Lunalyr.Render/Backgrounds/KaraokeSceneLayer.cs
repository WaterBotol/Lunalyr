// Karaoke mode's scene drawn in code, as a wallpaper background (the Mac's NowPlayingView .karaokeScene case, 8685563):
// the scene on the wallpaper's steady clock (which Reduce Motion already slows), then the shared scrim and text backing.
// The scene is unmeasured: the backing reads it as an unknown backdrop, as the Mac does.

using System.Numerics;
using Lunalyr.Core.Backgrounds;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.Backdrop;
using Lunalyr.Core.Logging;
using Lunalyr.Render.Backgrounds.Gpu;
using Lunalyr.Render.Scene;
using SharpGen.Runtime;
using Vortice.Direct2D1;
using Vortice.DirectWrite;

namespace Lunalyr.Render.Backgrounds;

/// <summary>Creates <see cref="KaraokeSceneLayer"/>s: one scene, id <c>karaoke.scene.&lt;scene&gt;</c>.</summary>
public sealed class KaraokeSceneLayerFactory(KaraokeScene scene, BackgroundOptions? options = null, Logger? log = null) : IRenderLayerFactory
{
    /// <summary>The layer id of <paramref name="scene"/>.</summary>
    public static string IdFor(KaraokeScene scene) => "karaoke.scene." + scene.Raw();

    public string Id => IdFor(scene);

    public IRenderLayer Create() => new KaraokeSceneLayer(scene, options ?? BackgroundOptions.Default, log ?? Logger.Null);
}

/// <summary>One karaoke scene over the whole surface, under the scrim and the text backing. Drawn every frame.</summary>
public sealed class KaraokeSceneLayer : IRenderLayer
{
    private readonly BackgroundOptions _options;
    private readonly Logger _log;
    private readonly KaraokeScenePainter _painter;
    private readonly WallpaperShadeDrawer _shade;
    private EffectClock _clock;
    private bool _ready;
    private bool _failed;

    internal KaraokeSceneLayer(KaraokeScene scene, BackgroundOptions options, Logger log)
    {
        _options = options;
        _log = log;
        _painter = new KaraokeScenePainter(scene);
        _shade = new WallpaperShadeDrawer(options);
    }

    public KaraokeScene Scene => _painter.Scene;

    /// <summary>Every scene moves (the Mac's <c>moves</c>).</summary>
    public bool IsAnimating => KaraokeScenes.Moves(_painter.Scene);

    public void CreateResources(ID2D1DeviceContext dc, IDWriteFactory dwrite, Vector2 size, float scale)
    {
        ReleaseResources();
        _painter.CreateResources(dc, size, scale);
        _shade.CreateResources(dc, size, scale);
        _ready = true;
        _failed = false;
    }

    public void Resize(Vector2 size, float scale)
    {
        _painter.Resize(size, scale);
        _shade.Resize(size, scale);
    }

    public void Render(in FrameContext frame)
    {
        if (!_ready || _failed) return;
        try
        {
            // The Mac's phases.colour: wall time at Motion speed, at 15% under Reduce Motion.
            var (time, _) = _clock.At(frame.WallSeconds, SceneAdjust.Speed(_options, frame.Scene), _options.ReduceMotion || frame.Scene.ReduceMotion);
            _painter.Draw(frame.Dc, KaraokeScenes.LoopPhase(_painter.Scene, time));
            _shade.Draw(frame, LyricLegibility.UnknownBackdropLuminance);
        }
        catch (SharpGenException ex)
        {
            _failed = true;
            _log.Render.Warn($"Karaoke scene ({_painter.Scene.Raw()}): drawing failed; waiting for new resources.", ex);
        }
    }

    /// <summary>Paints the scene alone at <paramref name="u"/> (the dramas' layer draws it where the player isn't).</summary>
    internal void PaintScene(ID2D1DeviceContext dc, double u) => _painter.Draw(dc, u);

    public void ReleaseResources()
    {
        _painter.Release();
        _shade.ReleaseResources();
        _ready = false;
    }

    public void Dispose()
    {
        ReleaseResources();
        _shade.Dispose();
    }
}
