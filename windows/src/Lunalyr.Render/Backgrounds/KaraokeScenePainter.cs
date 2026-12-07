// Karaoke mode's five scenes painted with Direct2D, ported from the Mac's KaraokeScenePainter and KaraokeSceneView
// (KaraokeScenes.swift, ccc0e20, 81db2b9; Lunalyr's own lines, none from a99fd65). Every scene is a pure function of its
// loop phase u (0 up to 1): the same u draws the same frame. Sizes are shares of the surface's height (or width, for
// drifts across), so the picture is the same at any size. The glows (the aurora's bands, the highway's halo) are drawn
// small, blurred and stretched, as the Mac draws them: a blur at native 4K is the costly part. The scatter, the city's
// towers and the highway's trails come from Lunalyr.Core's KaraokeScenes.

using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.Backdrop;
using Vortice.Direct2D1;
using Vortice.Direct2D1.Effects;
using Vortice.DXGI;
using Vortice.Mathematics;
using static Lunalyr.Core.Karaoke.Backdrop.KaraokeScenes;
using AlphaMode = Vortice.DCommon.AlphaMode;
using PixelFormat = Vortice.DCommon.PixelFormat;
using Blend = Vortice.Direct2D1.Effects.Blend;

namespace Lunalyr.Render.Backgrounds;

/// <summary>
/// Paints one scene on a device context. Brushes and the size-dependent shapes (the towers, the ridge, the rain's soft
/// discs) are made once per device and size; a frame allocates only the aurora's three band outlines.
/// </summary>
internal sealed class KaraokeScenePainter : IDisposable
{
    /// <summary>The glows are drawn at a quarter of a megapixel and stretched (the Mac's auroraGlowBudget, highwayGlowBudget).</summary>
    public const double GlowBudget = 250_000.0;

    private static readonly Color4 Clear = new(0, 0, 0, 0);
    private static readonly Vector3 WarmWindow = new(1, 0.82f, 0.5f), CoolWindow = new(0.6f, 0.8f, 1);
    private static readonly Vector3[] StreetLights = [new(1, 0.7f, 0.35f), new(1, 0.35f, 0.5f), new(0.4f, 0.7f, 1)];
    private static readonly Vector3[] RainLights = [new(1, 0.55f, 0.2f), new(0.2f, 0.8f, 0.9f), new(1, 0.25f, 0.45f), new(1, 0.9f, 0.6f)];
    private static readonly Vector3[] AuroraBands = [new(0.2f, 1, 0.6f), new(0.3f, 0.8f, 1), new(0.8f, 0.4f, 1)];
    private static readonly Vector3 HighwayWhite = new(1, 0.95f, 0.85f), HighwayRed = new(1, 0.18f, 0.15f), Lamp = new(1, 0.75f, 0.4f);

    private readonly KaraokeScene _scene;
    private ID2D1DeviceContext? _dc;
    private Vector2 _size;
    private float _scale = 1;
    private bool _sized;

    private ID2D1SolidColorBrush? _solid;
    private ID2D1LinearGradientBrush? _sky, _water;
    private ID2D1RadialGradientBrush?[] _radials = [];
    private ID2D1StrokeStyle? _round;

    // City: per layer, the towers and the steady lit windows (warm, cool), in tile coordinates.
    private (ID2D1PathGeometry Towers, ID2D1PathGeometry Warm, ID2D1PathGeometry Cool, TowerLayer Layout)[] _city = [];
    // Rain: one soft disc per street light (its size is fixed; only its place and brightness move).
    private ID2D1RadialGradientBrush?[] _discs = [];
    private double[] _discReach = [];
    // Aurora: the mountain ridge.
    private ID2D1PathGeometry? _ridge;

    // The small canvas the glows are drawn on (aurora and highway only).
    private ID2D1DeviceContext? _softDc;
    private (int Width, int Height) _canvas;
    private ID2D1Bitmap1? _strokes, _soft, _smallSky;
    private GaussianBlur? _blur;
    private Blend? _screen;
    private ID2D1SolidColorBrush? _softBrush;
    private ID2D1LinearGradientBrush? _smallSkyBrush;

