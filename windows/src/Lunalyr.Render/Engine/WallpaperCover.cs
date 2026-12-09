// A lyric layer covering the whole surface (Book's page) pauses the wallpaper under it: the Mac's BookCoversWallpaper
// (d149288), where the wallpaper's timeline and players stop under Book's paper, which fades in over 0.6 s in its place,
// and come back when Book leaves. Re-implemented for Windows' engine: a surface leaves its backgrounds undrawn (a layer
// that isn't drawn doesn't advance, decode or ask for frames) while the cover is whole.

using System.Numerics;
using Lunalyr.Render.Scene;
using Vortice.Direct2D1;
using Vortice.Mathematics;

namespace Lunalyr.Render.Engine;

/// <summary>
/// One surface's cover over its wallpaper: how far the colour of a covering lyric layer (<see cref="IWallpaperCover"/>)
/// has faded in over the backgrounds. Whole, the backgrounds are paused: not drawn, not animating, not measured. Render
/// thread only; nothing is allocated per frame.
/// </summary>
internal sealed class WallpaperCover : IDisposable
{
    /// <summary>Seconds the cover takes to come or go (the Mac's NowPlayingView.backingFadeDuration).</summary>
    public const double Fade = 0.6;

    private ID2D1SolidColorBrush? _brush;
    private ID2D1DeviceContext? _brushFor;

    /// <summary>How far the cover has come in (0-1, linear in time).</summary>
    public double Level { get; private set; }

    /// <summary>The colour in the wallpaper's place (straight RGBA), as the covering layer last gave it.</summary>
    public Vector4 Colour { get; private set; } = new(0, 0, 0, 1);

    /// <summary>The cover is whole: the backgrounds are paused and left undrawn.</summary>
    public bool Covered => Level >= 1;

    /// <summary>The cover is still coming or going: the surface needs frames.</summary>
    public bool Moving { get; private set; }

    /// <summary>What <paramref name="lyric"/> covers the wallpaper with in <paramref name="frame"/>; null when it doesn't.</summary>
    public static Vector4? Asked(IRenderLayer? lyric, in FrameContext frame) =>
        lyric is IWallpaperCover cover ? cover.Covers(frame) : null;

    /// <summary>
    /// Moves the cover toward <paramref name="cover"/> (null: no cover) by <paramref name="deltaSeconds"/>; at once when
    /// <paramref name="instant"/> (a surface's first frame). True when it turned whole or stopped being whole.
    /// </summary>
    public bool Step(Vector4? cover, double deltaSeconds, bool instant)
    {
        var was = Covered;
        if (cover is { } colour) Colour = colour;
        double target = cover is null ? 0 : 1;
        var step = double.IsFinite(deltaSeconds) && deltaSeconds > 0 ? deltaSeconds / Fade : 0;
        Level = instant ? target : Level < target ? Math.Min(target, Level + step) : Math.Max(target, Level - step);
        Moving = Level != target;
        return was != Covered;
    }

    /// <summary>The cover's colour, eased in and out, over the backgrounds drawn while it is not yet whole.</summary>
    public void Fill(ID2D1DeviceContext dc, Vector2 size)
    {
        if (Level <= 0.001) return;
        if (_brush is null || !ReferenceEquals(_brushFor, dc))
        {
            _brush?.Dispose();
            _brush = dc.CreateSolidColorBrush(new Color4(0, 0, 0, 1));
            _brushFor = dc;
        }
        _brush.Color = new Color4(Colour.X, Colour.Y, Colour.Z, 1);
        // Eased in and out, as the Mac's animation is.
        var x = Math.Clamp(Level, 0, 1);
        _brush.Opacity = (float)(x * x * (3 - 2 * x) * Colour.W);
        dc.Transform = Matrix3x2.Identity;
        dc.FillRectangle(new Vortice.RawRectF(0, 0, size.X, size.Y), _brush);
    }

    /// <summary>The surface's backing while the cover is whole, in the backgrounds' place.</summary>
    public void Clear(ID2D1DeviceContext dc) => dc.Clear(new Color4(Colour.X, Colour.Y, Colour.Z, 1));

    /// <summary>Lets the device's brush go (device lost or surface going away).</summary>
    public void Release() => Dispose();

    public void Dispose()
    {
        _brush?.Dispose();
        _brush = null;
        _brushFor = null;
    }
}
