using System.Numerics;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Platform.Readings;
using Lunalyr.Render.Compositions.Stage;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;

namespace Lunalyr.Render.Compositions.Tests;

/// <summary>The typing dots drawn in a break between verses, offscreen, in every layout.</summary>
[Collection(GpuCollection.Name)]
public sealed class InterludeDotsRenderTests : IDisposable
{
    private const int Width = 960, Height = 540;
    private readonly Offscreen _stage = new(Width, Height);
    private static readonly Vector4 Background = Fixtures.Night.Base;
    private static readonly IWordBreaker Breaker = IcuWordBreaker.TryCreate() ?? (IWordBreaker)SimpleWordBreaker.Instance;

    public void Dispose() => _stage.Dispose();

    public static TheoryData<string> Layouts()
    {
        var data = new TheoryData<string>();
        foreach (var id in new[] { "scattered", "constellation", "constellationEditorial", "echo", "editorial", "spoken", "cascade", "cutout" })
            data.Add(id);
        // Text messages shows its typing bubble in the thread instead (TextMessagesLayoutTests); Book keeps its page in
        // view (the Mac's list leaves both out).
        foreach (var factory in StageFactories.All(Breaker, Logger.Null))
            if (factory.Id != "textMessages") data.Add(factory.Id);
        return data;
    }

    private IRenderLayer Layer(string id)
    {
        IRenderLayerFactory factory = id switch
        {
            "scattered" => new ScatteredFactory(Breaker, Logger.Null),
            "constellation" => new ConstellationFactory(Breaker, Logger.Null),
            "constellationEditorial" => new ConstellationEditorialFactory(Breaker, Logger.Null),
            "echo" => new EchoFactory(Breaker, Logger.Null),
            "editorial" => new EditorialFactory(Breaker, Logger.Null),
            "spoken" => new SpokenFactory(Breaker, Logger.Null),
            "cascade" => new CascadeFactory(Breaker, Logger.Null),
            "cutout" => new CutoutFactory(Breaker, Logger.Null),
            _ => StageFactories.All(Breaker, Logger.Null).Single(f => f.Id == id),
        };
        var layer = factory.Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), 1);
        return layer;
    }

    private byte[] Frame(string id, bool dots, double time)
    {
        using var layer = Layer(id);
        var scene = ExtrasFixtures.KaraokeGap(LyricStyle.Default with { Credits = false, OpeningTitle = false, Interludes = dots });
        for (var t = time - 1.5; t < time; t += 0.1) _stage.Render(layer, scene, t, 100 + t, 1, Background);
        _stage.Render(layer, scene, time, 100 + time, 1, Background);
        return _stage.Pixels();
    }

    // Ported from RenderingPerformanceTests.swift: testTheInstrumentalCueRendersOverYourWallpaperInEveryLayout (the dots'
    // pixels are what the switch adds: a row of three, large, centred across the stage; nothing with the switch off)
    [Theory]
    [MemberData(nameof(Layouts))]
    public void TheInstrumentalCueRendersOverYourWallpaperInEveryLayout(string id)
    {
        // Paper Lanterns: a break from 8.5 s to 18.5 s, the dots well in at 12 s.
        var on = Frame(id, dots: true, 12);
        var off = Frame(id, dots: false, 12);
        int lit = 0, left = Width, right = -1, top = Height, bottom = -1;
        for (var y = 0; y < Height; y++)
        for (var x = 0; x < Width; x++)
        {
            var i = (y * Width + x) * 4;
            var difference = Math.Max(Math.Abs(on[i] - off[i]), Math.Max(Math.Abs(on[i + 1] - off[i + 1]), Math.Abs(on[i + 2] - off[i + 2])));
            if (difference < 40) continue;
            lit++;
            left = Math.Min(left, x);
            right = Math.Max(right, x);
            top = Math.Min(top, y);
            bottom = Math.Max(bottom, y);
        }
        Assert.True(lit > 600, $"large dots: {id} ({lit})");
        double width = right - left, height = bottom - top;
        Assert.True(Math.Abs((left + right) / 2.0 - Width / 2.0) < 10, $"centred: {id} ({left}…{right})");
        Assert.True(width > 1.6 * height, $"a row of three dots: {id} ({width}×{height})");
        // Three dots: two gaps across the row's middle.
        var middle = (top + bottom) / 2;
        var runs = 0;
        var inside = false;
        for (var x = left; x <= right; x++)
        {
            var i = (middle * Width + x) * 4;
            var shows = Math.Max(Math.Abs(on[i] - off[i]), Math.Abs(on[i + 1] - off[i + 1])) >= 40;
            if (shows && !inside) runs++;
            inside = shows;
        }
        Assert.True(runs == 3, $"three dots: {id} ({runs})");
    }
}