    public KaraokeScenePainter(KaraokeScene scene) => _scene = scene;

    public KaraokeScene Scene => _scene;

    public void CreateResources(ID2D1DeviceContext dc, Vector2 size, float scale)
    {
        Release();
        _dc = dc;
        _size = size;
        _scale = scale;
        _solid = dc.CreateSolidColorBrush(new Color4(1, 1, 1, 1));
        _round = dc.Factory.CreateStrokeStyle(new StrokeStyleProperties { StartCap = CapStyle.Round, EndCap = CapStyle.Round, LineJoin = LineJoin.Round });
        switch (_scene)
        {
            case KaraokeScene.City:
                _sky = Linear(dc, Stop(0, 0.03f, 0.04f, 0.12f), Stop(0.5f, 0.12f, 0.07f, 0.22f), Stop(1, 0.35f, 0.16f, 0.25f));
                _radials = [.. StreetLights.Select(c => Radial(dc, Stop(0, c, 0.55f), Stop(0.5f, c, 0.35f), Stop(1, c, 0)))];
                break;
            case KaraokeScene.Rain:
                _sky = Linear(dc, Stop(0, 0.05f, 0.08f, 0.14f), Stop(1, 0.08f, 0.12f, 0.2f));
                // A drop: lit at its top-left edge, clear in the middle.
                _radials = [Radial(dc, Stop(0, Vector3.One, 0.05f), Stop(1, Vector3.One, 0.35f))];
                break;
            case KaraokeScene.Sea:
                _sky = Linear(dc, Stop(0, 0.18f, 0.15f, 0.4f), Stop(0.5f, 0.85f, 0.35f, 0.35f), Stop(1, 1, 0.7f, 0.35f));
                _water = Linear(dc, Stop(0, 0.55f, 0.3f, 0.35f), Stop(1, 0.08f, 0.08f, 0.2f));
                _radials = [Radial(dc, Stop(0, new Vector3(1, 0.95f, 0.8f), 1), Stop(0.5f, new Vector3(1, 0.7f, 0.4f), 0.5f), Stop(1, new Vector3(1, 0.7f, 0.4f), 0))];
                break;
            case KaraokeScene.Aurora:
                // Drawn on the small canvas, under the glow (screened over it there).
                break;
            case KaraokeScene.Highway:
                _sky = Linear(dc, Stop(0, 0.02f, 0.03f, 0.09f), Stop(1, 0.1f, 0.05f, 0.16f));
                _radials = [Radial(dc, Stop(0, Lamp, 1), Stop(1, Lamp, 0))];
                break;
        }
        if (_scene is KaraokeScene.Aurora or KaraokeScene.Highway)
            using (var device = dc.Device) _softDc = device.CreateDeviceContext(DeviceContextOptions.None);
        _sized = false;
    }

    public void Resize(Vector2 size, float scale)
    {
        if (size == _size && scale == _scale) return;
        _size = size;
        _scale = scale;
        _sized = false;
    }

    /// <summary>Paints the scene at loop phase <paramref name="u"/> over the whole surface (opaque).</summary>
    public void Draw(ID2D1DeviceContext dc, double u)
    {
        if (_dc is null || _solid is null) return;
        if (!_sized) Size(dc);
        var transform = dc.Transform;
        try
        {
            switch (_scene)
            {
                case KaraokeScene.City: City(dc, u, transform); break;
                case KaraokeScene.Rain: Rain(dc, u); break;
                case KaraokeScene.Sea: Sea(dc, u); break;
                case KaraokeScene.Aurora: Aurora(dc, u); break;
                case KaraokeScene.Highway: Highway(dc, u); break;
            }
        }
        finally
        {
            dc.Transform = transform;
        }
    }

    // ---- Size-dependent shapes ----

