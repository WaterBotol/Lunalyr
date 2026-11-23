// The per-letter parts of the seven action words added on 23 Nov 2026 (the Mac's WordActions/WordAction{Sunlight,Rush,
// Glitch,Sparkle,Free,Stretch}.swift, 6679e45 and a247717, Lunalyr's own lines, ported): each letter is drawn through its
// own transform, as the eighteen before them are, and their particles are drawn with the word in its layout pixels.
//
// Windows differences, all in how a frame is drawn rather than what moves:
// - SwiftUI's flat colour matrix (a glyph painted one colour at a share of its coverage) is the letter's region drawn in
//   that colour alone (Flat).
// - A gradient a letter is clipped to (Sunlight's sheen, Sparkle's light) is a layer with that gradient as its opacity.
// - Sunlight's rays and Rush's speed lines are drawn without their soft blur.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Motion;
using Vortice.Direct2D1;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions;

internal sealed partial class LivelyLetters
{
    /// <summary>
    /// A letter's region painted in <paramref name="colour"/> alone (its alpha the share of the letter's coverage), through
    /// <paramref name="local"/>: the Mac's flat colour matrix.
    /// </summary>
    private void Flat(in Glyph g, in Matrix3x2 local, Vector4 colour, float top = float.NegativeInfinity, float bottom = float.PositiveInfinity)
    {
        var a = colour.W * _opacity;
        if (!(a > 0.004f)) return;
        var l = Math.Max(g.SliceLeft, _clipLeft);
        var r = Math.Min(g.SliceRight, _clipRight);
        if (!(r > l)) return;
        _ink.DrawRegion(_dc!, local * _world, l, top, r, bottom, 0, 0, colour with { W = Math.Min(1, a) });
    }

    /// <summary>
    /// Draws what <paramref name="draw"/> draws through <paramref name="brush"/> as its opacity, in the label's space
    /// moved by <paramref name="local"/>, within <paramref name="bounds"/> (the Mac's <c>clipToLayer</c> with a gradient).
    /// </summary>
    private void Masked(ID2D1DeviceContext dc, ID2D1Brush brush, in Matrix3x2 local, Rect bounds, Action draw)
    {
        dc.Transform = local * _world;
        dc.PushLayer(new LayerParameters1
        {
            ContentBounds = new Vortice.RawRectF(bounds.Left, bounds.Top, bounds.Right, bounds.Bottom),
            MaskTransform = Matrix3x2.Identity, MaskAntialiasMode = AntialiasMode.PerPrimitive, Opacity = 1,
            OpacityBrush = brush, LayerOptions = LayerOptions1.None,
        }, null!);
        try
        {
            draw();
        }
        finally
        {
            dc.Transform = local * _world;
            dc.PopLayer();
        }
    }

    // ---- Sunlight and Moonlight ----

    private bool Cool => _s.Action == WordAction.Moonlight;

    /// <summary>The tint the letters warm (or cool) to, and the sheen's brighter core.</summary>
    private static (Vector4 Tint, Vector4 Sheen) SunInk(bool cool) => cool
        ? (new Vector4(0.80f, 0.88f, 1.0f, 1), new Vector4(0.95f, 0.98f, 1.0f, 1))
        : (new Vector4(1.0f, 0.84f, 0.5f, 1), new Vector4(1.0f, 0.97f, 0.86f, 1));

