// The karaoke overlays' drawing kit (U6/U7, re-implemented for Direct2D from the Mac's SwiftUI Canvas drawing): solid
// and gradient fills, round strokes, simple paths, type set by DirectWrite at a baseline (tracked capitals, tabular
// figures, italics), colour emoji, and soft drop shadows behind a group (recorded as a command list and shadowed, as the
// Mac's drawLayer with a shadow filter). The faces stand in for the Mac's: SF Pro Thin/Light/Black become Segoe UI
// Variable's weights (Segoe UI's on Windows 10), New York becomes Georgia, SF Rounded becomes Segoe UI Variable. Render
// thread only.

using System.Numerics;
using Vortice.Direct2D1;
using Vortice.DirectWrite;
using Vortice.Mathematics;
using FontStyle = Vortice.DirectWrite.FontStyle;

namespace Lunalyr.Render.Compositions;

/// <summary>A face the overlays set type in.</summary>
internal enum OverlayFace
{
    /// <summary>Figures: the Mac's SF Pro, tabular.</summary>
    Figures,
    /// <summary>Tracked capitals and labels: SF Pro.</summary>
    Sans,
    /// <summary>The human words: New York (Georgia).</summary>
    Serif,
    /// <summary>The note names in the strip's gutter: SF Rounded.</summary>
    Rounded,
    /// <summary>The Cheer pad's emoji.</summary>
    Emoji,
}

/// <summary>One piece of set type: its layout, width and ascent (px).</summary>
internal sealed record OverlayText(IDWriteTextLayout Layout, float Width, float Ascent);

internal sealed class KaraokeOverlayInk : IDisposable
{
    private const int MostTexts = 384;

    private readonly IDWriteFactory _dwrite;
    private readonly Dictionary<(string, OverlayFace, int, bool, int, int), OverlayText> _texts = [];
    private readonly Dictionary<string, (string Family, IDWriteFontCollection? Fonts)> _families = [];
    private IDWriteTypography? _tabular;
    private ID2D1DeviceContext? _dc;
    private ID2D1DeviceContext? _main;
    private ID2D1DeviceContext? _bake;
    private ID2D1SolidColorBrush? _brush;
    private ID2D1StrokeStyle? _round;
    private Vortice.Direct2D1.Effects.Shadow? _shadow;

    public KaraokeOverlayInk(IDWriteFactory dwrite) => _dwrite = dwrite;

    public ID2D1DeviceContext Dc => _dc!;

    public void Ensure(ID2D1DeviceContext dc)
    {
        if (_main is not null) return;
        _dc = _main = dc;
        using (var device = dc.Device) _bake = device.CreateDeviceContext(DeviceContextOptions.None);
        _bake.SetDpi(96, 96);
        _brush = dc.CreateSolidColorBrush(new Color4(1, 1, 1, 1));
        using (var factory = dc.Factory)
            _round = factory.CreateStrokeStyle(new StrokeStyleProperties
            {
                StartCap = CapStyle.Round, EndCap = CapStyle.Round, DashCap = CapStyle.Round, LineJoin = LineJoin.Round,
            });
        _shadow = new Vortice.Direct2D1.Effects.Shadow(dc) { Optimization = ShadowOptimization.Balanced };
        _tabular = _dwrite.CreateTypography();
        _tabular.AddFontFeature(new FontFeature { NameTag = FontFeatureTag.TabularFigures, Parameter = 1 });
    }

    public Matrix3x2 Transform
    {
        get => _dc!.Transform;
        set => _dc!.Transform = value;
    }

    private ID2D1SolidColorBrush Brush(Vector4 colour)
    {
        _brush!.Color = new Color4(colour.X, colour.Y, colour.Z, colour.W);
        return _brush;
    }

    // ---- Shapes ----

    public void FillRect(float x, float y, float width, float height, Vector4 colour)
    {
        if (colour.W > 0.001f && width > 0 && height > 0) _dc!.FillRectangle(new Vortice.RawRectF(x, y, x + width, y + height), Brush(colour));
    }

