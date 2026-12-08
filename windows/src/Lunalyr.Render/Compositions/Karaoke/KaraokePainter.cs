// Karaoke's text, set once and painted each frame: the Mac's KaraokeText and KaraokePainter (KaraokeStage.swift,
// KaraokeLooks.swift; Test Builds 178–191, Lunalyr's own lines). A piece is one text's letters as a geometry (DirectWrite's
// glyph outlines), tessellated once, with its soft shadow (and Neon's halo and glow) baked once into alpha masks. A frame
// paints it wiped: the unsung letters right of the wipe, the sung ones left of it (mirrored for a right-to-left line),
// meeting at a hard vertical edge.
//
// The finish is KaraokeType's (the owner's option A): no outline, a shadow-only soft drop shadow (black 65 %, blur 0.07
// em, 0.04 em down) and the sung letters filled out by a 0.012 em stroke of their own colour. Band and Scroll paint the
// same letters without the weight, over a lighter or the same shadow; Scroll's words each rise a little as they are sung.
// Neon is a white tube round a dark core that lights in its glow colour.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Vortice.Direct2D1;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions.Karaoke;

/// <summary>A baked alpha mask and where its top-left sits in its piece's units.</summary>
internal readonly record struct KaraokeMask(ID2D1Bitmap1 Bitmap, Vector2 Origin);

/// <summary>One text set for karaoke: its letters, words and baked masks (piece units: its left at 0, baseline at y 0).</summary>
internal sealed class KaraokePiece : IDisposable
{
    public required double Size { get; init; }
    /// <summary>Set right to left (Arabic, Hebrew): wiped from the right.</summary>
    public required bool RightToLeft { get; init; }
    /// <summary>Its advance width.</summary>
    public required double Width { get; init; }
    /// <summary>Each found word's span and singing, in singing order.</summary>
    public required KaraokeWordSpan[] Spans { get; init; }
    /// <summary>The left of each of the words it was set with, by index (NaN for a word not found in its text).</summary>
    public required double[] WordLefts { get; init; }
    /// <summary>Its letters' bounds.</summary>
    public required Vortice.RawRectF Bounds { get; init; }
    public required ID2D1GeometryRealization Fill { get; init; }
    /// <summary>The sung letters' weight: a stroke <see cref="KaraokeType.SungWeight"/> wide.</summary>
    public required ID2D1GeometryRealization Weight { get; init; }
    public KaraokeMask? Shadow { get; init; }
    // Neon only.
    public ID2D1GeometryRealization? TubeUnsung { get; init; }
    public ID2D1GeometryRealization? TubeSung { get; init; }
    public KaraokeMask? Halo { get; init; }
    public KaraokeMask? Glow { get; init; }
    /// <summary>Its letters' outline, kept for voice-lit's glow (baked per word when first lit).</summary>
    public ID2D1Geometry? Outline { get; init; }
    /// <summary>Voice-lit's baked glow and core, by word and glow step.</summary>
    public Dictionary<(int Span, int Step), (KaraokeMask? Glow, KaraokeMask? Core)> VoiceMasks { get; } = [];
    /// <summary>The frame it was last drawn on (pieces not drawn for a while are let go).</summary>
    public long LastUsed { get; set; }

    /// <summary>Where the first word starts and the last ends (the Mac's <c>x0</c>, <c>x1</c>).</summary>
    public double X0 => Spans.Length > 0 ? Spans.Min(s => s.Left) : Bounds.Left;
    public double X1 => Spans.Length > 0 ? Spans.Max(s => s.Right) : Bounds.Right;

    /// <summary>The wipe's x at <paramref name="time"/> (<see cref="KaraokeWipe.X"/>).</summary>
    public double WipeAt(double time) => KaraokeWipe.X(Spans, time, Size, RightToLeft);

    /// <summary>A wipe that leaves every letter unsung.</summary>
    public double Unwiped => RightToLeft ? Bounds.Right + 2 * Size : Bounds.Left - 2 * Size;

