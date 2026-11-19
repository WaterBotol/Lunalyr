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

// GpuEffectsPreview meter [-only id,id] [-tile 480x270] [-palettes bright] [-frames 60]: how steady the lyrics' measured
// backdrop is. Every app background matching -only runs for -frames seconds at 4 frames a second under a stand-in lyric
// layer, as the Settings picture measures it; prints the value the lyrics were given each half second, in the lyrics'
// 0.05 steps, and how often the step changed.
internal static partial class Preview
{
    private sealed class Recorder : Lunalyr.Render.Scene.IRenderLayer
    {
        public double? Behind { get; private set; }
        public bool IsAnimating => true;
        public void CreateResources(Vortice.Direct2D1.ID2D1DeviceContext dc, Vortice.DirectWrite.IDWriteFactory dwrite, System.Numerics.Vector2 size, float scale) { }
        public void Resize(System.Numerics.Vector2 size, float scale) { }
        public void Render(in Lunalyr.Render.Scene.FrameContext frame) => Behind = frame.StageUnbacked;
        public void ReleaseResources() { }
        public void Dispose() { }
    }

    public static int Meter(Args a)
    {
        var all = Lunalyr.Shell.Rendering.WallpaperLayers.Backgrounds(new Lunalyr.Render.Backgrounds.BackgroundOptions());
        var factories = all.Where(f => a.Only is null || a.Only.Any(o => f.Id == o)).ToList();
        using var surface = Surfaces.Make(a, 1);
        var inv = CultureInfo.InvariantCulture;
        var seconds = a.Frames == 240 ? 60 : a.Frames;
        foreach (var name in a.Palettes)
        {
            var scene = new SceneSnapshot { Palette = Palettes.Named(name) };
            foreach (var factory in factories)
            {
                using var layer = factory.Create();
                var lyrics = new Recorder();
                surface.Prepare(layer);
                List<double> steps = [];
                for (var t = 0.0; t <= seconds; t += 0.25)
                {
                    surface.Draw([layer, lyrics], scene, double.NaN, false, t, 0.25, measureStage: true);
                    if (Math.Abs(t * 2 - Math.Round(t * 2)) < 1e-9 && t >= 2 && lyrics.Behind is { } v) steps.Add(Math.Round(v * 20) / 20);
                }
                var changes = 0;
                for (var i = 1; i < steps.Count; i++) if (steps[i] != steps[i - 1]) changes++;
                var sides = 0;
                bool? dark = null;
                foreach (var s in steps)
                {
                    bool? now = s > LyricInkDirector.DarkAbove ? true : s < LyricInkDirector.LightBelow ? false : dark;
                    if (dark is not null && now != dark) sides++;
                    dark = now;
                }
                Console.WriteLine(string.Create(inv,
                    $"{factory.Id}\t{name}\tmin {steps.DefaultIfEmpty(double.NaN).Min():0.00}\tmax {steps.DefaultIfEmpty(double.NaN).Max():0.00}\tstep changes {changes}/{Math.Max(0, steps.Count - 1)}\tlight/dark flips {sides}\t{string.Join(' ', steps.Select(s => s.ToString("0.00", inv)))}"));
            }
        }
        return 0;
    }
}