    private void Size(ID2D1DeviceContext dc)
    {
        _sized = true;
        ReleaseSized();
        double w = _size.X, h = _size.Y;
        if (!(w >= 1 && h >= 1)) return;
        var factory = dc.Factory;
        switch (_scene)
        {
            case KaraokeScene.City:
                _city = new (ID2D1PathGeometry, ID2D1PathGeometry, ID2D1PathGeometry, TowerLayer)[CityCounts.Length];
                for (var layer = 0; layer < _city.Length; layer++)
                {
                    var layout = Towers(layer, w, h);
                    _city[layer] = (Rects(factory, layout.Towers), Rects(factory, layout.Warm), Rects(factory, layout.Cool), layout);
                }
                break;
            case KaraokeScene.Rain:
                _discs = new ID2D1RadialGradientBrush?[40];
                _discReach = new double[40];
                var stops = new GradientStop[11];
                for (var i = 0; i < _discs.Length; i++)
                {
                    var (opacities, reach) = SoftDisc(1, h * (0.04 + 0.08 * Hash(i, 4)), h * 0.016);
                    var colour = RainLights[i % RainLights.Length];
                    for (var k = 0; k < stops.Length; k++) stops[k] = Stop(k / 10f, colour, (float)opacities[k]);
                    _discs[i] = Radial(dc, stops);
                    _discReach[i] = reach;
                }
                break;
            case KaraokeScene.Aurora:
                _ridge = Polygon(factory, Ridge(w, h));
                break;
        }
        if (_softDc is not null) CreateCanvas();
    }

    private void CreateCanvas()
    {
        var dc = _softDc!;
        _canvas = ColourField.CanvasSize(_size.X, _size.Y, _scale, GlowBudget);
        var properties = new BitmapProperties1(new PixelFormat(Format.B8G8R8A8_UNorm, AlphaMode.Premultiplied), 96, 96, BitmapOptions.Target);
        var size = new SizeI(_canvas.Width, _canvas.Height);
        _strokes = dc.CreateBitmap(size, IntPtr.Zero, 0, properties);
        _soft = dc.CreateBitmap(size, IntPtr.Zero, 0, properties);
        _softBrush = dc.CreateSolidColorBrush(new Color4(1, 1, 1, 1));
        _blur = new GaussianBlur(dc) { BorderMode = BorderMode.Soft, Optimization = GaussianBlurOptimization.Balanced };
        _blur.SetInput(0, _strokes, true);
        if (_scene != KaraokeScene.Aurora) return;
        // The aurora's sky, on the small canvas: the glow is screened over it there (the Mac's .blendMode(.screen)).
        _smallSky = dc.CreateBitmap(size, IntPtr.Zero, 0, properties);
        _smallSkyBrush = Linear(dc, Stop(0, 0.01f, 0.02f, 0.08f), Stop(1, 0.03f, 0.08f, 0.16f));
        _smallSkyBrush.StartPoint = Vector2.Zero;
        _smallSkyBrush.EndPoint = new Vector2(0, _canvas.Height);
        dc.Target = _smallSky;
        dc.BeginDraw();
        dc.FillRectangle(new Vortice.RawRectF(0, 0, _canvas.Width, _canvas.Height), _smallSkyBrush);
        dc.EndDraw();
        dc.Target = null;
        _screen = new Blend(dc) { Mode = BlendMode.Screen };
        _screen.SetInput(0, _smallSky, true);
        _screen.SetInputEffect(1, _blur, true);
    }

    // ---- City at night ----

