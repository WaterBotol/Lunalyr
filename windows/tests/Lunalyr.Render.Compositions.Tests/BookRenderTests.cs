// Book's layer, drawn off screen (Windows' own; the Mac's Book tests are layout tests, ported in BookLayoutTests): the id
// resolves to the Book layer, a synced song is set as dark ink on a light, warm page with the sung line's highlighter on
// it (a close-up: the stage is past 1000 x 560), and a scene Book doesn't set (plain lyrics) falls back to the shared
// stage. Structure only, not exact pixels. The bundled faces (this checkout's Assets/Book/Fonts) set Latin and Japanese
// books, their licences beside them, and the system's faces stand in without them.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Compositions.Book;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;

namespace Lunalyr.Render.Compositions.Tests;

[Collection(GpuCollection.Name)]
public sealed class BookRenderTests : IDisposable
{
    private const int Width = 1280, Height = 720;
    private static readonly Vector3 Paper = new(0.957f, 0.932f, 0.874f);
    private readonly Offscreen _stage = new(Width, Height);
    private readonly Sink _sink = new();

    public void Dispose() => _stage.Dispose();

    private sealed class Sink : ILogSink
    {
        public List<string> Entries { get; } = [];
        public void Write(in LogEntry entry) => Entries.Add(entry.ToString() ?? "");
    }

