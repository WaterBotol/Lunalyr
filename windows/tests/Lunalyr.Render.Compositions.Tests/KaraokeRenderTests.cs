// Karaoke mode's stage drawn offscreen through the lyric layer (the Mac's Test Build 178, and Test Builds 180–191's
// numbered countdown, karaoke title and LyricLayerView wiring: cf423e4, 9787454, 23fe510). Windows' own tests: the Mac
// tests its stage by itself (KaraokeLooksRenderTests ports those).

using System.Numerics;
using Lunalyr.Core.Logging;
using Lunalyr.Platform.Readings;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;

namespace Lunalyr.Render.Compositions.Tests;

[Collection(GpuCollection.Name)]
public sealed class KaraokeRenderTests : IDisposable
{
    private const int Width = 960, Height = 540;
    private const float Scale = 1;
    private readonly Offscreen _stage = new(Width, Height);
    private readonly Sink _sink = new();
    private readonly Logger _logger;
    private static readonly Vector4 Background = Fixtures.Night.Base;

    // At 960 × 540: type 31 (0.085 × 540 / 1.5), margins 67.2, baselines 450.1 (top) and 494.1 (bottom).
    private const int Margin = 67;
    private const int TopBaseline = 450, BottomBaseline = 494;
    // The corner title "Paper Lanterns · Fixture Ensemble" sits above this, top left.
    private const int CornerFoot = 60;
    // The countdown's badge: a disc 0.68 type round, at the left margin over the top row.
    private const int BadgeTop = TopBaseline - 85, BadgeFoot = TopBaseline - 26, BadgeRight = Margin + 60;

    public KaraokeRenderTests() => _logger = new Logger(LogLevel.Warn, _sink);

    public void Dispose() => _stage.Dispose();

    private sealed class Sink : ILogSink
    {
        public List<string> Entries { get; } = [];
        public void Write(in LogEntry entry) => Entries.Add(entry.ToString() ?? "");
    }