    /// <summary>
    /// A letter: drawn, then washed in the warm (cool) tint where the sheen has passed, and lit by the sheen's band
    /// itself, a slanted soft stripe across the whole word, so it crosses each letter smoothly.
    /// </summary>
    private void SunlightGlyph(ID2D1DeviceContext dc, in Glyph g, Rect word)
    {
        var s = _s;
        double t = s.T, d = s.Duration, a = s.Intensity, size = s.Size;
        Slice(g, Matrix3x2.Identity);
        var lit = LivelyAction.SunLit(t, d);
        if (!(lit > 0.002)) return;
        var sweep = LivelyAction.SunSweep(t);
        var (tint, sheen) = SunInk(Cool);
        // Behind the sheen: the letter keeps a warm wash until the light fades.
        var passed = LivelyAction.Ss((sweep - g.Along) / 0.3);
        var wash = Math.Min(0.65, 0.62 * passed * lit * a);
        if (wash > 0.004) Flat(g, Matrix3x2.Identity, tint with { W = (float)wash });
        // The sheen: a soft slanted band, brightest at its centre.
        var x = word.Left + word.Width * (float)sweep;
        var band = (float)Math.Max(size * 0.45, word.Width * 0.16);
        if (!(x + band > g.Left) || !(x - band < g.Right)) return;
        var slant = band * 0.45f;
        var mid = word.Top + word.Height / 2;
        _sheen!.StartPoint = new Vector2(x - band, mid + slant);
        _sheen.EndPoint = new Vector2(x + band, mid - slant);
        var alpha = (float)Math.Min(0.97, 0.97 * a * LivelyAction.Ss(lit / 0.4));
        var glyph = g;
        var bounds = new Rect(g.Left - (float)(size * 0.2), _letters.Top - (float)(size * 0.3),
                              g.Width + (float)(size * 0.4), _letters.Bottom - _letters.Top + (float)(size * 0.6));
        Masked(dc, _sheen, Matrix3x2.Identity, bounds, () => Flat(glyph, Matrix3x2.Identity, sheen with { W = alpha }));
    }

    /// <summary>
    /// Sunlight: soft warm rays fanning up from behind the word, each growing as the sheen passes its side and fading with
    /// the light. Moonlight: none (a halo round the word read as the dropped glow).
    /// </summary>
    private void SunRays(ID2D1DeviceContext dc, Rect word)
    {
        var s = _s;
        double t = s.T, d = s.Duration, a = s.Intensity, size = s.Size;
        var seed = s.Seed;
        var lit = LivelyAction.SunLit(t, d);
        if (!(lit > 0.004) || Cool) return;
        var centre = new Vector2(word.Left + word.Width / 2, word.Top + word.Height / 2 + word.Height * 0.2f);
        var sweep = LivelyAction.SunSweep(t);
        var gold = new Color4(1, 0.8f, 0.42f, 0);
        double halfWidth = word.Width * 0.5, halfHeight = word.Height * 0.5;
        dc.Transform = _world;
        using var factory = dc.Factory;
        const int count = 7;
        for (var k = 0; k < count; k++)
        {
            var u = (k + 0.5) / count;
            var grown = LivelyAction.Ss((sweep - u + 0.15) / 0.35);
            var strength = grown * lit * a * (0.75 + 0.25 * LivelyAction.Rnd(seed, k, 1));
            if (!(strength > 0.01)) continue;
            // Up from the left to up from the right; swaying a touch.
            var angle = -Math.PI * (0.9 - 0.8 * u) + 0.035 * Math.Sin(1.3 * t + k * 1.7);
            var reach = 0.35 + 0.65 * LivelyAction.Ss5(grown);
            var outX = (halfWidth + size * (1.1 + 0.55 * LivelyAction.Rnd(seed, k, 2))) * reach;
            var outY = (halfHeight + size * (1.0 + 0.45 * LivelyAction.Rnd(seed, k, 3))) * reach;
            double inX = halfWidth * 0.3, inY = halfHeight * 0.3;
            Vector2 Point(double at, double rx, double ry) =>
                new(centre.X + (float)(rx * Math.Cos(at)), centre.Y + (float)(ry * Math.Sin(at)));
            const double baseWidth = 0.03;
            var tip = 0.085 + 0.03 * LivelyAction.Rnd(seed, k, 4);
            using var beam = factory.CreatePathGeometry();
            using (var sink = beam.Open())
            {
                sink.BeginFigure(Point(angle - baseWidth, inX, inY), FigureBegin.Filled);
                sink.AddLine(Point(angle - tip, outX, outY));
                sink.AddLine(Point(angle + tip, outX, outY));
                sink.AddLine(Point(angle + baseWidth, inX, inY));
                sink.EndFigure(FigureEnd.Closed);
                sink.Close();
            }
            // SwiftUI's radial gradient from the inner radius to the end: 0.75, 0.32, then clear.
            var end = (float)Math.Max(outX, outY);
            var start = (float)Math.Min(inX, inY) / Math.Max(1e-3f, end);
            var o = (float)strength * _opacity;
            var stops = new[]
            {
                new GradientStop { Position = 0, Color = new Color4(1, 0.8f, 0.42f, 0.75f * o) },
                new GradientStop { Position = start, Color = new Color4(1, 0.8f, 0.42f, 0.75f * o) },
                new GradientStop { Position = start + (1 - start) / 2, Color = new Color4(1, 0.8f, 0.42f, 0.32f * o) },
                new GradientStop { Position = 1, Color = gold },
            };
            using var collection = dc.CreateGradientStopCollection(stops);
            using var brush = dc.CreateRadialGradientBrush(new RadialGradientBrushProperties
            {
                Center = centre, GradientOriginOffset = Vector2.Zero, RadiusX = end, RadiusY = end,
            }, collection);
            dc.FillGeometry(beam, brush);
        }
    }