    public void Dispose()
    {
        Fill.Dispose();
        Weight.Dispose();
        Shadow?.Bitmap.Dispose();
        TubeUnsung?.Dispose();
        TubeSung?.Dispose();
        Halo?.Bitmap.Dispose();
        Glow?.Bitmap.Dispose();
        Outline?.Dispose();
        foreach (var (glow, core) in VoiceMasks.Values)
        {
            glow?.Bitmap.Dispose();
            core?.Bitmap.Dispose();
        }
        VoiceMasks.Clear();
    }
}

/// <summary>Sets and paints karaoke pieces on one surface.</summary>
internal sealed class KaraokePainter : IDisposable
{
    private const float Tolerance = 0.25f;
    private const float Far = 1e5f;

    // Neon's tube (the Mac's drawNeon): a dark halo, a white tube unsung, lit in the glow with a pale tube.
    public const double NeonHaloWidth = 0.2, NeonHaloBlur = 0.09, NeonHaloAlpha = 0.75;
    public const double NeonTube = 0.055, NeonLitTube = 0.05, NeonGlowWide = 0.14, NeonGlowWideBlur = 0.16, NeonGlowNear = 0.1, NeonGlowNearBlur = 0.04;
    public static readonly Vector4 NeonCore = new(0.06f, 0.06f, 0.06f, 0.85f);
    /// <summary>Neon's lit tube (the Mac's <c>neonTube</c>).</summary>
    public static readonly Vector4 NeonLit = new(1.0f, 0.88f, 0.95f, 1);

    private ID2D1DeviceContext? _dc;
    private ID2D1DeviceContext1? _dc1;
    private ID2D1SolidColorBrush? _brush;
    private ID2D1StrokeStyle? _round;
    private ID2D1DeviceContext? _bake;
    private Vortice.Direct2D1.Effects.GaussianBlur? _blur;
    private ID2D1Image? _blurOut;

    public void Ensure(ID2D1DeviceContext dc)
    {
        if (_dc1 is not null) return;
        _dc = dc;
        _dc1 = dc.QueryInterface<ID2D1DeviceContext1>();
        _brush = dc.CreateSolidColorBrush(new Color4(1, 1, 1, 1));
        using (var factory = dc.Factory)
            _round = factory.CreateStrokeStyle(new StrokeStyleProperties
            {
                StartCap = CapStyle.Round, EndCap = CapStyle.Round, DashCap = CapStyle.Round, LineJoin = LineJoin.Round,
            });
        using (var device = dc.Device) _bake = device.CreateDeviceContext(DeviceContextOptions.None);
        _bake.SetDpi(96, 96);
        _blur = new Vortice.Direct2D1.Effects.GaussianBlur(_bake) { BorderMode = BorderMode.Soft, Optimization = GaussianBlurOptimization.Quality };
        _blurOut = _blur.Output;
    }

    /// <summary>The surface's transform.</summary>
    public Matrix3x2 Transform
    {
        get => _dc!.Transform;
        set => _dc!.Transform = value;
    }

    // ---- Setting ----

