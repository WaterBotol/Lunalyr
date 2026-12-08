// Text messages drawn offscreen (TextThreadPainter, TextMessagesLayer): the Mac's TextMessagesLayoutTests' drawing
// tests, with its pixel checks. The model's tests are in Lunalyr.Core.Tests.

using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Motion;
using Lunalyr.Render.Compositions.Stage;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;
using Vortice.Direct2D1;
using Vortice.DirectWrite;

namespace Lunalyr.Render.Compositions.Tests;

[Collection(GpuCollection.Name)]
public sealed class TextMessagesRenderTests : IDisposable
{
    private const int Width = 1400, Height = 520;
    private readonly List<Offscreen> _surfaces = [];
    private readonly Sink _sink = new();

    public void Dispose()
    {
        foreach (var surface in _surfaces) surface.Dispose();
    }

    private Offscreen Surface(int width, int height)
    {
        var surface = new Offscreen(width, height);
        _surfaces.Add(surface);
        return surface;
    }

    /// <summary>Draws a thread through the painter, as a layer would, on black.</summary>
    private sealed class ThreadProbe(IReadOnlyList<ThreadMessage> messages, Func<Vector2, ThreadFrame> frame) : IRenderLayer
    {
        private TextThreadPainter? _painter;
        public bool IsAnimating => false;
        public void CreateResources(ID2D1DeviceContext dc, IDWriteFactory dwrite, Vector2 size, float scale) { }
        public void Resize(Vector2 size, float scale) { }
        public void ReleaseResources()
        {
            _painter?.Dispose();
            _painter = null;
        }
        public void Dispose() => ReleaseResources();
        public void Render(in FrameContext context)
        {
            _painter ??= new TextThreadPainter(context.Dc, context.DWrite);
            _painter.Draw(messages, context.SongSeconds, frame(context.Size));
        }
    }

    /// <summary>The thread on a stage the size of the surface (the Mac's TextThreadView at baseSize 64), BGRA pixels.</summary>
    private byte[] Render(IReadOnlyList<ThreadMessage> messages, double time, int width = Width, int height = Height,
                          double? typeSize = null, ThreadBubbleStyle? reply = null, bool typing = true, bool songStart = false,
                          ThreadDocking? dock = null, bool karaoke = false)
    {
        var surface = Surface(width, height);
        using var probe = new ThreadProbe(messages, size => new ThreadFrame
        {
            Stage = new Vortice.RawRectF(0, 0, size.X, size.Y),
            Em = typeSize ?? TextThread.TypeSize(64, size.X, size.Y),
            Lead = ThreadBubbleStyle.Grey, Reply = reply ?? ThreadBubbleStyle.Violet(),
            Typing = typing, SongStart = songStart, Dock = dock, Karaoke = karaoke,
        });
        surface.Render(probe, new SceneSnapshot(), time, 100 + time, 1, new Vector4(0, 0, 0, 1));
        return surface.Pixels();
    }

    private static Vector3 Colour(byte[] pixels, int width, int x, int y)
    {
        var i = (y * width + x) * 4;
        return new Vector3(pixels[i + 2], pixels[i + 1], pixels[i]) / 255f;
    }

    /// <summary>The singer's grey glass over black.</summary>
    private static bool IsSingerGrey(Vector3 c) =>
        c.X > 0.07f && c.X < 0.22f && MathF.Abs(c.X - c.Y) < 0.015f && MathF.Abs(c.Y - c.Z) < 0.015f;

    private static bool IsViolet(Vector3 c) =>
        MathF.Abs(c.X - 0x74 / 255f) < 0.06f && MathF.Abs(c.Y - 0x7A / 255f) < 0.06f && MathF.Abs(c.Z - 0xF2 / 255f) < 0.06f;

    /// <summary>Columns holding the singer's grey bubble pixels.</summary>
    private static List<int> SingerColumns(byte[] pixels, int width = Width, int height = Height) => Columns(pixels, width, height, IsSingerGrey);

