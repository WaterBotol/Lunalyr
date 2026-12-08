// Text messages' picture cards' pictures (the Mac's MessageCardArt.swift, Test Build 199's b937280 and after): Lunalyr's
// own code (git blame -w -M -C finds no line from the Verso import), ported as it is in Direct2D, without the Mac's
// views from above (the owner's "Drop the aerials": no place, sea, drive or flight card on Windows). Each picture is drawn
// at MessageCardArt's reference size (506.5 by 215.5 points) scaled to its bubble, and is a function of t, its own clock
// (MessageCard.Clock). SwiftUI's blur radius r is a Gaussian standard deviation of r / 2, as everywhere in the port; its
// fonts are Segoe UI Variable's (SF Rounded's digits are Segoe's), and its SF Symbols Segoe Fluent Icons'.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Motion;
using Vortice.Direct2D1;
using Vortice.DirectWrite;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions.Stage;

/// <summary>Draws a card's picture into the device context's target. One per painter; all calls on the render thread.</summary>
internal sealed class MessageCardScene : IDisposable
{
    /// <summary>The Mac's <c>MessageCardArt.reference</c>: the size every picture is drawn at, then scaled.</summary>
    public const float W = 506.5f, H = 215.5f;

    private readonly ID2D1DeviceContext _dc;
    private readonly IDWriteFactory _dwrite;
    private readonly ID2D1Factory _factory;
    private readonly ID2D1SolidColorBrush _brush;
    private readonly ID2D1StrokeStyle _round;
    private readonly Dictionary<(string Family, FontWeight Weight, float Size), IDWriteTextFormat> _formats = [];
    private Matrix3x2 _base = Matrix3x2.Identity;
    private float _k = 1;

    public MessageCardScene(ID2D1DeviceContext dc, IDWriteFactory dwrite)
    {
        _dc = dc;
        _dwrite = dwrite;
        _factory = dc.Factory;
        _brush = dc.CreateSolidColorBrush(new Color4(1, 1, 1, 1));
        _round = _factory.CreateStrokeStyle(new StrokeStyleProperties
        {
            StartCap = CapStyle.Round, EndCap = CapStyle.Round, DashCap = CapStyle.Round, LineJoin = LineJoin.Round,
        });
    }

    public void Dispose()
    {
        foreach (var format in _formats.Values) format.Dispose();
        _formats.Clear();
        _round.Dispose();
        _brush.Dispose();
        _factory.Dispose();
    }

    /// <summary>
    /// Draws <paramref name="kind"/>'s picture at <paramref name="t"/>, <paramref name="scale"/> pixels a reference point,
    /// its top-left at the target's origin. <paramref name="picture"/>: its photograph (the moon, snow, fire and birthday
    /// cards'); <paramref name="cover"/> and <paramref name="artist"/>: who the call card names.
    /// </summary>
    public void Draw(MessageCardKind kind, ID2D1Bitmap? picture, ID2D1Bitmap? cover, string artist, double t, float scale)
    {
        _k = scale;
        _base = Matrix3x2.CreateScale(scale);
        try
        {
            switch (kind.Subject)
            {
                case MessageCardSubject.Rain: Rain(t); break;
                case MessageCardSubject.Time: Time(t, kind.Minutes, kind.Alarm); break;
                case MessageCardSubject.Call: Call(t, cover, artist); break;
                case MessageCardSubject.Day: Day(t, kind.Day); break;
                case MessageCardSubject.Heart: Heart(t); break;
                case MessageCardSubject.Money: Money(t); break;
                case MessageCardSubject.Moon: Moon(t, picture); break;
                case MessageCardSubject.Snow: Snow(t, picture); break;
                case MessageCardSubject.Fire: Flame(t, picture, new Vector2(0.62f, 0.47f), 1.12, 0.13); break;
                case MessageCardSubject.Birthday: Flame(t, picture, new Vector2(0.5f, 0.45f), 1, 0.06); break;
                default: Fill(new Vortice.RawRectF(0, 0, W, H), Grey(0.2)); break;
            }
        }
        finally
        {
            _dc.Transform = Matrix3x2.Identity;
        }
    }

    // ---- Helpers ----------------------------------------------------------------------------------------------------

    /// <summary>A fixed scatter: the same drop or flake is always in the same place.</summary>
    private static double Rnd(int i, int k)
    {
        var x = Math.Sin(i * 127.1 + k * 311.7) * 43758.5453;
        return x - Math.Floor(x);
    }

    /// <summary>Apple's critically damped spring: no bounce, settles softly.</summary>
    private static double Spring(double t, double response)
    {
        var w = 2 * Math.PI / response;
        var x = Math.Max(0, t);
        return 1 - Math.Exp(-w * x) * (1 + w * x);
    }

    private static double Clamp01(double value) => Math.Min(1, Math.Max(0, value));
    private static Vector4 Rgb(double r, double g, double b, double a = 1) => new((float)r, (float)g, (float)b, (float)a);
    private static Vector4 Grey(double white, double a = 1) => Rgb(white, white, white, a);
    private static Vector4 White(double a) => Rgb(1, 1, 1, a);
    private static Vector4 Black(double a) => Rgb(0, 0, 0, a);

    /// <summary>Draws in reference points placed by <paramref name="local"/>.</summary>
    private void Use(in Matrix3x2 local) => _dc.Transform = local * _base;
    private void Use() => _dc.Transform = _base;

    private ID2D1SolidColorBrush Paint(Vector4 colour)
    {
        _brush.Color = new Color4(colour);
        return _brush;
    }

    private void Fill(Vortice.RawRectF rect, Vector4 colour) => _dc.FillRectangle(rect, Paint(colour));

    private void FillEllipse(Vector2 centre, float rx, float ry, Vector4 colour) =>
        _dc.FillEllipse(new Ellipse(centre, rx, ry), Paint(colour));

    private void FillRounded(Vortice.RawRectF rect, float radius, Vector4 colour) =>
        _dc.FillRoundedRectangle(new RoundedRectangle(rect, radius, radius), Paint(colour));