    /// <summary>
    /// A piece for <paramref name="layout"/> (laid out from its text's left on the first line), its
    /// <paramref name="words"/> found in <paramref name="text"/> (with none found, the whole text is one word sung from
    /// <paramref name="start"/> to <paramref name="end"/>). Null for text with no letters.
    /// </summary>
    public KaraokePiece? Make(Vortice.DirectWrite.IDWriteTextLayout layout, string text, IReadOnlyList<Lunalyr.Core.Lyrics.LyricWord> words,
                              double size, bool rightToLeft, double start, double end, bool neon)
    {
        var lineMetrics = new Vortice.DirectWrite.LineMetrics[1];
        layout.GetLineMetrics(lineMetrics, out var lineCount);
        var baseline = lineCount > 0 ? lineMetrics[0].Baseline : (float)size;
        var ranges = KaraokeWipe.Ranges(words, text, start, end);
        var found = KaraokeWipe.Find(words, text);
        var spans = new List<KaraokeWordSpan>(ranges.Count);
        foreach (var (from, length, sungFrom, sungTo) in ranges)
        {
            var (left, right) = Measure(layout, text, from, length);
            if (right > left) spans.Add(new KaraokeWordSpan(sungFrom, sungTo, left, right));
        }
        var lefts = new double[words.Count];
        for (var i = 0; i < words.Count; i++)
            lefts[i] = found[i] is var (from, length) && Measure(layout, text, from, length) is var (l, r) && r > l ? l : double.NaN;
        using var factory = _dc!.Factory;
        // Kept by the piece (voice-lit bakes its words' glow from it).
        var geometry = GlyphOutlines.Of(factory, layout, new Vector2(0, -baseline));
        if (geometry is null) return null;
        var bounds = geometry.GetBounds();
        var em = (float)size;
        var weight = (float)(KaraokeType.SungWeight * em);
        return new KaraokePiece
        {
            Size = size,
            RightToLeft = rightToLeft,
            Width = layout.Metrics.Width,
            Spans = [.. spans],
            WordLefts = lefts,
            Bounds = bounds,
            Fill = _dc1!.CreateFilledGeometryRealization(geometry, Tolerance),
            Weight = _dc1.CreateStrokedGeometryRealization(geometry, Tolerance, MathF.Max(0.01f, weight), _round),
            Shadow = Bake(geometry, bounds, em, [(0f, (float)KaraokeType.ShadowRadius)]),
            TubeUnsung = neon ? _dc1.CreateStrokedGeometryRealization(geometry, Tolerance, (float)(NeonTube * em), _round) : null,
            TubeSung = neon ? _dc1.CreateStrokedGeometryRealization(geometry, Tolerance, (float)(NeonLitTube * em), _round) : null,
            Halo = neon ? Bake(geometry, bounds, em, [((float)NeonHaloWidth, (float)NeonHaloBlur), (0f, (float)NeonHaloBlur)]) : null,
            Glow = neon ? Bake(geometry, bounds, em, [((float)NeonGlowWide, (float)NeonGlowWideBlur), ((float)NeonGlowNear, (float)NeonGlowNearBlur)]) : null,
            Outline = geometry,
        };
    }

    private static (float Left, float Right) Measure(Vortice.DirectWrite.IDWriteTextLayout layout, string text, int from, int length)
    {
        float left = float.PositiveInfinity, right = float.NegativeInfinity;
        for (var c = from; c < from + length && c < text.Length; c++)
        {
            // The low half of a surrogate pair is measured with its high half.
            if (char.IsLowSurrogate(text[c])) continue;
            layout.HitTestTextPosition((uint)c, false, out _, out _, out var hit);
            if (!(hit.Width > 0)) continue;
            left = MathF.Min(left, hit.Left);
            right = MathF.Max(right, hit.Left + hit.Width);
        }
        return (left, right);
    }