    public void FillRounded(float x, float y, float width, float height, float radius, Vector4 colour)
    {
        if (!(colour.W > 0.001f) || !(width > 0) || !(height > 0)) return;
        var rounded = new RoundedRectangle(new Vortice.RawRectF(x, y, x + width, y + height), radius, radius);
        _dc!.FillRoundedRectangle(ref rounded, Brush(colour));
    }

    public void StrokeRounded(float x, float y, float width, float height, float radius, Vector4 colour, float lineWidth)
    {
        if (!(colour.W > 0.001f) || !(width > 0) || !(height > 0)) return;
        var rounded = new RoundedRectangle(new Vortice.RawRectF(x, y, x + width, y + height), radius, radius);
        _dc!.DrawRoundedRectangle(rounded, Brush(colour), lineWidth);
    }

    public void FillDisc(Vector2 centre, float radius, Vector4 colour)
    {
        if (colour.W > 0.001f && radius > 0) _dc!.FillEllipse(new Ellipse(centre, radius, radius), Brush(colour));
    }

    public void StrokeDisc(Vector2 centre, float radius, Vector4 colour, float lineWidth)
    {
        if (colour.W > 0.001f && radius > 0) _dc!.DrawEllipse(new Ellipse(centre, radius, radius), Brush(colour), lineWidth);
    }

    public void Line(Vector2 a, Vector2 b, Vector4 colour, float width, bool round = true)
    {
        if (colour.W > 0.001f && width > 0) _dc!.DrawLine(a, b, Brush(colour), width, round ? _round : null);
    }

    /// <summary>A polyline through <paramref name="runs"/> (each run a separate figure), stroked round.</summary>
    public void Polyline(IReadOnlyList<List<Vector2>> runs, Vector4 colour, float width)
    {
        if (!(colour.W > 0.001f) || !(width > 0) || runs.Count == 0) return;
        using var factory = _dc!.Factory;
        using var path = factory.CreatePathGeometry();
        using (var sink = path.Open())
        {
            foreach (var run in runs)
            {
                if (run.Count < 2) continue;
                sink.BeginFigure(run[0], FigureBegin.Hollow);
                for (var i = 1; i < run.Count; i++) sink.AddLine(run[i]);
                sink.EndFigure(FigureEnd.Open);
            }
            sink.Close();
        }
        _dc.DrawGeometry(path, Brush(colour), width, _round);
    }

    /// <summary>A closed polygon, filled and optionally edged.</summary>
    public void Polygon(ReadOnlySpan<Vector2> points, Vector4 fill, Vector4? edge = null, float edgeWidth = 1)
    {
        if (points.Length < 3) return;
        using var factory = _dc!.Factory;
        using var path = factory.CreatePathGeometry();
        using (var sink = path.Open())
        {
            sink.BeginFigure(points[0], FigureBegin.Filled);
            for (var i = 1; i < points.Length; i++) sink.AddLine(points[i]);
            sink.EndFigure(FigureEnd.Closed);
            sink.Close();
        }
        if (fill.W > 0.001f) _dc.FillGeometry(path, Brush(fill));
        if (edge is { W: > 0.001f } e) _dc.DrawGeometry(path, Brush(e), edgeWidth, _round);
    }

    /// <summary>A horizontal gradient across a rectangle.</summary>
    public void HorizontalGradient(float x, float y, float width, float height, Vector4 from, Vector4 to)
    {
        if (!(width > 0) || !(height > 0)) return;
        GradientStop[] stops = [new(0, new Color4(from.X, from.Y, from.Z, from.W)), new(1, new Color4(to.X, to.Y, to.Z, to.W))];
        using var collection = _dc!.CreateGradientStopCollection(stops);
        using var brush = _dc.CreateLinearGradientBrush(new LinearGradientBrushProperties(new Vector2(x, 0), new Vector2(x + width, 0)), collection);
        _dc.FillRectangle(new Vortice.RawRectF(x, y, x + width, y + height), brush);
    }