    /// <summary>A linear gradient between two points (in the current transform's space), its stops evenly spread unless
    /// placed.</summary>
    private ID2D1LinearGradientBrush Linear(Vector2 from, Vector2 to, params (float At, Vector4 Colour)[] stops)
    {
        var gradient = new GradientStop[stops.Length];
        for (var i = 0; i < stops.Length; i++) gradient[i] = new GradientStop(stops[i].At, new Color4(stops[i].Colour));
        using var collection = _dc.CreateGradientStopCollection(gradient, Gamma.StandardRgb, ExtendMode.Clamp);
        return _dc.CreateLinearGradientBrush(new LinearGradientBrushProperties(from, to), collection);
    }

    /// <summary>What <paramref name="draw"/> draws, as an image in device pixels (a command list; the caller disposes it).</summary>
    private ID2D1CommandList Record(Action draw)
    {
        var list = _dc.CreateCommandList();
        var target = _dc.Target;
        _dc.Target = list;
        try
        {
            draw();
        }
        finally
        {
            _dc.Target = target;
            target?.Dispose();
        }
        list.Close();
        return list;
    }

    /// <summary>What <paramref name="draw"/> draws, blurred by <paramref name="sigma"/> reference points (sharp below a
    /// fifth of a pixel).</summary>
    private void Blurred(float sigma, Action draw)
    {
        if (sigma * _k < 0.2f)
        {
            draw();
            return;
        }
        using var list = Record(draw);
        using var blur = new Vortice.Direct2D1.Effects.GaussianBlur(_dc)
        {
            BorderMode = BorderMode.Soft, Optimization = GaussianBlurOptimization.Balanced, StandardDeviation = sigma * _k,
        };
        blur.SetInput(0, list, true);
        using var output = blur.Output;
        _dc.Transform = Matrix3x2.Identity;
        _dc.DrawImage(output, InterpolationMode.Linear, CompositeMode.SourceOver);
        blur.SetInput(0, null, true);
    }

    /// <summary>What <paramref name="draw"/> draws, at <paramref name="opacity"/> and within <paramref name="mask"/> (in
    /// reference points placed by <paramref name="local"/>) when given.</summary>
    private void Layered(double opacity, Action draw, ID2D1Geometry? mask = null, Matrix3x2? local = null)
    {
        if (!(opacity > 0.002)) return;
        if (mask is null && opacity >= 0.999)
        {
            draw();
            return;
        }
        _dc.Transform = (local ?? Matrix3x2.Identity) * _base;
        var parameters = new LayerParameters1
        {
            ContentBounds = new Vortice.RawRectF(-1e6f, -1e6f, 1e6f, 1e6f), GeometricMask = mask,
            MaskAntialiasMode = AntialiasMode.PerPrimitive, MaskTransform = Matrix3x2.Identity,
            Opacity = (float)Math.Clamp(opacity, 0, 1), LayerOptions = LayerOptions1.None,
        };
        _dc.PushLayer(ref parameters, null);
        try
        {
            draw();
        }
        finally
        {
            _dc.Transform = (local ?? Matrix3x2.Identity) * _base;
            _dc.PopLayer();
        }
    }

    /// <summary>A soft shadow under a rounded rectangle (SwiftUI's <c>.shadow(color:radius:y:)</c> on a filled shape).</summary>
    private void Shadow(Matrix3x2 local, Vortice.RawRectF rect, float radius, double alpha, float blur, float y) =>
        Blurred(blur / 2, () =>
        {
            Use(Matrix3x2.CreateTranslation(0, y) * local);
            FillRounded(rect, radius, Black(alpha));
        });

    private IDWriteTextFormat Format(string family, FontWeight weight, float size)
    {
        size = MathF.Max(1, MathF.Round(size * 4) / 4);
        var key = (family, weight, size);
        if (_formats.TryGetValue(key, out var found)) return found;
        var made = _dwrite.CreateTextFormat(family, null, weight, Vortice.DirectWrite.FontStyle.Normal, FontStretch.Normal, size, "en-us");
        made.WordWrapping = WordWrapping.NoWrap;
        _formats[key] = made;
        return made;
    }

    /// <summary>A line of text in the system face (the caller disposes it).</summary>
    private IDWriteTextLayout Text(string text, float size, FontWeight weight = FontWeight.Normal) =>
        _dwrite.CreateTextLayout(text, Format(TextThread.ChatFace, weight, size), 100_000, 100_000);

    /// <summary>A Segoe Fluent Icons glyph (the caller disposes it).</summary>
    private IDWriteTextLayout Glyph(string glyph, float size) =>
        _dwrite.CreateTextLayout(glyph, Format(SegoeIcons.Family, FontWeight.Normal, size), 100_000, 100_000);

    private static Vector2 Measure(IDWriteTextLayout layout)
    {
        var metrics = layout.Metrics;
        return new Vector2(metrics.WidthIncludingTrailingWhitespace, metrics.Height);
    }

    private void Write(IDWriteTextLayout layout, Vector2 topLeft, Vector4 colour) =>
        _dc.DrawTextLayout(topLeft, layout, Paint(colour), DrawTextOptions.None);

    /// <summary>Writes <paramref name="layout"/> centred on <paramref name="centre"/>.</summary>
    private void WriteCentred(IDWriteTextLayout layout, Vector2 centre, Vector4 colour) => Write(layout, centre - Measure(layout) / 2, colour);

    /// <summary>The glyph standing in for one of the cards' SF Symbols, or null.</summary>
    public static string? SymbolGlyph(string symbol) => symbol switch
    {
        // Windows' own: a bell for the alarm, its calendar, its payment card, its gift for the cake, its hang-up.
        "alarm.fill" => SegoeIcons.For("bell.fill"),
        "calendar" => "",
        "creditcard.fill" => "",
        "birthday.cake.fill" => SegoeIcons.For("gift.fill"),
        "phone.down.fill" => "",
        _ => SegoeIcons.For(symbol),
    };

    /// <summary>A bitmap's size in its own pixels.</summary>
    private static Vector2 Size(ID2D1Bitmap bitmap)
    {
        var size = bitmap.Size;
        return new Vector2(Math.Max(1, size.Width), Math.Max(1, size.Height));
    }

    // ---- Rain -------------------------------------------------------------------------------------------------------