    private static List<int> VioletColumns(byte[] pixels, int width = Width, int height = Height) => Columns(pixels, width, height, IsViolet);

    private static List<int> Columns(byte[] pixels, int width, int height, Func<Vector3, bool> match)
    {
        var columns = new List<int>();
        for (var x = 0; x < width; x++)
            for (var y = 0; y < height; y += 2)
                if (match(Colour(pixels, width, x, y))) { columns.Add(x); break; }
        return columns;
    }

    /// <summary>The violet bubble's pixels.</summary>
    private static int VioletPixels(byte[] pixels, int width = Width, int height = Height)
    {
        var count = 0;
        for (var x = 0; x < width; x++)
            for (var y = 0; y < height; y++)
                if (IsViolet(Colour(pixels, width, x, y))) count++;
        return count;
    }

    /// <summary>Light text pixels (every second row and column).</summary>
    private static int TextPixels(byte[] pixels, int width = Width, int height = Height)
    {
        var count = 0;
        for (var x = 0; x < width; x += 2)
            for (var y = 0; y < height; y += 2)
            {
                var c = Colour(pixels, width, x, y);
                if (c.X > 0.8f && c.Y > 0.8f && c.Z > 0.8f) count++;
            }
        return count;
    }

    /// <summary>The Mac's <c>words(_:at:step:)</c>: words 0.3 s apart, each sung for 85% of it.</summary>
    private static List<LyricWord> Words(string text, double start, double step = 0.3) =>
        [.. text.Split(' ').Select((part, i) => new LyricWord(part, start + i * step, start + i * step + step * 0.85))];

    private static LyricLine Line(IReadOnlyList<LyricWord> words) => new()
    {
        Start = words[0].Start, End = words[^1].End, Text = string.Join(" ", words.Select(word => word.Text)), Words = words, WordTimed = true,
    };

    /// <summary>The Mac's <c>message(_:at:line:liftsBacking:symbols:)</c>: each word with a symbol accented with it.</summary>
    private static List<ThreadMessage> Message(string text, double start, bool liftsBacking = true, bool symbols = true)
    {
        var words = Words(text, start);
        var plan = new Dictionary<LyricWord, RunAccent>();
        if (symbols)
            foreach (var word in words)
                if (LyricWordIcons.Symbol(word.Text) is { } symbol) plan[word] = new RunAccent(symbol, null);
        return TextThread.Messages(0, words, new bool[words.Count], wordTimed: true, liftsBacking, plan);
    }

    // Ported from TextMessagesLayoutTests.swift: testABubbleIsAsTallAsTheRowsItDraws
    [Fact]
    public void ABubbleIsAsTallAsTheRowsItDraws()
    {
        for (var type = 30.0; type <= 56.0; type += 1.3)
        {
            var whole = Message("Are you coming home tonight", 1)[0] with { Arrive = 0 };
            var pixels = Render([whole], 5, 1280, 720, typeSize: type);
            // White type rows must all lie inside the singer's bubble's rows.
            var grey = new List<int>();
            var white = new List<int>();
            for (var y = 0; y < 720; y++)
                for (var x = 300; x < 1100; x += 3)
                {
                    var c = Colour(pixels, 1280, x, y);
                    if (c.X > 0.9f && c.Y > 0.9f && c.Z > 0.9f) white.Add(y);
                    if (IsSingerGrey(c)) grey.Add(y);
                }
            Assert.NotEmpty(grey);
            Assert.NotEmpty(white);
            var (top, bottom) = (grey.Min(), grey.Max());
            Assert.True(white.All(row => row >= top && row <= bottom), $"type {type}: words run out of the bubble");
        }
    }