    /// <summary>Sunlight: a few warm motes drifting up through the light.</summary>
    private void SunMotes(ID2D1DeviceContext dc, Rect word)
    {
        if (Cool) return;
        var s = _s;
        double t = s.T, d = s.Duration, a = s.Intensity, size = s.Size;
        var seed = s.Seed;
        var lit = LivelyAction.SunLit(t, d);
        if (!(lit > 0.01)) return;
        dc.Transform = _world;
        for (var k = 0; k < 8; k++)
        {
            var born = 0.25 + LivelyAction.Rnd(seed, k, 5) * Math.Max(0.2, d - 1.4);
            var p = (t - born) / 1.1;
            if (!(p > 0) || !(p < 1)) continue;
            var x = word.Left + word.Width * (float)LivelyAction.Rnd(seed, k, 6) + (float)(size * 0.08 * Math.Sin(p * 4 + k));
            var y = word.Top + word.Height * (float)(0.3 * LivelyAction.Rnd(seed, k, 7)) - (float)(size * 0.5 * p);
            var r = (float)(size * (0.018 + 0.016 * LivelyAction.Rnd(seed, k, 8)));
            var alpha = Math.Sin(Math.PI * p) * lit * a;
            SetBrush(new Vector4(1, 0.85f, 0.5f, (float)(0.18 * alpha)));
            dc.FillEllipse(new Ellipse(new Vector2(x, y), r * 2.5f, r * 2.5f), _brush!);
            SetBrush(new Vector4(1, 0.95f, 0.8f, (float)(0.85 * alpha)));
            dc.FillEllipse(new Ellipse(new Vector2(x, y), r, r), _brush!);
        }
    }

    // ---- Rush ----

    /// <summary>
    /// Rush's per-letter part: each letter slants forward with the speed (sheared, the foot swept back), and the word
    /// squeezes toward its front as it brakes, then spreads out again on the way home.
    /// </summary>
    private void RushGlyph(in Glyph g, Rect word)
    {
        var s = _s;
        double t = s.T, d = s.Duration, a = s.Intensity, size = s.Size;
        var r = LivelyAction.Rest(t, d);
        var fast = LivelyAction.RushFast(t - 0.03 * (1 - g.Along), d);
        var pressing = LivelyAction.Ss((t - 0.3) / 0.3) * (1 - LivelyAction.Ss((t - (d - 0.66)) / 0.45));
        var shear = a * (0.26 * fast + 0.09 * pressing) * r;
        // The bunch: the word squeezes toward its front edge, each letter drawn narrower and moved toward the front by the
        // same share, so the spacing closes without letters running into each other and nothing passes the trailing edge.
        // A long word squeezes by at most ~0.6 em.
        var bunch = LivelyAction.RushBunch(t, d);
        var cap = 0.6 * size / Math.Max(1, word.Width);
        var squeeze = Math.Min(0.15 * a, cap) * bunch * r;
        var toFront = word.Right - g.MidX;
        // On launch the rear letters trail a hair behind the front one.
        var lagTravel = LivelyAction.RushTravel(t - 0.04 * (1 - g.Along), d) - LivelyAction.RushTravel(t, d);
        var trail = LivelyAction.Soft(0.3 * lagTravel, 0.06) * size;
        var dx = squeeze * toFront + a * trail * r;
        if (!(Math.Abs(dx) > 0.01) && !(shear > 0.001) && !(Math.Abs(squeeze) > 0.0005))
        {
            Slice(g, Matrix3x2.Identity);
            return;
        }
        // x' = x − shear·(y − top): the letter leans forward with its top still and its foot swept back, so it never
        // reaches past the word's trailing edge.
        var k = (float)shear;
        var top = _letters.Top;
        var lean = new Matrix3x2(1, 0, -k, 1, k * top, 0);
        var mid = g.MidX;
        Slice(g, lean * Matrix3x2.CreateTranslation(-mid, 0) * Matrix3x2.CreateScale((float)(1 - squeeze), 1)
                 * Matrix3x2.CreateTranslation(mid + (float)dx, 0));
    }