    /// <summary>Rain outside, and drops running down the glass.</summary>
    private void Rain(double t)
    {
        Use();
        using (var sky = Linear(new Vector2(0, 0), new Vector2(0, H), (0, Rgb(0.13, 0.18, 0.29)), (0.5f, Rgb(0.28, 0.38, 0.52)), (1, Rgb(0.47, 0.55, 0.64))))
            _dc.FillRectangle(new Vortice.RawRectF(0, 0, W, H), sky);
        Blurred(22, () =>
        {
            Use();
            for (var i = 0; i < 9; i++)
            {
                var w = W * (0.35 + 0.3 * Rnd(i, 1));
                var centre = new Vector2((float)(W * Rnd(i, 3) + (12 + 10 * Rnd(i, 5)) * t), (float)(H * (0.02 + 0.3 * Rnd(i, 4))));
                FillEllipse(centre, (float)(w / 2), (float)(w * 0.18), Grey(0.8 - 0.4 * Rnd(i, 2), 0.42));
            }
        });
        Use();
        for (var layer = 0; layer < 3; layer++)
        {
            var near = layer / 2.0;
            var brush = Paint(White(0.16 + 0.3 * near));
            var width = (float)(0.9 + 0.9 * near);
            for (var i = 0; i < 80 - layer * 22; i++)
            {
                var speed = 520 + 520 * near + 120 * Rnd(i, 7 + layer);
                var h = H + 80.0;
                var y = (Rnd(i, 8 + layer) * h + speed * t) % h - 50;
                var x = Rnd(i, 9 + layer) * (W + 60) - y * 0.14;
                var length = 14 + 30 * near;
                _dc.DrawLine(new Vector2((float)x, (float)y), new Vector2((float)(x - length * 0.14), (float)(y + length)), brush, width, _round);
            }
        }
        // Drops running down the glass.
        using var drop = Linear(Vector2.Zero, Vector2.UnitY, (0, Black(0.22)), (1, White(0.55)));
        for (var i = 0; i < 16; i++)
        {
            var y0 = Rnd(i, 21) * H;
            var run = Math.Max(0, t - 0.4 - Rnd(i, 22) * 4);
            var y = y0 + 46 * run * run;
            var r = 1.8 + 2.6 * Rnd(i, 23);
            var x = Rnd(i, 24) * W;
            var grow = Clamp01((t - Rnd(i, 25)) / 0.3);
            if (!(grow > 0)) continue;
            var rect = new Vortice.RawRectF((float)(x - r * grow), (float)(y - r * grow), (float)(x + r * grow), (float)(y - r * grow + 2.4 * r * grow));
            drop.StartPoint = new Vector2((float)x, rect.Top);
            drop.EndPoint = new Vector2((float)x, rect.Bottom);
            _dc.FillEllipse(new Ellipse(new Vector2((float)x, (rect.Top + rect.Bottom) / 2), (float)(r * grow), (rect.Bottom - rect.Top) / 2), drop);
        }
    }

    // ---- Time -------------------------------------------------------------------------------------------------------

    private static readonly Vector4 Orange = Rgb(1, 0.62, 0.04);

    /// <summary>StandBy at the bedside: the hands wind round to the hour and the digits roll with them.</summary>
    private void Time(double t, int target, bool alarm)
    {
        Use();
        Fill(new Vortice.RawRectF(0, 0, W, H), Black(1));
        var p = Clamp01((t - 0.25) / 1.7);
        var wound = 1 - Math.Pow(1 - p, 2.3);
        // Half a day on, so an hour before twelve is still above nought.
        var end = target + 720.0;
        var minutes = p >= 1 ? end : end - 60 + 60 * wound;
        var r = H * 0.43f;
        var wake = Spring(t - 1.95, 0.5);
        var since = Math.Max(0, t - 1.95);
        var shake = alarm ? Math.Sin(since * 40) * 11 * Math.Exp(-(since % 1.4) * 4.5) : 0;

        // The words beside the clock: what it is, over the time.
        var px = H * (target / 60 == 0 || target / 60 >= 10 ? 0.35f : 0.42f);
        using var icon = Glyph(SymbolGlyph(alarm ? "alarm.fill" : "clock.fill") ?? "", 19);
        using var name = Text(alarm ? "Alarm" : "Clock", 19, FontWeight.SemiBold);
        Vector2 iconSize = Measure(icon), nameSize = Measure(name);
        var labelWidth = iconSize.X + 5 + nameSize.X;
        var labelHeight = MathF.Max(iconSize.Y, nameSize.Y);
        var h = Math.Floor(minutes / 60);
        var m = minutes - h * 60;
        var hour = h + Math.Max(0, (m - 58) / 2);
        var ten = Math.Floor(m / 10) + Math.Max(0, m % 10 - 9);
        (double Value, int Base, int First)[] rolls = [(hour, 12, 1), (ten, 6, 0), (m % 10, 10, 0)];
        var digits = new (IDWriteTextLayout Out, IDWriteTextLayout In, double X, float Width)[3];
        using var colon = Text(":", px, FontWeight.SemiBold);
        var digitsHeight = Measure(colon).Y;
        try
        {
            var digitsWidth = 0f;
            for (var i = 0; i < 3; i++)
            {
                var (value, @base, first) = rolls[i];
                var k = (int)Math.Floor(value);
                var raw = value - k;
                var x = Easing.Smoothstep((raw - 0.35) / 0.65);
                var outgoing = Text(Roll(k, @base, first), px, FontWeight.SemiBold);
                var incoming = Text(Roll(k + 1, @base, first), px, FontWeight.SemiBold);
                var width = MathF.Max(Measure(outgoing).X, Measure(incoming).X);
                digits[i] = (outgoing, incoming, x, width);
                digitsWidth += width;
                digitsHeight = MathF.Max(digitsHeight, Measure(outgoing).Y);
            }
            digitsWidth += Measure(colon).X;
            var blockWidth = MathF.Max(labelWidth, digitsWidth);
            var total = 2 * r + W * 0.075f + blockWidth;
            var left = (W - total) / 2;
            var centre = new Vector2(left + r, H / 2);
            ClockFace(centre, r, minutes, t);

            var blockLeft = left + 2 * r + W * 0.075f;
            var blockTop = H / 2 - (labelHeight - 2 + digitsHeight) / 2;
            var tint = Orange with { W = (float)(0.35 + 0.65 * wake) };
            var iconCentre = new Vector2(blockLeft + iconSize.X / 2, blockTop + labelHeight / 2);
            Use(Matrix3x2.CreateRotation((float)(shake * Math.PI / 180), iconCentre));
            WriteCentred(icon, iconCentre, tint);
            Use();
            Write(name, new Vector2(blockLeft + iconSize.X + 5, blockTop + (labelHeight - nameSize.Y) / 2), tint);
            var top = blockTop + labelHeight - 2;
            var at = blockLeft;
            for (var i = 0; i < 3; i++)
            {
                var (outgoing, incoming, x, width) = digits[i];
                var middle = new Vector2(at + width / 2, top + digitsHeight / 2);
                RollText(outgoing, middle + new Vector2(0, (float)(-px * 0.5 * x)), 1 - x * 1.4, x * 5);
                RollText(incoming, middle + new Vector2(0, (float)(px * 0.5 * (1 - x))), x * 1.4 - 0.4, (1 - x) * 5);
                at += width;
                if (i == 0)
                {
                    Use();
                    Write(colon, new Vector2(at, top + (digitsHeight - Measure(colon).Y) / 2 - px * 0.06f), White(1));
                    at += Measure(colon).X;
                }
            }
        }
        finally
        {
            foreach (var (outgoing, incoming, _, _) in digits)
            {
                outgoing?.Dispose();
                incoming?.Dispose();
            }
        }
    }

