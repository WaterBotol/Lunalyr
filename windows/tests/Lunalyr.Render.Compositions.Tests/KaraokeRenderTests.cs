// Karaoke mode's stage drawn offscreen (the Mac's Test Build 178). The Mac commit (39988e53) is not reachable yet, so
// these tests are written from the Mac's handoff notes of 29 Nov 2026; none is ported from a Swift test.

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
        // The first verse's two lines, both in, nothing sung yet (the countdown's four dots wait over the top row, as the
        // Mac shows them from when the line comes in).
        var pixels = Frame(layer, Karaoke(ExtrasFixtures.KaraokeGap()), 0.9);
        var white = Where(pixels, White).ToList();
        Assert.True(white.Count > 500, $"{white.Count}");
        // Nothing above the rows.
        Assert.DoesNotContain(white, p => p.Y < TopBaseline - 45);
        var top = white.Where(p => p.Y is > TopBaseline - 30 and < TopBaseline - 2).ToList();
        var bottom = white.Where(p => p.Y is > BottomBaseline - 22 and < BottomBaseline + 2).ToList();
        Assert.True(top.Count > 200 && bottom.Count > 200, $"top {top.Count}, bottom {bottom.Count}");
        // The top row starts at the left margin; the bottom row ends at the right margin.
        Assert.InRange(top.Min(p => p.X), Margin - 2, Margin + 8);
        Assert.InRange(bottom.Max(p => p.X), Width - Margin - 8, Width - Margin + 2);
        Assert.True(top.Max(p => p.X) < Width - Margin - 100, "the top row does not reach the right margin");
        Assert.True(bottom.Min(p => p.X) > Margin + 100, "the bottom row does not start at the left margin");
        Assert.Empty(Where(pixels, Blue, TopBaseline - 25, Height));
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
        // The second verse starts at 18.5 s after 10 s without singing: its lines come in at 16 s with all four dots, 1.05
        // em over the top row, which go one every half second from 16.5 s (the Mac's countdown, 39988e5).
        var dots = (From: TopBaseline - 48, To: TopBaseline - 26, ToX: Margin + 80);
        int DotPixels(double time) => Where(Frame(layer, scene, time), Blue, dots.From, dots.To, Margin - 4, dots.ToX).Count();
        Assert.Equal(0, DotPixels(15.9));
        Assert.True(DotPixels(16.3) > 40, $"{DotPixels(16.3)}");
        Assert.True(DotPixels(16.6) > 40, $"{DotPixels(16.6)}");
        // The rightmost has gone by 17.2 s: three left.
        var three = DotPixels(17.2);
        Assert.True(three > 30 && three < DotPixels(16.6), $"{three}");
        // Gone once the line is under way.
        Assert.Equal(0, DotPixels(18.8));
        // No countdown before a verse's second line, nor mid-verse.
        Assert.Equal(0, DotPixels(21.0));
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
    public void ABreakBetweenVersesIsEmptyWithoutTheInterludeOrb()
    {
        using var layer = Layer();
        var pixels = Frame(layer, Karaoke(ExtrasFixtures.KaraokeGap()), 12);
        Assert.Empty(Where(pixels, Bright));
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
        // The break: still until the next verse comes in at 16.0 s (0.15 s ahead).
        Frame(layer, scene, 12);
        Assert.False(layer.IsAnimating);
        Assert.Equal(15.85, paced.NextMoveAt, 6);
        // Paused mid-wipe: nothing moves.
        Frame(layer, scene, 3.72, playing: false);
        Assert.False(layer.IsAnimating);
        // Outside karaoke a synced scene animates throughout and is never paced by the clock.
        Frame(layer, ExtrasFixtures.KaraokeGap(), 12);
        Assert.True(layer.IsAnimating);
        Assert.Equal(double.PositiveInfinity, paced.NextMoveAt);
    }

    [Fact]
    public void TheTitleCardKeepsTheClockRunningWhileTheStageRests()
    {
        using var layer = Layer();
        var english = Fixtures.English();
        var scene = Karaoke(english) with { Style = english.Style with { OpeningTitle = true } };
        // The card enters and holds long before the first line comes in at 7.5 s: the stage is still, the card is not.
        foreach (var time in new[] { 1.0, 3.0 })
        {
            Frame(layer, scene, time);
            Assert.True(layer.IsAnimating, $"{time}");
        }
        Assert.Empty(_sink.Entries);
    }

    [Fact]
    public void ATitleCardKeptAtTheFootLiftsTheRows()
    {
        using var layer = Layer();
        var english = Fixtures.English();
        var shown = Karaoke(english) with { Style = english.Style with { OpeningTitle = true } };
        var kept = shown with { Style = shown.Style with { OpeningTitleKeep = true } };
        // The bottom row (ending at the right margin) is clear of the card on the left: its lowest white pixel.
        int Foot(SceneSnapshot scene) => Where(Frame(layer, scene, 11.0), White, fromX: Width / 2).Max(p => p.Y);
        var lifted = Foot(shown) - Foot(kept);
        Assert.True(lifted > 10, $"{lifted}");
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
        Assert.NotEmpty(Where(pixels, Blue));
        Assert.Empty(_sink.Entries);
    }
}
