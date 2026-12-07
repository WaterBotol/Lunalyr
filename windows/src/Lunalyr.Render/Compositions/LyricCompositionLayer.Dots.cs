// The instrumental break as three typing dots (the Mac's InterludeDotsView, fbce9a6 and d41c2ee, which replaced the
// thinking orb): large dots in the lyric colours that light and hop in turn, swell with the music when audio is
// captured, grow in, gather in the last two seconds and shrink into the next line's first word. The pose, colours and
// audio follower are Lunalyr.Core.Motion.InterludeDots; this draws them.
//
// Approximated: SwiftUI's per-dot drop shadow (radius 0.16 of a dot, 0.05 of a dot down) is drawn as a soft radial
// gradient under each dot, the edge of a disc blurred by about half that radius.

using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Core.Motion;
using Vortice.Direct2D1;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions;

/// <summary>
/// Where the interlude dots hear the music: the app's sound analysis while audio capture runs (set at start-up, as the
/// visualisers' sound is); null, the dots only take their turns. (Named for the thinking orb it first fed.)
/// </summary>
public static class OrbSound
{
    private static volatile Func<(double Level, double Bass, double Pulse)>? _source;

    public static void Use(Func<(double Level, double Bass, double Pulse)>? source) => _source = source;

    internal static (double Level, double Bass, double Pulse)? Latest() => _source?.Invoke();
}

internal abstract partial class LyricCompositionLayer
{
    private ID2D1SolidColorBrush? _dotsInk;
    private ID2D1GradientStopCollection? _dotsShadeStops;
    private ID2D1RadialGradientBrush? _dotsShade;
    private (int Inner, int Edge, int Outer, bool White) _dotsShadeKey = (-1, -1, -1, false);
    private readonly InterludeDotsAudioFollower _dotsAudio = new();

    /// <summary>
    /// The music for the dots while a break is on screen: level and onsets with a 60 ms attack and 250 ms release. Null
    /// when audio capture is off. Only stepped while the dots are drawn, so nothing runs outside a break.
    /// </summary>
    private InterludeDotsAudio? DotsAudio(double wall)
    {
        if (OrbSound.Latest() is not { } sound) return null;
        var (level, onset) = InterludeDots.Targets(sound.Level, sound.Bass, sound.Pulse);
        return _dotsAudio.Step(level, onset, wall);
    }

    private void DrawCue(ID2D1DeviceContext dc, InstrumentalCue cue, double yield = 1)
    {
        if (SceneShown is null || yield <= 0.002 || !(cue.Opacity > 0)) return;
        var reduce = ReduceMotion;
        var pose = InterludeDots.Pose(cue, reduce);
        var shown = (float)(yield * pose.Opacity);
        if (!(shown > 0.002f)) return;
        var ink = SettledInk;
        OkLab? accent = ink.Accent is { } a ? Perceptual.ToOkLab(new Lunalyr.Core.Colour.Double3(a.R, a.G, a.B)) : null;
        var colours = InterludeDots.Colours(ink, accent, OkLab.White);
        var dimmest = InterludeDots.DimmestFor(ink);
        // The dot's size in points from the type's, then in pixels.
        var dot = InterludeDots.Dot(BaseSize / Scale) * Scale;
        var step = dot * (1 + InterludeDots.Gap) * pose.Scale;
        var radius = dot / 2 * pose.Scale * pose.DotScale;
        if (!(radius > 0.05)) return;
        var blur = dot * 0.16 / 2;
        var drop = (float)(dot * 0.05);
        var centre = StageCentre;
        dc.Transform = Matrix3x2.Identity;
        if (!EnsureDotBrushes(dc, radius, blur, colours.Shade.L > 0.5)) return;
        var outer = (float)(radius + 2.5 * blur);
        for (var index = 0; index < 3; index++)
        {
            var wave = InterludeDots.Wave(index, cue.Elapsed);
            var at = centre + new Vector2((float)((index - 1) * step),
                                          (float)(dot * InterludeDots.Hop * (reduce ? 0 : 0.5 - wave) * pose.Scale));
            var lit = (float)(dimmest + (1 - dimmest) * wave) * shown;
            var shadeAt = at + new Vector2(0, drop);
            _dotsShade!.Center = shadeAt;
            _dotsShade.GradientOriginOffset = Vector2.Zero;
            _dotsShade.RadiusX = _dotsShade.RadiusY = outer;
            _dotsShade.Opacity = Math.Clamp((float)colours.ShadeOpacity * lit, 0, 1);
            dc.FillEllipse(new Ellipse(shadeAt, outer, outer), _dotsShade);
            var c = Perceptual.ToColour(colours[index]);
            _dotsInk!.Color = new Color4((float)c.R, (float)c.G, (float)c.B, Math.Clamp(lit, 0, 1));
            dc.FillEllipse(new Ellipse(at, (float)radius, (float)radius), _dotsInk);
        }
    }

    /// <summary>
    /// The dots' brush, and the shade's soft disc: a radial gradient, solid to a blur inside the dot's edge, half at the
    /// edge and gone 2.5 blurs out, remade only when those proportions (to 1/64) or the shade's colour change.
    /// </summary>
    private bool EnsureDotBrushes(ID2D1DeviceContext dc, double radius, double blur, bool white)
    {
        try
        {
            _dotsInk ??= dc.CreateSolidColorBrush(new Color4(1, 1, 1, 1));
            var outer = radius + 2.5 * blur;
            var key = (Step((radius - blur) / outer), Step(radius / outer), Step((radius + blur) / outer), white);
            if (_dotsShade is not null && _dotsShadeKey == key) return true;
            _dotsShade?.Dispose();
            _dotsShadeStops?.Dispose();
            _dotsShade = null;
            var shade = white ? 1f : 0f;
            _dotsShadeStops = dc.CreateGradientStopCollection(
            [
                new GradientStop(0, new Color4(shade, shade, shade, 1)),
                new GradientStop(key.Item1 / 64f, new Color4(shade, shade, shade, 1)),
                new GradientStop(Math.Max(key.Item1, key.Item2) / 64f, new Color4(shade, shade, shade, 0.5f)),
                new GradientStop(Math.Max(key.Item2, key.Item3) / 64f, new Color4(shade, shade, shade, 0.16f)),
                new GradientStop(1, new Color4(shade, shade, shade, 0)),
            ], Gamma.StandardRgb, ExtendMode.Clamp);
            _dotsShade = dc.CreateRadialGradientBrush(new RadialGradientBrushProperties(), _dotsShadeStops);
            _dotsShadeKey = key;
            return true;
        }
        catch (SharpGen.Runtime.SharpGenException)
        {
            return false;
        }

        static int Step(double fraction) => (int)Math.Round(Math.Clamp(fraction, 0, 1) * 64);
    }

    private void ReleaseDots()
    {
        _dotsShade?.Dispose();
        _dotsShade = null;
        _dotsShadeStops?.Dispose();
        _dotsShadeStops = null;
        _dotsShadeKey = (-1, -1, -1, false);
        _dotsInk?.Dispose();
        _dotsInk = null;
    }
}
