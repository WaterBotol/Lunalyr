// GpuEffectsPreview luma: how bright each layer really is behind the lyric stage, next to the estimate that decides
// light or dark lyrics (Palette.TextUnbacked, LyricBackdrop.BeforeBacking from the album colours alone).
//
//   GpuEffectsPreview luma [-kind effects|patterns|all] [-only id,id] [-times 8,40] [-tile 640x360] [-palettes dark,bright,two]
//
// Prints one row per layer and palette: the estimate, the stage's measured mean and 90th-percentile luminance (WCAG
// relative luminance, the middle 70% x 50% of the frame, where the lyric stage sits), and which way each would turn the
// lyrics (dark above LyricInkDirector.DarkAbove).

using System.Globalization;
using Lunalyr.Core.Colour;
using Lunalyr.Render.Scene;

internal static partial class Preview
{
    public static int Luma(Args a)
    {
        var factories = a.Factories();
        using var surface = Surfaces.Make(a, 1);
        var inv = CultureInfo.InvariantCulture;
        Console.WriteLine("layer\tpalette\testimate\tmean\tp90\testimate says\tmeasured says");
        foreach (var name in a.Palettes)
        {
            var palette = Palettes.Named(name);
            var scene = new SceneSnapshot { Palette = palette };
            var estimate = palette.TextUnbacked ?? double.NaN;
            foreach (var factory in factories)
            {
                using var layer = factory.Create();
                surface.Prepare(layer);
                List<double> values = [];
                foreach (var time in a.Times)
                {
                    // Ten seconds of frames first, so colour fades from the layer's start have settled.
                    for (var t = time - 10; t < time; t += 0.25) surface.Draw([layer], scene, double.NaN, false, t, 0.25);
                    surface.Draw([layer], scene, double.NaN, false, time, 0.25);
                    var pixels = surface.ReadPixels();
                    int x0 = a.Width * 15 / 100, x1 = a.Width * 85 / 100, y0 = a.Height * 25 / 100, y1 = a.Height * 75 / 100;
                    for (var y = y0; y < y1; y += 2)
                        for (var x = x0; x < x1; x += 2)
                        {
                            var i = (y * a.Width + x) * 4; // BGRA
                            values.Add(0.2126 * Linear(pixels[i + 2]) + 0.7152 * Linear(pixels[i + 1]) + 0.0722 * Linear(pixels[i]));
                        }
                }
                values.Sort();
                var mean = values.Average();
                var p90 = values[(int)(values.Count * 0.9)];
                static string Says(double v) => v > LyricInkDirector.DarkAbove ? "dark" : v < LyricInkDirector.LightBelow ? "light" : "either";
                Console.WriteLine(string.Create(inv, $"{factory.Id}\t{name}\t{estimate:0.000}\t{mean:0.000}\t{p90:0.000}\t{Says(estimate)}\t{Says(mean)}"));
            }
        }
        return 0;
    }

    private static double Linear(byte channel)
    {
        var c = channel / 255.0;
        return c <= 0.04045 ? c / 12.92 : Math.Pow((c + 0.055) / 1.055, 2.4);
    }
}