    // Ported from TextMessagesLayoutTests.swift: testADockedThreadLinesUpAsAChatAppsConversation (its drawing; the
    // geometry is in Lunalyr.Core.Tests)
    [Fact]
    public void ADockedThreadLinesUpAsAChatAppsConversation()
    {
        const int width = 1400, height = 700;
        var dock = TextThread.DockGeometry(width, TextThread.DockType);
        var pixels = Render(Message("Are you coming home (coming home)", 1), 6, width, height, typeSize: TextThread.DockType,
                            dock: new ThreadDocking(new Vortice.RawRectF(0, 0, width, height)));
        // (The picture's empty stand-in is grey too: look past its column.)
        var singer = SingerColumns(pixels, width, height).Where(x => x > dock.Leading - 8).ToList();
        Assert.NotEmpty(singer);
        Assert.InRange(singer.Min(), dock.Leading - 3, dock.Leading + 3);
        var reply = VioletColumns(pixels, width, height);
        Assert.NotEmpty(reply);
        Assert.InRange(reply.Max(), width - 16 * 2 - 3, width - 16 * 2 + 3);
        // The picture column holds the song's picture (its grey stand-in) beside the singer's last bubble.
        var picture = 0;
        for (var x = 0; x < (int)dock.Leading; x++)
            for (var y = 0; y < height; y++)
            {
                var c = Colour(pixels, width, x, y);
                if (MathF.Abs(c.X - 0.2f) < 0.04f && MathF.Abs(c.Y - 0.2f) < 0.04f) { picture++; break; }
            }
        Assert.True(picture > 30, $"{picture} columns of picture");
    }

    // Ported from TextMessagesLayoutTests.swift: testTheSingersBubblesSitFlushLeftEvenWhenALineJustWraps
    [Fact]
    public void TheSingersBubblesSitFlushLeftEvenWhenALineJustWraps()
    {
        var em = 64 * TextThread.TypeShare;
        // The singer's widest bubble is centred on the stage.
        var left = Width / 2.0 - TextThread.Geometry(Width, em).MaxBubble / 2;
        foreach (var text in new[] { "Leave the porch light on tonight", "I'm on my way, just leave the porch light on tonight", "Stay" })
        {
            var columns = SingerColumns(Render(Message(text, 1), 8));
            Assert.True(columns.Count > 0, $"no bubble drawn for {text}");
            Assert.InRange(columns.Min(), left - 3, left + 3);
            if (text.Length > 40)
            {
                // A line that fills the bubble sits centred.
                Assert.InRange((columns.Max() + columns.Min()) / 2.0, Width / 2.0 - 0.03 * Width, Width / 2.0 + 0.03 * Width);
            }
        }
    }

    // Ported from TextMessagesLayoutTests.swift: testTheWholeBubbleShowsFirstAndItsWordsComeInAsSung
    [Fact]
    public void TheWholeBubbleShowsFirstAndItsWordsComeInAsSung()
    {
        var messages = Message("every word you send me falls like rain", 1);
        // Early: two words in, the bubble's pop settled.
        var early = Render(messages, 1.5);
        var late = Render(messages, 4);
        var earlyColumns = SingerColumns(early);
        var lateColumns = SingerColumns(late);
        Assert.True(earlyColumns.Count > 100);
        Assert.Equal(earlyColumns.Min(), lateColumns.Min());
        Assert.InRange(earlyColumns.Max(), lateColumns.Max() - 2, lateColumns.Max() + 2);
        Assert.True(TextPixels(late) > TextPixels(early) * 3 + 50, $"{TextPixels(early)} then {TextPixels(late)}");
    }