    /// <summary>A rectangle filled with a radial gradient about <paramref name="centre"/>, clear inside <paramref name="from"/> to <paramref name="colour"/> at <paramref name="to"/>.</summary>
    public void Vignette(Vortice.RawRectF rect, Vector2 centre, float from, float to, Vector4 colour)
    {
        if (!(to > 0)) return;
        var share = Math.Clamp(from / to, 0, 0.999f);
        GradientStop[] stops =
        [
            new(0, new Color4(colour.X, colour.Y, colour.Z, 0)), new(share, new Color4(colour.X, colour.Y, colour.Z, 0)),
            new(1, new Color4(colour.X, colour.Y, colour.Z, colour.W)),
        ];
        using var collection = _dc!.CreateGradientStopCollection(stops);
        using var brush = _dc.CreateRadialGradientBrush(new RadialGradientBrushProperties(centre, Vector2.Zero, to, to), collection);
        _dc.FillRectangle(rect, brush);
    }

    // ---- Groups ----

    /// <summary>Runs <paramref name="draw"/> at <paramref name="opacity"/> (in a layer when part).</summary>
    public void Layered(double opacity, Action draw)
    {
        if (!(opacity > 0.002)) return;
        var dc = _dc!;
        var layered = opacity < 0.999;
        if (layered)
        {
            var saved = dc.Transform;
            dc.Transform = Matrix3x2.Identity;
            var parameters = new LayerParameters1
            {
                ContentBounds = new Vortice.RawRectF(-1e7f, -1e7f, 1e7f, 1e7f), Opacity = (float)Math.Clamp(opacity, 0, 1),
                MaskTransform = Matrix3x2.Identity, LayerOptions = LayerOptions1.None,
            };
            dc.PushLayer(ref parameters, null);
            dc.Transform = saved;
        }
        try
        {
            draw();
        }
        finally
        {
            if (layered) dc.PopLayer();
        }
    }

    /// <summary>
    /// Draws <paramref name="draw"/> over its own soft shadow (black at <paramref name="shadowOpacity"/>, blurred by
    /// <paramref name="radius"/> px, dropped <paramref name="drop"/> px): the group is recorded once and drawn twice.
    /// </summary>
    public void Shadowed(double shadowOpacity, float radius, float drop, Action draw)
    {
        var main = _main!;
        if (!(shadowOpacity > 0.002) || !(radius > 0) || !ReferenceEquals(_dc, main))
        {
            draw();
            return;
        }
        // Recorded on a context of its own, so the surface's target (and any layer the engine has pushed) is untouched.
        var bake = _bake!;
        using var list = bake.CreateCommandList();
        bake.Target = list;
        bake.BeginDraw();
        bake.Transform = main.Transform;
        _dc = bake;
        try
        {
            draw();
        }
        finally
        {
            _dc = main;
            bake.EndDraw();
            bake.Target = null;
            list.Close();
        }
        var transform = main.Transform;
        main.Transform = Matrix3x2.CreateTranslation(0, drop);
        _shadow!.SetInput(0, list, true);
        // The Mac's shadow radius is about two standard deviations.
        _shadow.BlurStandardDeviation = radius / 2;
        _shadow.Color = new Vector4(0, 0, 0, (float)Math.Clamp(shadowOpacity, 0, 1));
        main.DrawImage(_shadow.Output, InterpolationMode.Linear, CompositeMode.SourceOver);
        _shadow.SetInput(0, null!, true);
        main.Transform = Matrix3x2.Identity;
        main.DrawImage(list, InterpolationMode.Linear, CompositeMode.SourceOver);
        main.Transform = transform;
    }

    // ---- Type ----