    private void City(ID2D1DeviceContext dc, double u, Matrix3x2 transform)
    {
        float w = _size.X, h = _size.Y;
        FillSky(dc, 0, h);
        // Three layers of towers, the nearer ones darker, taller, faster.
        for (var layer = 0; layer < _city.Length; layer++)
        {
            var (towers, warm, cool, layout) = _city[layer];
            var shade = (float)CityShades[layer];
            var lights = 0.35f + 0.25f * layer;
            dc.Transform = Matrix3x2.CreateTranslation((float)(-layout.Tile * Frac(CityTurns[layer] * u)), 0) * transform;
            Fill(dc, towers, new Vector3(shade * 0.8f, shade * 0.8f, shade * 1.4f), 1);
            Fill(dc, warm, WarmWindow, lights);
            Fill(dc, cool, CoolWindow, lights);
            // A few windows dim and come back, over a minute or so.
            foreach (var f in layout.Fading)
            {
                var k = 0.5 + 0.5 * Math.Cos(Angle(u, 3 + f.Seed % 4) + f.Seed);
                Paint(f.Warm ? WarmWindow : CoolWindow, (float)(lights * (0.2 + 0.8 * k)));
                for (var copy = 0; copy < 2; copy++)
                {
                    var x = (float)(f.Rect.X + layout.Tile * copy);
                    dc.FillRectangle(new Vortice.RawRectF(x, (float)f.Rect.Y, x + (float)f.Rect.Width, (float)f.Rect.MaxY), _solid!);
                }
            }
        }
        dc.Transform = transform;
        // Out-of-focus street lights in front, drifting left.
        var margin = h * 0.09;
        for (var i = 0; i < 26; i++)
        {
            var turns = 7 + (int)(5 * Hash(i, 2));
            var x = (float)(Frac(Hash(i) - turns * u) * (w + 2 * margin) - margin);
            var y = (float)(h * (0.55 + 0.4 * Hash(i, 5)));
            var r = (float)(h * (0.03 + 0.05 * Hash(i, 7)));
            FillRadial(dc, _radials[i % 3]!, new Vector2(x, y), r, r, new Vector2(x, y), r);
        }
    }

    // ---- Rain on glass ----

    private void Rain(ID2D1DeviceContext dc, double u)
    {
        float w = _size.X, h = _size.Y;
        FillSky(dc, 0, h);
        // A street's lights, blurred, seen through a wet window.
        for (var i = 0; i < _discs.Length; i++)
        {
            var brush = _discs[i]!;
            var x = (float)(w * Hash(i) + w * 0.02 * Math.Sin(Angle(u, 2) + i));
            var y = (float)(h * (0.2 + 0.7 * Hash(i, 3)));
            var pulse = 0.6 + 0.4 * Math.Sin(Angle(u, 5 + (int)(9 * Hash(i, 6))) + i);
            var reach = (float)_discReach[i];
            brush.Opacity = (float)(0.5 * pulse);
            FillRadial(dc, brush, new Vector2(x, y), reach, reach, new Vector2(x, y), reach);
        }
        // Drops resting on the glass, and a few running down.
        var drop = _radials[0]!;
        for (var i = 0; i < 160; i++)
        {
            var x = w * Hash(i, 11);
            var r = h * (0.002 + 0.006 * Hash(i, 23));
            double y;
            if (Hash(i, 13) > 0.85)
            {
                var turns = 8 + (int)(16 * Hash(i, 17));
                // From above the top until the streak has left the foot.
                y = -2 * r + Frac(Hash(i, 19) + turns * u) * (h * 1.08 + 4 * r);
                Paint(Vector3.One, 0.10f);
                var streak = new Vortice.RawRectF((float)(x - r * 0.4), (float)(y - h * 0.08), (float)(x + r * 0.4), (float)y);
                dc.FillRoundedRectangle(new RoundedRectangle(streak, (float)(r * 0.4), (float)(r * 0.4)), _solid!);
            }
            else
            {
                y = h * Hash(i, 19);
            }
            FillRadial(dc, drop, new Vector2((float)x, (float)y), (float)r, (float)(r * 1.2),
                new Vector2((float)(x - r * 0.3), (float)(y - r * 0.4)), (float)(r * 1.3));
        }
    }

    // ---- Sunset sea ----