    // Ported from TextMessagesLayoutTests.swift: testAPreviewedWordWaitsWhereItsGlideStarts
    [Fact]
    public void APreviewedWordWaitsWhereItsGlideStarts()
    {
        // Show next word is on (the default): a word not sung yet waits faintly where its glide starts, below its place,
        // not settled in it (owner, 1 Dec).
        Assert.True(new WordRevealOptions().PreviewsNextWord);
        string[] tokens = ["Come", "back", "to", "me"];
        var words = tokens.Select((t, i) => new LyricWord(t, 1 + i * 0.6, 1.5 + i * 0.6)).ToList();
        var messages = TextThread.Messages(0, words, new bool[words.Count], wordTimed: true, liftsBacking: true);
        var early = Render(messages, words[1].Start - 0.1);
        var late = Render(messages, 6);
        static double Luma(byte[] pixels, int x, int y)
        {
            var c = Colour(pixels, Width, x, y);
            return 0.2126 * c.X + 0.7152 * c.Y + 0.0722 * c.Z;
        }
        // "Come" is sung white: "back" starts just right of it.
        var comeEnd = 0;
        for (var x = 0; x < Width; x++)
            for (var y = 0; y < Height; y++)
                if (Luma(early, x, y) > 0.7) comeEnd = Math.Max(comeEnd, x);
        Assert.True(comeEnd > 0);
        int bandFrom = comeEnd + 10, bandTo = Math.Min(Width, comeEnd + 40);
        // The text's centre, down the band: luma over the bubble's grey.
        double Centre(byte[] pixels)
        {
            var buckets = new Dictionary<int, int>();
            for (var x = bandFrom; x < bandTo; x++)
                for (var y = 0; y < Height; y++)
                {
                    var l = Luma(pixels, x, y);
                    if (l > 0.05) buckets[(int)(l * 100)] = buckets.GetValueOrDefault((int)(l * 100)) + 1;
                }
            var grey = (buckets.Count == 0 ? 0 : buckets.MaxBy(pair => pair.Value).Key) / 100.0;
            double weight = 0, sum = 0;
            for (var x = bandFrom; x < bandTo; x++)
                for (var y = 0; y < Height; y++)
                {
                    var excess = Luma(pixels, x, y) - grey - 0.02;
                    if (excess > 0)
                    {
                        weight += excess;
                        sum += excess * y;
                    }
                }
            Assert.True(weight > 0.5, "text in the band");
            return sum / Math.Max(weight, 1e-9);
        }
        var em = TextThread.TypeSize(64, Width, Height);
        Assert.True(Centre(early) > Centre(late) + 0.25 * em, $"the preview sits lower than the settled word: {Centre(early)} against {Centre(late)}");
    }

    // Ported from TextMessagesLayoutTests.swift: testALongTranslationWithoutSpacesWraps
    // A translation with no spaces wraps into its bubble at the size of the rest.
    [Fact]
    public void ALongTranslationWithoutSpacesWraps()
    {
        var words = Words("hi", 1);
        int Height(string translation) =>
            VioletPixels(Render(TextThread.Messages(0, words, new bool[words.Count], wordTimed: true, liftsBacking: true, translation: translation), 5));
        // An invented line.
        Assert.True(Height("窓をあけて海の音を聞きながら朝まで君の手紙を読んでいた夏の夜") > Height("窓をあけて") * 3);
    }

    // Ported from TextMessagesLayoutTests.swift: testOnlyTheLyricLayoutClearsASection
    // Karaoke and the chat screen keep the sections before.
    [Fact]
    public void OnlyTheLyricLayoutClearsASection()
    {
        List<ThreadMessage> At(string text, double start, int line, int chunk)
        {
            var words = Words(text, start);
            return [.. TextThread.Messages(line, words, new bool[words.Count], wordTimed: true, liftsBacking: true)
                .Select(message => message with { Chunk = chunk, Sent = chunk == 1 })];
        }
        List<ThreadMessage> messages = [.. At("one two three four", 1, 0, 0), .. At("five six", 4, 1, 1)];
        int Grey(bool karaoke = false, bool docked = false) =>
            SingerColumns(Render(messages, 6, typing: false, karaoke: karaoke,
                                 dock: docked ? new ThreadDocking(new Vortice.RawRectF(0, 0, Width, Height)) : null)).Count;
        Assert.True(Grey() < 5);
        Assert.True(Grey(karaoke: true) > 100);
        Assert.True(Grey(docked: true) > 100);
    }