    /// <summary>Soft horizontal speed lines streaming off the word's trailing side, sliding away behind it like air rushing past.</summary>
    private void SpeedLines(ID2D1DeviceContext dc, Rect word)
    {
        var s = _s;
        double t = s.T, d = s.Duration, a = s.Intensity, size = s.Size;
        var seed = s.Seed;
        var strength = LivelyAction.RushStreak(t, d) * a;
        if (!(strength > 0.004)) return;
        var fast = LivelyAction.RushFast(t, d);
        var ink = new Color4(s.Glow.X, s.Glow.Y, s.Glow.Z, 0);
        var tail = word.Left + size * 0.12;
        dc.Transform = _world;
        const int count = 7;
        for (var k = 0; k < count; k++)
        {
            var u = (k + 0.5) / count;
            var jitter = 0.12 * (LivelyAction.Rnd(seed, k, 21) - 0.5);
            var y = (float)(word.Top + word.Height * (0.16 + 0.68 * u + jitter));
            // Each line slides back from the tail and fades, then comes again.
            var rate = 1.6 + 0.9 * LivelyAction.Rnd(seed, k, 22);
            var cycle = (t * rate + LivelyAction.Rnd(seed, k, 23)) % 1;
            var life = Math.Sin(Math.PI * cycle);
            var longer = 0.45 + 0.75 * LivelyAction.Rnd(seed, k, 24);
            var length = size * longer * (0.55 + 0.45 * fast) * (0.5 + 0.5 * a);
            var right = tail - size * 0.55 * cycle;
            var left = Math.Max(word.Left - size * 1.7, right - length);
            if (!(right - left > 1)) continue;
            var alpha = strength * life * (0.6 + 0.35 * LivelyAction.Rnd(seed, k, 25)) * (0.75 + 0.25 * fast);
            if (!(alpha > 0.01)) continue;
            var width = (float)Math.Max(1, size * (0.03 + 0.03 * LivelyAction.Rnd(seed, k, 26)));
            var stops = new[]
            {
                new GradientStop { Position = 0, Color = ink },
                new GradientStop { Position = 1, Color = new Color4(ink.R, ink.G, ink.B, (float)(0.85 * alpha) * _opacity) },
            };
            using var collection = dc.CreateGradientStopCollection(stops);
            using var brush = dc.CreateLinearGradientBrush(new LinearGradientBrushProperties
            {
                StartPoint = new Vector2((float)left, y), EndPoint = new Vector2((float)right, y),
            }, collection);
            dc.DrawLine(new Vector2((float)left, y), new Vector2((float)right, y), brush, width, _round);
        }
    }

    // ---- Glitch ----

    /// <summary>Bands across the word in a burst step.</summary>
    private const int GlitchBandCount = 5;

    /// <summary>
    /// A burst step's bands, top to bottom (y across the whole word, so every letter is cut the same, and how far each
    /// jumps): five, with jittered edges; one pushed well sideways, maybe one or two more nudged, the rest left in place
    /// (on a burst's last step all stay). A pure function of the step.
    /// </summary>
    private (float Top, float Bottom, float Shift)[] GlitchBands(int step, double strength, Rect word, bool settling)
    {
        var s = _s;
        var seed = s.Seed;
        var far = word.Height * 4 + (float)s.Size * 4;
        Span<float> edges = stackalloc float[GlitchBandCount + 1];
        edges[0] = word.Top - far;
        for (var j = 1; j < GlitchBandCount; j++)
        {
            var jitter = 0.8 * (LivelyAction.Rnd(seed, step, 10 + j) - 0.5);
            edges[j] = word.Top + word.Height * (float)((j + jitter) / GlitchBandCount);
        }
        edges[GlitchBandCount] = word.Bottom + far;
        var forced = (int)(LivelyAction.Rnd(seed, step, 30) * GlitchBandCount) % GlitchBandCount;
        var bands = new (float, float, float)[GlitchBandCount];
        for (var j = 0; j < GlitchBandCount; j++)
        {
            var big = j == forced;
            var moved = !settling && (big || LivelyAction.Rnd(seed, step, 20 + j) < 0.3);
            var shift = 0.0;
            if (moved)
            {
                var r = LivelyAction.Rnd(seed, step, 50 + j);
                var side = LivelyAction.Rnd(seed, step, 40 + j) < 0.5 ? -1 : 1;
                var ems = big ? 0.12 + 0.16 * r : 0.03 + 0.07 * r;
                shift = side * ems * s.Intensity * strength * s.Size;
            }
            bands[j] = (edges[j], edges[j + 1], (float)shift);
        }
        return bands;
    }