    /// <summary>
    /// An alpha mask of <paramref name="geometry"/>: each part filled (width 0) or stroked that many ems, blurred by its
    /// radius in ems (a Gaussian of half that deviation, as the Mac's blur radius), laid over one another.
    /// </summary>
    private KaraokeMask? Bake(ID2D1Geometry geometry, Vortice.RawRectF bounds, float em, (float Width, float Blur)[] parts)
    {
        var widest = parts.Max(p => p.Width) * em;
        var sigma = parts.Max(p => p.Blur) * em * 0.5f;
        var pad = widest / 2 + 3 * sigma + 2;
        float left = MathF.Floor(bounds.Left - pad), top = MathF.Floor(bounds.Top - pad);
        var w = (int)MathF.Ceiling(bounds.Right + pad - left);
        var h = (int)MathF.Ceiling(bounds.Bottom + pad - top);
        if (w <= 0 || h <= 0 || w > 8192 || h > 8192) return null;
        var properties = new BitmapProperties1(new Vortice.DCommon.PixelFormat(Vortice.DXGI.Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied),
                                               96, 96, BitmapOptions.Target);
        var bake = _bake!;
        using var white = bake.CreateSolidColorBrush(new Color4(1, 1, 1, 1));
        var mask = bake.CreateBitmap(new SizeI(w, h), IntPtr.Zero, 0, properties);
        using var silhouette = bake.CreateBitmap(new SizeI(w, h), IntPtr.Zero, 0, properties);
        bake.Target = mask;
        bake.BeginDraw();
        bake.Clear(new Color4(0, 0, 0, 0));
        bake.EndDraw();
        foreach (var (width, blur) in parts)
        {
            bake.Target = silhouette;
            bake.BeginDraw();
            bake.Clear(new Color4(0, 0, 0, 0));
            bake.Transform = Matrix3x2.CreateTranslation(-left, -top);
            if (width > 0) bake.DrawGeometry(geometry, white, width * em, _round);
            else bake.FillGeometry(geometry, white);
            bake.EndDraw();
            bake.Target = mask;
            bake.BeginDraw();
            bake.Transform = Matrix3x2.Identity;
            _blur!.SetInput(0, silhouette, true);
            _blur.StandardDeviation = MathF.Max(0.1f, blur * em * 0.5f);
            bake.DrawImage(_blurOut!, Vector2.Zero, new Vortice.RawRectF(0, 0, w, h), InterpolationMode.Linear, CompositeMode.SourceOver);
            bake.EndDraw();
            _blur.SetInput(0, null, true);
        }
        bake.Target = null;
        return new KaraokeMask(mask, new Vector2(left, top));
    }

    // ---- Painting ----

    /// <summary>
    /// <paramref name="piece"/> with its baseline's left at <paramref name="origin"/>, scaled by <paramref name="scale"/>,
    /// at <paramref name="opacity"/>, wiped to <paramref name="wipe"/> (piece units) from <paramref name="unsung"/> to
    /// <paramref name="sung"/>, over a shadow of <paramref name="shadow"/>; the sung letters weighted when
    /// <paramref name="weighted"/>. <paramref name="lifts"/> (per word of its spans, Scroll) raise each word.
    /// </summary>
    public void Paint(KaraokePiece piece, Vector2 origin, double scale, double opacity, double wipe, Vector4 unsung, Vector4 sung,
                      double shadow, bool weighted = true, IReadOnlyList<double>? lifts = null)
    {
        if (!(opacity > 0.002)) return;
        Layered(opacity, () =>
        {
            var lifted = lifts is not null && lifts.Count == piece.Spans.Length && piece.Spans.Length > 0;
            if (!lifted)
            {
                PaintPart(piece, origin, scale, wipe, unsung, sung, shadow, weighted, float.NegativeInfinity, float.PositiveInfinity, Matrix3x2.Identity);
                return;
            }
            // Each word clipped to its own stretch (from its left to the next word's), raised by its lift.
            var order = Enumerable.Range(0, piece.Spans.Length).OrderBy(i => piece.Spans[i].Left).ToArray();
            for (var k = 0; k < order.Length; k++)
            {
                var i = order[k];
                var from = k == 0 ? float.NegativeInfinity : (float)piece.Spans[i].Left;
                var to = k + 1 < order.Length ? (float)piece.Spans[order[k + 1]].Left : float.PositiveInfinity;
                var move = Matrix3x2.CreateTranslation(0, -(float)(lifts![i] * KaraokeLooks.LiftHeight * piece.Size));
                PaintPart(piece, origin, scale, wipe, unsung, sung, shadow, weighted, from, to, move);
            }
        });
    }

