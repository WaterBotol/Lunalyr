using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Platform.Readings;
using Lunalyr.Render.Compositions.Stage;
using Lunalyr.Render.Scene;
using Lunalyr.Shell.Demo;
using Lunalyr.Tools.CompositionPreview;
using static Lunalyr.Shell.Demo.LyricBuilder;

namespace Lunalyr.Render.Compositions.Tests;

/// <summary>
/// An action word's moving letters keep the size its layout fitted it to (the Mac's bf64d5e, LivelyGlyphFitTests). On the
/// Mac SwiftUI laid a word out again in its frame plus the renderer's display padding to draw it, so a word set to shrink
/// to fit (Hinge, Torque, Mosaic, Portal) was drawn at full size while its action ran. Windows bakes a word once, at the
/// size it fits (<see cref="StageLayer.Fitted"/>), and its letters are slices of that bake: these tests show it keeps
/// its place and size with its letters moving, and that Hinge moves it by the size it is drawn at.
/// </summary>
[Collection(GpuCollection.Name)]
public sealed class LivelyGlyphFitTests : IDisposable
{
    private const int Width = 960, Height = 540;
    private readonly Offscreen _stage = new(Width, Height);
    private static readonly Vector4 Background = Fixtures.Night.Base;
    private static readonly IWordBreaker Breaker = IcuWordBreaker.TryCreate() ?? (IWordBreaker)SimpleWordBreaker.Instance;

    /// <summary>A word far wider than any page or stage: it must shrink to fit.</summary>
    private const string LongWord = "Fallingfalling";

    public void Dispose() => _stage.Dispose();

    // Ported from LivelyGlyphFitTests.swift: testHingeActionTravelsInTheWordsDrawnSize
    [Fact]
    public void Hinge_action_travels_in_the_words_drawn_size()
    {
        Assert.Equal(100, StageLayer.Fitted(size: 200, width: 800, room: 400, shrink: 0.3));
        Assert.Equal(60, StageLayer.Fitted(size: 200, width: 800, room: 100, shrink: 0.3), 9); // no smaller than the shrink
        Assert.Equal(200, StageLayer.Fitted(size: 200, width: 300, room: 400, shrink: 0.3)); // a word that fits
    }

    public static readonly TheoryData<string> Layouts = new() { "hinge", "torque", "mosaic", "portal" };

    private static IRenderLayerFactory Factory(string id) => id switch
    {
        "hinge" => new HingeFactory(Breaker),
        "torque" => new TorqueFactory(Breaker),
        "mosaic" => new MosaicFactory(Breaker),
        _ => new PortalFactory(Breaker),
    };

    /// <summary>One line: "a", then the long word (a Dip in the list) from 10.4 s held 1 s, then "now".</summary>
    private static SceneSnapshot Scene(bool actions)
    {
        Sung[] line = [new("a", 10.0, 10.3), new(LongWord, 10.4, 11.4), new("now", 13.0, 14.5)];
        var lists = new WordAccentLists([], [new(LongWord.ToLowerInvariant(), WordAction.Dip)]);
        var result = LyricBuilder.Parse(LyricFormat.Ttml, Ttml("en", line), 30);
        return new SceneSnapshot
        {
            Title = "Fit", Artist = "Fixture Ensemble", Lyrics = result, Readings = new Dictionary<int, string>(),
            Palette = Fixtures.Night,
            Style = LyricStyle.Default with { ActionWords = actions, WordSymbols = false, WordLists = lists },
        };
    }

    /// <summary>The box of lit pixels (green above 128, as the Mac's test reads them), or null.</summary>
    private (int MinX, int MinY, int MaxX, int MaxY)? Ink(string id, bool actions, double time)
    {
        using var layer = Factory(id).Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), 1);
        var scene = Scene(actions);
        for (var t = Math.Max(0, time - 2.0); t < time; t += 0.25) _stage.Render(layer, scene, t, 100 + t, 1, Background);
        _stage.Render(layer, scene, time, 100 + time, 1, Background);
        var pixels = _stage.Pixels();
        int minX = int.MaxValue, minY = int.MaxValue, maxX = -1, maxY = -1;
        for (var y = 0; y < Height; y++)
            for (var x = 0; x < Width; x++)
            {
                if (pixels[(y * Width + x) * 4 + 1] <= 128) continue;
                minX = Math.Min(minX, x); maxX = Math.Max(maxX, x); minY = Math.Min(minY, y); maxY = Math.Max(maxY, y);
            }
        return maxX >= minX ? (minX, minY, maxX, maxY) : null;
    }

    // Ported from LivelyGlyphFitTests.swift: testAShrunkWordIsDrawnInItsOwnPlaceWhileItsLettersMove
    // On Windows the stage layouts bring a word in from its onset, so the moment taken is the end of the Dip (1.7 s on),
    // when its letters are still drawn one by one but have come back to rest: the same place and size as the word drawn
    // whole, and inside the stage (shrunk to fit), in each layout that shrinks words to fit.
    [Theory]
    [MemberData(nameof(Layouts))]
    public void A_shrunk_word_is_drawn_in_its_own_place_while_its_letters_move(string id)
    {
        const double moment = 10.4 + 1.695;
        var still = Ink(id, actions: false, moment);
        var live = Ink(id, actions: true, moment);
        Assert.NotNull(still);
        Assert.NotNull(live);
        var (s, l) = (still!.Value, live!.Value);
        Assert.True(s.MinX > 0 && s.MaxX < Width - 1, $"{id}: the word fits the stage ({s.MinX}…{s.MaxX})");
        Assert.True(Math.Abs(l.MinX - s.MinX) <= 3, $"{id}: left {l.MinX} against {s.MinX}");
        Assert.True(Math.Abs(l.MaxX - s.MaxX) <= 4, $"{id}: right {l.MaxX} against {s.MaxX}");
        Assert.True(Math.Abs(l.MinY - s.MinY) <= 3, $"{id}: top {l.MinY} against {s.MinY}");
        Assert.True(Math.Abs(l.MaxY - s.MaxY) <= 3, $"{id}: foot {l.MaxY} against {s.MaxY}");
    }
}