    /// <summary>Forty white and black stripes across the surface, drawn through a top edge.</summary>
    private sealed class EdgeProbe(ThreadTopEdge edge, bool still) : IRenderLayer
    {
        public bool IsAnimating => false;
        public void CreateResources(ID2D1DeviceContext dc, IDWriteFactory dwrite, Vector2 size, float scale) { }
        public void Resize(Vector2 size, float scale) { }
        public void ReleaseResources() { }
        public void Dispose() { }
        public void Render(in FrameContext context)
        {
            var dc = context.Dc;
            using var brush = dc.CreateSolidColorBrush(new Vortice.Mathematics.Color4(1, 1, 1, 1));
            using var stripes = dc.CreateCommandList();
            var target = dc.Target;
            dc.Target = stripes;
            var width = context.Size.X / 40;
            for (var i = 0; i < 40; i += 2)
                dc.FillRectangle(new Vortice.RawRectF(i * width, 0, (i + 1) * width, context.Size.Y), brush);
            dc.Target = target;
            target?.Dispose();
            stripes.Close();
            using var drawer = new ThreadTopEdgeDrawer(dc);
            drawer.Draw(stripes, Vector2.Zero, edge, 0, still, new Vortice.RawRectF(0, 0, context.Size.X, context.Size.Y));
        }
    }

    // Ported from TextMessagesLayoutTests.swift: testTheThreadBlursMoreAndMoreTowardsItsTop
    // The thread's top edge: sharp below the zone, then blurrier the higher it is, all the way up, and gone at the top.
    // Reduce Motion only fades.
    [Fact]
    public void TheThreadBlursMoreAndMoreTowardsItsTop()
    {
        var edge = new ThreadTopEdge(200, 60, 12);
        // How far one row swings between the stripes, 0 to 255.
        Dictionary<int, int> Swings(bool still)
        {
            var surface = Surface(240, 300);
            using var probe = new EdgeProbe(edge, still);
            surface.Render(probe, new SceneSnapshot(), 0, 0, 1, new Vector4(0, 0, 0, 1));
            var pixels = surface.Pixels();
            var swings = new Dictionary<int, int>();
            foreach (var y in new[] { 1, 80, 110, 140, 250 })
            {
                var row = Enumerable.Range(60, 120).Select(x => (int)pixels[(y * 240 + x) * 4 + 1]).ToList();
                swings[y] = row.Max() - row.Min();
            }
            return swings;
        }
        var moving = Swings(still: false);
        var still = Swings(still: true);
        Assert.True(moving[250] > 250, $"{moving[250]}");
        Assert.True(moving[140] > moving[110], $"{moving[140]} {moving[110]}");
        Assert.True(moving[110] > moving[80] + 20, $"{moving[110]} {moving[80]}");
        Assert.True(moving[1] < 8, $"{moving[1]}");
        Assert.True(still[80] > 250, $"{still[80]}");
        Assert.True(still[1] < 8, $"{still[1]}");
    }

    // Ported from TextMessagesLayoutTests.swift: testOwnColoursFillTheRepliesBubbleAsPicked (the layer takes the ink's
    // first stop with Custom gradient: here the painter is handed the colour)
    [Fact]
    public void OwnColoursFillTheRepliesBubbleAsPicked()
    {
        // #1E6B3A, picked.
        var own = new Vector4(0x1E / 255f, 0x6B / 255f, 0x3A / 255f, 1);
        var messages = Message("our own colour here (all of it)", 1);
        Assert.Contains(messages, message => message.Backing);
        var pixels = Render(messages, 6, reply: ThreadBubbleStyle.Violet(own));
        var matches = 0;
        for (var y = 0; y < Height; y += 3)
            for (var x = 0; x < Width; x += 3)
            {
                var c = Colour(pixels, Width, x, y);
                if (MathF.Abs(c.X - own.X) < 0.02f && MathF.Abs(c.Y - own.Y) < 0.02f && MathF.Abs(c.Z - own.Z) < 0.02f) matches++;
            }
        Assert.True(matches > 300, $"{matches}: the reply's bubble is the colour as picked");
        Assert.Empty(VioletColumns(pixels));
    }