    private static string Roll(int value, int @base, int first) =>
        (((value - first) % @base + @base) % @base + first).ToString(System.Globalization.CultureInfo.InvariantCulture);

    /// <summary>A rolling digit: moved, faded and blurred by SwiftUI's radius <paramref name="blur"/>.</summary>
    private void RollText(IDWriteTextLayout layout, Vector2 centre, double opacity, double blur)
    {
        if (!(opacity > 0.002)) return;
        Blurred((float)(blur / 2), () =>
        {
            Use();
            WriteCentred(layout, centre, White(Math.Min(1, opacity)));
        });
    }

    /// <summary>The clock's face, its hands at <paramref name="minutes"/>, and the second hand sweeping.</summary>
    private void ClockFace(Vector2 centre, float r, double minutes, double t)
    {
        for (var i = 0; i < 60; i++)
        {
            var major = i % 5 == 0;
            float w = major ? 2.8f : 1.6f, h = major ? r * 0.11f : r * 0.07f;
            Use(Matrix3x2.CreateRotation(i * 6 * MathF.PI / 180) * Matrix3x2.CreateTranslation(centre));
            FillRounded(new Vortice.RawRectF(-w / 2, -r * 0.95f - h / 2, w / 2, -r * 0.95f + h / 2), w / 2, White(major ? 0.95 : 0.34));
        }
        Use();
        for (var n = 1; n < 13; n++)
        {
            var a = n * Math.PI / 6;
            using var number = Text(n.ToString(System.Globalization.CultureInfo.InvariantCulture), r * 0.21f, FontWeight.Medium);
            WriteCentred(number, centre + new Vector2((float)(Math.Sin(a) * r * 0.73), (float)(-Math.Cos(a) * r * 0.73)), White(0.95));
        }
        // A watch hand: a thin neck, then a rounded body, casting a soft shadow.
        void Hands(Vector4 colour)
        {
            Hand(centre, r * 0.5f, r * 0.1f, minutes / 2, colour);
            Hand(centre, r * 0.8f, r * 0.1f, minutes * 6, colour);
        }
        Blurred(1.5f, () => Hands(Black(0.5)));
        Hands(White(1));
        Use(Matrix3x2.CreateRotation((float)((t * 6 + 205) * Math.PI / 180)) * Matrix3x2.CreateTranslation(centre));
        FillRounded(new Vortice.RawRectF(-1, -r * 0.94f, 1, r * 0.18f), 1, Orange);
        Use();
        FillEllipse(centre, r * 0.055f, r * 0.055f, Orange);
        FillEllipse(centre, r * 0.0225f, r * 0.0225f, Black(1));
    }

    private void Hand(Vector2 centre, float length, float width, double degrees, Vector4 colour)
    {
        Use(Matrix3x2.CreateRotation((float)(degrees * Math.PI / 180)) * Matrix3x2.CreateTranslation(centre));
        Fill(new Vortice.RawRectF(-width * 0.18f, -length * 0.3f, width * 0.18f, 0), colour);
        FillRounded(new Vortice.RawRectF(-width / 2, -length, width / 2, -length * 0.18f), width / 2, colour);
    }

    // ---- Call -------------------------------------------------------------------------------------------------------