    /// <summary>The part of a letter between <paramref name="top"/> and <paramref name="bottom"/>, moved <paramref name="shift"/> sideways, with a red ghost <paramref name="split"/> to one side and a cyan one to the other.</summary>
    private void GlitchPiece(in Glyph g, float top, float bottom, float shift, float split, float ghost)
    {
        if (ghost > 0.004f && split != 0)
        {
            Flat(g, Matrix3x2.CreateTranslation(shift - split, 0), new Vector4(1.0f, 0.16f, 0.3f, ghost), top, bottom);
            Flat(g, Matrix3x2.CreateTranslation(shift + split, 0), new Vector4(0.12f, 0.9f, 1.0f, ghost), top, bottom);
        }
        Slice(g, Matrix3x2.CreateTranslation(shift, 0), 1, default, top, bottom);
    }

    /// <summary>
    /// Glitch's per-letter part: outside a burst the letter as it is; in a burst step, cut into the step's bands, the moved
    /// ones drawn shifted with a strong colour split, the still ones with a faint one.
    /// </summary>
    private void GlitchGlyph(in Glyph g, Rect word)
    {
        var s = _s;
        double t = s.T, d = s.Duration, a = s.Intensity, size = s.Size;
        if (!(a > 0.001) || LivelyAction.GlitchBurst(t, d) is not { } burst)
        {
            Slice(g, Matrix3x2.Identity);
            return;
        }
        var step = LivelyAction.GlitchStep(t);
        var strength = burst.Strength;
        var settling = LivelyAction.GlitchLastStep(step, d);
        var bands = GlitchBands(step, strength, word, settling);
        var side = LivelyAction.Rnd(s.Seed, step, 60) < 0.5 ? -1.0 : 1.0;
        var strongSplit = (float)(side * 0.045 * a * strength * size);
        var faintSplit = (float)(side * (settling ? 0.035 : 0.02) * a * strength * size);
        var strongGhost = (float)Math.Min(0.85, 0.85 * a * strength);
        var faintGhost = (float)Math.Min(0.6, (settling ? 0.6 : 0.45) * a * strength);
        // The bands left in place, each run of them as one region (no seams between them).
        var j = 0;
        while (j < bands.Length)
        {
            if (bands[j].Shift != 0)
            {
                GlitchPiece(g, bands[j].Top, bands[j].Bottom, bands[j].Shift, strongSplit, strongGhost);
                j++;
                continue;
            }
            var top = bands[j].Top;
            while (j < bands.Length && bands[j].Shift == 0) j++;
            GlitchPiece(g, top, bands[j - 1].Bottom, 0, faintSplit, faintGhost);
        }
    }

    // ---- Sparkle ----

    /// <summary>Where a twinkle sits on its letter: over the upper part, a little off its middle.</summary>
    private Vector2 TwinklePoint(in SparkleTwinkle twinkle, Rect letter)
    {
        var fx = 0.2 + 0.6 * LivelyAction.Rnd(_s.Seed, twinkle.Key, 51);
        var fy = 0.14 + 0.28 * LivelyAction.Rnd(_s.Seed, twinkle.Key, 52);
        return new Vector2(letter.Left + letter.Width * (float)fx, letter.Top + letter.Height * (float)fy);
    }

    private Rect LetterRect(in Glyph g) => new(g.Left, _letters.Top, g.Width, _letters.Bottom - _letters.Top);