    private void PaintPart(KaraokePiece piece, Vector2 origin, double scale, double wipe, Vector4 unsung, Vector4 sung, double shadow,
                           bool weighted, float from, float to, Matrix3x2 move)
    {
        var dc = _dc!;
        var world = move * Matrix3x2.CreateScale((float)scale) * Matrix3x2.CreateTranslation(origin);
        dc.Transform = world;
        var clipped = float.IsFinite(from) || float.IsFinite(to);
        if (clipped) dc.PushAxisAlignedClip(new Vortice.RawRectF(Math.Max(from, -Far), -Far, Math.Min(to, Far), Far), AntialiasMode.Aliased);
        try
        {
            if (shadow > 0 && piece.Shadow is { } mask)
                FillMask(mask, new Vector4(0, 0, 0, (float)shadow), new Vector2(0, (float)(KaraokeType.ShadowDrop * piece.Size)));
            Wiped(piece, wipe, (sungSide) =>
            {
                Fill(piece.Fill, sungSide ? sung : unsung);
                if (sungSide && weighted) Fill(piece.Weight, sung);
            });
        }
        finally
        {
            if (clipped) dc.PopAxisAlignedClip();
        }
    }

    /// <summary>Neon (the Mac's <c>drawNeon</c>): <paramref name="piece"/> as a white tube round a dark core, lit in <paramref name="glow"/> up to the wipe.</summary>
    public void PaintNeon(KaraokePiece piece, Vector2 origin, double scale, double opacity, double wipe, Vector4 glow)
    {
        if (!(opacity > 0.002)) return;
        Layered(opacity, () =>
        {
            var dc = _dc!;
            dc.Transform = Matrix3x2.CreateScale((float)scale) * Matrix3x2.CreateTranslation(origin);
            // A soft dark halo so the tubes read over a bright picture.
            if (piece.Halo is { } halo) FillMask(halo, new Vector4(0, 0, 0, (float)NeonHaloAlpha), Vector2.Zero);
            Wiped(piece, wipe, sungSide =>
            {
                if (!sungSide)
                {
                    Fill(piece.Fill, NeonCore);
                    if (piece.TubeUnsung is { } tube) Fill(tube, Vector4.One);
                    return;
                }
                if (piece.Glow is { } lit) FillMask(lit, glow, Vector2.Zero);
                Fill(piece.Fill, glow);
                if (piece.TubeSung is { } sungTube) Fill(sungTube, NeonLit);
            });
        });
    }