    // Ported from TextMessagesLayoutTests.swift: testAVeryLongWordShrinksIntoItsBubble
    [Fact]
    public void AVeryLongWordShrinksIntoItsBubble()
    {
        var columns = SingerColumns(Render(Message("supercalifragilisticexpialidociousandthensome", 1), 4));
        var em = TextThread.TypeSize(64, Width, Height);
        var widest = TextThread.Geometry(Width, em).MaxBubble;
        Assert.NotEmpty(columns);
        var drawn = columns.Max() - columns.Min();
        Assert.True(drawn > 0);
        Assert.True(drawn <= widest + 4, $"{drawn} drawn, {widest} at most");
    }

    // Ported from TextMessagesLayoutTests.swift: testKaraokeShowsTheWholeLineBeforeItIsSung (Karaoke's own colours are
    // WP1's look; the singer's grey here)
    [Fact]
    public void KaraokeShowsTheWholeLineBeforeItIsSung()
    {
        LyricLine Line(string text, double start, double end)
        {
            var tokens = text.Split(' ');
            var step = (end - start) / tokens.Length;
            return new LyricLine
            {
                Start = start, End = end + 0.3, Text = text, WordTimed = true,
                Words = [.. tokens.Select((token, i) => new LyricWord(token, start + i * step, start + (i + 1) * step - 0.02))],
            };
        }
        List<LyricLine> song =
        [
            Line("City lights are calling", 4, 6.6), Line("Every window burning gold", 7, 9.6),
            new() { Start = 9.9, End = 15, Text = "", Words = [], IsInstrumental = true }, Line("Hold me close (so close) tonight", 15, 18),
        ];
        List<ThreadKaraokeEntry> entries = [new(0, 1, 1, 6.6), new(1, 5.5, null, 9.6), new(3, 12, 12, 18)];
        int Columns(double time)
        {
            var thread = TextThread.Karaoke(song, null, entries, time, 10);
            return SingerColumns(Render(thread.Messages, time, typeSize: 34, songStart: thread.SongStart)).Count;
        }
        // Before its first word, the first line's bubble is already whole.
        var ahead = Columns(3.5);
        var sung = Columns(5.0);
        Assert.True(ahead > 100);
        Assert.InRange(ahead, sung * 0.95, sung * 1.05);
    }

    // Ported from TextMessagesLayoutTests.swift: testBubbleTypeSweepsFaintToWhiteWhateverTheLyricColours (the styles are
    // the same in every colour mode: the bubbles never take the lyric colours, only the reply's fill takes a custom one)
    [Fact]
    public void BubbleTypeSweepsFaintToWhiteWhateverTheLyricColours()
    {
        foreach (var style in new[] { ThreadBubbleStyle.Grey, ThreadBubbleStyle.Violet(), ThreadBubbleStyle.Violet(new Vector4(0.1f, 0.4f, 0.2f, 1)) })
        {
            Assert.Equal(new Vector4(1, 1, 1, (float)LyricHighlight.UnsweptText), style.Rest);
            Assert.Equal(Vector4.One, style.Sung);
            Assert.True(style.Sweeps);
        }
    }

    // Ported from TextMessagesLayoutTests.swift: testNothingIsDrawnBeforeTheFirstBubbleWithoutALeadIn
    [Fact]
    public void NothingIsDrawnBeforeTheFirstBubbleWithoutALeadIn()
    {
        var pixels = Render(Message("later on", 5), 1);
        Assert.Empty(SingerColumns(pixels));
        Assert.Empty(VioletColumns(pixels));
    }

    /// <summary>
    /// The reaction comes in lively: its emoji is drawn over the bubble mid-flight, then sits in its badge (the Mac's
    /// testAReactionPopsUpBigThenDropsIntoItsBadge draws nothing; this checks the drawing does).
    /// </summary>
    [Fact]
    public void AReactionsEmojiFliesIntoItsBadge()
    {
        var messages = Message("leave the porch light on tonight", 1);
        var reaction = TextThread.Reaction(messages[0])!;
        static int Coloured(byte[] pixels)
        {
            var count = 0;
            for (var y = 0; y < Height; y += 2)
                for (var x = 0; x < Width; x += 2)
                {
                    var c = Colour(pixels, Width, x, y);
                    if (c.X > 0.6f && c.Y > 0.45f && c.Z < 0.35f) count++;
                }
            return count;
        }
        var flying = Render(messages, reaction.Start + 0.3);
        var landed = Render(messages, reaction.Start + 2);
        var none = Render(Message("leave the porch light on tonight", 1, symbols: false), reaction.Start + 2);
        Assert.True(Coloured(flying) > 20, $"{Coloured(flying)} emoji pixels in flight");
        Assert.True(Coloured(landed) > 10, $"{Coloured(landed)} emoji pixels in the badge");
        Assert.Equal(0, Coloured(none));
    }