    private void Sea(ID2D1DeviceContext dc, double u)
    {
        float w = _size.X, h = _size.Y;
        var horizon = h * 0.55f;
        FillSky(dc, 0, horizon);
        var sun = new Vector2(w * 0.62f, (float)(horizon - h * 0.06 + h * 0.01 * Math.Sin(Angle(u, 1))));
        FillRadial(dc, _radials[0]!, sun, h * 0.3f, h * 0.3f, sun, h * 0.3f);
        Paint(new Vector3(1, 0.96f, 0.86f), 1);
        dc.FillEllipse(new Ellipse(sun, h * 0.07f, h * 0.07f), _solid!);
        _water!.StartPoint = new Vector2(0, horizon);
        _water.EndPoint = new Vector2(0, h);
        dc.FillRectangle(new Vortice.RawRectF(0, horizon, w, h), _water);
        // Glints on the swell, gathered under the sun, each fading in and out.
        var glint = new Vector3(1, 0.85f, 0.6f);
        for (var i = 0; i < 240; i++)
        {
            var depth = Hash(i, 3);
            var shine = Math.Max(0, Math.Sin(Angle(u, 14 + (int)(19 * Hash(i, 7))) + i * 1.7));
            var alpha = 0.7 * shine * (1 - depth * 0.6);
            if (!(alpha > 0.004)) continue;
            var y = horizon + (h - horizon) * Math.Pow(depth, 1.6);
            var spread = w * (0.04 + 0.5 * depth);
            var x = sun.X + spread * (Hash(i, 5) * 2 - 1) + w * 0.02 * Math.Sin(Angle(u, 7) + i);
            var length = w * (0.01 + 0.04 * depth);
            Paint(glint, (float)alpha);
            dc.FillRectangle(new Vortice.RawRectF((float)(x - length / 2), (float)y, (float)(x + length / 2),
                (float)(y + h * 0.003 * (1 + depth))), _solid!);
        }
    }

    // ---- Aurora ----

    private void Aurora(ID2D1DeviceContext dc, double u)
    {
        float w = _size.X, h = _size.Y;
        if (_softDc is null || _strokes is null || _soft is null || _screen is null) return;
        // The glow: three bands, each two strokes, blurred, screened over the sky; all on the small canvas.
        float cw = _canvas.Width, ch = _canvas.Height;
        var factory = dc.Factory;
        var soft = _softDc;
        soft.Target = _strokes;
        soft.BeginDraw();
        soft.Clear(Clear);
        for (var band = 0; band < 3; band++)
        {
            using var path = factory.CreatePathGeometry();
            using (var sink = path.Open())
            {
                var baseline = ch * (0.22 + 0.1 * band);
                const int steps = 60;
                for (var s = 0; s <= steps; s++)
                {
                    var point = new Vector2(cw * s / steps, (float)(baseline + ch * 0.08 * Math.Sin(s * 0.18 + Angle(u, 3) + band * 1.9)
                        + ch * 0.03 * Math.Sin(s * 0.5 - Angle(u, 6))));
                    if (s == 0) sink.BeginFigure(point, FigureBegin.Hollow); else sink.AddLine(point);
                }
                sink.EndFigure(FigureEnd.Open);
                sink.Close();
            }
            var colour = AuroraBands[band];
            _softBrush!.Color = new Color4(colour.X, colour.Y, colour.Z, 0.55f);
            soft.DrawGeometry(path, _softBrush, ch * (0.09f - 0.02f * band), _round);
            _softBrush.Color = new Color4(colour.X, colour.Y, colour.Z, 0.35f);
            soft.DrawGeometry(path, _softBrush, ch * 0.22f, _round);
        }
        soft.EndDraw();
        soft.Target = _soft;
        soft.BeginDraw();
        _blur!.StandardDeviation = ch * 0.025f;
        soft.DrawImage(_screen.Output, InterpolationMode.Linear, CompositeMode.SourceCopy);
        soft.EndDraw();
        soft.Target = null;
        dc.DrawBitmap(_soft, new Vortice.RawRectF(0, 0, w, h), 1, InterpolationMode.Linear, null, null);
        // The stars over it: white, so drawn after the screened glow they come out as they would under it.
        for (var i = 0; i < 220; i++)
        {
            var twinkle = 0.5 + 0.5 * Math.Sin(Angle(u, 10 + (int)(19 * Hash(i, 3))) + i);
            var r = (float)(h * (0.0011 + 0.003 * Hash(i, 5)));
            Paint(Vector3.One, (float)(0.3 + 0.6 * twinkle));
            var corner = new Vector2((float)(w * Hash(i)), (float)(h * 0.7 * Hash(i, 2)));
            dc.FillEllipse(new Ellipse(corner + new Vector2(r / 2), r / 2, r / 2), _solid!);
        }
        if (_ridge is not null) Fill(dc, _ridge, new Vector3(0.01f, 0.02f, 0.05f), 1);
    }

