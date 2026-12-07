// Karaoke mode's five scenes drawn in code, the maths side, ported from the Mac's KaraokeScenes.swift (ccc0e20, 81db2b9;
// Lunalyr's own lines): the backgrounds for a song with no music video (nothing licensed). Every scene is a pure function
// of time: the same time draws the same frame, so a paused song shows a still. Every motion turns a whole number of times
// in the scene's period, so the scene repeats exactly and shows no jump where it wraps. Nothing flashes: lights fade,
// slowly. The timing, the scatter, the city's towers and the highway's trails are here; Lunalyr.Render's
// KaraokeScenePainter draws them with Direct2D.

using Lunalyr.Core.Compositions;

namespace Lunalyr.Core.Karaoke.Backdrop;

/// <summary>The scenes' clock (Mac <c>KaraokeSceneView</c>'s statics).</summary>
public static class KaraokeScenes
{
    /// <summary>The frame rate the scenes are made for: their motion is slow, and 30 fps halves the cost of 60 with no visible difference.</summary>
    public const double FramesPerSecond = 30;

    /// <summary>How fast time runs under Reduce Motion.</summary>
    public const double ReduceMotionRate = 0.1;

    /// <summary>Every scene moves, so it needs a frame clock while it is seen.</summary>
    public static bool Moves(KaraokeScene scene) => Enum.IsDefined(scene);

    /// <summary>Seconds after which the scene repeats exactly. The city's slowest layer of towers takes four minutes to pass once; the rest a minute.</summary>
    public static double Period(KaraokeScene scene) => scene == KaraokeScene.City ? 240 : 60;

    /// <summary>The time the scene is drawn at, Reduce Motion applied.</summary>
    public static double SceneTime(double time, bool reduceMotion) => reduceMotion ? time * ReduceMotionRate : time;

    /// <summary>Where in its loop the scene is, 0 up to 1.</summary>
    public static double LoopPhase(KaraokeScene scene, double time, bool reduceMotion = false)
    {
        var p = SceneTime(time, reduceMotion) / Period(scene);
        if (!double.IsFinite(p)) return 0;
        var u = p - Math.Floor(p);
        // A tiny negative time can round up to exactly 1.
        return u >= 1 ? 0 : u;
    }

    // ---- The drawing's maths ----

    /// <summary>The same scatter the approved renders were drawn with.</summary>
    public static double Hash(int i, double k = 1)
    {
        var v = Math.Sin(i * 12.9898 * k + 78.233) * 43758.5453;
        return v - Math.Floor(v);
    }

    public static double Frac(double x) => x - Math.Floor(x);

    public static double Smoothstep(double a, double b, double x)
    {
        var k = Math.Min(1, Math.Max(0, (x - a) / (b - a)));
        return k * k * (3 - 2 * k);
    }

    /// <summary>An angle turning <paramref name="turns"/> whole times per loop.</summary>
    public static double Angle(double u, int turns) => 2 * Math.PI * turns * u;

    /// <summary>The error function (Abramowitz and Stegun 7.1.26, within 1.5e-7): .NET has none.</summary>
    public static double Erf(double x)
    {
        var sign = x < 0 ? -1 : 1;
        x = Math.Abs(x);
        var t = 1 / (1 + 0.3275911 * x);
        var y = 1 - ((((1.061405429 * t - 1.453152027) * t + 1.421413741) * t - 0.284496736) * t + 0.254829592) * t * Math.Exp(-x * x);
        return sign * y;
    }

    /// <summary>
    /// A disc of radius <paramref name="r"/> seen through a blur of <paramref name="sigma"/>, as eleven radial-gradient
    /// stops (opacity at each share of the reach) and the reach: the blur of the renders without a full-screen blur pass.
    /// </summary>
    public static (double[] Opacities, double Reach) SoftDisc(double opacity, double r, double sigma)
    {
        var reach = r + 2.6 * sigma;
        var s = sigma * Math.Sqrt(2);
        var stops = new double[11];
        for (var k = 0; k <= 10; k++)
        {
            var d = k / 10.0 * reach;
            stops[k] = opacity * 0.5 * (Erf((r - d) / s) + Erf((r + d) / s));
        }
        return (stops, reach);
    }

    // ---- City at night ----

    public static readonly double[] CityShades = [0.16, 0.10, 0.04];
    public static readonly int[] CityCounts = [14, 10, 7];

    /// <summary>Whole passes of each layer per loop (240 s): 240, 120 and 60 s each.</summary>
    public static readonly int[] CityTurns = [1, 2, 4];