    private IRenderLayer Layer()
    {
        var factory = new BookFactory(SimpleWordBreaker.Instance, new Logger(LogLevel.Warn, _sink), fontFolder: FontFolder());
        var layer = factory.Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), 1);
        return layer;
    }

    /// <summary>The app's bundled book faces in this checkout.</summary>
    private static string FontFolder()
    {
        for (var folder = new DirectoryInfo(AppContext.BaseDirectory); folder is not null; folder = folder.Parent)
        {
            var path = Path.Combine(folder.FullName, "src", "Lunalyr.App", "Assets", "Book", "Fonts");
            if (Directory.Exists(path)) return path;
        }
        throw new DirectoryNotFoundException("src/Lunalyr.App/Assets/Book/Fonts");
    }

    private static LyricLine Line(double start, params string[] texts)
    {
        var words = texts.Select((text, i) => new LyricWord(text + (i < texts.Length - 1 ? " " : ""), start + i * 0.5,
                                                            start + i * 0.5 + 0.45)).ToList();
        return new LyricLine
        {
            Start = start, End = start + texts.Length * 0.5, Text = string.Concat(words.Select(w => w.Text)), WordTimed = true,
            Words = words,
        };
    }

    private static SceneSnapshot Synced() => new()
    {
        Title = "Book", Artist = "Test",
        Lyrics = new LyricResult.Synced(
            [
                Line(3, "turn", "the", "page", "slowly"),
                Line(10, "the", "lamp", "is", "low", "tonight"),
                Line(14, "and", "every", "word", "is", "read"),
            ],
            new LyricProvenance("Word-by-word", "Test")),
        Palette = Fixtures.Night,
    };

    private static float Luminance(byte[] p, int i) => (0.0722f * p[i] + 0.7152f * p[i + 1] + 0.2126f * p[i + 2]) / 255;

    /// <summary>How far a pixel's hue is from the paper's (zero for the paper, the ink and the light, all of which are
    /// the paper's colour scaled): the spread of its channels divided by the paper's, over their mean.</summary>
    private static float OffPaper(byte[] p, int i)
    {
        var r = p[i + 2] / Paper.X;
        var g = p[i + 1] / Paper.Y;
        var b = p[i] / Paper.Z;
        var mean = (r + g + b) / 3;
        return mean < 40 ? 0 : (MathF.Max(r, MathF.Max(g, b)) - MathF.Min(r, MathF.Min(g, b))) / mean;
    }

    private static (int Light, int Dark, int Marked) Count(byte[] pixels)
    {
        int light = 0, dark = 0, marked = 0;
        for (var i = 0; i < pixels.Length; i += 4)
        {
            var luminance = Luminance(pixels, i);
            if (luminance > 0.62f && pixels[i + 2] > pixels[i]) light++;
            if (luminance < 0.3f) dark++;
            if (OffPaper(pixels, i) > 0.2f) marked++;
        }
        return (light, dark, marked);
    }

    [Fact]
    public void TheBookIdDrawsDarkInkOnALightPageWithoutAnError()
    {
        Assert.Equal("book", new BookFactory().Id);
        Assert.Equal(CompositionKind.Book.Id(), new BookFactory().Id);
        using var layer = Layer();
        var scene = Synced();
        _stage.Settle(layer, scene, 4.9, 1, Fixtures.Night.Base);
        _stage.Render(layer, scene, 4.9, 104.9, 1, Fixtures.Night.Base);
        var (light, dark, _) = Count(_stage.Pixels());
        const int all = Width * Height;
        Assert.True(light > all / 2, $"the page is light and warm in only {light} of {all} pixels");
        Assert.True(dark > 2000, $"only {dark} pixels of dark ink");
        Assert.True(layer.IsAnimating, "the page animates while a line is sung");
        Assert.Empty(_sink.Entries);
    }

    [Fact]
    public void TheSungLineIsHighlighted()
    {
        using var layer = Layer();
        var scene = Synced();
        _stage.Settle(layer, scene, 3.02, 1, Fixtures.Night.Base);
        _stage.Render(layer, scene, 3.02, 103.02, 1, Fixtures.Night.Base);
        var (_, _, before) = Count(_stage.Pixels());
        _stage.Render(layer, scene, 4.9, 104.9, 1, Fixtures.Night.Base);
        var (_, _, after) = Count(_stage.Pixels());
        Assert.True(after > 5000, $"only {after} highlighted pixels once the line is sung");
        Assert.True(after > before * 5, $"the highlighter didn't grow as the line was sung ({before} → {after})");
        Assert.Empty(_sink.Entries);
    }

    [Fact]
    public void PlainLyricsFallBackToTheSharedStage()
    {
        using var layer = Layer();
        var scene = Synced() with
        {
            Lyrics = new LyricResult.Plain(["turn the page slowly", "the lamp is low tonight"],new LyricProvenance("Plain", "Test")),
        };
        _stage.Render(layer, scene, 4.9, 104.9, 1, Fixtures.Night.Base);
        var (light, _, _) = Count(_stage.Pixels());
        Assert.True(light < Width * Height / 10, $"{light} pixels of a page under plain lyrics");
        Assert.Empty(_sink.Entries);
    }

    [Fact]
    public void AnActionWordMovesOnThePageAndStillsWithActionWordsOff()
    {
        // "spin" is sung at 3.5–3.95 s; a little after its start it is mid-turn.
        var scene = Synced() with
        {
            Lyrics = new LyricResult.Synced([Line(3, "we", "spin", "around", "tonight"), Line(10, "the", "lamp", "is", "low")],
                                            new LyricProvenance("Word-by-word", "Test")),
        };
        byte[] Frame(SceneSnapshot shown, double time)
        {
            using var layer = Layer();
            _stage.Settle(layer, shown, time, 1, Fixtures.Night.Base);
            _stage.Render(layer, shown, time, 100 + time, 1, Fixtures.Night.Base);
            return _stage.Pixels();
        }
        var still = scene with { Style = scene.Style with { ActionWords = false } };
        static int Differing(byte[] a, byte[] b)
        {
            var count = 0;
            for (var i = 0; i < a.Length; i += 4)
                if (Math.Abs(a[i] - b[i]) + Math.Abs(a[i + 1] - b[i + 1]) + Math.Abs(a[i + 2] - b[i + 2]) > 60) count++;
            return count;
        }
        var moving = Differing(Frame(scene, 3.7), Frame(still, 3.7));
        Assert.True(moving > 150, $"the action word moved only {moving} pixels mid-action");
        // Long after it was sung the word is back in its place: the page is the same with action words on or off.
        var settled = Differing(Frame(scene, 9), Frame(still, 9));
        Assert.True(settled < 30, $"{settled} pixels still differ once the action is over");
        Assert.Empty(_sink.Entries);
    }

    [Fact]
    public void TheBundledFacesSetLatinAndJapaneseBooksWithTheirLicences()
    {
        var folder = FontFolder();
        foreach (var file in BookFaces.BundledFiles.Concat(BookFaces.BundledLicences))
            Assert.True(File.Exists(Path.Combine(folder, file)), $"{file} is missing");
        using var faces = new BookFaces(_stage.DWrite, folder);
        Assert.Equal("EB Garamond", faces.Family(BookLanguage.English));
        Assert.Equal("EB Garamond", faces.Family(BookLanguage.French));
        Assert.Equal("Noto Serif JP", faces.Family(BookLanguage.Japanese));
        Assert.True(faces.IsBundled("EB Garamond"));
        Assert.True(faces.IsBundled("Noto Serif JP"));
        // Chinese and Korean books are set in the system's faces.
        Assert.False(faces.IsBundled(faces.Family(BookLanguage.SimplifiedChinese)));
        Assert.False(faces.IsBundled(faces.Family(BookLanguage.Korean)));
        // The faces measure: EB Garamond's own italic is narrower than its upright, and Japanese is set a full em a
        // character.
        var english = faces.Measure(BookLanguage.English);
        Assert.InRange(english.ItalicWidth("turn the page"), 0.1, english.Width("turn the page") - 0.05);
        Assert.InRange(faces.Measure(BookLanguage.Japanese).Width("窓辺に座って"), 5.9, 6.1);
    }

    [Fact]
    public void WithoutTheBundledFilesTheSystemFacesStandIn()
    {
        var empty = Directory.CreateTempSubdirectory("lunalyr-book-faces-");
        try
        {
            using var faces = new BookFaces(_stage.DWrite, empty.FullName);
            Assert.False(faces.IsBundled("EB Garamond"));
            Assert.Contains(faces.Family(BookLanguage.English), BookLanguage.English.Faces());
            Assert.Contains(faces.Family(BookLanguage.Japanese), BookLanguage.Japanese.Faces());
        }
        finally
        {
            empty.Delete(true);
        }
    }

    /// <summary>A song whose first line comes late enough for the opening title to hold before it (from 2.1 s).</summary>
    private static SceneSnapshot LateStart() => Synced() with
    {
        Lyrics = new LyricResult.Synced(
            [
                Line(11, "turn", "the", "page", "slowly"),
                Line(15, "the", "lamp", "is", "low", "tonight"),
                Line(19, "and", "every", "word", "is", "read"),
            ],
            new LyricProvenance("Word-by-word", "Test")),
        Style = LyricStyle.Default with { OpeningTitle = true },
    };

    private static int Differing(byte[] a, byte[] b, int fromX, int toX, int fromY, int toY)
    {
        var count = 0;
        for (var y = fromY; y < toY; y++)
        for (var x = fromX; x < toX; x++)
        {
            var i = (y * Width + x) * 4;
            if (Math.Abs(a[i] - b[i]) + Math.Abs(a[i + 1] - b[i + 1]) + Math.Abs(a[i + 2] - b[i + 2]) > 24) count++;
        }
        return count;
    }

    [Fact]
    public void TheOpeningTitleIsDrawnOverThePageAndGoneByTheFirstLine()
    {
        using var layer = Layer();
        var scene = LateStart();
        var off = scene with { Style = scene.Style with { OpeningTitle = false } };
        byte[] Frame(SceneSnapshot shown, double time)
        {
            _stage.Settle([layer], shown, time, 100 + time, 1);
            _stage.Render([layer], shown, time, 100 + time, 1);
            return _stage.Pixels();
        }
        var on = Frame(scene, 5);
        var plain = Frame(off, 5);
        // The card, low on the left, over the paper (the page under it is the same page).
        var card = Differing(on, plain, 0, Width / 2, Height / 2, Height);
        Assert.True(card > 2000, $"the opening title changed only {card} pixels of the page's lower left");
        Assert.Equal(0, Differing(on, plain, Width * 3 / 4, Width, 0, Height));
        var page = Count(on);
        Assert.True(page.Light > Width * Height / 2, "the page is still drawn under the title");
        var saved = Environment.GetEnvironmentVariable("LUNALYR_BOOK_TITLE_PNG");
        if (!string.IsNullOrEmpty(saved))
        {
            Directory.CreateDirectory(Path.GetDirectoryName(saved)!);
            Png.Save(saved, on, Width, Height);
        }
        // Gone once the first line can show.
        Assert.Equal(0, Differing(Frame(scene, 11.6), Frame(off, 11.6), 0, Width, 0, Height));
        Assert.Empty(_sink.Entries);
    }

    /// <summary>A background that counts the frames it is drawn in.</summary>
    private sealed class Counting : IRenderLayer
    {
        public int Drawn { get; private set; }
        public void CreateResources(Vortice.Direct2D1.ID2D1DeviceContext dc, Vortice.DirectWrite.IDWriteFactory dwrite, Vector2 size, float scale) { }
        public void Resize(Vector2 size, float scale) { }
        public void Render(in FrameContext frame)
        {
            Drawn++;
            frame.Dc.Clear(new Vortice.Mathematics.Color4(0.1f, 0.2f, 0.6f, 1));
        }
        public void ReleaseResources() { }
        public bool IsAnimating => true;
        public void Dispose() { }
    }

    // Ported from d149288 (NowPlayingView's bookCovers): the wallpaper under Book's page is paused and hidden until Book
    // leaves.
    [Fact]
    public void TheWallpaperIsPausedUnderThePageUntilBookLeaves()
    {
        using var surface = new Lunalyr.Render.Diagnostics.OffscreenSurface(Width, Height);
        var background = new Counting();
        var factory = new BookFactory(SimpleWordBreaker.Instance, new Logger(LogLevel.Warn, _sink), fontFolder: FontFolder());
        using var book = factory.Create();
        surface.Prepare(book);
        IRenderLayer[] layers = [background, book];
        var scene = Synced();
        var wall = 100.0;
        void Draw(SceneSnapshot shown, IRenderLayer[] drawn, int frames)
        {
            for (var i = 0; i < frames; i++)
            {
                wall += 0.1;
                surface.Draw(drawn, shown, 4.9, true, wall, 0.1, measureStage: true);
            }
        }
        // The page comes in: the wallpaper fades out under the paper over 0.6 s, then is not drawn at all.
        Draw(scene, layers, 3);
        Assert.Equal(3, background.Drawn);
        Assert.InRange(surface.CoverLevel, 0.45, 0.55);
        Draw(scene, layers, 10);
        Assert.Equal(1, surface.CoverLevel);
        var paused = background.Drawn;
        Assert.InRange(paused, 5, 6);
        Draw(scene, layers, 20);
        Assert.Equal(paused, background.Drawn);
        // What shows is the page, on the paper's colour: nothing of the wallpaper's blue.
        var pixels = surface.ReadPixels();
        var (light, _, _) = Count(pixels);
        Assert.True(light > Width * Height / 2, $"the page is light in only {light} pixels");
        // Plain lyrics: Book stops drawing its page, and the wallpaper comes back at once (drawn as the cover fades).
        var plain = scene with { Lyrics = new LyricResult.Plain(["turn the page slowly"], new LyricProvenance("Plain", "Test")) };
        Draw(plain, layers, 1);
        Assert.Equal(paused + 1, background.Drawn);
        Draw(plain, layers, 10);
        Assert.Equal(0, surface.CoverLevel);
        Assert.Equal(paused + 11, background.Drawn);
        // Back to the page: paused again; then another layout on top never covers it.
        Draw(scene, layers, 10);
        Assert.Equal(1, surface.CoverLevel);
        var editorial = new EditorialFactory(SimpleWordBreaker.Instance, Logger.Null).Create();
        using (editorial)
        {
            surface.Prepare(editorial);
            var before = background.Drawn;
            Draw(scene, [background, editorial], 10);
            Assert.Equal(0, surface.CoverLevel);
            Assert.Equal(before + 10, background.Drawn);
        }
        Assert.Empty(_sink.Entries);
    }
}
