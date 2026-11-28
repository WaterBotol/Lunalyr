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
/// The text colour modes across the layouts (the Mac's LayoutColourMatrixTests, Test Build 177): Sung sweep's words are
/// grey swept white in every layout without highlight cards, with none of the cover's colours in them, where Album drift
/// colours them. Drawn offscreen over the night palette.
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
        "scattered", "constellation", "echo", "editorial", "spoken", "cascade", "hinge", "torque", "fable",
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

    // Sung sweep: no hue in the words, mid-word ("dreaming") or once the line is sung through ("rain"), where Album drift
    // colours them from the cover.
    [Theory]
    [MemberData(nameof(Layouts))]
    public void Sung_sweep_words_stay_uncoloured(string id)
    {
        var scene = Fixtures.English(LyricStyle.Default with { WordSymbols = false, ActionWords = false });
        foreach (var time in new[] { 11.0, 12.6 })
        {
            var swept = Coloured(id, scene, LyricColourMode.SungSweep, time);
            var drift = Coloured(id, scene, LyricColourMode.AlbumDrift, time);
            Assert.True(drift > 1000, $"{id} at {time}: {drift} coloured pixels in Album drift");
            Assert.True(swept < 40, $"{id} at {time}: {swept} coloured pixels in Sung sweep ({drift} in Album drift)");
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