    /// <summary>An iPhone call: the Dynamic Island opens into it. The picture and the name are the song's cover and artist.</summary>
    private void Call(double t, ID2D1Bitmap? cover, string artist)
    {
        // The Island's own spring: a little give, then still.
        var x = Math.Max(0, t - 0.28);
        double w = 2 * Math.PI / 0.55, z = 0.74, d = w * Math.Sqrt(1 - z * z);
        var open = 1 - Math.Exp(-z * w * x) * (Math.Cos(d * x) + z * w / d * Math.Sin(d * x));
        var inside = Spring(t - 0.42, 0.5);
        var ring = (t - 1) % 2;
        var shake = t > 1 ? Math.Sin(ring * 38) * 13 * Math.Exp(-ring * 3.2) : 0;
        Vector2 small = new(126, 36), big = new(W * 0.9f, 96);
        var pw = (float)(small.X + (big.X - small.X) * open);
        var ph = (float)(small.Y + (big.Y - small.Y) * open);

        Use();
        using (var back = Linear(Vector2.Zero, new Vector2(W, H), (0, Rgb(0.20, 0.28, 0.44)), (1, Rgb(0.42, 0.36, 0.52))))
            _dc.FillRectangle(new Vortice.RawRectF(0, 0, W, H), back);
        if (cover is not null)
        {
            // The cover, filling a wide frame, blurred, richer and a touch darker, drifting.
            using var list = Record(() =>
            {
                Use(Matrix3x2.CreateTranslation((float)(-6 * t), 0));
                Filled(cover, new Vortice.RawRectF((W - W * 1.3f) / 2, (H - W * 0.554f) / 2, (W + W * 1.3f) / 2, (H + W * 0.554f) / 2));
            });
            using var blur = new Vortice.Direct2D1.Effects.GaussianBlur(_dc)
            {
                BorderMode = BorderMode.Hard, Optimization = GaussianBlurOptimization.Balanced, StandardDeviation = 12 * _k,
            };
            blur.SetInput(0, list, true);
            using var tone = new Vortice.Direct2D1.Effects.ColorMatrix(_dc) { Matrix = Saturated(1.35, -0.04) };
            using (var blurred = blur.Output) tone.SetInput(0, blurred, true);
            using var output = tone.Output;
            _dc.Transform = Matrix3x2.Identity;
            _dc.PushAxisAlignedClip(new Vortice.RawRectF(0, 0, W * _k, H * _k), AntialiasMode.Aliased);
            _dc.DrawImage(output, InterpolationMode.Linear, CompositeMode.SourceOver);
            _dc.PopAxisAlignedClip();
            tone.SetInput(0, null, true);
            blur.SetInput(0, null, true);
        }

        var island = new Vortice.RawRectF((W - pw) / 2, (H - ph) / 2, (W + pw) / 2, (H + ph) / 2);
        var radius = MathF.Min(ph / 2, 46);
        // Its shadows: its own as it opens, and the whole one's.
        Shadow(Matrix3x2.Identity, island, radius, 0.35 * Math.Min(1, open), 18, 8);
        Shadow(Matrix3x2.Identity, island, radius, 0.3, 16, 7);
        Use();
        FillRounded(island, radius, Black(1));
        using var shape = _factory.CreateRoundedRectangleGeometry(new RoundedRectangle(island, radius, radius));
        Layered(inside, () =>
        {
            using var content = Record(() => CallContent(t, cover, artist, big, shake));
            var blur = (float)(9 * (1 - inside) / 2 * _k);
            var scale = (float)(0.86 + 0.14 * inside);
            _dc.Transform = Matrix3x2.CreateScale(scale, new Vector2(W / 2, H / 2) * _k);
            if (blur < 0.2f)
            {
                _dc.DrawImage(content, InterpolationMode.Linear, CompositeMode.SourceOver);
                return;
            }
            using var effect = new Vortice.Direct2D1.Effects.GaussianBlur(_dc)
            {
                BorderMode = BorderMode.Soft, Optimization = GaussianBlurOptimization.Balanced, StandardDeviation = blur,
            };
            effect.SetInput(0, content, true);
            using var output = effect.Output;
            _dc.DrawImage(output, InterpolationMode.Linear, CompositeMode.SourceOver);
            effect.SetInput(0, null, true);
        }, shape, Matrix3x2.Identity);
    }

    /// <summary>The call itself, the Island's full size, centred in the card.</summary>
    private void CallContent(double t, ID2D1Bitmap? cover, string artist, Vector2 big, double shake)
    {
        var left = (W - big.X) / 2;
        var middle = H / 2;
        // The song's cover on the call, or a note where it has none.
        var side = 64f;
        var art = new Vortice.RawRectF(left + 23, middle - side / 2, left + 23 + side, middle + side / 2);
        using (var corner = _factory.CreateRoundedRectangleGeometry(new RoundedRectangle(art, side * 0.17f, side * 0.17f)))
        {
            Layered(1, () =>
            {
                Use();
                Fill(art, Grey(0.24));
                if (cover is not null)
                {
                    var size = Size(cover);
                    var fill = MathF.Max(side / size.X, side / size.Y);
                    Filled(cover, new Vortice.RawRectF(art.Left + (side - size.X * fill) / 2, art.Top + (side - size.Y * fill) / 2,
                                                       art.Left + (side + size.X * fill) / 2, art.Top + (side + size.Y * fill) / 2));
                }
                else
                {
                    using var note = Glyph(SymbolGlyph("music.note") ?? "", side * 0.42f);
                    WriteCentred(note, new Vector2((art.Left + art.Right) / 2, middle), White(0.8));
                }
            }, corner, Matrix3x2.Identity);
        }
        // The buttons from the right: decline, then answer.
        var right = left + big.X - 19;
        var accept = new Vector2(right - 29, middle);
        var decline = new Vector2(right - 58 - 13 - 29, middle);
        Button(SymbolGlyph("phone.down.fill"), Rgb(1, 0.23, 0.19), 0, Spring(t - 0.5, 0.4), decline);
        Button(SymbolGlyph("phone.fill"), Rgb(0.19, 0.82, 0.35), shake, Spring(t - 0.58, 0.4), accept);
        // Who is calling.
        var textLeft = art.Right + 13;
        var room = MathF.Max(1, decline.X - 29 - 26 - textLeft);
        using var mobile = Text("mobile", 15);
        using var name = Text(artist, 22, FontWeight.SemiBold);
        var natural = Measure(name).X;
        IDWriteTextLayout? shrunk = null;
        try
        {
            var shown = name;
            if (natural > room)
            {
                // Shrunk as far as seven tenths, then cut with "…".
                shrunk = Text(artist, 22 * MathF.Max(0.7f, room / natural), FontWeight.SemiBold);
                shown = shrunk;
                if (Measure(shown).X > room)
                {
                    shown.MaxWidth = room;
                    using var sign = _dwrite.CreateEllipsisTrimmingSign(shown);
                    shown.SetTrimming(new Trimming { Granularity = TrimmingGranularity.Character }, sign);
                }
            }
            Vector2 mobileSize = Measure(mobile), nameSize = Measure(shown);
            var stackTop = middle - (mobileSize.Y + 1 + nameSize.Y) / 2;
            Use();
            Write(mobile, new Vector2(textLeft, stackTop), White(0.6));
            Write(shown, new Vector2(textLeft, stackTop + mobileSize.Y + 1), White(1));
        }
        finally
        {
            shrunk?.Dispose();
        }
    }