    /// <summary>
    /// Voice-lit's glow under <paramref name="piece"/>'s <paramref name="lit"/> words (the Mac's <c>drawVoiceGlow</c>, c34b460):
    /// each word's outline stroked <see cref="KaraokeVoiceLight.GlowWidth"/> wide and filled, blurred by the table's radius
    /// for its strength, in <paramref name="colour"/> at <see cref="KaraokeVoiceLight.SoftGlowOpacity"/>; a white core over
    /// it. Everything swept, fading out over <see cref="KaraokeVoiceLight.SweepSoftness"/> type sizes up to the sweep at
    /// <paramref name="wipe"/> (piece units), never ahead of it; past the line's end the wipe is a size on, so the last
    /// letter keeps its halo. Added to what is under it, so it only adds light; drawn before the letters, outside their
    /// layer. The letters are not touched. The blur steps through four levels (each baked once per word), each strength
    /// a blend of the two either side; the vibrato's ripple and shimmer are not drawn.
    /// </summary>
    public void PaintVoiceGlow(KaraokePiece piece, IReadOnlyList<(int Index, double Strength)> lit, Vector2 origin, double scale, double opacity,
                               double wipe, Vector4 colour)
    {
        if (piece.Outline is null || lit.Count == 0 || !(opacity > 0.002)) return;
        var size = piece.Size;
        var soft = (float)(size * KaraokeVoiceLight.SweepSoftness);
        // Left of the sweep is swept, or right of it for a right-to-left line.
        float sweep, from;
        if (piece.RightToLeft)
        {
            sweep = (float)Math.Max(wipe, piece.X0 - size);
            if (!(sweep < piece.X1 + 2 * size)) return;
            from = sweep + soft;
        }
        else
        {
            sweep = (float)Math.Min(wipe, piece.X1 + size);
            if (!(sweep > piece.X0 - 2 * size)) return;
            from = sweep - soft;
        }
        var dc = _dc!;
        var blend = dc.PrimitiveBlend;
        dc.PrimitiveBlend = PrimitiveBlend.Add;
        try
        {
            dc.Transform = Matrix3x2.CreateScale((float)scale) * Matrix3x2.CreateTranslation(origin);
            var glow = Fade(colour, from, sweep);
            var core = Fade(Vector4.One, from, sweep);
            foreach (var (span, strength) in lit)
            {
                if (span < 0 || span >= piece.Spans.Length || !(strength > 0.01)) continue;
                // Between the baked blur steps either side of this strength.
                var u = Math.Clamp(strength * 4 - 0.5, 0, 3);
                var low = (int)Math.Floor(u);
                var high = Math.Min(3, low + 1);
                var share = u - low;
                var alpha = KaraokeVoiceLight.SoftGlowOpacity(strength) * opacity;
                var lower = WordMasks(piece, span, low);
                if (lower.Glow is { } a) FillFaded(a, glow, alpha * (1 - share));
                if (share > 0 && WordMasks(piece, span, high).Glow is { } b) FillFaded(b, glow, alpha * share);
                if (lower.Core is { } c) FillFaded(c, core, KaraokeVoiceLight.CoreOpacity * strength * opacity);
            }
        }
        finally
        {
            dc.PrimitiveBlend = blend;
        }
    }

    /// <summary>Word <paramref name="span"/>'s glow and core baked at blur step <paramref name="step"/> (0–3), once.</summary>
    private (KaraokeMask? Glow, KaraokeMask? Core) WordMasks(KaraokePiece piece, int span, int step)
    {
        if (!piece.VoiceMasks.TryGetValue((span, step), out var masks))
        {
            masks = BakeWord(piece, span, (step + 0.5) / 4);
            piece.VoiceMasks[(span, step)] = masks;
        }
        return masks;
    }

    private readonly Dictionary<Vector4, ID2D1LinearGradientBrush> _fades = [];

    /// <summary><paramref name="colour"/> whole at <paramref name="from"/>, clear at <paramref name="to"/> (piece units, along x).</summary>
    private ID2D1LinearGradientBrush Fade(Vector4 colour, float from, float to)
    {
        colour.W = 1;
        if (!_fades.TryGetValue(colour, out var brush))
        {
            if (_fades.Count > 16) DropFades();
            GradientStop[] stops =
            [
                new(0, new Color4(colour.X, colour.Y, colour.Z, 1)), new(1, new Color4(colour.X, colour.Y, colour.Z, 0)),
            ];
            using var collection = _dc!.CreateGradientStopCollection(stops, Gamma.StandardRgb, ExtendMode.Clamp);
            brush = _dc.CreateLinearGradientBrush(new LinearGradientBrushProperties(Vector2.Zero, Vector2.UnitX), collection);
            _fades[colour] = brush;
        }
        brush.StartPoint = new Vector2(from, 0);
        brush.EndPoint = new Vector2(to, 0);
        return brush;
    }

    private void DropFades()
    {
        foreach (var brush in _fades.Values) brush.Dispose();
        _fades.Clear();
    }

