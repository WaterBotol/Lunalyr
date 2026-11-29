// Karaoke mode's look "Stage" (the Mac's Test Build 178, from its handoff notes of 29 Nov 2026, checked against the
// Mac's commit 39988e5, KaraokeStage.swift): two rows of edged letters at the foot of the lyric layer, wiped from white to
// karaoke blue as they are sung, with countdown dots before a verse. The schedule, layout and wipe are Core's
// (KaraokeSchedule, KaraokeLayout, KaraokeWipe); this draws them.
//
// Each line is set once: its letters as one geometry (DirectWrite's glyph outlines, GlyphOutlines), tessellated once
// into a filled and a stroked realization, and the shadow of the edged letters baked into a bitmap. A frame draws the
// shadow, then the stroke under the fill twice, clipped either side of the wipe: sung letters blue with a white edge,
// the rest white with a #080A1A edge, meeting at a hard vertical edge.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Vortice.Direct2D1;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions;

/// <summary>Where the karaoke stage is drawn this frame.</summary>
/// <param name="Origin">The lyric layer's top-left on the surface (a floating window's box inset).</param>
/// <param name="Size">The lyric layer's size.</param>
/// <param name="TypeSize">The lines' type size (<see cref="KaraokeLayout.TypeSize"/>).</param>
/// <param name="Readings">The song has readings under its lines (room is kept for them).</param>
/// <param name="FootInset">A title card kept at the foot lifts the rows by this much.</param>
internal readonly record struct KaraokeFrame(Vector2 Origin, Vector2 Size, double TypeSize, bool Readings, double FootInset);

/// <summary>Karaoke mode's stage on one surface: the song's schedule, each showing line's letters, and the drawing.</summary>
internal sealed class KaraokeStage : IDisposable
{
    /// <summary>The letters still to be sung, and their edge (#080A1A).</summary>
    public static readonly Vector4 Unsung = new(1, 1, 1, 1), UnsungEdge = new(0.03f, 0.04f, 0.10f, 1);
    /// <summary>The letters sung: karaoke blue with a white edge.</summary>
    public static readonly Vector4 Sung = new(0.16f, 0.45f, 1.0f, 1), SungEdge = new(1, 1, 1, 1);
    /// <summary>The edge: a round-joined stroke this many ems wide, drawn under the fill (so half of it shows).</summary>
    public const double EdgeWidth = 2 * 0.085;
    /// <summary>The edged letters' shadow: black at 35 %, a radius of 0.08 em, 0.02 em down.</summary>
    public const float ShadowAlpha = 0.35f;
    public const double ShadowRadius = 0.08, ShadowDrop = 0.02;

    /// <summary>A line is set this long before it starts to appear, so it never appears on the frame it was set.</summary>
    private const double SetAhead = 0.5;
    private const float Tolerance = 0.25f;

    /// <summary>One text drawn with the wipe: a line, or the reading under it.</summary>
    private sealed class Piece : IDisposable
    {
        public required double Size { get; init; }
        /// <summary>Set right to left (Arabic, Hebrew): wiped from the right, sung letters right of the wipe.</summary>
        public required bool RightToLeft { get; init; }
        /// <summary>Its advance width (layout pixels, from its left at 0; the baseline at y 0).</summary>
        public required double Width { get; init; }
        public required KaraokeWordSpan[] Spans { get; init; }
        public required float InkLeft { get; init; }
        public required float InkRight { get; init; }
        public required ID2D1GeometryRealization Fill { get; init; }
        public required ID2D1GeometryRealization Edge { get; init; }
        public ID2D1Bitmap1? Shadow { get; init; }
        public Vector2 ShadowOrigin { get; init; }

        public void Dispose()
        {
            Fill.Dispose();
            Edge.Dispose();
            Shadow?.Dispose();
        }
    }

    private sealed class Art(Piece? line, Piece? reading) : IDisposable
    {
        public Piece? Line { get; } = line;
        public Piece? Reading { get; } = reading;

        public void Dispose()
        {
            Line?.Dispose();
            Reading?.Dispose();
        }
    }

