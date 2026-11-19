using Lunalyr.Platform.Desktop;
using Lunalyr.Render.Scene;

namespace Lunalyr.Shell.Rendering;

/// <summary>
/// What the app needs from the desktop wallpaper renderer (built separately in <c>Lunalyr.Render</c>; integration comes
/// after both land). Every member may be called from any thread and must return quickly; the renderer applies changes
/// on its own render thread.
/// </summary>
public interface IWallpaperRenderer : IDisposable
{
    /// <summary>Attaches to the desktop and starts drawing (again, after <see cref="Stop"/>).</summary>
    void Start();

    /// <summary>Stops drawing and detaches from the desktop, leaving the system wallpaper. Calling it twice is harmless.</summary>
    void Stop();

    /// <summary>Swaps in what to show. The snapshot is immutable; the renderer keeps the latest one.</summary>
    void SetScene(SceneSnapshot scene);

    /// <summary>Chooses the layers by factory id: a background (e.g. "gradient") and a lyric composition (e.g. "editorial").</summary>
    void SetLayers(string background, string composition);

    /// <summary>
    /// The song clock, read once per frame on the render thread: the lyric time in seconds (offsets already applied;
    /// NaN when nothing is playing) and whether it is moving. It never allocates or blocks.
    /// </summary>
    void SetClock(Func<(double Seconds, bool Playing)> clock);

    /// <summary>Frame-rate cap in frames a second; 0 follows the display.</summary>
    void SetFrameRate(int framesPerSecond);

    /// <summary>
    /// The layer ids the renderer has (backgrounds and lyric compositions), for "Custom Mix" to choose among. Empty
    /// when it cannot say; the controller then assumes the compositions every build has ("editorial", "spoken").
    /// </summary>
    IReadOnlyCollection<string> LayerIds => [];

    /// <summary>
    /// Registers a layer in place of the one with its id (the imported picture or video when its file or placement
    /// changes); the background on screen crossfades into it. Renderers that can't ignore it.
    /// </summary>
    void ReplaceLayer(IRenderLayerFactory factory) { }

    /// <summary>
    /// The floating lyrics (milestone 7): with <see cref="FloatingLyricsOptions.Enabled"/> the wallpaper draws no lyrics
    /// and a window over every app shows them when <see cref="FloatingLyricsOptions.Shown"/>. Renderers without a
    /// window ignore it.
    /// </summary>
    void SetFloating(FloatingLyricsOptions options) { }

    /// <summary>
    /// Once the displays are known (the Mac's per-display lyrics): a floating window for each entry, on the display its
    /// <see cref="FloatingLyricsOptions.Display"/> names. Unlike <see cref="SetFloating"/>, it leaves the wallpapers'
    /// lyrics to <see cref="SetDesktopLyrics"/>. Renderers without a window ignore it.
    /// </summary>
    void SetFloatingWindows(IReadOnlyList<FloatingLyricsOptions> windows) { }

    /// <summary>The monitors (by device name) whose wallpaper draws no lyrics; every other wallpaper draws them.</summary>
    void SetDesktopLyrics(IReadOnlyCollection<string> monitorsWithout) { }

    /// <summary>
    /// The surfaces drawn in a look of their own (a style and composition other than the scene's): the floating windows
    /// by display key, the wallpapers by monitor device name. The others draw the scene's. Renderers that can't ignore it.
    /// </summary>
    void SetLooks(IReadOnlyDictionary<string, Render.SurfaceLook> floating, IReadOnlyDictionary<string, Render.SurfaceLook> desktop) { }

    /// <summary>
    /// Hide lyrics (milestone 7): the wallpapers' lyrics and their text backing fade out (0.45 s) or back in (0.6 s), from
    /// wherever they are; <paramref name="animate"/> false puts them there at once (start-up). Renderers without lyrics
    /// ignore it.
    /// </summary>
    void SetLyricsShown(bool shown, bool animate = true) { }
}
