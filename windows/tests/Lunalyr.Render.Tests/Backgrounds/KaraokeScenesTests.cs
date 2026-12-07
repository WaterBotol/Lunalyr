// Karaoke mode's scenes drawn in code, ported from the Mac's KaraokeScenesTests.swift (ccc0e20, 8685563): the pixel tests,
// drawn offscreen on WARP and read back. The clock and folder tests are in Lunalyr.Core.Tests (KaraokeVideoFolderTests);
// testTiming and testProductionSheet are the Mac's env-gated renders and aren't ported.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.Backdrop;
using Lunalyr.Render.Backgrounds;
using Lunalyr.Render.Diagnostics;
using Lunalyr.Render.Scene;
using Vortice.Mathematics;

namespace Lunalyr.Render.Tests.Backgrounds;

public sealed class KaraokeScenesTests : IDisposable
{
    private readonly Dictionary<(KaraokeScene, int, int), (OffscreenSurface Surface, KaraokeScenePainter Painter)> _drawn = [];

    public void Dispose()
    {
        foreach (var (surface, painter) in _drawn.Values)
        {
            painter.Dispose();
            surface.Dispose();
        }
    }

    /// <summary>A frame, read back: BGRA, premultiplied, 8 bits.</summary>
    private sealed record Frame(int Width, int Height, byte[] Bytes)
    {
        private static double Luma(byte[] b, int p) => (0.2126 * b[p + 2] + 0.7152 * b[p + 1] + 0.0722 * b[p]) / 255;

        public double MeanLuma
        {
            get
            {
                var sum = 0.0;
                for (var p = 0; p < Bytes.Length; p += 4) sum += Luma(Bytes, p);
                return sum / (Width * Height);
            }
        }

        /// <summary>The spread of luma: zero for a flat colour.</summary>
        public double LumaDeviation
        {
            get
            {
                var mean = MeanLuma;
                var sum = 0.0;
                for (var p = 0; p < Bytes.Length; p += 4) sum += (Luma(Bytes, p) - mean) * (Luma(Bytes, p) - mean);
                return Math.Sqrt(sum / (Width * Height));
            }
        }

        /// <summary>The mean absolute difference per colour channel, 0 to 1.</summary>
        public double Difference(Frame other)
        {
            Assert.Equal(Bytes.Length, other.Bytes.Length);
            long sum = 0;
            for (var i = 0; i < Bytes.Length; i++)
                if (i % 4 != 3) sum += Math.Abs(Bytes[i] - other.Bytes[i]);
            return sum / (double)(Width * Height * 3) / 255;
        }
    }

    /// <summary>The scene at time <paramref name="t"/> over a clear surface (the Mac's KaraokeSceneView(scene:time:reduceMotion:)).</summary>
    private Frame Draw(KaraokeScene scene, double t, int width = 320, int height = 180, bool reduceMotion = false)
    {
        if (!_drawn.TryGetValue((scene, width, height), out var drawn))
        {
            var surface = new OffscreenSurface(width, height);
            var painter = new KaraokeScenePainter(scene);
            painter.CreateResources(surface.Context, surface.Size, surface.Scale);
            _drawn[(scene, width, height)] = drawn = (surface, painter);
        }
        var dc = drawn.Surface.Context;
        dc.BeginDraw();
        dc.Clear(new Color4(0, 0, 0, 0));
        drawn.Painter.Draw(dc, KaraokeScenes.LoopPhase(scene, t, reduceMotion));
        dc.EndDraw().CheckError();
        return new Frame(width, height, drawn.Surface.ReadPixels());
    }

    public static TheoryData<KaraokeScene> Scenes => [.. KaraokeChoices.Scenes];

    [Theory]
    [MemberData(nameof(Scenes))]
    public void EveryScenePaintsAPictureAtTwoSizes(KaraokeScene scene)
    {
        // Ported from KaraokeScenesTests.swift: testEveryScenePaintsAPictureAtTwoSizes
        foreach (var (w, h) in new[] { (320, 180), (480, 360) })
        {
            var f = Draw(scene, 8.9, w, h);
            Assert.True(f.MeanLuma > 0.02, $"{scene} at {w}x{h} is not black ({f.MeanLuma})");
            Assert.True(f.LumaDeviation > 0.02, $"{scene} at {w}x{h} is a picture, not a flat colour ({f.LumaDeviation})");
            // Opaque all over: nothing behind shows through.
            for (var p = 3; p < f.Bytes.Length; p += 4) Assert.Equal(255, f.Bytes[p]);
        }
    }

    [Theory]
    [MemberData(nameof(Scenes))]
    public void EverySceneMoves(KaraokeScene scene)
    {
        // Ported from KaraokeScenesTests.swift: testEverySceneMoves
        Assert.True(KaraokeScenes.Moves(scene));
        Assert.True(Draw(scene, 10).Difference(Draw(scene, 11)) > 0.0005, $"{scene} changes over a second");
    }

    [Theory]
    [MemberData(nameof(Scenes))]
    public void TheSameTimeDrawsTheSameFrame(KaraokeScene scene)
    {
        // Ported from KaraokeScenesTests.swift: testTheSameTimeDrawsTheSameFrame
        Assert.Equal(0, Draw(scene, 33.3).Difference(Draw(scene, 33.3)));
    }