    // ---- Highway ----

    private void Highway(ID2D1DeviceContext dc, double u)
    {
        float w = _size.X, h = _size.Y;
        FillSky(dc, 0, h);
        // The glow around the trails: one blur over all of them, drawn small.
        if (_softDc is not null && _strokes is not null && _soft is not null && _blur is not null)
        {
            float ch = _canvas.Height;
            var soft = _softDc;
            soft.Target = _strokes;
            soft.BeginDraw();
            soft.Clear(Clear);
            foreach (var trail in Trails(_canvas.Width, ch, u))
            {
                var colour = trail.White ? HighwayWhite : HighwayRed;
                _softBrush!.Color = new Color4(colour.X, colour.Y, colour.Z, (float)(0.5 * trail.Fade));
                soft.DrawLine(new Vector2((float)trail.X0, (float)trail.Y0), new Vector2((float)trail.X1, (float)trail.Y1), _softBrush,
                    (float)(ch * (0.0074 + 0.0333 * trail.Near)), _round);
            }
            soft.EndDraw();
            soft.Target = _soft;
            soft.BeginDraw();
            soft.Clear(Clear);
            _blur.StandardDeviation = ch * 0.016f;
            soft.DrawImage(_blur.Output, InterpolationMode.Linear, CompositeMode.SourceOver);
            soft.EndDraw();
            soft.Target = null;
            dc.DrawBitmap(_soft, new Vortice.RawRectF(0, 0, w, h), 1, InterpolationMode.Linear, null, null);
        }
        foreach (var trail in Trails(w, h, u))
        {
            Paint(trail.White ? HighwayWhite : HighwayRed, (float)(0.85 * trail.Fade));
            dc.DrawLine(new Vector2((float)trail.X0, (float)trail.Y0), new Vector2((float)trail.X1, (float)trail.Y1), _solid!,
                (float)(h * (0.00185 + 0.0111 * trail.Near)));
        }
        // Lamp posts' glow passing overhead.
        var vanish = new Vector2(w * 0.5f, h * 0.42f);
        var lamp = _radials[0]!;
        for (var i = 0; i < 6; i++)
        {
            var k = Frac(i / 6.0 + 6 * u);
            var p = new Vector2((float)(vanish.X + (i % 2 == 0 ? -1 : 1) * w * 0.9 * k * k), (float)(vanish.Y - h * 0.5 * k * k));
            var r = (float)(h * 0.02 + h * 0.15 * k * k);
            lamp.Opacity = (float)(0.7 * Smoothstep(0, 0.1, k));
            FillRadial(dc, lamp, p, r, r, p, r);
        }
    }

    // ---- Helpers ----

    private void FillSky(ID2D1DeviceContext dc, float from, float to)
    {
        if (_sky is null) return;
        _sky.StartPoint = new Vector2(0, from);
        _sky.EndPoint = new Vector2(0, to);
        dc.FillRectangle(new Vortice.RawRectF(0, from, _size.X, to), _sky);
    }

    private void Paint(Vector3 colour, float opacity) => _solid!.Color = new Color4(colour.X, colour.Y, colour.Z, opacity);

    private void Fill(ID2D1DeviceContext dc, ID2D1Geometry geometry, Vector3 colour, float opacity)
    {
        Paint(colour, opacity);
        dc.FillGeometry(geometry, _solid!);
    }

    /// <summary>An ellipse at <paramref name="at"/> filled with a radial gradient about <paramref name="centre"/> reaching <paramref name="radius"/>.</summary>
    private static void FillRadial(ID2D1DeviceContext dc, ID2D1RadialGradientBrush brush, Vector2 at, float rx, float ry, Vector2 centre, float radius)
    {
        if (!(rx > 0 && ry > 0 && radius > 0)) return;
        brush.Center = centre;
        brush.RadiusX = radius;
        brush.RadiusY = radius;
        dc.FillEllipse(new Ellipse(at, rx, ry), brush);
    }