    private IRenderLayer Layer()
    {
        var layer = new EditorialFactory(IcuWordBreaker.TryCreate(), _logger).Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), Scale);
        return layer;
    }

    private static SceneSnapshot Karaoke(SceneSnapshot scene) => scene with { Karaoke = true };

    private byte[] Frame(IRenderLayer layer, SceneSnapshot scene, double time, bool playing = true)
    {
        _stage.Render(layer, scene, time, 100, Scale, Background, playing);
        return _stage.Pixels();
    }

    private static IEnumerable<(int X, int Y)> Where(byte[] pixels, Func<int, int, int, bool> match,
                                                      int fromY = 0, int toY = Height, int fromX = 0, int toX = Width)
    {
        for (var y = fromY; y < toY; y++)
        for (var x = fromX; x < toX; x++)
        {
            var i = (y * Width + x) * 4;
            // BGRA.
            if (match(pixels[i + 2], pixels[i + 1], pixels[i])) yield return (x, y);
        }
    }

    private static bool White(int r, int g, int b) => r > 225 && g > 225 && b > 225;
    // Karaoke blue, (0.16, 0.45, 1.0): about (41, 115, 255).
    private static bool Blue(int r, int g, int b) => b > 200 && r < 110 && g is > 70 and < 170;
    private static bool Bright(int r, int g, int b) => r + g + b > 3 * 60;

    private static int Differing(byte[] a, byte[] b)
    {
        var count = 0;
        for (var i = 0; i < a.Length; i += 4)
            if (Math.Abs(a[i] - b[i]) + Math.Abs(a[i + 1] - b[i + 1]) + Math.Abs(a[i + 2] - b[i + 2]) > 60) count++;
        return count;
    }

    [Fact]
    public void TheStageDrawsTwoRowsAtTheFoot()
    {
        using var layer = Layer();
        // The first verse's two lines, both in, nothing sung yet (the countdown's badge waits over the top row).
        var pixels = Frame(layer, Karaoke(ExtrasFixtures.KaraokeGap()), 0.9);
        var white = Where(pixels, White, fromY: CornerFoot).Where(p => !(p.X < BadgeRight && p.Y is > BadgeTop and < BadgeFoot)).ToList();
        Assert.True(white.Count > 500, $"{white.Count}");
        // Nothing above the rows but the corner title and the badge.
        Assert.DoesNotContain(white, p => p.Y < TopBaseline - 45);
        var top = white.Where(p => p.Y is > TopBaseline - 30 and < TopBaseline - 2).ToList();
        var bottom = white.Where(p => p.Y is > BottomBaseline - 22 and < BottomBaseline + 2).ToList();
        Assert.True(top.Count > 200 && bottom.Count > 200, $"top {top.Count}, bottom {bottom.Count}");
        // The top row starts at the left margin; the bottom row ends at the right margin.
        Assert.InRange(top.Min(p => p.X), Margin - 2, Margin + 8);
        Assert.InRange(bottom.Max(p => p.X), Width - Margin - 8, Width - Margin + 2);
        Assert.True(top.Max(p => p.X) < Width - Margin - 100, "the top row does not reach the right margin");
        Assert.True(bottom.Min(p => p.X) > Margin + 100, "the bottom row does not start at the left margin");
        Assert.Empty(Where(pixels, Blue, BadgeFoot, Height));
        Assert.Empty(_sink.Entries);
    }

    [Fact]
    public void AWordMidWipeIsPartBluePartWhite()
    {
        using var layer = Layer();
        // "drifting" is sung from 3.5 s to 3.95 s: halfway through it.
        var pixels = Frame(layer, Karaoke(ExtrasFixtures.KaraokeGap()), 3.72);
        var band = (From: TopBaseline - 30, To: TopBaseline + 8);
        var blue = Where(pixels, Blue, band.From, band.To).ToList();
        var white = Where(pixels, White, band.From, band.To).ToList();
        Assert.True(blue.Count > 150, $"{blue.Count} blue");
        Assert.True(white.Count > 150, $"{white.Count} white");
        // Sung letters (blue) on the left, the rest (white) on the right, split at one vertical edge.
        var edge = blue.Max(p => p.X);
        Assert.True(white.Count(p => p.X > edge + 2) > 150, "white letters right of the wipe");
        Assert.True(blue.Min(p => p.X) < Margin + 20, "blue from the line's start");
        // The bottom row is not sung yet.
        Assert.Empty(Where(pixels, Blue, BottomBaseline - 25, BottomBaseline + 8));
        Assert.Empty(_sink.Entries);
    }

    [Fact]
    public void ACountdownShowsBeforeAVerseAfterAGap()
    {
        using var layer = Layer();
        var scene = Karaoke(ExtrasFixtures.KaraokeGap());
        // The second verse starts at 18.5 s after 10 s without singing: a blue badge over the top row counts 3, 2, 1 into
        // it from 15.5 s, before its lines come in at 16 s (the Mac's numbered countdown, 23fe510).
        byte[] Badge(double time) => Frame(layer, scene, time);
        int BadgePixels(byte[] pixels) => Where(pixels, Blue, BadgeTop, BadgeFoot, Margin - 8, BadgeRight).Count();
        Assert.Equal(0, BadgePixels(Badge(15.4)));
        var three = Badge(15.9);
        var two = Badge(16.9);
        Assert.True(BadgePixels(three) > 400, $"{BadgePixels(three)}");
        Assert.True(BadgePixels(two) > 400, $"{BadgePixels(two)}");
        // Its number changes: white inside the badge, in a different shape.
        var numbers = 0;
        for (var y = BadgeTop; y < BadgeFoot; y++)
        for (var x = Margin - 8; x < BadgeRight; x++)
        {
            var i = (y * Width + x) * 4;
            if ((three[i + 2] > 225) != (two[i + 2] > 225)) numbers++;
        }
        Assert.True(numbers > 30, $"{numbers}");
        // Gone once the line is under way.
        Assert.Equal(0, BadgePixels(Badge(18.8)));
        // No countdown before a verse's second line, nor mid-verse.
        Assert.Equal(0, BadgePixels(Badge(21.0)));
        Assert.Empty(_sink.Entries);
    }

    [Fact]
    public void TurningKaraokeOffBringsTheLayoutBack()
    {
        using var layer = Layer();
        var scene = Fixtures.English();
        _stage.Settle(layer, scene, 12.9, Scale, Background);
        var before = Frame(layer, scene, 12.9);
        var karaoke = Frame(layer, Karaoke(scene), 12.9);
        Assert.True(Differing(before, karaoke) > 500, $"{Differing(before, karaoke)}");
        var after = Frame(layer, scene, 12.9);
        Assert.Equal(0, Differing(before, after));
        Assert.Empty(_sink.Entries);
    }

    [Fact]
    public void PlainMissingAndLoadingScenesAreDrawnAsEver()
    {
        using var layer = Layer();
        foreach (var scene in new[] { Fixtures.Plain(), Fixtures.NoLyrics(), Fixtures.English() with { Lyrics = null, Status = "Looking for lyrics…" } })
        {
            _ = Frame(layer, scene, 5);
            var off = Frame(layer, scene, 5);
            var on = Frame(layer, Karaoke(scene), 5);
            Assert.Equal(0, Differing(off, on));
        }
        Assert.Empty(_sink.Entries);
    }

    [Fact]
    public void ABreakBetweenVersesIsEmptyWithoutTheInterludeDots()
    {
        using var layer = Layer();
        var pixels = Frame(layer, Karaoke(ExtrasFixtures.KaraokeGap()), 12);
        // Only the corner title.
        Assert.Empty(Where(pixels, Bright, fromY: CornerFoot));
        Assert.NotEmpty(Where(pixels, Bright, toY: CornerFoot));
        Assert.Empty(_sink.Entries);
    }

    [Fact]
    public void TheFrameClockRestsBetweenMovesAndRunsThroughAWipe()
    {
        using var layer = Layer();
        var scene = Karaoke(ExtrasFixtures.KaraokeGap());
        var paced = Assert.IsAssignableFrom<ISongPacedLayer>(layer);
        Frame(layer, scene, 3.72);
        Assert.True(layer.IsAnimating);
        // The break: still until the next verse's countdown starts at 15.5 s (0.15 s ahead).
        Frame(layer, scene, 12);
        Assert.False(layer.IsAnimating);
        Assert.Equal(15.35, paced.NextMoveAt, 6);
        // Paused mid-wipe: nothing moves.
        Frame(layer, scene, 3.72, playing: false);
        Assert.False(layer.IsAnimating);
        // Outside karaoke a synced scene animates throughout and is never paced by the clock.
        Frame(layer, ExtrasFixtures.KaraokeGap(), 12);
        Assert.True(layer.IsAnimating);
        Assert.Equal(double.PositiveInfinity, paced.NextMoveAt);
    }

    [Fact]
    public void KaraokesTitleCardTakesTheOpeningTitlesPlaceAndMovesOnlyWhileItFades()
    {
        using var layer = Layer();
        var english = Fixtures.English();
        var scene = Karaoke(english);
        var paced = Assert.IsAssignableFrom<ISongPacedLayer>(layer);
        // The card arrives before the first line comes in at 7.5 s and leaves 0.5 s before it: moving while it fades in,
        // then still (the Mac's testTheTitleMovesOnlyWhileItFades, 9787454).
        Frame(layer, scene, 0.3);
        Assert.True(layer.IsAnimating);
        var card = Frame(layer, scene, 3.0);
        Assert.False(layer.IsAnimating);
        Assert.True(paced.NextMoveAt > 3.0 && paced.NextMoveAt < 7.5, $"{paced.NextMoveAt}");
        // The title, centred at 0.43 of the height.
        var middle = Where(card, White, (int)(Height * 0.43) - 40, (int)(Height * 0.43) + 4).ToList();
        Assert.True(middle.Count > 300, $"{middle.Count}");
        Assert.InRange((middle.Min(p => p.X) + middle.Max(p => p.X)) / 2, Width / 2 - 20, Width / 2 + 20);
        // The opening title is not drawn as well.
        var opening = Frame(layer, scene with { Style = english.Style with { OpeningTitle = true, OpeningTitleKeep = true } }, 3.0);
        Assert.Equal(0, Differing(card, opening));
        // "Off" draws no title at all.
        var off = Frame(layer, scene with { KaraokeOptions = scene.KaraokeOptions with { Title = Core.Compositions.KaraokeTitleMode.Off } }, 3.0);
        Assert.Empty(Where(off, Bright));
        Assert.Empty(_sink.Entries);
    }

    [Fact]
    public void TheFloatingLyricsDrawTheStageInTheirBox()
    {
        using var layer = Layer();
        const int inset = 24;
        var scene = Karaoke(ExtrasFixtures.KaraokeGap());
        scene = scene with { Style = scene.Style with { FloatingTextSize = 28, FloatingInset = inset } };
        var pixels = Frame(layer, scene, 3.72);
        var lit = Where(pixels, Bright).ToList();
        Assert.True(lit.Count > 300, $"{lit.Count}");
        Assert.DoesNotContain(lit, p => p.X < inset || p.X >= Width - inset || p.Y < inset || p.Y >= Height - inset);
        // No corner title in the floating lyrics: the wallpaper's alone.
        Assert.DoesNotContain(lit, p => p.Y < CornerFoot + inset);
        Assert.NotEmpty(Where(pixels, Blue));
        Assert.Empty(_sink.Entries);
    }
}