    private void Button(string? glyph, Vector4 colour, double angle, double pop, Vector2 centre)
    {
        var opacity = Math.Min(1, pop * 1.4);
        if (!(opacity > 0.002)) return;
        var scale = (float)(0.4 + 0.6 * pop);
        Layered(opacity, () =>
        {
            Use(Matrix3x2.CreateScale(scale, centre));
            FillEllipse(centre, 29, 29, colour);
            if (glyph is null) return;
            using var symbol = Glyph(glyph, 25);
            Use(Matrix3x2.CreateRotation((float)(angle * Math.PI / 180), centre) * Matrix3x2.CreateScale(scale, centre));
            WriteCentred(symbol, centre, White(1));
        });
    }

    /// <summary>A colour matrix (row vectors) that saturates by <paramref name="saturation"/> (Rec. 709's weights, as
    /// SwiftUI's) and adds <paramref name="brightness"/>.</summary>
    private static Matrix5x4 Saturated(double saturation, double brightness)
    {
        float s = (float)saturation, b = (float)brightness, r = 0.2126f * (1 - s), g = 0.7152f * (1 - s), u = 0.0722f * (1 - s);
        return new Matrix5x4(
            r + s, r, r, 0,
            g, g + s, g, 0,
            u, u, u + s, 0,
            0, 0, 0, 1,
            b, b, b, 0);
    }

    /// <summary>A bitmap drawn into <paramref name="rect"/> (in the current transform), smoothly.</summary>
    private void Filled(ID2D1Bitmap bitmap, Vortice.RawRectF rect) =>
        _dc.DrawBitmap(bitmap, rect, 1, InterpolationMode.HighQualityCubic, null, null);

    // ---- Day --------------------------------------------------------------------------------------------------------

    private static readonly string[] DayNames = ["MON", "TUE", "WED", "THU", "FRI", "SAT", "SUN"];

    /// <summary>Calendar's tiles: the week slides along to the day.</summary>
    private void Day(double t, int day)
    {
        double from = day < 3 ? 6 : 0;
        var at = from + (day - from) * Easing.Smoothstep((t - 0.15) / 1.1);
        var w = H * 0.62f;
        Use();
        using (var back = Linear(Vector2.Zero, new Vector2(W, H), (0, Rgb(0.23, 0.20, 0.48)), (1, Rgb(0.55, 0.33, 0.68))))
            _dc.FillRectangle(new Vortice.RawRectF(0, 0, W, H), back);
        var tile = new Vortice.RawRectF(0, 0, w, w);
        using var shape = _factory.CreateRoundedRectangleGeometry(new RoundedRectangle(tile, w * 0.2f, w * 0.2f));
        for (var i = 0; i < 7; i++)
        {
            var off = i - at;
            var near = Math.Max(0, 1 - Math.Abs(off));
            var scale = (float)(0.72 + 0.4 * near);
            var opacity = Math.Max(0, 1 - 0.3 * Math.Abs(off)) * (0.55 + 0.45 * near);
            var local = Matrix3x2.CreateTranslation(-w / 2, -w / 2) * Matrix3x2.CreateScale(scale)
                * Matrix3x2.CreateTranslation((float)(W / 2 + off * w * 1.08), H / 2);
            var index = i;
            Layered(opacity, () =>
            {
                Shadow(local, tile, w * 0.2f, 0.3, 10, 6);
                Use(local);
                FillRounded(tile, w * 0.2f, White(1));
                Layered(1, () =>
                {
                    Use(local);
                    Fill(new Vortice.RawRectF(0, 0, w, w * 0.3f), Rgb(0.95, 0.27, 0.27));
                }, shape, local);
                Use(local);
                using var label = Text(DayNames[index], w * 0.19f, FontWeight.Bold);
                WriteCentred(label, new Vector2(w / 2, w * 0.15f), White(1));
                using var number = Text((8 + index).ToString(System.Globalization.CultureInfo.InvariantCulture), w * 0.52f, FontWeight.Medium);
                WriteCentred(number, new Vector2(w / 2, w * 0.3f + w * 0.35f), Black(0.88));
            });
        }
    }

    // ---- Heart ------------------------------------------------------------------------------------------------------

    /// <summary>Apple Watch's ECG trace, one beat of it at <paramref name="x"/> (0…1 a beat).</summary>
    private static double Ecg(double x)
    {
        var p = x - Math.Floor(x);
        double G(double c, double w, double a) => a * Math.Exp(-Math.Pow((p - c) / w, 2));
        return G(0.22, 0.035, 0.13) - G(0.36, 0.012, 0.18) + G(0.40, 0.014, 1) - G(0.44, 0.014, 0.3) + G(0.64, 0.05, 0.22);
    }

    /// <summary>As Apple Watch's ECG draws: the trace runs across, the heart beats with it.</summary>
    private void Heart(double t)
    {
        var beat = t / 0.85;
        var p = beat - Math.Floor(beat) - 0.4;
        var since = p < 0 ? p + 1 : p;
        var thump = Math.Exp(-5.5 * since) * Math.Min(1, since / 0.07);
        var red = Rgb(1, 0.18, 0.33);
        var head = (float)(Math.Min(1, t / 2.6) * W * 0.94);
        Use();
        Fill(new Vortice.RawRectF(0, 0, W, H), Black(1));
        var g = W / 28;
        for (var i = 0; i <= 28; i++)
            _dc.DrawLine(new Vector2(i * g, 0), new Vector2(i * g, H), Paint(red with { W = i % 4 == 0 ? 0.26f : 0.11f }), 1);
        for (var i = 0; i <= (int)(H / g); i++)
            _dc.DrawLine(new Vector2(0, i * g), new Vector2(W, i * g), Paint(red with { W = i % 4 == 0 ? 0.26f : 0.11f }), 1);
        float Y(float x) => (float)(H * 0.70 - H * 0.42 * Ecg(x / (W * 0.94) * 2.6 / 0.85));
        if (head > 0)
        {
            using var line = _factory.CreatePathGeometry();
            using (var sink = line.Open())
            {
                sink.BeginFigure(new Vector2(0, Y(0)), FigureBegin.Hollow);
                var x = 0f;
                while (x < head)
                {
                    x = MathF.Min(head, x + 1);
                    sink.AddLine(new Vector2(x, Y(x)));
                }
                sink.EndFigure(FigureEnd.Open);
                sink.Close();
            }
            _dc.DrawGeometry(line, Paint(red), 3, _round);
        }
        FillEllipse(new Vector2(head, Y(head)), 5, 5, White(1));
        using var heart = Glyph(SymbolGlyph("heart.fill") ?? "", 40);
        var size = Measure(heart);
        var centre = new Vector2(18 + size.X / 2, 18 + size.Y / 2);
        Use(Matrix3x2.CreateScale((float)(1 + 0.2 * thump), centre));
        WriteCentred(heart, centre, red);
    }