    /// <summary>
    /// Sparkle's per-letter part: as its glint fires, the letter pops a hair and lights up, warm white round the point
    /// where its twinkle sits (the top of the letter for a letter without one), fading across the rest of it, and is back
    /// to its ink a third of a second on.
    /// </summary>
    private void SparkleGlyph(ID2D1DeviceContext dc, in Glyph g)
    {
        var s = _s;
        double t = s.T, d = s.Duration, a = s.Intensity, size = s.Size;
        var glint = LivelyAction.SparkleGlint(t, g.Index, _count, s.Seed, d);
        if (!(glint > 0.003))
        {
            Slice(g, Matrix3x2.Identity);
            return;
        }
        var rect = LetterRect(g);
        var pop = (float)(1 + 0.05 * a * glint);
        var popped = Matrix3x2.CreateScale(pop, pop, new Vector2(g.MidX, rect.Bottom));
        Slice(g, popped);
        // The light: from the twinkle's point, if this letter has one now.
        var point = new Vector2(g.MidX, rect.Top + rect.Height * 0.3f);
        var best = 0.0;
        foreach (var twinkle in LivelyAction.SparkleTwinkles(_count, s.Seed, d))
        {
            if (twinkle.Letter != g.Index) continue;
            var near = LivelyAction.GlintCurve(t - twinkle.At);
            if (near > best)
            {
                best = near;
                point = TwinklePoint(twinkle, rect);
            }
        }
        var spread = Math.Max(rect.Width, rect.Height) * 0.8f + (float)(size * 0.1);
        var alpha = (float)Math.Min(1, 1.05 * glint * (0.35 + 0.65 * a));
        _glint!.Center = point;
        _glint.RadiusX = spread;
        _glint.RadiusY = spread;
        var glyph = g;
        var grow = (float)(size * 0.2);
        var bounds = new Rect(rect.Left - grow, rect.Top - grow, rect.Width + 2 * grow, rect.Height + 2 * grow);
        Masked(dc, _glint, popped, bounds, () => Flat(glyph, popped, new Vector4(1.0f, 0.93f, 0.72f, alpha)));
    }

    /// <summary>Drawn in front of the letters, once per word: the twinkles, each over the upper part of its letter, with a tiny companion beside some.</summary>
    private void Twinkles(ID2D1DeviceContext dc, int drawn, Rect word)
    {
        var s = _s;
        double t = s.T, d = s.Duration, a = s.Intensity, size = s.Size;
        var seed = s.Seed;
        if (!(t > 0) || !(t < d) || _count <= 0) return;
        var grow = 0.45 + 0.55 * a;
        var reach = Math.Min(1, 0.4 + 0.6 * a);
        foreach (var twinkle in LivelyAction.SparkleTwinkles(_count, seed, d))
        {
            var p = (t - twinkle.At) / LivelyAction.TwinkleLife;
            if (!(p > -0.2) || !(p < 1.3)) continue;
            // The letter's box: its own, or (a word set letter by letter) its share of the word's estimated width.
            var rect = new Rect(word.Left + word.Width / _count * twinkle.Letter, word.Top, word.Width / _count, word.Height);
            for (var i = 0; i < drawn; i++)
                if (_glyphs[i].Index == twinkle.Letter) { rect = LetterRect(_glyphs[i]); break; }
            var key = twinkle.Key;
            var centre = TwinklePoint(twinkle, rect);
            var radius = size * (0.3 + 0.12 * LivelyAction.Rnd(seed, key, 53)) * twinkle.Scale * grow;
            var turn0 = -15 + 30 * LivelyAction.Rnd(seed, key, 54);
            DrawTwinkle(dc, centre, radius, turn0, p, reach);
            // A tiny companion just after it, up and to one side.
            if (!(LivelyAction.Rnd(seed, key, 55) < 0.65)) continue;
            var side = LivelyAction.Rnd(seed, key, 56) < 0.5 ? -1 : 1;
            var ox = side * size * (0.22 + 0.1 * LivelyAction.Rnd(seed, key, 57));
            var oy = -size * (0.1 + 0.12 * LivelyAction.Rnd(seed, key, 58));
            var b = (t - twinkle.At - 0.1) / (0.8 * LivelyAction.TwinkleLife);
            DrawTwinkle(dc, centre + new Vector2((float)ox, (float)oy), radius * 0.42, -turn0, b, reach * 0.9);
        }
    }