    private IReadOnlyList<LyricLine>? _lines;
    private KaraokeText?[] _texts = [];
    private Func<int, KaraokeText>? _textOf;
    private readonly Dictionary<int, Art> _arts = [];
    private readonly List<int> _drop = [];
    private double _artType = double.NaN;

    private ID2D1DeviceContext1? _dc1;
    private ID2D1SolidColorBrush? _brush;
    private ID2D1StrokeStyle? _round;
    private ID2D1DeviceContext? _bake;
    private ID2D1SolidColorBrush? _bakeBrush;
    private Vortice.Direct2D1.Effects.Shadow? _shadow;
    private ID2D1Image? _shadowOut;

    /// <summary>The song's karaoke plan (empty until <see cref="Prepare"/>).</summary>
    public KaraokeSchedule Schedule { get; private set; } = KaraokeSchedule.Empty;

    /// <summary>Some sung line has a reading drawn under it.</summary>
    public bool HasReadings { get; private set; }

    /// <summary>
    /// Takes in the song's <paramref name="lines"/> (once per song: the same list again keeps what is set), each line's
    /// text as <paramref name="textOf"/> gives it by row.
    /// </summary>
    public void Prepare(IReadOnlyList<LyricLine> lines, Func<int, KaraokeText> textOf)
    {
        if (ReferenceEquals(lines, _lines)) return;
        Reset();
        _lines = lines;
        _textOf = textOf;
        Schedule = KaraokeSchedule.Build(lines);
        _texts = new KaraokeText?[lines.Count];
        foreach (var line in Schedule.Lines)
            if (TextOf(line.Row).Reading is not null) HasReadings = true;
    }

    /// <summary>Lets go of the song (new lyrics, readings, style or size): it is taken in again when next drawn.</summary>
    public void Reset()
    {
        DropArts();
        _lines = null;
        _textOf = null;
        _texts = [];
        Schedule = KaraokeSchedule.Empty;
        HasReadings = false;
    }

    private KaraokeText TextOf(int row) => _texts[row] ??= _textOf!(row);

    /// <summary>Draws the stage at <paramref name="time"/>.</summary>
    public void Draw(ID2D1DeviceContext dc, TextKit kit, in KaraokeFrame frame, double time)
    {
        Ensure(dc);
        if (frame.TypeSize != _artType)
        {
            DropArts();
            _artType = frame.TypeSize;
        }
        var lines = Schedule.Lines;
        // Lines long gone, or not due for a while (after a seek), let go of what was set for them.
        foreach (var (k, _) in _arts)
            if (k >= lines.Count || time > lines[k].Leave + 1 || time < lines[k].Appear - 3) _drop.Add(k);
        foreach (var k in _drop)
        {
            _arts[k].Dispose();
            _arts.Remove(k);
        }
        _drop.Clear();
        var (top, bottom) = KaraokeLayout.Baselines(frame.Size.Y, frame.TypeSize, frame.Readings, frame.FootInset);
        var saved = dc.Transform;
        try
        {
            for (var k = 0; k < lines.Count; k++)
            {
                var line = lines[k];
                if (time < line.Appear - SetAhead || time > line.Leave + KaraokeSchedule.LeaveSpan) continue;
                var art = ArtFor(dc, kit, k, line.Row, frame.TypeSize);
                var presence = line.Presence(time);
                if (!(presence > 0.001) || art.Line is not { } piece) continue;
                DrawLine(dc, art, piece, line, line.StageRow == 0 ? top : bottom, (float)presence, frame, time);
            }
        }
        finally
        {
            dc.Transform = saved;
        }
    }