    // ---- Money ------------------------------------------------------------------------------------------------------

    /// <summary>As paying with Wallet looks: the card comes up, then the tick draws itself.</summary>
    private void Money(double t)
    {
        var up = Spring(t, 0.7);
        var h = H * 0.80f;
        var w = h * 1.586f;
        var paid = Spring(t - 1.0, 0.5);
        var tick = Easing.Smoothstep((t - 1.15) / 0.3);
        var blue = Rgb(0.04, 0.52, 1);
        Use();
        Fill(new Vortice.RawRectF(0, 0, W, H), Grey(0.11));
        using var done = Text("Done", 19, FontWeight.SemiBold);
        var doneSize = Measure(done);
        var column = MathF.Max(66, doneSize.X);
        var total = w + W * 0.07f + column;
        var left = (W - total) / 2;

        // The card.
        var card = new Vortice.RawRectF(0, 0, w, h);
        var scale = (float)(1 - 0.04 * (1 - up));
        var local = Matrix3x2.CreateTranslation(0, (float)((1 - up) * H)) * Matrix3x2.CreateTranslation(left, (H - h) / 2)
            * Matrix3x2.CreateScale(scale, new Vector2(left + w / 2, H / 2));
        Shadow(local, card, 13, 0.5, 16, 8);
        using var shape = _factory.CreateRoundedRectangleGeometry(new RoundedRectangle(card, 13, 13));
        Layered(1, () =>
        {
            Use(local);
            using (var face = Linear(Vector2.Zero, new Vector2(w, h), (0, Grey(0.97)), (0.5f, Grey(0.84)), (1, Grey(0.93))))
                _dc.FillRectangle(card, face);
            // The shine passing over it.
            var shine = Matrix3x2.CreateTranslation(-w * 0.175f, -h / 2) * Matrix3x2.CreateRotation(20 * MathF.PI / 180) * Matrix3x2.CreateScale(1.6f)
                * Matrix3x2.CreateTranslation((float)(w / 2 + w * (-0.9 + 1.9 * Spring(t - 0.35, 1.6))), h / 2) * local;
            Use(shine);
            using (var light = Linear(Vector2.Zero, new Vector2(w * 0.35f, 0), (0, White(0)), (0.5f, White(0.9)), (1, White(0))))
                _dc.FillRectangle(new Vortice.RawRectF(0, 0, w * 0.35f, h), light);
            Use(local);
            // Contactless, as three arcs.
            var waves = new Vector2(w - 15 - 10, 15 + 10);
            for (var i = 1; i <= 3; i++)
            {
                using var arc = Arc(waves - new Vector2(6, 0), 3.5f * i, -50, 50);
                _dc.DrawGeometry(arc, Paint(Black(0.55)), 2.2f, _round);
            }
            using var dots = Text("••••", 22, FontWeight.Bold);
            Write(dots, new Vector2(15, h - 15 - Measure(dots).Y), Black(0.5));
        }, shape, local);

        // Paid: the ring closes, then the tick draws itself.
        var stack = 66 + 9 + doneSize.Y;
        var ringCentre = new Vector2(left + w + W * 0.07f + column / 2, H / 2 - stack / 2 + 33);
        Use();
        if (paid > 0.001)
        {
            using var ring = Arc(ringCentre, 33, -90, -90 + 360 * Math.Min(1, paid));
            _dc.DrawGeometry(ring, Paint(blue), 4.5f, _round);
        }
        if (tick > 0.001)
        {
            Vector2[] points = [new(19, 35), new(29, 46), new(48, 22)];
            var origin = ringCentre - new Vector2(33, 33);
            using var path = _factory.CreatePathGeometry();
            using (var sink = path.Open())
            {
                float first = Vector2.Distance(points[0], points[1]), second = Vector2.Distance(points[1], points[2]);
                var length = (first + second) * (float)tick;
                sink.BeginFigure(origin + points[0], FigureBegin.Hollow);
                if (length <= first) sink.AddLine(origin + Vector2.Lerp(points[0], points[1], length / first));
                else
                {
                    sink.AddLine(origin + points[1]);
                    sink.AddLine(origin + Vector2.Lerp(points[1], points[2], (length - first) / second));
                }
                sink.EndFigure(FigureEnd.Open);
                sink.Close();
            }
            _dc.DrawGeometry(path, Paint(blue), 5, _round);
        }
        Write(done, new Vector2(ringCentre.X - doneSize.X / 2, ringCentre.Y + 33 + 9), White(tick));
    }

    /// <summary>An arc of a circle, clockwise from <paramref name="from"/> to <paramref name="to"/> degrees (0 at three
    /// o'clock).</summary>
    private ID2D1PathGeometry Arc(Vector2 centre, float radius, double from, double to)
    {
        var path = _factory.CreatePathGeometry();
        using var sink = path.Open();
        static Vector2 At(Vector2 c, float r, double degrees) =>
            c + new Vector2((float)(Math.Cos(degrees * Math.PI / 180) * r), (float)(Math.Sin(degrees * Math.PI / 180) * r));
        sink.BeginFigure(At(centre, radius, from), FigureBegin.Hollow);
        // In halves, so a whole turn draws.
        var middle = (from + to) / 2;
        foreach (var end in new[] { middle, to })
            sink.AddArc(new ArcSegment
            {
                Point = At(centre, radius, end), Size = new Vortice.Mathematics.Size(radius, radius), RotationAngle = 0,
                SweepDirection = SweepDirection.Clockwise, ArcSize = ArcSize.Small,
            });
        sink.EndFigure(FigureEnd.Open);
        sink.Close();
        return path;
    }

