// The road under Road's words, ported from the Mac's StageLayouts/RoadLayer.swift (RoadLayer.drawLanes, drawStars;
// d075554; Lunalyr's own code, no line from the Verso import, ported as it is). Drawn once under the whole stage, not per
// line, so it streams on through line changes and instrumental gaps without fading or doubling. Only light is drawn (no
// tarmac, scenery or sky), so the wallpaper shows through everywhere. Nothing is drawn by default (the owner, 5 Dec 2026:
// "the roadlike bit is only how it animates"); the two looks are star streaks flying past all round, out of the words'
// way, or lane dashes streaming past under a faint sheen of road. The projection is RoadGeometry's, the words' own.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Vortice.Direct2D1;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions.Stage;

/// <summary>Draws Road's markings under its stage (the Mac's <c>RoadLayer</c>), with brushes kept per device and tint.</summary>
internal sealed class RoadMarkingsLayer : IDisposable
{
    private ID2D1DeviceContext? _on;
    private ID2D1SolidColorBrush? _solid;
    private ID2D1GradientStopCollection? _sheenStops, _streakStops;
    private ID2D1LinearGradientBrush? _sheen, _streak;
    private ID2D1StrokeStyle? _round;
    private Vector4 _tint = new(float.NaN);

    /// <summary>
    /// Draws <paramref name="markings"/> on a <paramref name="stage"/> mapped to the device by <paramref name="toDevice"/>
    /// (stage pixels, top-left origin), <paramref name="travel"/> road units along and with the horizon lifted by
    /// <paramref name="lift"/> of the stage's height. <paramref name="pt"/> is pixels per point.
    /// </summary>
    public void Draw(ID2D1DeviceContext dc, in Matrix3x2 toDevice, SizeD stage, double pt, RoadMarkings markings, double travel,
                     double lift, Vector4 tint, double opacity)
    {
        if (markings == RoadMarkings.None || !(opacity > 0.002) || !(stage.Width > 0) || !(stage.Height > 0)) return;
        Ensure(dc, tint);
        var frame = RoadGeometry.Frame.Of(stage);
        frame = frame with { Horizon = frame.Horizon - lift * stage.Height };
        var road = new RoadProjection(frame, stage.Height * RoadGeometry.Reach);
        dc.Transform = toDevice;
        // The road runs on past the stage to the screen's foot and sides (the stage is 80% by 72% of the screen, centred).
        var side = (float)(stage.Width * RoadGeometry.SideReach);
        dc.PushAxisAlignedClip(new Vortice.RawRectF(-side, 0, (float)stage.Width + side, (float)(stage.Height * RoadGeometry.Reach)),
                               AntialiasMode.PerPrimitive);
        try
        {
            if (markings == RoadMarkings.Lanes) DrawLanes(dc, road, travel, tint, pt, opacity);
            else DrawStars(dc, road, travel, pt, opacity);
        }
        finally
        {
            dc.PopAxisAlignedClip();
        }
    }

    private static Vector2 V(PointD p) => new((float)p.X, (float)p.Y);

    /// <summary>Lane dashes on both sides of the words' lane, a fainter shoulder line beyond each, and a faint sheen on the road between.</summary>
    private void DrawLanes(ID2D1DeviceContext dc, in RoadProjection road, double travel, Vector4 tint, double pt, double opacity)
    {
        // The sheen: the road surface, barely there, brightest near the front.
        var vanishing = V(road.VanishingPoint);
        _sheen!.StartPoint = vanishing;
        _sheen.EndPoint = new Vector2(vanishing.X, (float)road.Bottom);
        _sheen.Opacity = (float)opacity;
        using (var factory = dc.Factory)
        using (var sheen = factory.CreatePathGeometry())
        {
            using (var sink = sheen.Open())
            {
                sink.BeginFigure(vanishing, FigureBegin.Filled);
                sink.AddLine(V(road.Point(-1, road.Nearest)));
                sink.AddLine(V(road.Point(1, road.Nearest)));
                sink.EndFigure(FigureEnd.Closed);
                sink.Close();
            }
            dc.FillGeometry(sheen, _sheen, null);
        }
        // Shoulder lines: continuous, faint, out at the road's edge.
        foreach (var x in (ReadOnlySpan<double>)[-1.35, 1.35])
        {
            for (var z = road.Farthest; z > road.Nearest; z -= 0.25)
            {
                var next = Math.Max(road.Nearest, z - 0.25);
                var alpha = 0.16 * road.Light((z + next) / 2);
                if (!(alpha > 0.004)) continue;
                dc.DrawLine(V(road.Point(x, z)), V(road.Point(x, next)), Solid(tint, alpha * opacity),
                            (float)(Math.Max(0.6, 1.6 * RoadProjection.K(next)) * pt), _round);
            }
        }
        // Lane dashes streaming past: a dash and its gap make one road unit. Each dash is a pair of filled quads (one
        // each side) in its own light, as on the Mac; drawing them as stroked pieces left seams where the pieces met.
        var phase = travel % 1;
        using var dashFactory = dc.Factory;
        for (var z = road.Farthest + 1 - phase; z > road.Nearest - 0.5; z -= 1)
        {
            double far = z, near = z - RoadGeometry.DashLength;
            if (!(near < road.Farthest && far > road.Nearest)) continue;
            var alpha = 0.5 * road.Light(Math.Max(road.Nearest, (far + near) / 2));
            if (!(alpha > 0.004)) continue;
            using var dash = dashFactory.CreatePathGeometry();
            using (var sink = dash.Open())
            {
                foreach (var x in (ReadOnlySpan<double>)[-1.0, 1.0]) Quad(sink, road, x, 0.035, Math.Max(near, road.Nearest * 0.6), far);
                sink.Close();
            }
            dc.FillGeometry(dash, Solid(tint, alpha * opacity), null);
        }
    }