    // ---- The layer ----------------------------------------------------------------------------------------------------

    private static readonly IWordBreaker Breaker = SimpleWordBreaker.Instance;

    // Ported from TextMessagesLayoutTests.swift: testTheLyricLayerDrawsTheThread
    [Fact]
    public void TheLyricLayerDrawsTheThread()
    {
        const int width = 1280, height = 720;
        var surface = Surface(width, height);
        using var layer = new TextMessagesFactory(Breaker, new Logger(LogLevel.Warn, _sink)).Create();
        layer.CreateResources(surface.Dc, surface.DWrite, new Vector2(width, height), 1);
        static LyricLine Rest(double start) => new() { Start = start, End = start + 2, Text = "", Words = [], IsInstrumental = true };
        LyricLine[] lines =
        [
            Line(Words("one two three", 1)), Rest(4), Rest(6), Line(Words("four five six", 12)),
        ];
        SceneSnapshot Scene(bool dots) => new()
        {
            Title = "Thread", Lyrics = new LyricResult.Synced(lines, new LyricProvenance("Word-by-word", "Test")),
            Style = LyricStyle.Default with { Interludes = dots },
        };
        var withDots = Scene(true);
        var without = Scene(false);
        // The grey (or, on the sent side, violet) pixels, and the widest of the lowest rows (the bottom element's width).
        (int Pixels, int BottomWidth) Measure(double time, bool dots = true)
        {
            var scene = dots ? withDots : without;
            for (var t = Math.Max(0, time - 1); t < time; t += 0.1) surface.Render(layer, scene, t, 100 + t, 1, new Vector4(0, 0, 0, 1));
            surface.Render(layer, scene, time, 100 + time, 1, new Vector4(0, 0, 0, 1));
            var pixels = surface.Pixels();
            var total = 0;
            var rows = new List<int>();
            for (var y = 0; y < height; y += 2)
            {
                var row = 0;
                for (var x = 0; x < width; x += 2)
                {
                    var c = Colour(pixels, width, x, y);
                    // Either side: a song with no backing vocals alternates.
                    if (IsSingerGrey(c) || (c.Z > 0.6f && c.Z - c.X > 0.25f)) row++;
                }
                total += row;
                if (row > 3) rows.Add(row);
            }
            return (total, rows.TakeLast(12).DefaultIfEmpty(0).Max());
        }
        Assert.Equal(0, Measure(0.3).Pixels);
        Assert.True(Measure(2.0).Pixels > 200, "the first bubble");
        // Over the instrumental rows the thread stays, and the typing bubble joins it, waiting for the next sung line.
        var gap = Measure(5, dots: false);
        var typing = Measure(5);
        Assert.True(gap.Pixels > 200, "the thread holds through the gap");
        // With the dots, the lowest element is the narrow typing bubble, under the line's.
        Assert.True(gap.BottomWidth > 100, $"{gap.BottomWidth}");
        Assert.True(typing.BottomWidth < 70, $"{typing.BottomWidth}: the typing bubble under it");
        Assert.True(typing.BottomWidth > 20, $"{typing.BottomWidth}");
        Assert.True(Measure(30).Pixels > 200, "the thread after the last line");
        Assert.Empty(_sink.Entries);
    }

    private sealed class Sink : ILogSink
    {
        public List<string> Entries { get; } = [];
        public void Write(in LogEntry entry) => Entries.Add(entry.ToString() ?? "");
    }
}