    /// <summary>An alpha mask filled with <paramref name="brush"/> at <paramref name="opacity"/>.</summary>
    private void FillFaded(KaraokeMask mask, ID2D1LinearGradientBrush brush, double opacity)
    {
        if (!(opacity > 0.001)) return;
        var dc = _dc!;
        var size = mask.Bitmap.PixelSize;
        var at = mask.Origin;
        var mode = dc.AntialiasMode;
        dc.AntialiasMode = AntialiasMode.Aliased;
        brush.Opacity = (float)Math.Clamp(opacity, 0, 1);
        dc.FillOpacityMask(mask.Bitmap, brush, new Vortice.RawRectF(at.X, at.Y, at.X + size.Width, at.Y + size.Height), null);
        dc.AntialiasMode = mode;
    }

    /// <summary>Word <paramref name="span"/>'s glow at <paramref name="level"/> and its core, baked from its letters alone.</summary>
    private (KaraokeMask? Glow, KaraokeMask? Core) BakeWord(KaraokePiece piece, int span, double level)
    {
        var word = piece.Spans[span];
        using var factory = _dc!.Factory;
        using var box = factory.CreateRectangleGeometry(new Vortice.RawRectF((float)word.Left, -1e5f, (float)word.Right, 1e5f));
        using var letters = factory.CreatePathGeometry();
        using (var sink = letters.Open())
        {
            piece.Outline!.CombineWithGeometry(box, CombineMode.Intersect, sink);
            sink.Close();
        }
        var bounds = letters.GetBounds();
        if (!(bounds.Right > bounds.Left) || !(bounds.Bottom > bounds.Top)) return (null, null);
        var em = (float)piece.Size;
        var radius = (float)KaraokeVoiceLight.GlowRadius(level);
        return (Bake(letters, bounds, em, [((float)KaraokeVoiceLight.GlowWidth, radius), (0f, radius)]),
                Bake(letters, bounds, em, [((float)KaraokeVoiceLight.CoreWidth, (float)KaraokeVoiceLight.CoreRadius)]));
    }

    /// <summary>The unsung side, then (when the wipe has reached the letters) the sung side, each clipped at the wipe.</summary>
    private void Wiped(KaraokePiece piece, double wipe, Action<bool> pass)
    {
        var dc = _dc!;
        var w = (float)Math.Clamp(wipe, -Far, Far);
        // Left of the wipe is sung, or right of it for a right-to-left line.
        var (leftSung, rightSung) = piece.RightToLeft ? (false, true) : (true, false);
        dc.PushAxisAlignedClip(new Vortice.RawRectF(w, -Far, Far, Far), AntialiasMode.Aliased);
        pass(rightSung);
        dc.PopAxisAlignedClip();
        var reached = piece.RightToLeft ? wipe < piece.Bounds.Right + piece.Size * 0.5 : wipe > piece.Bounds.Left - piece.Size * 0.5;
        if (!reached) return;
        dc.PushAxisAlignedClip(new Vortice.RawRectF(-Far, -Far, w, Far), AntialiasMode.Aliased);
        pass(leftSung);
        dc.PopAxisAlignedClip();
    }

    private void Fill(ID2D1GeometryRealization realization, Vector4 colour)
    {
        if (!(colour.W > 0.001f)) return;
        _brush!.Color = new Color4(colour.X, colour.Y, colour.Z, colour.W);
        _dc1!.DrawGeometryRealization(realization, _brush);
    }

    /// <summary>An alpha mask filled with <paramref name="colour"/>, its origin moved by <paramref name="offset"/>.</summary>
    public void FillMask(KaraokeMask mask, Vector4 colour, Vector2 offset)
    {
        if (!(colour.W > 0.001f)) return;
        var dc = _dc!;
        var size = mask.Bitmap.PixelSize;
        var at = mask.Origin + offset;
        var mode = dc.AntialiasMode;
        dc.AntialiasMode = AntialiasMode.Aliased;
        _brush!.Color = new Color4(colour.X, colour.Y, colour.Z, colour.W);
        dc.FillOpacityMask(mask.Bitmap, _brush, new Vortice.RawRectF(at.X, at.Y, at.X + size.Width, at.Y + size.Height), null);
        dc.AntialiasMode = mode;
    }

