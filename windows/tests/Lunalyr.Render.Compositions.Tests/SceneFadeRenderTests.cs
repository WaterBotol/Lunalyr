using System.Numerics;
using Lunalyr.Platform.Readings;
using Lunalyr.Render.Engine;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;
using Vortice.Direct2D1;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions.Tests;

/// <summary>
/// The engine's scene cross-fade with a real lyric layer: the layer, still holding the old song, draws it once more onto
/// the leaving picture; mid-fade both are on screen, and once settled the frame is the new song's alone.
/// </summary>
[Collection(GpuCollection.Name)]
public sealed class SceneFadeRenderTests : IDisposable
{
    private const int Width = 640, Height = 360;
    private readonly Offscreen _stage = new(Width, Height);

    public void Dispose() => _stage.Dispose();

    private static int Lit(byte[] pixels)
    {
        var count = 0;
        for (var i = 0; i < pixels.Length; i += 4)
            if (pixels[i] + pixels[i + 1] + pixels[i + 2] > 3 * 110) count++;
        return count;
    }

    /// <summary>One engine-like frame: the fader, then the lyrics at the incoming presence.</summary>
    private byte[] Frame(IRenderLayer layer, LyricSceneFader fader, SceneSnapshot scene, double song, double wall)
    {
        var dc = _stage.Dc;
        dc.Target = _stage.Target;
        dc.BeginDraw();
        dc.Transform = Matrix3x2.Identity;
        dc.Clear(new Color4(0, 0, 0, 1));
        var frame = new FrameContext
        {
            Dc = dc, DWrite = _stage.DWrite, D2DFactory = _stage.Factory, Size = new Vector2(Width, Height), Scale = 1,
            WallSeconds = wall, SongSeconds = song, IsPlaying = true, Scene = scene, DeltaSeconds = 1 / 60.0,
        };
        var incoming = fader.Draw(frame, 1, (previous, time) => LyricSceneFader.Capture(dc, Width, Height, () =>
            layer.Render(previous with { SongSeconds = time, WallSeconds = wall, DeltaSeconds = 0 })));
        if (incoming > 0.001)
        {
            dc.Transform = Matrix3x2.Identity;
            dc.PushLayer(new LayerParameters1
            {
                ContentBounds = new Vortice.RawRectF(0, 0, Width, Height), MaskTransform = Matrix3x2.Identity,
                MaskAntialiasMode = AntialiasMode.PerPrimitive, Opacity = (float)incoming, LayerOptions = LayerOptions1.None,
            }, null!);
            layer.Render(frame);
            dc.PopLayer();
        }
        dc.EndDraw().CheckError();
        dc.Target = null;
        fader.Drew(frame);
        return _stage.Pixels();
    }

    [Fact]
    public void ASongChangeHoldsBothMidFadeAndOnlyTheNewOnceSettled()
    {
        var factory = new EditorialFactory(IcuWordBreaker.TryCreate(), null);
        var layer = factory.Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), 1);
        using var fader = new LyricSceneFader();
        var a = Fixtures.English();
        var b = Fixtures.Japanese();

        _stage.Settle([layer], a, 11.3, 100, 1);
        Frame(layer, fader, a, 11.3, 100);
        var before = Lit(Frame(layer, fader, a, 11.32, 100.02));
        Assert.True(before > 200, $"{before}: the first song should show");

        // The song changes: the old stage is still there, near full strength, on the first frame of the fade.
        var mid = Lit(Frame(layer, fader, b, 12.8, 100.04));
        Assert.True(fader.Fading);
        Assert.True(mid >= before * 0.6, $"{mid} of {before}: the old song should still show as the fade begins");

        // Settled: the new song alone, as an un-faded frame draws it.
        var wall = 100.04;
        for (var i = 0; i < 120 && fader.Fading; i++) Frame(layer, fader, b, 12.8, wall += 1 / 60.0);
        Assert.False(fader.Fading);
        _stage.Settle([layer], b, 12.8, wall, 1);
        var faded = Frame(layer, fader, b, 12.8, wall += 1 / 60.0);
        _stage.Render([layer], b, 12.8, wall, 1);
        var plain = _stage.Pixels();
        Assert.Equal((double)Lit(plain), Lit(faded), Lit(plain) * 0.03 + 5);
    }
}