    private void DrawLine(ID2D1DeviceContext dc, Art art, Piece piece, in KaraokeLine line, double baseline, float presence,
                          in KaraokeFrame frame, double time)
    {
        var width = frame.Size.X;
        var fit = KaraokeLayout.Fit(width, piece.Width);
        var x = KaraokeLayout.RowX(line.StageRow, width, piece.Width * fit);
        var layered = presence < 0.999f;
        if (layered)
        {
            dc.Transform = Matrix3x2.Identity;
            var layer = new LayerParameters1
            {
                ContentBounds = new Vortice.RawRectF(-1e7f, -1e7f, 1e7f, 1e7f), Opacity = presence, MaskTransform = Matrix3x2.Identity,
                LayerOptions = LayerOptions1.None,
            };
            dc.PushLayer(ref layer, null);
        }
        try
        {
            DrawPiece(dc, piece, frame.Origin + new Vector2((float)x, (float)baseline), (float)fit, time);
            if (art.Reading is { } reading)
            {
                var readingFit = KaraokeLayout.ReadingFit(fit, width, reading.Width);
                var readingX = KaraokeLayout.RowX(line.StageRow, width, reading.Width * readingFit);
                var readingBaseline = KaraokeLayout.ReadingBaseline(baseline, frame.TypeSize);
                DrawPiece(dc, reading, frame.Origin + new Vector2((float)readingX, (float)readingBaseline), (float)readingFit, time);
            }
            if (line.CountsDownAt(time)) DrawCountdown(dc, frame.Origin + new Vector2((float)x, (float)baseline), frame.TypeSize, line.Start, time);
        }
        finally
        {
            if (layered) dc.PopLayer();
        }
    }

    /// <summary>One piece at <paramref name="origin"/> (its left on its baseline), scaled by <paramref name="fit"/>, wiped as at <paramref name="time"/>.</summary>
    private void DrawPiece(ID2D1DeviceContext dc, Piece piece, Vector2 origin, float fit, double time)
    {
        var world = Matrix3x2.CreateScale(fit) * Matrix3x2.CreateTranslation(origin);
        if (piece.Shadow is { } shadow)
        {
            dc.Transform = Matrix3x2.CreateTranslation(piece.ShadowOrigin) * world;
            dc.DrawBitmap(shadow, null, ShadowAlpha, InterpolationMode.Linear, null, null);
        }
        dc.Transform = world;
        var wipe = KaraokeWipe.X(piece.Spans, time, piece.Size, piece.RightToLeft);
        // Left of the wipe is sung, or right of it for a right-to-left line.
        var (leftEdge, left, rightEdge, right) = piece.RightToLeft ? (UnsungEdge, Unsung, SungEdge, Sung) : (SungEdge, Sung, UnsungEdge, Unsung);
        if (!(wipe > piece.InkLeft))
        {
            Letters(piece, rightEdge, right);
            return;
        }
        if (wipe >= piece.InkRight)
        {
            Letters(piece, leftEdge, left);
            return;
        }
        // A hard vertical edge: the two halves clipped either side of it, without antialiasing, so they meet exactly.
        dc.PushAxisAlignedClip(new Vortice.RawRectF(piece.InkLeft - 4, -1e5f, (float)wipe, 1e5f), AntialiasMode.Aliased);
        Letters(piece, leftEdge, left);
        dc.PopAxisAlignedClip();
        dc.PushAxisAlignedClip(new Vortice.RawRectF((float)wipe, -1e5f, piece.InkRight + 4, 1e5f), AntialiasMode.Aliased);
        Letters(piece, rightEdge, right);
        dc.PopAxisAlignedClip();
    }

    private void Letters(Piece piece, Vector4 edge, Vector4 fill)
    {
        _brush!.Color = new Color4(edge.X, edge.Y, edge.Z, edge.W);
        _dc1!.DrawGeometryRealization(piece.Edge, _brush);
        _brush.Color = new Color4(fill.X, fill.Y, fill.Z, fill.W);
        _dc1.DrawGeometryRealization(piece.Fill, _brush);
    }