    // ---- Photographs ------------------------------------------------------------------------------------------------

    /// <summary>A real photo, filling the card: eases in, then drifts (the Mac's <c>PhotoFill</c>).</summary>
    private void PhotoFill(ID2D1Bitmap picture, double t, Vector2 at, double zoom = 1)
    {
        var size = Size(picture);
        var h = W * size.Y / size.X;
        var down = Spring(t, 1.5);
        var scale = (float)(zoom * (1.2 - 0.14 * down + 0.01 * t));
        var top = -(h - H) * at.Y;
        var anchor = new Vector2(at.X * W, top + at.Y * h);
        Use(Matrix3x2.CreateScale(scale, anchor));
        Filled(picture, new Vortice.RawRectF(0, top, W, top + h));
    }

    /// <summary>NASA's moon, from Lunar Reconnaissance Orbiter data, coming up.</summary>
    private void Moon(double t, ID2D1Bitmap? picture)
    {
        var up = Spring(t, 2.2);
        var d = H * 1.72f;
        Use();
        Fill(new Vortice.RawRectF(0, 0, W, H), Black(1));
        for (var i = 0; i < 70; i++)
        {
            var r = (float)(0.4 + 0.7 * Math.Pow(Rnd(i, 3), 3));
            FillEllipse(new Vector2((float)(Rnd(i, 1) * W) + r, (float)(Rnd(i, 2) * H) + r), r, r, White(0.25 + 0.5 * Rnd(i, 4)));
        }
        var centre = new Vector2(W / 2, (float)(H / 2 + H * (1.15 - 0.72 * up) - 1.2 * t));
        Blurred(13, () =>
        {
            Use();
            FillEllipse(centre, d * 0.97f / 2, d * 0.97f / 2, White(0.13 * up));
        });
        if (picture is null) return;
        using var disc = _factory.CreateEllipseGeometry(new Ellipse(centre, d / 2 - d * 0.027f, d / 2 - d * 0.027f));
        using var list = Record(() =>
        {
            Use();
            Filled(picture, new Vortice.RawRectF(centre.X - d / 2, centre.Y - d / 2, centre.X + d / 2, centre.Y + d / 2));
        });
        // .brightness(0.06).contrast(1.08).
        const float contrast = 1.08f, offset = (0.06f - 0.5f) * contrast + 0.5f;
        using var tone = new Vortice.Direct2D1.Effects.ColorMatrix(_dc)
        {
            Matrix = new Matrix5x4(contrast, 0, 0, 0, 0, contrast, 0, 0, 0, 0, contrast, 0, 0, 0, 0, 1, offset, offset, offset, 0),
        };
        tone.SetInput(0, list, true);
        using var output = tone.Output;
        Layered(1, () =>
        {
            _dc.Transform = Matrix3x2.Identity;
            _dc.DrawImage(output, InterpolationMode.Linear, CompositeMode.SourceOver);
        }, disc, Matrix3x2.Identity);
        tone.SetInput(0, null, true);
    }

    /// <summary>Snow falling in front of a photograph of it.</summary>
    private void Snow(double t, ID2D1Bitmap? picture)
    {
        if (picture is not null) PhotoFill(picture, t, new Vector2(0.5f, 0.62f));
        for (var layer = 0; layer < 3; layer++)
        {
            var near = layer / 2.0;
            var index = layer;
            Blurred((float)((0.5 + 1.5 * near) / 2), () =>
            {
                Use();
                var brush = Paint(White(0.85 - 0.25 * near));
                for (var i = 0; i < 90 - 34 * index; i++)
                {
                    var h = H + 30.0;
                    var v = 26 + 44 * near + 12 * Rnd(i, 61 + index);
                    var y = (Rnd(i, 62 + index) * h + v * t) % h - 15;
                    var x = Rnd(i, 63 + index) * (W + 40) - 20 + Math.Sin(t * (0.5 + 0.5 * Rnd(i, 64)) + i) * (4 + 6 * near);
                    var r = (float)(0.8 + 1.7 * near + 0.6 * Rnd(i, 65));
                    _dc.FillEllipse(new Ellipse(new Vector2((float)x, (float)y), r, r), brush);
                }
            });
        }
    }

    /// <summary>Firelight: the photo's own light breathes (a blurred copy of it, screened over it).</summary>
    private void Flame(double t, ID2D1Bitmap? picture, Vector2 at, double zoom, double depth)
    {
        if (picture is null) return;
        var f = 0.5 * Math.Sin(t * 7.3) + 0.3 * Math.Sin(t * 12.9 + 1) + 0.2 * Math.Sin(t * 19.7 + 2);
        using var photo = Record(() => PhotoFill(picture, t, at, zoom));
        using var blur = new Vortice.Direct2D1.Effects.GaussianBlur(_dc)
        {
            BorderMode = BorderMode.Soft, Optimization = GaussianBlurOptimization.Balanced, StandardDeviation = 7 * _k,
        };
        blur.SetInput(0, photo, true);
        var glow = (float)Math.Clamp(0.28 + depth * f, 0, 1);
        using var faded = new Vortice.Direct2D1.Effects.ColorMatrix(_dc)
        {
            Matrix = new Matrix5x4(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, glow, 0, 0, 0, 0),
        };
        using (var blurred = blur.Output) faded.SetInput(0, blurred, true);
        using var screen = new Vortice.Direct2D1.Effects.Blend(_dc) { Mode = BlendMode.Screen };
        screen.SetInput(0, photo, true);
        using (var light = faded.Output) screen.SetInput(1, light, true);
        using var output = screen.Output;
        _dc.Transform = Matrix3x2.Identity;
        _dc.PushAxisAlignedClip(new Vortice.RawRectF(0, 0, W * _k, H * _k), AntialiasMode.Aliased);
        _dc.DrawImage(output, InterpolationMode.Linear, CompositeMode.SourceOver);
        _dc.PopAxisAlignedClip();
        screen.SetInput(0, null, true);
        screen.SetInput(1, null, true);
        faded.SetInput(0, null, true);
        blur.SetInput(0, null, true);
    }
}