    /// <summary>
    /// One twinkle <paramref name="p"/> of the way through its life (0…1): a crisp four-point glint (the upright points a
    /// little longer), a small diagonal cross and a soft core, white with a faint warm edge so it reads on a light tile or
    /// light ink too. It pops in a touch past its size, holds, turns ~25°, and shrinks out.
    /// </summary>
    private void DrawTwinkle(ID2D1DeviceContext dc, Vector2 centre, double radius, double turn0, double p, double alpha)
    {
        if (!(p > 0) || !(p < 1) || !(radius > 0.5)) return;
        var pop = LivelyAction.EaseOutBack(LivelyAction.Clamp01(p / 0.17), 2.4);
        var breathe = 1 + 0.06 * Math.Sin(2 * Math.PI * 2.6 * p) * LivelyAction.Bump(p - 0.15, 0.45);
        var shrink = 1 - LivelyAction.Ss((p - 0.45) / 0.55);
        var scale = Math.Max(0, pop * breathe * shrink);
        var fade = LivelyAction.Ss(p / 0.05) * (1 - LivelyAction.Ss((p - 0.82) / 0.18));
        var opacity = (float)(alpha * fade);
        var r = (float)(radius * scale);
        if (!(r > 0.3f) || !(opacity > 0.005f)) return;
        var turn = turn0 + 25 * LivelyAction.EaseOutCubic(p);
        var frame = Matrix3x2.CreateRotation((float)(turn * Math.PI / 180)) * Matrix3x2.CreateTranslation(centre) * _world;
        var warmWhite = new Vector4(1, 0.97f, 0.88f, 1);
        // The soft core.
        var core = r * 0.62f;
        var stops = new[]
        {
            new GradientStop { Position = 0, Color = new Color4(warmWhite.X, warmWhite.Y, warmWhite.Z, 0.75f * opacity * _opacity) },
            new GradientStop { Position = 1, Color = new Color4(warmWhite.X, warmWhite.Y, warmWhite.Z, 0) },
        };
        dc.Transform = frame;
        using (var collection = dc.CreateGradientStopCollection(stops))
        using (var soft = dc.CreateRadialGradientBrush(new RadialGradientBrushProperties
               {
                   Center = Vector2.Zero, GradientOriginOffset = Vector2.Zero, RadiusX = core, RadiusY = core,
               }, collection))
        {
            dc.FillEllipse(new Ellipse(Vector2.Zero, core, core), soft);
        }
        using var factory = dc.Factory;
        // The small diagonal cross.
        using (var small = GlintStar(factory, r * 0.4f, r * 0.4f, r * 0.06f))
        {
            dc.Transform = Matrix3x2.CreateRotation(MathF.PI / 4) * frame;
            SetBrush(warmWhite with { W = 0.7f * opacity });
            dc.FillGeometry(small, _brush!);
        }
        // The four-point glint, edged.
        using var star = GlintStar(factory, r, r * 0.72f, r * 0.12f);
        dc.Transform = frame;
        SetBrush(new Vector4(0.5f, 0.27f, 0.06f, 0.45f * opacity));
        dc.DrawGeometry(star, _brush!, Math.Max(0.6f, r * 0.06f), _round);
        SetBrush(new Vector4(1, 1, 1, opacity));
        dc.FillGeometry(star, _brush!);
    }

    /// <summary>
    /// A four-point star round the origin: slender points <paramref name="tall"/> up and down, <paramref name="wide"/>
    /// left and right, flaring into a small waist (<paramref name="waist"/> out along each diagonal) at the middle.
    /// </summary>
    private static ID2D1PathGeometry GlintStar(ID2D1Factory factory, float tall, float wide, float waist)
    {
        var k = waist;
        ReadOnlySpan<Vector2> tips = [new(0, -tall), new(wide, 0), new(0, tall), new(-wide, 0)];
        ReadOnlySpan<Vector2> waists = [new(k, -k), new(k, k), new(-k, k), new(-k, -k)];
        var path = factory.CreatePathGeometry();
        using var sink = path.Open();
        sink.BeginFigure(tips[0], FigureBegin.Filled);
        for (var n = 0; n < 4; n++)
        {
            Vector2 tip = tips[n], next = tips[(n + 1) % 4], w = waists[n];
            // Along the arm, bowed in towards its axis, to the waist; then out along the next arm.
            sink.AddQuadraticBezier(new QuadraticBezierSegment { Point1 = tip * 0.3f + w * 0.35f, Point2 = w });
            sink.AddQuadraticBezier(new QuadraticBezierSegment { Point1 = next * 0.3f + w * 0.35f, Point2 = next });
        }
        sink.EndFigure(FigureEnd.Closed);
        sink.Close();
        return path;
    }

