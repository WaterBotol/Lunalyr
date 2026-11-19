// The limit that keeps Windows' lyrics light. The owner, 19 Nov 2026, of dark lyrics over a light field: "get rid of
// those types of lyrics and make it a limitation so the user wont do it". Lyrics are always light (LyricInkDirector), so
// a wallpaper brighter than LyricBackdrop.LightLyricsCeiling behind them is dimmed to it, whatever its type, picture or
// settings. Windows' own.

using System.Numerics;
using Lunalyr.Core.Colour;
using Vortice.Direct2D1;
using Vortice.Mathematics;

namespace Lunalyr.Render.Engine;

/// <summary>
/// Dims a surface's wallpaper, after it is drawn and before the lyrics, to <see cref="LyricBackdrop.LightLyricsCeiling"/>
/// behind them: black over the whole surface, as much as <see cref="LyricBackdrop.LimitDim"/> says for what was measured.
/// The amount eases over <see cref="Ease"/> seconds, so a new wallpaper or a brighter shot never jumps. Render thread
/// only; nothing is allocated per frame.
/// </summary>
internal sealed class StageLimitShade : IDisposable
{
    /// <summary>Seconds to ease from no dimming to full.</summary>
    public const double Ease = 0.6;

    private ID2D1SolidColorBrush? _brush;
    private ID2D1DeviceContext? _brushFor;

    /// <summary>How much black is drawn now (0-1).</summary>
    public double Shown { get; private set; }

    /// <summary>
    /// Whether this frame has light lyrics to keep readable: lyrics on this desktop (not only floating, not hidden) and
    /// a song's lyrics or title on the stage. With nothing playing the wallpaper is left as it is.
    /// </summary>
    public static bool Wanted(in Scene.FrameContext frame) => Wanted(frame.LyricsElsewhere, frame.Scene);

    /// <summary><see cref="Wanted(in Scene.FrameContext)"/> from what it reads.</summary>
    public static bool Wanted(bool lyricsElsewhere, Scene.SceneSnapshot scene) =>
        !lyricsElsewhere && (scene.Lyrics is not null || scene.Title is not null);

    /// <summary>
    /// Draws the dimming for <paramref name="measured"/> (the wallpaper behind the stage; null when not known, which keeps
    /// what is shown) and returns what the lyrics sit on: <paramref name="measured"/> under the dimming drawn.
    /// <paramref name="lyricsShown"/> false lets the dimming go: there is nothing to keep light.
    /// </summary>
    public double? Apply(ID2D1DeviceContext dc, Vector2 size, double? measured, bool lyricsShown, double deltaSeconds, bool instant,
                         out bool moving)
    {
        var target = !lyricsShown ? 0 : measured is { } m ? LyricBackdrop.LimitDim(m) : Shown;
        var step = double.IsFinite(deltaSeconds) && deltaSeconds > 0 ? deltaSeconds / Ease : 0;
        Shown = instant ? target : Shown < target ? Math.Min(target, Shown + step) : Math.Max(target, Shown - step);
        moving = Shown != target;
        if (Shown > 0.001)
        {
            if (_brush is null || !ReferenceEquals(_brushFor, dc))
            {
                _brush?.Dispose();
                _brush = dc.CreateSolidColorBrush(new Color4(0, 0, 0, 1));
                _brushFor = dc;
            }
            _brush.Opacity = (float)Shown;
            var transform = dc.Transform;
            dc.Transform = Matrix3x2.Identity;
            dc.FillRectangle(new Vortice.RawRectF(0, 0, size.X, size.Y), _brush);
            dc.Transform = transform;
        }
        return measured is { } value ? LyricLegibility.Darkened(value, Shown) : null;
    }

    /// <summary>Lets go of the brush (device loss, the surface rebuilt); the amount stays.</summary>
    public void Release()
    {
        _brush?.Dispose();
        _brush = null;
        _brushFor = null;
    }

    public void Dispose() => Release();
}