    /// <summary>The four countdown dots over a line whose left is on its baseline at <paramref name="origin"/>.</summary>
    private void DrawCountdown(ID2D1DeviceContext dc, Vector2 origin, double type, double start, double time)
    {
        dc.Transform = Matrix3x2.Identity;
        var y = (float)(origin.Y - KaraokeCountdown.Rise * type);
        for (var i = 0; i < KaraokeSchedule.CountdownDots; i++)
        {
            var (scale, opacity) = KaraokeCountdown.Dot(i, time, start);
            if (!(opacity > 0.001)) continue;
            var centre = new Vector2((float)(origin.X + KaraokeCountdown.CentreX(i) * type), y);
            var radius = (float)(KaraokeCountdown.Diameter / 2 * type * scale);
            // As the Mac draws it (39988e5): a white disc 0.05 em wider all round (not shrinking with the dot), then the
            // blue dot on it, each at the dot's opacity.
            var ring = radius + (float)(KaraokeCountdown.Ring * type);
            _brush!.Color = new Color4(SungEdge.X, SungEdge.Y, SungEdge.Z, (float)opacity);
            dc.FillEllipse(new Ellipse(centre, ring, ring), _brush);
            _brush.Color = new Color4(Sung.X, Sung.Y, Sung.Z, (float)opacity);
            dc.FillEllipse(new Ellipse(centre, radius, radius), _brush);
        }
    }

    // ---- Setting a line ----------------------------------------------------------------------------------------------

    private Art ArtFor(ID2D1DeviceContext dc, TextKit kit, int k, int row, double type)
    {
        if (_arts.TryGetValue(k, out var art)) return art;
        var text = TextOf(row);
        var sung = k < Schedule.Lines.Count ? Schedule.Lines[k] : default;
        var line = Make(dc, kit, text.Text, text.Words, (float)type, Face.Hero, sung.Start, sung.End);
        var reading = text.Reading is { } shown
            ? Make(dc, kit, shown, text.ReadingWords, (float)KaraokeLayout.ReadingSize(type), Face.Quiet, sung.Start, sung.End)
            : null;
        art = new Art(line, reading);
        _arts[k] = art;
        return art;
    }

    /// <param name="start">The line's start, and <paramref name="end"/> where its singing ends: with none of its words
    /// found in its text, the whole line is wiped as one word over that time (the Mac's KaraokeText, 39988e5).</param>
    private Piece? Make(ID2D1DeviceContext dc, TextKit kit, string text, IReadOnlyList<LyricWord> words, float size, Face face,
                        double start, double end)
    {
        if (string.IsNullOrWhiteSpace(text)) return null;
        var rightToLeft = Lunalyr.Core.Motion.ScriptDirection.IsRightToLeft(text);
        using var layout = kit.Layout(text, face, size, TextKit.LocaleFor(text), rightToLeft);
        var lineMetrics = new Vortice.DirectWrite.LineMetrics[1];
        layout.GetLineMetrics(lineMetrics, out var lineCount);
        var baseline = lineCount > 0 ? lineMetrics[0].Baseline : size;
        var ranges = KaraokeWipe.Ranges(words, text, start, end);
        var spans = new List<KaraokeWordSpan>(ranges.Count);
        foreach (var (from, length, sungFrom, sungTo) in ranges)
        {
            float left = float.PositiveInfinity, right = float.NegativeInfinity;
            for (var c = from; c < from + length; c++)
            {
                // The low half of a surrogate pair is measured with its high half.
                if (char.IsLowSurrogate(text[c])) continue;
                layout.HitTestTextPosition((uint)c, false, out _, out _, out var hit);
                if (!(hit.Width > 0)) continue;
                left = MathF.Min(left, hit.Left);
                right = MathF.Max(right, hit.Left + hit.Width);
            }
            if (right > left) spans.Add(new KaraokeWordSpan(sungFrom, sungTo, left, right));
        }
        using var factory = dc.Factory;
        using var geometry = GlyphOutlines.Of(factory, layout, new Vector2(0, -baseline));
        if (geometry is null) return null;
        var edgeWidth = (float)(EdgeWidth * size);
        var bounds = geometry.GetWidenedBounds(edgeWidth, _round!, Tolerance);
        var (shadow, shadowOrigin) = BakeShadow(geometry, bounds, edgeWidth, size);
        return new Piece
        {
            Size = size,
            RightToLeft = rightToLeft,
            Width = layout.Metrics.Width,
            Spans = [.. spans],
            InkLeft = bounds.Left,
            InkRight = bounds.Right,
            Fill = _dc1!.CreateFilledGeometryRealization(geometry, Tolerance),
            Edge = _dc1.CreateStrokedGeometryRealization(geometry, Tolerance, edgeWidth, _round),
            Shadow = shadow,
            ShadowOrigin = shadowOrigin,
        };
    }