    // ---- Free ----

    /// <summary>
    /// Free's per-letter part: the last letters fly off and come home (a faint ghost keeps each one's place while it is
    /// gone, a short trail of afterimages follows it while it moves fast); the others stay where they are.
    /// </summary>
    private void FreeGlyph(in Glyph g, Rect word)
    {
        var s = _s;
        double t = s.T, d = s.Duration, a = s.Intensity, size = s.Size;
        var count = _count;
        var m = LivelyAction.FreeFlyers(count);
        var r = count - 1 - g.Index;
        if (r < 0 || r >= m || !(t > 0) || !(t < d))
        {
            Slice(g, Matrix3x2.Identity);
            return;
        }
        var f = LivelyAction.Flight(t, r, m, d, s.Seed);
        if (!(f.Away > 0.0005) && !(Math.Abs(f.Dx) > 0.0005) && !(Math.Abs(f.Dy) > 0.0005))
        {
            Slice(g, Matrix3x2.Identity);
            return;
        }
        // A word of one glyph (a single CJK character) flies whole: less far.
        var span = count == 1 ? 0.6 : 1;
        // Out past the word's own end (the right for left-to-right text).
        var outward = g.MidX >= word.Left + word.Width / 2 ? 1 : -1;
        // Its place, faintly, while it is away.
        var ghost = 0.16 * f.Away * a;
        if (ghost > 0.004) Slice(g, Matrix3x2.Identity, (float)ghost);
        var mid = new Vector2(g.MidX, (_letters.Top + _letters.Bottom) / 2);
        var flap = Math.Sin(2 * Math.PI * 3.2 * t);
        var beat = 0.16 * a * f.Flap * flap * flap;
        var glyph = g;
        // The letter drawn where flight p puts it.
        void Place(in FreeFlight p, double opacity)
        {
            var shrink = 1 - (1 - p.Scale) * a;
            Slice(glyph, Xf(outward * p.Dx * a * span * size, p.Dy * a * span * size, shrink * (1 - beat), shrink * (1 + 0.3 * beat),
                            outward * p.Deg * a, mid), (float)opacity);
        }
        // While it moves fast (the take-off, the drop home): a short trail of fading afterimages, where it was a few frames ago.
        var settleOut = LivelyAction.Ss((d - t) / 0.3);
        for (var k = 1; k <= 3; k++)
        {
            var back = LivelyAction.Flight(t - 0.035 * k, r, m, d, s.Seed);
            double ddx = f.Dx - back.Dx, ddy = f.Dy - back.Dy;
            var fast = Math.Min(1, Math.Sqrt(ddx * ddx + ddy * ddy) / 0.2);
            var alpha = 0.3 * a * settleOut * fast * (1 - k / 4.0);
            if (alpha > 0.004) Place(back, alpha);
        }
        Place(f, 1 - 0.2 * f.Away * a);
    }

    // ---- Stretch ----

    /// <summary>
    /// Stretch's per-letter part: the whole word's widen undone on each letter, which is set at its own share of the
    /// widened word instead (outer letters a beat behind the inner ones, so it reads as elastic); the letters themselves
    /// widen only 10 %: mostly the gaps open.
    /// </summary>
    private void StretchGlyph(in Glyph g, Rect word)
    {
        var s = _s;
        double t = s.T, d = s.Duration, a = s.Intensity;
        var count = _count;
        if (count <= 1)
        {
            Slice(g, Matrix3x2.Identity);
            return;
        }
        var half = (count - 1) / 2.0;
        var place = g.Index - half;
        var lag = 0.06 * Math.Min(1, Math.Abs(place) / half);
        var open = LivelyAction.StretchOpen(t - lag, d);
        // The whole word is widened by `widen` about its centre: undo it, and set the letter where its own (lagging) widen puts it.
        var widen = 1 + LivelyAction.StretchWiden(LivelyAction.StretchOpen(t, d), a);
        var own = 1 + LivelyAction.StretchWiden(open, a);
        var offset = g.MidX - (word.Left + word.Width / 2);
        var dx = offset * own / widen - offset;
        var sx = (1 + LivelyAction.StretchLetter(open, a)) / widen;
        Slice(g, Xf(dx, 0, sx, 1, 0, new Vector2(g.MidX, _letters.Baseline)));
    }
}