    /// <summary>Runs <paramref name="draw"/> in a layer at <paramref name="opacity"/> (none when whole).</summary>
    public void Layered(double opacity, Action draw)
    {
        var dc = _dc!;
        var layered = opacity < 0.999;
        if (layered)
        {
            var saved = dc.Transform;
            dc.Transform = Matrix3x2.Identity;
            var layer = new LayerParameters1
            {
                ContentBounds = new Vortice.RawRectF(-1e7f, -1e7f, 1e7f, 1e7f), Opacity = (float)Math.Clamp(opacity, 0, 1),
                MaskTransform = Matrix3x2.Identity, LayerOptions = LayerOptions1.None,
            };
            dc.PushLayer(ref layer, null);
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

    /// <summary>A plain circle or ring, for the countdown's badge.</summary>
    public void Disc(Vector2 centre, float radius, Vector4 colour, float ring = 0)
    {
        if (!(colour.W > 0.001f) || !(radius > 0)) return;
        _brush!.Color = new Color4(colour.X, colour.Y, colour.Z, colour.W);
        if (ring > 0) _dc!.DrawEllipse(new Ellipse(centre, radius, radius), _brush, ring);
        else _dc!.FillEllipse(new Ellipse(centre, radius, radius), _brush);
    }

    /// <summary>A rounded rectangle, for the title card's rule.</summary>
    public void RoundedRect(Vortice.RawRectF rect, float radius, Vector4 colour)
    {
        if (!(colour.W > 0.001f)) return;
        _brush!.Color = new Color4(colour.X, colour.Y, colour.Z, colour.W);
        var rounded = new RoundedRectangle(rect, radius, radius);
        _dc!.FillRoundedRectangle(ref rounded, _brush);
    }

    /// <summary>A rectangle filled with a vertical gradient (Band's band).</summary>
    public void VerticalGradient(Vortice.RawRectF rect, (float Position, Vector4 Colour)[] stops)
    {
        var dc = _dc!;
        var gradient = stops.Select(s => new GradientStop(s.Position, new Color4(s.Colour.X, s.Colour.Y, s.Colour.Z, s.Colour.W))).ToArray();
        using var collection = dc.CreateGradientStopCollection(gradient);
        using var brush = dc.CreateLinearGradientBrush(new LinearGradientBrushProperties(new Vector2(0, rect.Top), new Vector2(0, rect.Bottom)), collection);
        dc.FillRectangle(rect, brush);
    }

    /// <summary>A baked blurred disc (the badge's shadow, Neon's glowing ring) of <paramref name="radius"/>, cached by size.</summary>
    public KaraokeMask? DiscMask(float radius, float strokeWidth, float blur)
    {
        var key = (MathF.Round(radius), MathF.Round(strokeWidth * 10), MathF.Round(blur * 10));
        if (_discs.TryGetValue(key, out var found)) return found;
        if (_discs.Count > 16) DropDiscs();
        using var factory = _dc!.Factory;
        using var circle = factory.CreateEllipseGeometry(new Ellipse(Vector2.Zero, radius, radius));
        var made = Bake(circle, circle.GetBounds(), 1, [(strokeWidth, blur)]);
        _discs[key] = made;
        return made;
    }

    private readonly Dictionary<(float, float, float), KaraokeMask?> _discs = [];

    private void DropDiscs()
    {
        foreach (var mask in _discs.Values) mask?.Bitmap.Dispose();
        _discs.Clear();
    }

    public void Dispose()
    {
        DropDiscs();
        DropFades();
        _blurOut?.Dispose();
        _blurOut = null;
        _blur?.Dispose();
        _blur = null;
        _bake?.Dispose();
        _bake = null;
        _round?.Dispose();
        _round = null;
        _brush?.Dispose();
        _brush = null;
        _dc1?.Dispose();
        _dc1 = null;
        _dc = null;
    }
}