    /// <summary>The edged letters' soft shadow, baked once on a context of its own; its top-left (with the drop) in layout pixels.</summary>
    private (ID2D1Bitmap1? Bitmap, Vector2 Origin) BakeShadow(ID2D1Geometry geometry, Vortice.RawRectF bounds, float edgeWidth, float size)
    {
        var sigma = (float)(ShadowRadius * size * 0.5);
        var pad = 3 * sigma + 2;
        float left = MathF.Floor(bounds.Left - pad), top = MathF.Floor(bounds.Top - pad);
        var w = (int)MathF.Ceiling(bounds.Right + pad - left);
        var h = (int)MathF.Ceiling(bounds.Bottom + pad - top);
        if (w <= 0 || h <= 0 || w > 8192 || h > 8192) return (null, default);
        var properties = new BitmapProperties1(new Vortice.DCommon.PixelFormat(Vortice.DXGI.Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied),
                                               96, 96, BitmapOptions.Target);
        var bake = _bake!;
        using var silhouette = bake.CreateBitmap(new SizeI(w, h), IntPtr.Zero, 0, properties);
        bake.Target = silhouette;
        bake.BeginDraw();
        bake.Clear(new Color4(0, 0, 0, 0));
        bake.Transform = Matrix3x2.CreateTranslation(-left, -top);
        bake.DrawGeometry(geometry, _bakeBrush!, edgeWidth, _round);
        bake.FillGeometry(geometry, _bakeBrush!);
        bake.EndDraw();
        var shadow = bake.CreateBitmap(new SizeI(w, h), IntPtr.Zero, 0, properties);
        bake.Target = shadow;
        bake.BeginDraw();
        bake.Clear(new Color4(0, 0, 0, 0));
        bake.Transform = Matrix3x2.Identity;
        _shadow!.SetInput(0, silhouette, true);
        _shadow.BlurStandardDeviation = MathF.Max(0.1f, sigma);
        _shadow.Color = new Vector4(0, 0, 0, 1);
        bake.DrawImage(_shadowOut!, Vector2.Zero, new Vortice.RawRectF(0, 0, w, h), InterpolationMode.Linear, CompositeMode.SourceOver);
        bake.EndDraw();
        bake.Target = null;
        _shadow.SetInput(0, null, true);
        return (shadow, new Vector2(left, top + (float)(ShadowDrop * size)));
    }

    private void Ensure(ID2D1DeviceContext dc)
    {
        if (_dc1 is not null) return;
        _dc1 = dc.QueryInterface<ID2D1DeviceContext1>();
        _brush = dc.CreateSolidColorBrush(new Color4(1, 1, 1, 1));
        using (var factory = dc.Factory)
            _round = factory.CreateStrokeStyle(new StrokeStyleProperties
            {
                StartCap = CapStyle.Round, EndCap = CapStyle.Round, DashCap = CapStyle.Round, LineJoin = LineJoin.Round,
            });
        using (var device = dc.Device) _bake = device.CreateDeviceContext(DeviceContextOptions.None);
        _bake.SetDpi(96, 96);
        _bakeBrush = _bake.CreateSolidColorBrush(new Color4(0, 0, 0, 1));
        _shadow = new Vortice.Direct2D1.Effects.Shadow(_bake) { Optimization = ShadowOptimization.Quality };
        _shadowOut = _shadow.Output;
    }

    private void DropArts()
    {
        foreach (var art in _arts.Values) art.Dispose();
        _arts.Clear();
        _artType = double.NaN;
    }

    /// <summary>Lets go of the song and every device resource (the device is lost, or the surface goes away).</summary>
    public void Dispose()
    {
        Reset();
        _shadowOut?.Dispose();
        _shadowOut = null;
        _shadow?.Dispose();
        _shadow = null;
        _bakeBrush?.Dispose();
        _bakeBrush = null;
        _bake?.Dispose();
        _bake = null;
        _round?.Dispose();
        _round = null;
        _brush?.Dispose();
        _brush = null;
        _dc1?.Dispose();
        _dc1 = null;
    }
}