    /// <summary>A window that fades slowly in and out, in tile coordinates.</summary>
    public readonly record struct FadingWindow(KaraokeRect Rect, bool Warm, int Seed);

    /// <summary>One layer of towers, laid out twice side by side so a single fill shifted by up to one tile covers the screen.</summary>
    public sealed record TowerLayer(IReadOnlyList<KaraokeRect> Towers, IReadOnlyList<KaraokeRect> Warm, IReadOnlyList<KaraokeRect> Cool,
        IReadOnlyList<FadingWindow> Fading, double Tile);

    public static TowerLayer Towers(int layer, double w, double h)
    {
        var count = CityCounts[layer];
        var bw = w / (count - 2);
        var tile = bw * count;
        var towers = new List<KaraokeRect>();
        var warm = new List<KaraokeRect>();
        var cool = new List<KaraokeRect>();
        var fading = new List<FadingWindow>();
        for (var copy = 0; copy < 2; copy++)
        {
            for (var i = 0; i < count; i++)
            {
                var bh = h * (0.25 + 0.35 * Hash(i + layer * 31) + 0.1 * layer);
                var rect = new KaraokeRect(copy * tile + i * bw, h - bh, bw * (0.7 + 0.25 * Hash(i, 3)), bh);
                towers.Add(rect);
                var win = h * 0.012 * (3 - layer);
                var row = 0;
                var y = rect.Y + win * 2;
                while (y < h - win * 2)
                {
                    var col = 0;
                    var x0 = rect.X + win;
                    while (x0 < rect.MaxX - win * 2)
                    {
                        var lit = Hash(i * 97 + row * 13 + col + layer * 1000, 1.3);
                        if (lit > 0.55)
                        {
                            var isWarm = Hash(row + col * 7 + i, 2.1) > 0.3;
                            var r = new KaraokeRect(x0, y, win, win * 1.3);
                            if (lit > 0.995)
                            {
                                if (copy == 0) fading.Add(new FadingWindow(r, isWarm, i * 31 + row * 7 + col));
                            }
                            else if (isWarm)
                            {
                                warm.Add(r);
                            }
                            else
                            {
                                cool.Add(r);
                            }
                        }
                        x0 += win * 2.2;
                        col++;
                    }
                    y += win * 2.6;
                    row++;
                }
            }
        }
        return new TowerLayer(towers, warm, cool, fading, tile);
    }

    // ---- Highway ----

    /// <summary>One car's long-exposure trail, from (X0, Y0) to (X1, Y1).</summary>
    /// <param name="Fade">Fades in out of the vanishing point.</param>
    /// <param name="Near">How near its front end is, 0 at the vanishing point to 1.</param>
    public readonly record struct Trail(double X0, double Y0, double X1, double Y1, bool White, double Fade, double Near);

    /// <summary>Eight lanes of ten cars: white coming towards us on the right, red going away on the left.</summary>
    public static Trail[] Trails(double w, double h, double u)
    {
        var vanishX = w * 0.5;
        var vanishY = h * 0.42;
        var trails = new Trail[80];
        var n = 0;
        for (var lane = 0; lane < 8; lane++)
        {
            var spread = (lane - 3.5) / 3.5;
            var towards = lane >= 4;
            for (var car = 0; car < 10; car++)
            {
                var start = Hash(lane * 17 + car, 3);
                var phase = towards ? Frac(start + 11 * u) : Frac(start + 7 * u);
                var a = Math.Pow(phase, 2.2);
                var b = Math.Pow(Math.Min(1, phase + 0.18), 2.2);
                // Out of the vanishing point gently; off the foot of the screen.
                trails[n++] = new Trail(vanishX + spread * w * 0.75 * a, vanishY + (h - vanishY) * a * 1.1,
                    vanishX + spread * w * 0.75 * b, vanishY + (h - vanishY) * b * 1.1, towards, Smoothstep(0, 0.12, phase), b);
            }
        }
        return trails;
    }

    // ---- Aurora ----

    /// <summary>The ridge's outline, from the bottom-left corner along the skyline to the bottom-right.</summary>
    public static (double X, double Y)[] Ridge(double w, double h)
    {
        var points = new (double, double)[43];
        points[0] = (0, h);
        for (var s = 0; s <= 40; s++) points[s + 1] = (w * s / 40, h * (0.66 + 0.12 * Hash(s, 9) + 0.06 * Math.Sin(s * 0.7)));
        points[42] = (w, h);
        return points;
    }
}