    [Theory]
    [MemberData(nameof(Scenes))]
    public void EverySceneRepeatsAfterItsPeriod(KaraokeScene scene)
    {
        // Ported from KaraokeScenesTests.swift: testEverySceneRepeatsAfterItsPeriod
        var period = KaraokeScenes.Period(scene);
        foreach (var t in new[] { 3.7, 41.2 })
            Assert.True(Draw(scene, t).Difference(Draw(scene, t + period)) < 0.0005, $"{scene} at {t} and one period on");
    }

    [Theory]
    [MemberData(nameof(Scenes))]
    public void NoSceneJumpsWhereItWraps(KaraokeScene scene)
    {
        // Ported from KaraokeScenesTests.swift: testNoSceneJumpsWhereItWraps
        const double step = 1.0 / 30;
        var period = KaraokeScenes.Period(scene);
        var seam = Draw(scene, period - step / 2).Difference(Draw(scene, period + step / 2));
        var typical = 0.0;
        foreach (var t in new[] { 7.0, 19.0, 28.5, 50.0 })
            typical = Math.Max(typical, Draw(scene, t - step / 2).Difference(Draw(scene, t + step / 2)));
        Assert.True(seam <= typical * 2 + 0.0005, $"{scene}: the wrap is a frame like any other ({seam} against {typical})");
    }

    [Theory]
    [MemberData(nameof(Scenes))]
    public void ReduceMotionSlowsTimeToATenth(KaraokeScene scene)
    {
        // Ported from KaraokeScenesTests.swift: testReduceMotionSlowsTimeToATenth (the pictures)
        var slowed = Draw(scene, 77, reduceMotion: true);
        var tenth = Draw(scene, 7.7);
        Assert.True(slowed.Difference(tenth) < 0.0005, $"{scene}");
        // A second under Reduce Motion moves less than a tenth of a second does at full speed would suggest.
        var next = Draw(scene, 78, reduceMotion: true);
        var full = Draw(scene, 7.7 + 1);
        Assert.True(slowed.Difference(next) < tenth.Difference(full) + 1e-9, $"{scene} is slower");
    }

    [Theory]
    [MemberData(nameof(Scenes))]
    public void NothingFlashes(KaraokeScene scene)
    {
        // Ported from KaraokeScenesTests.swift: testNothingFlashes
        double? last = null;
        var worst = 0.0;
        for (var f = 0; f < 60; f++)
        {
            var luma = Draw(scene, 20 + f / 30.0, 192, 108).MeanLuma;
            if (last is { } previous) worst = Math.Max(worst, Math.Abs(luma - previous));
            last = luma;
        }
        Assert.True(worst < 0.01, $"{scene}: no frame-to-frame flash ({worst})");
    }

    [Theory]
    [MemberData(nameof(Scenes))]
    public void NoStepBetweenFramesStandsOut(KaraokeScene scene)
    {
        // Ported from KaraokeScenesTests.swift: testNoStepBetweenFramesStandsOut
        var steps = new List<double>();
        var last = Draw(scene, 30, 192, 108);
        for (var f = 1; f <= 90; f++)
        {
            var next = Draw(scene, 30 + f / 30.0, 192, 108);
            steps.Add(last.Difference(next));
            last = next;
        }
        steps.Sort();
        var median = steps[steps.Count / 2];
        Assert.True(steps[^1] < median * 4 + 0.002, $"{scene}: steps {median} … {steps[^1]}");
    }

    /// <summary>
    /// The Mac's testProductionSheet, as one picture per scene (set LUNALYR_KARAOKE_SCENES_OUT to a folder): each scene at
    /// 8.9 s and the highway at 18 s, at 960 × 540. Skipped otherwise.
    /// </summary>
    [Fact]
    public void ProductionPictures()
    {
        var output = Environment.GetEnvironmentVariable("LUNALYR_KARAOKE_SCENES_OUT");
        if (string.IsNullOrEmpty(output)) return;
        Directory.CreateDirectory(output);
        foreach (var (scene, t) in KaraokeChoices.Scenes.Select(s => (s, 8.9)).Append((KaraokeScene.Highway, 18.0)))
        {
            Draw(scene, t, 960, 540);
            _drawn[(scene, 960, 540)].Surface.SavePng(Path.Combine(output, $"scene-{scene.Raw()}-{t:0.#}s.png"));
        }
    }

    [Fact]
    public void TheLayerHasItsSceneId()
    {
        foreach (var scene in KaraokeChoices.Scenes)
            Assert.Equal("karaoke.scene." + scene.Raw(), new KaraokeSceneLayerFactory(scene).Id);
    }

    [Fact]
    public void TheLayerDrawsTheSceneUnderItsShade()
    {
        using var surface = new OffscreenSurface(320, 180);
        using var layer = new KaraokeSceneLayerFactory(KaraokeScene.Sea, new BackgroundOptions { Grain = false }).Create();
        surface.Prepare(layer);
        surface.Draw(layer, new SceneSnapshot(), 12);
        var pixels = surface.ReadPixels();
        var sum = 0.0;
        for (var p = 0; p < pixels.Length; p += 4) sum += pixels[p] + pixels[p + 1] + pixels[p + 2];
        Assert.True(sum / (pixels.Length / 4 * 3) > 10, "the sunset shows through the scrim");
        Assert.True(layer.IsAnimating);
    }
}