    /// <summary>
    /// <paramref name="text"/> set in <paramref name="face"/> at <paramref name="size"/> px and <paramref name="weight"/>,
    /// italic when asked, its letters spaced by <paramref name="tracking"/> of the size (cached).
    /// </summary>
    public OverlayText Set(string text, OverlayFace face, float size, FontWeight weight = FontWeight.Regular, bool italic = false,
                           double tracking = 0)
    {
        size = Math.Max(1, size);
        var key = (text, face, (int)MathF.Round(size * 4), italic, (int)weight, (int)Math.Round(tracking * 1000));
        if (_texts.TryGetValue(key, out var found)) return found;
        if (_texts.Count > MostTexts) Forget();
        var (family, fonts) = Family(face);
        using var format = _dwrite.CreateTextFormat(family, fonts, weight, italic ? FontStyle.Italic : FontStyle.Normal, FontStretch.Normal, size, "en-us");
        format.WordWrapping = WordWrapping.NoWrap;
        var layout = _dwrite.CreateTextLayout(text, format, 1e5f, 1e5f);
        var range = new TextRange(0, (uint)text.Length);
        if (face is OverlayFace.Figures or OverlayFace.Sans && _tabular is not null) layout.SetTypography(_tabular, range);
        if (tracking != 0 && layout.QueryInterfaceOrNull<IDWriteTextLayout1>() is { } spaced)
        {
            using (spaced) spaced.SetCharacterSpacing(0, (float)(tracking * size), 0, range);
        }
        var lines = new LineMetrics[1];
        layout.GetLineMetrics(lines, out _);
        var made = new OverlayText(layout, layout.Metrics.WidthIncludingTrailingWhitespace, lines[0].Baseline);
        _texts[key] = made;
        return made;
    }

    /// <summary>Draws <paramref name="text"/> with its baseline's left at (<paramref name="x"/>, <paramref name="baseline"/>).</summary>
    public void Draw(OverlayText text, float x, float baseline, Vector4 colour)
    {
        if (!(colour.W > 0.001f)) return;
        _dc!.DrawTextLayout(new Vector2(x, baseline - text.Ascent), text.Layout, Brush(colour), DrawTextOptions.EnableColorFont);
    }

    /// <summary><paramref name="text"/> cut with "…" to fit <paramref name="maxWidth"/> px.</summary>
    public string Fitted(string text, OverlayFace face, float size, float maxWidth, FontWeight weight = FontWeight.Regular, bool italic = false,
                         double tracking = 0)
    {
        if (Set(text, face, size, weight, italic, tracking).Width <= maxWidth) return text;
        var low = 0;
        var high = text.Length;
        while (low < high)
        {
            var mid = (low + high + 1) / 2;
            if (Set(text[..mid].TrimEnd() + "…", face, size, weight, italic, tracking).Width <= maxWidth) low = mid;
            else high = mid - 1;
        }
        return text[..low].TrimEnd() + "…";
    }

    private (string Family, IDWriteFontCollection? Fonts) Family(OverlayFace face)
    {
        var name = face switch
        {
            OverlayFace.Serif => "Georgia",
            OverlayFace.Emoji => "Segoe UI Emoji",
            _ => "Segoe UI Variable Display",
        };
        if (_families.TryGetValue(name, out var found)) return found;
        // Segoe UI Variable came with Windows 11; Windows 10 has Segoe UI.
        using var system = _dwrite.GetSystemFontCollection(false);
        var has = system.FindFamilyName(name, out _);
        var family = (has ? name : "Segoe UI", (IDWriteFontCollection?)null);
        _families[name] = family;
        return family;
    }

    private void Forget()
    {
        foreach (var text in _texts.Values) text.Layout.Dispose();
        _texts.Clear();
    }

    public void Dispose()
    {
        Forget();
        _shadow?.Dispose();
        _round?.Dispose();
        _brush?.Dispose();
        _tabular?.Dispose();
        _bake?.Dispose();
        _dc = _main = _bake = null;
    }
}
