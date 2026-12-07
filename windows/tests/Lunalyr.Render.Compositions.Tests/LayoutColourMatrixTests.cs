using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Platform.Readings;
using Lunalyr.Render.Compositions.Stage;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;

namespace Lunalyr.Render.Compositions.Tests;

/// <summary>
/// The text colour modes across the layouts (the Mac's LayoutColourMatrixTests, Test Builds 177 and 191): Sung sweep's
/// words are grey until sung, then carry two close cover colours (the Mac's f4bad58), as Album drift's carry the cover's,
/// in every layout without highlight cards. Drawn offscreen over the night palette.
/// </summary>
[Collection(GpuCollection.Name)]
public sealed class LayoutColourMatrixTests : IDisposable
{
    private const int Width = 960, Height = 540;
    private readonly Offscreen _stage = new(Width, Height);
    private static readonly Vector4 Background = Fixtures.Night.Base;
    private static readonly IWordBreaker Breaker = IcuWordBreaker.TryCreate() ?? (IWordBreaker)SimpleWordBreaker.Instance;

    public void Dispose() => _stage.Dispose();

    /// <summary>
    /// The layouts without highlight cards (Cutout's labels, Broadside's labels, Mosaic's bar and Portal's pill are cards).
    /// </summary>
    public static readonly TheoryData<string> Layouts = new()
    {
        "scattered", "constellation", "echo", "editorial", "spoken", "cascade", "hinge", "torque", "fable", "road",
    };

    private IRenderLayer Layer(string id)
    {
        IRenderLayerFactory factory = id switch
        {
            "scattered" => new ScatteredFactory(Breaker, Logger.Null),
            "constellation" => new ConstellationFactory(Breaker, Logger.Null),
            "echo" => new EchoFactory(Breaker, Logger.Null),
            "editorial" => new EditorialFactory(Breaker, Logger.Null),
            "spoken" => new SpokenFactory(Breaker, Logger.Null),
            "cascade" => new CascadeFactory(Breaker, Logger.Null),
            _ => StageFactories.All(Breaker, Logger.Null).Single(f => f.Id == id),
        };
        var layer = factory.Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), 1);
        return layer;
    }

    /// <summary>
    /// The pixels with colour in them (BGRA): lit, and with a spread between their channels (<paramref name="spread"/>)
    /// no grey has.
    /// </summary>
    private int Coloured(string id, SceneSnapshot scene, LyricColourMode mode, double time, int spread = 40)
    {
        using var layer = Layer(id);
        scene = scene with { Style = scene.Style with { ColourMode = mode } };
        for (var t = Math.Max(0, time - 1.5); t < time; t += 0.1) _stage.Render(layer, scene, t, 100 + t, 1, Background);
        _stage.Render(layer, scene, time, 100 + time, 1, Background);
        var pixels = _stage.Pixels();
        var count = 0;
        for (var i = 0; i < pixels.Length; i += 4)
        {
            int b = pixels[i], g = pixels[i + 1], r = pixels[i + 2];
            int max = Math.Max(r, Math.Max(g, b)), min = Math.Min(r, Math.Min(g, b));
            if (max > 90 && max - min > spread) count++;
        }
        return count;
    }

    /// <summary>
    /// The Mac's measure: the bright text pixels (OKLab L above 0.55, over the dark night wallpaper), and how many of them
    /// carry colour (OKLab chroma above 0.04).
    /// </summary>
    private (int Bright, int Coloured) Measure(string id, SceneSnapshot scene, LyricColourMode mode, double time)
    {
        using var layer = Layer(id);
        scene = scene with { Style = scene.Style with { ColourMode = mode } };
        for (var t = Math.Max(0, time - 1.5); t < time; t += 0.1) _stage.Render(layer, scene, t, 100 + t, 1, Background);
        _stage.Render(layer, scene, time, 100 + time, 1, Background);
        var pixels = _stage.Pixels();
        int bright = 0, coloured = 0;
        for (var i = 0; i < pixels.Length; i += 4)
        {
            var lab = Perceptual.ToOkLab(new Double3(pixels[i + 2] / 255.0, pixels[i + 1] / 255.0, pixels[i] / 255.0));
            if (!(lab.L > 0.55)) continue;
            bright++;
            if (lab.Chroma > 0.04) coloured++;
        }
        return (bright, coloured);
    }

    // Ported from LayoutColourMatrixTests.swift: testEveryLayoutCarriesEveryColourMode, for Sung sweep and Album drift
    // (the Mac's f4bad58: Sung sweep's sung words carry two close cover colours, so the check that they stayed grey and
    // white is gone and Sung sweep joins the modes whose sung words carry the colour). Measured once the first line has
    // been sung through ("rain" ends at 13.2 s; the next line starts at 13.6 s), as the Mac measures a line sung through.
    [Theory]
    [MemberData(nameof(Layouts))]
    public void Sung_words_carry_the_colour_in_sung_sweep_and_album_drift(string id)
    {
        var scene = Fixtures.English(LyricStyle.Default with { WordSymbols = false, ActionWords = false });
        foreach (var mode in new[] { LyricColourMode.SungSweep, LyricColourMode.AlbumDrift })
        {
            var (bright, coloured) = Measure(id, scene, mode, 13.3);
            var share = bright == 0 ? 0 : (double)coloured / bright;
            Assert.True(bright > 40, $"{id} draws its words");
            Assert.True(share > 0.5, $"{id} · {mode.Title()}: sung words carry the colour ({coloured} of {bright})");
        }
    }

    // Unsynced lyrics under Sung sweep are Static white (the Mac's Test Build 177), where Album drift sets them in the
    // palette's text colour, a pale tint of the cover (here the fallback cover's).
    [Fact]
    public void Unsynced_lyrics_in_sung_sweep_are_white()
    {
        var scene = Fixtures.Plain() with { Palette = PaletteMapper.Fallback };
        var drift = Coloured("editorial", scene, LyricColourMode.AlbumDrift, 5, spread: 16);
        var swept = Coloured("editorial", scene, LyricColourMode.SungSweep, 5, spread: 16);
        Assert.True(drift > 300, $"{drift} tinted pixels in Album drift");
        Assert.True(swept < 10, $"{swept} tinted pixels in Sung sweep");
    }
}