    private static GradientStop Stop(float position, float r, float g, float b) => new(position, new Color4(r, g, b, 1));

    private static GradientStop Stop(float position, Vector3 colour, float opacity) => new(position, new Color4(colour.X, colour.Y, colour.Z, opacity));

    // Gradients interpolate in sRGB, as the Mac's; a stop fading out keeps its colour (the Mac's fade to clear, premultiplied).
    private static ID2D1LinearGradientBrush Linear(ID2D1DeviceContext dc, params GradientStop[] stops)
    {
        using var collection = dc.CreateGradientStopCollection(stops, Gamma.StandardRgb, ExtendMode.Clamp);
        return dc.CreateLinearGradientBrush(new LinearGradientBrushProperties(Vector2.Zero, Vector2.UnitY), collection);
    }

    private static ID2D1RadialGradientBrush Radial(ID2D1DeviceContext dc, params GradientStop[] stops)
    {
        using var collection = dc.CreateGradientStopCollection(stops, Gamma.StandardRgb, ExtendMode.Clamp);
        return dc.CreateRadialGradientBrush(new RadialGradientBrushProperties(Vector2.Zero, Vector2.Zero, 1, 1), collection);
    }

    private static ID2D1PathGeometry Rects(ID2D1Factory factory, IReadOnlyList<KaraokeRect> rects)
    {
        var path = factory.CreatePathGeometry();
        using var sink = path.Open();
        sink.SetFillMode(FillMode.Winding);
        foreach (var r in rects)
        {
            sink.BeginFigure(new Vector2((float)r.X, (float)r.Y), FigureBegin.Filled);
            sink.AddLine(new Vector2((float)r.MaxX, (float)r.Y));
            sink.AddLine(new Vector2((float)r.MaxX, (float)r.MaxY));
            sink.AddLine(new Vector2((float)r.X, (float)r.MaxY));
            sink.EndFigure(FigureEnd.Closed);
        }
        sink.Close();
        return path;
    }

    /// <summary>The ridge: its outline (corners included), closed.</summary>
    private static ID2D1PathGeometry Polygon(ID2D1Factory factory, (double X, double Y)[] points)
    {
        var path = factory.CreatePathGeometry();
        using var sink = path.Open();
        sink.BeginFigure(new Vector2((float)points[0].X, (float)points[0].Y), FigureBegin.Filled);
        for (var i = 1; i < points.Length; i++) sink.AddLine(new Vector2((float)points[i].X, (float)points[i].Y));
        sink.EndFigure(FigureEnd.Closed);
        sink.Close();
        return path;
    }

    private void ReleaseSized()
    {
        foreach (var (towers, warm, cool, _) in _city)
        {
            towers.Dispose();
            warm.Dispose();
            cool.Dispose();
        }
        _city = [];
        foreach (var disc in _discs) disc?.Dispose();
        _discs = [];
        _discReach = [];
        _ridge?.Dispose();
        _ridge = null;
        _screen?.Dispose();
        _screen = null;
        _blur?.Dispose();
        _blur = null;
        _strokes?.Dispose();
        _strokes = null;
        _soft?.Dispose();
        _soft = null;
        _smallSky?.Dispose();
        _smallSky = null;
        _smallSkyBrush?.Dispose();
        _smallSkyBrush = null;
        _softBrush?.Dispose();
        _softBrush = null;
    }

    public void Release()
    {
        ReleaseSized();
        _solid?.Dispose();
        _solid = null;
        _sky?.Dispose();
        _sky = null;
        _water?.Dispose();
        _water = null;
        foreach (var radial in _radials) radial?.Dispose();
        _radials = [];
        _round?.Dispose();
        _round = null;
        _softDc?.Dispose();
        _softDc = null;
        _dc = null;
        _sized = false;
    }

    public void Dispose() => Release();
}