    /// <summary>
    /// A flat strip on the road at <paramref name="x"/>, <paramref name="width"/> wide, from <paramref name="near"/> to
    /// <paramref name="far"/> (the Mac's <c>RoadProjection.quad</c>), added to <paramref name="sink"/> as one figure.
    /// </summary>
    private static void Quad(ID2D1GeometrySink sink, in RoadProjection road, double x, double width, double near, double far)
    {
        sink.BeginFigure(V(road.Point(x - width / 2, far)), FigureBegin.Filled);
        sink.AddLine(V(road.Point(x + width / 2, far)));
        sink.AddLine(V(road.Point(x + width / 2, near)));
        sink.AddLine(V(road.Point(x - width / 2, near)));
        sink.EndFigure(FigureEnd.Closed);
    }

    /// <summary>Streaks of light flying past in a wide tube round the road, clear of the words' cone in the middle, each from a steady place of its own.</summary>
    private void DrawStars(ID2D1DeviceContext dc, in RoadProjection road, double travel, double pt, double opacity)
    {
        var span = road.Farthest - road.Nearest * 0.5;
        for (var index = 0; index < RoadGeometry.StarCount; index++)
        {
            double a = RoadGeometry.StarHash(index, 1), b = RoadGeometry.StarHash(index, 2), c = RoadGeometry.StarHash(index, 3);
            // Round the road, but not across the middle where the words travel.
            var angle = a * 2 * Math.PI;
            var radius = 1.25 + 2.6 * b;
            var x = Math.Cos(angle) * radius;
            // Squashed a little, so more of them stream along the sides.
            var y = 1 - Math.Sin(angle) * radius * 0.62;
            var offset = (c * span + travel * RoadGeometry.StarPace) % span;
            var far = road.Farthest - offset;
            var near = far - RoadGeometry.StarLength * (0.6 + 0.8 * RoadGeometry.StarHash(index, 4));
            if (!(near > road.Nearest * 0.35)) continue;
            var alpha = 0.7 * road.Light(far) * (0.5 + 0.5 * RoadGeometry.StarHash(index, 5));
            if (!(alpha > 0.004)) continue;
            var from = V(road.Point(x, far, y));
            var to = V(road.Point(x, near, y));
            _streak!.StartPoint = from;
            _streak.EndPoint = to;
            _streak.Opacity = (float)(alpha * opacity);
            dc.DrawLine(from, to, _streak, (float)(Math.Max(0.6, 2.4 * RoadProjection.K(near)) * pt), _round);
        }
    }

    private ID2D1SolidColorBrush Solid(Vector4 colour, double alpha)
    {
        _solid!.Color = new Color4(colour.X, colour.Y, colour.Z, Math.Clamp(colour.W * (float)alpha, 0, 1));
        return _solid;
    }

    private void Ensure(ID2D1DeviceContext dc, Vector4 tint)
    {
        if (!ReferenceEquals(_on, dc))
        {
            Release();
            _on = dc;
            _solid = dc.CreateSolidColorBrush(new Color4(1, 1, 1, 1));
            using var factory = dc.Factory;
            _round = factory.CreateStrokeStyle(new StrokeStyleProperties { StartCap = CapStyle.Round, EndCap = CapStyle.Round });
        }
        if (_tint == tint && _sheen is not null) return;
        ReleaseTinted();
        _tint = tint;
        Color4 At(float alpha) => new(tint.X, tint.Y, tint.Z, tint.W * alpha);
        _sheenStops = dc.CreateGradientStopCollection(
            [new GradientStop(0, At(0)), new GradientStop(0.55f, At(0.05f)), new GradientStop(1, At(0))], Gamma.StandardRgb, ExtendMode.Clamp);
        _sheen = dc.CreateLinearGradientBrush(new LinearGradientBrushProperties(Vector2.Zero, Vector2.UnitY), _sheenStops);
        _streakStops = dc.CreateGradientStopCollection([new GradientStop(0, At(0)), new GradientStop(1, At(1))], Gamma.StandardRgb, ExtendMode.Clamp);
        _streak = dc.CreateLinearGradientBrush(new LinearGradientBrushProperties(Vector2.Zero, Vector2.UnitY), _streakStops);
    }

    private void ReleaseTinted()
    {
        _sheen?.Dispose(); _sheen = null;
        _sheenStops?.Dispose(); _sheenStops = null;
        _streak?.Dispose(); _streak = null;
        _streakStops?.Dispose(); _streakStops = null;
    }

    /// <summary>Lets go of the device's brushes (a new device makes them again).</summary>
    public void Release()
    {
        ReleaseTinted();
        _solid?.Dispose(); _solid = null;
        _round?.Dispose(); _round = null;
        _on = null;
    }

    public void Dispose() => Release();
}
