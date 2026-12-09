using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Logging;
using Lunalyr.Platform.Readings;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;

namespace Lunalyr.Render.Compositions.Tests;

/// <summary>
/// The title card's colours, drawn (the Mac's 43ce914): white with a white glow by default, never the lyrics' colour; with
/// "Use my own title colours", the title, artist and album each in their own colour, glowing in it. Offscreen, on black.
/// </summary>
[Collection(GpuCollection.Name)]
public sealed class TitleColourRenderTests : IDisposable
{
    private const int Width = 1512, Height = 982;
    private readonly Offscreen _stage = new(Width, Height, warp: true);
    private readonly Logger _logger = new(LogLevel.Warn, new Sink());

    public void Dispose() => _stage.Dispose();

    private sealed class Sink : ILogSink
    {
        public void Write(in LogEntry entry) { }
    }

    private static readonly OpeningTitleColours Rgb = OpeningTitleColours.Resolved(true, "#FF3030", "#30FF30", "#3060FF");

    private static SceneSnapshot Song(OpeningTitleColours colours, LyricStyle? style = null) => new()
    {
        Title = "Human Nature", Artist = "WALLOWS", Album = "Rare Hymns", TrackKey = "human-nature", ReduceMotion = true,
        Palette = PaletteMapper.Fallback,
        Style = (style ?? LyricStyle.Default) with
        {
            OpeningTitle = true, OpeningTitleCover = false, Credits = false, Interludes = false, OpeningTitleColours = colours,
        },
    };

    private byte[] Draw(SceneSnapshot scene, double time = 5)
    {
        using var layer = new EditorialFactory(IcuWordBreaker.TryCreate(), _logger).Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), 1);
        _stage.Render([layer], scene, time, 100 + time, 1);
        return _stage.Pixels();
    }

    /// <summary>Lit pixels, counted by the colour they mostly are (white, or mostly red, green or blue).</summary>
    private static (int Red, int Green, int Blue, int White) Counts(byte[] pixels, int fromY = 0, int toY = Height)
    {
        int red = 0, green = 0, blue = 0, white = 0;
        for (var y = fromY; y < toY; y++)
        for (var x = 0; x < Width; x++)
        {
            var i = (y * Width + x) * 4;
            int b = pixels[i], g = pixels[i + 1], r = pixels[i + 2];
            if (r + g + b < 120) continue;
            if (r > 140 && g > 140 && b > 140) white++;
            else if (r > 90 && r > g * 2 && r > b * 2) red++;
            else if (g > 90 && g > r * 2 && g > b * 2) green++;
            else if (b > 90 && b > r * 2 && b > g) blue++;
        }
        return (red, green, blue, white);
    }

    /// <summary>The topmost row with a pixel that matches, or -1.</summary>
    private static int FirstRow(byte[] pixels, Func<int, int, int, bool> match)
    {
        for (var y = 0; y < Height; y++)
        for (var x = 0; x < Width; x++)
        {
            var i = (y * Width + x) * 4;
            if (match(pixels[i + 2], pixels[i + 1], pixels[i])) return y;
        }
        return -1;
    }

    [Fact]
    public void TheTitleCardIsWhiteByDefault()
    {
        var counts = Counts(Draw(Song(OpeningTitleColours.White)));
        Assert.True(counts.White > 500, $"{counts}");
        Assert.True(counts.Red + counts.Green + counts.Blue < counts.White / 50, $"{counts}");
    }

    [Fact]
    public void WithYourOwnColoursTheTitleArtistAndAlbumEachTakeTheirs()
    {
        var pixels = Draw(Song(Rgb));
        var counts = Counts(pixels);
        Assert.True(counts.Red > 500, $"{counts}");
        Assert.True(counts.Green > 100, $"{counts}");
        Assert.True(counts.Blue > 50, $"{counts}");
        Assert.True(counts.White < counts.Red / 10, $"{counts}");
        // In the card's order: the title above the artist above the album.
        var red = FirstRow(pixels, (r, g, b) => r > 90 && r > g * 2 && r > b * 2);
        var green = FirstRow(pixels, (r, g, b) => g > 90 && g > r * 2 && g > b * 2);
        var blue = FirstRow(pixels, (r, g, b) => b > 90 && b > r * 2 && b > g);
        Assert.True(red < green && green < blue, $"{red} {green} {blue}");
        // Kept as picked: the title's solid type is #FF3030 itself, neither lifted nor muted.
        var (br, bg, bb) = (0, 0, 0);
        for (var i = 0; i < pixels.Length; i += 4)
            if (pixels[i + 2] > br && pixels[i + 2] > pixels[i + 1] * 2) (br, bg, bb) = (pixels[i + 2], pixels[i + 1], pixels[i]);
        Assert.InRange(br, 245, 255);
        Assert.InRange(bg, 38, 60);
        Assert.InRange(bb, 38, 60);
    }

    [Fact]
    public void EachLineGlowsInItsOwnColour()
    {
        // The glow: dim pixels round the type that carry its colour (lit, but under the type's own strength).
        var pixels = Draw(Song(OpeningTitleColours.Resolved(true, "#FF3030", "#FF3030", "#FF3030")));
        var glow = 0;
        for (var i = 0; i < pixels.Length; i += 4)
        {
            int b = pixels[i], g = pixels[i + 1], r = pixels[i + 2];
            if (r is > 12 and < 120 && r > g * 2 && r > b * 2) glow++;
        }
        Assert.True(glow > 2000, $"{glow}");
    }

    [Fact]
    public void TheFloatingWindowsRowTakesTheTitleAndArtistColours()
    {
        var style = LyricStyle.Default with { FloatingTextSize = 40, FloatingTitleOnly = true, OpeningTitleKeep = true, OpeningTitleStrength = 1 };
        // The card's window drawing its one-row title: a box too small for a stacked card.
        var scene = Song(Rgb, style with { FloatingInset = (Height - 30) / 2.0 });
        using var layer = new EditorialFactory(IcuWordBreaker.TryCreate(), _logger).Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), 1);
        _stage.Render([layer], scene, 60, 200, 1);
        _stage.Render([layer], scene, 60, 201, 1);
        var counts = Counts(_stage.Pixels());
        Assert.True(counts.Red > 50, $"{counts}");
        Assert.True(counts.Green > 20, $"{counts}");
        Assert.True(counts.White < counts.Red / 5, $"{counts}");
    }

    /// <summary>Writes a coloured card to look at (not run by default): set LUNALYR_TITLE_COLOUR_SHOTS to a folder.</summary>
    [Fact]
    public void ShotsForAPersonToLookAt()
    {
        if (Environment.GetEnvironmentVariable("LUNALYR_TITLE_COLOUR_SHOTS") is not { Length: > 0 } folder) return;
        Directory.CreateDirectory(folder);
        Draw(Song(OpeningTitleColours.Resolved(true, "#FF8FB1", "#8FD3FF", "#FFD36E")) with { TitleReading = "hyūman neichā" });
        _stage.SavePng(Path.Combine(folder, "title-colours.png"));
        Draw(Song(OpeningTitleColours.White));
        _stage.SavePng(Path.Combine(folder, "title-white.png"));
    }
}
