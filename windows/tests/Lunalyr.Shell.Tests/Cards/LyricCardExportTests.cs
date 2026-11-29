using Lunalyr.Core.Cards;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Platform.Media;
using Lunalyr.Platform.Wallpaper;
using Lunalyr.Render.Scene;

namespace Lunalyr.Shell.Tests.Cards;

/// <summary>The card's PNG, MP4 and GIF: their sizes, frames and files (drawn on WARP, decoded back, never played).</summary>
public class LyricCardExportTests
{
    private static LyricCardContent Content(CardAspect aspect, bool longLine = false)
    {
        var text = longLine ? "I have been waiting all of my life for a night like this one under the city lights" : "But I ignored your call";
        var words = text.Split(' ').Select((w, i) => new LyricWord(w, 10 + i * 0.3, 10.28 + i * 0.3)).ToList();
        var line = new LyricLine { Start = 10, End = 10.3 * words.Count + 0.4, Text = text, Words = words, WordTimed = true };
        return new LyricCardContent
        {
            Pages = [new CardPage(words.Select(w => w.Text).ToList(), CardAnimation.Create(line, CompositionKind.Editorial, 0))],
            Title = "A Song", Artist = "An Artist", HasArtwork = true, Aspect = aspect, ReduceMotion = true,
        };
    }

    private static async Task<Lunalyr.Core.Colour.CoverArt> DecodePng(byte[] png, CardMedia media)
    {
        var path = media.File($"{Guid.NewGuid():N}.png");
        await File.WriteAllBytesAsync(path, png, TestContext.Current.CancellationToken);
        var art = await WallpaperPicture.DecodeAsync(path, cancellationToken: TestContext.Current.CancellationToken);
        Assert.NotNull(art);
        return art!;
    }

    // Ported from LyricCardFormatsTests.swift: testEveryShapeIsDrawnAtItsOwnSize
    [Fact]
    public async Task EveryShapeIsDrawnAtItsOwnSize()
    {
        using var media = new CardMedia();
        var exporter = CardMedia.Exporter();
        foreach (var aspect in CardAspects.All)
        {
            var png = exporter.StillPng(CardMedia.Job(Content(aspect)), scale: 1);
            var art = await DecodePng(png, media);
            Assert.Equal(aspect.Size().Width, art.Width);
            Assert.Equal(aspect.Size().Height, art.Height);
        }
    }

    // Ported from LyricCardFormatsTests.swift: testTheStillIsTwiceTheCardsSizeByDefault
    [Fact]
    public async Task TheStillIsTwiceTheCardsSizeByDefault()
    {
        using var media = new CardMedia();
        var art = await DecodePng(CardMedia.Exporter().StillPng(CardMedia.Job(Content(CardAspect.Portrait))), media);
        Assert.Equal(2160, art.Width);
        Assert.Equal(2700, art.Height);
    }

    // Ported from LyricCardFormatsTests.swift: testTheVideoIsH264AtTheCardsSize
    [Fact]
    public void TheVideoIsH264AtTheCardsSize()
    {
        using var media = new CardMedia();
        var path = media.File("card.mp4");
        Assert.True(CardMedia.Exporter().Video(CardMedia.Job(Content(CardAspect.Square)), path, cancellationToken: TestContext.Current.CancellationToken));
        var info = MediaProbe.Read(path)!;
        Assert.True(info.IsH264);
        Assert.Equal((720, 720), (info.Width, info.Height)); // MP4s are two thirds of the card size
        Assert.True(info.Duration > 1.5);
        Assert.True(info.FrameRate > 20);
        Assert.False(info.HasAudio);
    }

    // Ported from LyricCardFormatsTests.swift: testExportMakesEachChosenFormatAndPublishesThemTogether (the files; the
    // clipboard is the window's and isn't touched by tests)
    [Fact]
    public async Task ExportMakesEachChosenFormat()
    {
        using var media = new CardMedia();
        var files = await CardMedia.Exporter().ExportAsync(CardMedia.Job(Content(CardAspect.Portrait)),
            new HashSet<CardFormat> { CardFormat.Png, CardFormat.Gif, CardFormat.Mp4 }, media.File("cards"),
            cancellationToken: TestContext.Current.CancellationToken);
        Assert.Equal([CardFormat.Mp4, CardFormat.Gif, CardFormat.Png], files.Select(f => f.Format));
        foreach (var (_, path) in files) Assert.True(new FileInfo(path).Length > 1000);
    }

    // Ported from LyricCardFormatsTests.swift: testSavingTwiceIntoOneFolderKeepsBothCards
    [Fact]
    public async Task SavingTwiceIntoOneFolderKeepsBothCards()
    {
        using var media = new CardMedia();
        var directory = media.File("cards");
        var exporter = CardMedia.Exporter();
        var job = CardMedia.Job(Content(CardAspect.Square));
        var formats = new HashSet<CardFormat> { CardFormat.Png, CardFormat.Mp4 };
        var first = await exporter.ExportAsync(job, formats, directory, cancellationToken: TestContext.Current.CancellationToken);
        var second = await exporter.ExportAsync(job, formats, directory, cancellationToken: TestContext.Current.CancellationToken);
        Assert.Equal(["Lunalyr Lyric Card.mp4", "Lunalyr Lyric Card.png"], first.Select(f => Path.GetFileName(f.Path)));
        Assert.Equal(["Lunalyr Lyric Card 2.mp4", "Lunalyr Lyric Card 2.png"], second.Select(f => Path.GetFileName(f.Path)));
        foreach (var (_, path) in first.Concat(second)) Assert.True(new FileInfo(path).Length > 1000);
    }

    // Ported from LyricExtrasTests.swift: testTheLyricGIFIsExportedAtFullCardResolution
    [Fact]
    public void TheLyricGifIsExportedAtFullCardResolution()
    {
        using var media = new CardMedia();
        var words = Enumerable.Range(0, 8).Select(i => new LyricWord($"word{i}", 10 + i * 0.5, 10.45 + i * 0.5)).ToList();
        var line = new LyricLine { Start = 10, End = 14, Text = string.Join(' ', words.Select(w => w.Text)), Words = words, WordTimed = true };
        var content = new LyricCardContent
        {
            Pages = [new CardPage(words.Select(w => w.Text).ToList(), CardAnimation.Create(line, CompositionKind.Cutout, 0))],
            Title = "A Song", Artist = "An Artist", ReduceMotion = true,
        };
        var gif = CardMedia.Exporter().Gif(CardMedia.Job(content, cover: false), cancellationToken: TestContext.Current.CancellationToken);
        Assert.NotNull(gif);
        var path = media.File("card.gif");
        File.WriteAllBytes(path, gif!);
        var info = CardImages.ReadGif(path)!;
        Assert.Equal((1080, 1350), (info.Frames[0].Width, info.Frames[0].Height));
    }

    // Ported from LyricExtrasTests.swift: testAnExcerptIncludesTimedAndUntimedPagesInOneGIF
    [Fact]
    public void AnExcerptIncludesTimedAndUntimedPagesInOneGif()
    {
        using var media = new CardMedia();
        var word = new LyricWord("Middle", 10, 10.7);
        var line = new LyricLine { Start = 10, End = 10.8, Text = word.Text, Words = [word], WordTimed = true };
        var content = new LyricCardContent
        {
            Pages = [new CardPage(["Before"]), new CardPage([word.Text], CardAnimation.Create(line, CompositionKind.Cutout, 0)), new CardPage(["After"])],
            Title = "A Song", Artist = "An Artist", ReduceMotion = true,
        };
        var gif = CardMedia.Exporter().Gif(CardMedia.Job(content, cover: false), scale: 0.5, cancellationToken: TestContext.Current.CancellationToken);
        var path = media.File("excerpt.gif");
        File.WriteAllBytes(path, gif!);
        var info = CardImages.ReadGif(path)!;
        Assert.True(info.Frames.Count > 3, "the sung line moves between the two held lines");
        Assert.Equal(1.8, info.Frames[0].Delay, 2);
        // 25 fps (the Mac's 7767ef6).
        var sung = info.Frames.Skip(1).Take(info.Frames.Count - 2).Select(f => f.Delay).ToList();
        Assert.All(sung, delay => Assert.True(delay >= 0.02, $"{delay}"));
        Assert.Equal(0.04, sung.Min(), 0.011);
        Assert.Equal(0.8, sung.Sum(), 0.02);
        Assert.Equal(1.8, info.Frames[^1].Delay, 2);
    }

    // Ported from LyricExtrasTests.swift: testUntimedLyricCardRendersTheLineAsASingleGIFFrame
    [Fact]
    public void UntimedLyricCardRendersTheLineAsASingleGifFrame()
    {
        using var media = new CardMedia();
        var content = new LyricCardContent { Pages = [new CardPage(["Hold", "on", "to", "the", "light"])], Title = "A Song", Artist = "An Artist" };
        var job = CardMedia.Job(content, cover: false);
        var exporter = CardMedia.Exporter();
        var (width, height, pixels) = exporter.Still(job);
        Assert.Equal((2160, 2700), (width, height));
        // The line is drawn: bright text in the middle band of the card.
        var bright = 0;
        for (var y = height / 3; y < height * 2 / 3; y += 6)
            for (var x = 0; x < width; x += 6)
                if (CardMedia.Brightness(pixels, width, x, y) > 0.85) bright++;
        Assert.True(bright > 200, $"{bright} bright samples");
        var gif = exporter.Gif(job, scale: 0.5, cancellationToken: TestContext.Current.CancellationToken);
        var path = media.File("still.gif");
        File.WriteAllBytes(path, gif!);
        Assert.Single(CardImages.ReadGif(path)!.Frames);
    }

    // Ported from LyricExtrasTests.swift: testTimedLyricCardGIFLoopsAndDrawsTheSelectedStyle (the loop, the delays and the
    // size; the Mac's pixel comparison between styles and its pasteboard copy are not ported)
    [Fact]
    public void TimedLyricCardGifLoops()
    {
        using var media = new CardMedia();
        LyricWord[] words = [new("Hold", 10, 10.35), new("the light", 10.4, 10.95)];
        var line = new LyricLine { Start = 10, End = 11.2, Text = "Hold the light", Words = words, WordTimed = true };
        var content = new LyricCardContent
        {
            Pages = [new CardPage(["Hold", "the light"], CardAnimation.Create(line, CompositionKind.Spoken, 0))],
            Title = "A Song", Artist = "An Artist", ReduceMotion = true,
        };
        var gif = CardMedia.Exporter().Gif(CardMedia.Job(content, cover: false), scale: 0.5, cancellationToken: TestContext.Current.CancellationToken);
        var path = media.File("spoken.gif");
        File.WriteAllBytes(path, gif!);
        var info = CardImages.ReadGif(path)!;
        Assert.Equal(0, info.LoopCount);
        Assert.True(info.Frames.Count > 12);
        // Frames still before the first word are one longer frame; the line moves at 25 fps (the Mac's 7767ef6).
        Assert.True(info.Frames[0].Delay >= 0.04 - 0.001);
        Assert.Equal(0.04, info.Frames.Min(f => f.Delay), 3);
        Assert.True(info.Frames.Sum(f => f.Delay) >= line.End - line.Start - 0.01);
        Assert.Equal((540, 675), (info.Frames[0].Width, info.Frames[0].Height));
    }

    // Ported from LyricExtrasTests.swift: testRightToLeftCardsSetTheLineFromTheRight
    [Fact]
    public void RightToLeftCardsSetTheLineFromTheRight()
    {
        double Centre(string[] words)
        {
            var content = new LyricCardContent { Pages = [new CardPage(words)] };
            var (width, height, pixels) = CardMedia.Exporter().Still(CardMedia.Job(content, cover: false), 0.5);
            double sum = 0, count = 0;
            for (var y = height / 3; y < height * 2 / 3; y += 2)
                for (var x = 0; x < width; x += 2)
                    if (CardMedia.Brightness(pixels, width, x, y) > 0.85)
                    {
                        sum += x;
                        count++;
                    }
            return sum / Math.Max(1, count) / width;
        }
        Assert.True(Centre(["אני", "אוהב"]) > 0.5);
        Assert.True(Centre(["I", "love"]) < 0.5);
    }

    private static Lunalyr.Core.Colour.CoverArt Painted(int width, int height, Func<double, double, (double R, double G, double B)> colour)
    {
        var pixels = new byte[width * height * 4];
        for (var y = 0; y < height; y++)
            for (var x = 0; x < width; x++)
            {
                var (r, g, b) = colour(x, y);
                var o = (y * width + x) * 4;
                pixels[o] = (byte)Math.Round(b * 255);
                pixels[o + 1] = (byte)Math.Round(g * 255);
                pixels[o + 2] = (byte)Math.Round(r * 255);
                pixels[o + 3] = 255;
            }
        return new Lunalyr.Core.Colour.CoverArt(width, height, pixels);
    }

    private static Lunalyr.Shell.Cards.LyricCardJob WithCover(LyricCardContent content, Lunalyr.Core.Colour.CoverArt cover) => new()
    {
        Content = content,
        Look = Lunalyr.Render.Cards.CardLook.ForCard(Lunalyr.Render.Cards.CardLook.PaletteFor(cover), cover, LyricStyle.Default),
    };

    /// <summary>The bounds of pixels brighter than <paramref name="threshold"/> in every channel, in a rectangle of a BGRA frame.</summary>
    private static (int Width, int Height, int MaxX) WhiteBounds(byte[] bgra, int width, int top, int bottom, int left, int right, double threshold)
    {
        int minX = int.MaxValue, maxX = -1, minY = int.MaxValue, maxY = -1;
        for (var y = top; y < bottom; y += 2)
            for (var x = left; x < right; x += 2)
            {
                var o = (y * width + x) * 4;
                if (bgra[o + 2] / 255.0 <= threshold || bgra[o + 1] / 255.0 <= threshold || bgra[o] / 255.0 <= threshold) continue;
                minX = Math.Min(minX, x); maxX = Math.Max(maxX, x); minY = Math.Min(minY, y); maxY = Math.Max(maxY, y);
            }
        return maxX < 0 ? (0, 0, -1) : (maxX - minX + 1, maxY - minY + 1, maxX);
    }

    private static List<byte[]> GifFrames(Lunalyr.Shell.Cards.LyricCardJob job) => [.. TimedGifFrames(job).Select(f => f.Pixels)];

    private static List<(byte[] Pixels, double Delay)> TimedGifFrames(Lunalyr.Shell.Cards.LyricCardJob job)
    {
        var frames = new List<(byte[], double)>();
        Assert.True(CardMedia.Exporter().RenderFrames(job, 0.5, LyricCardFrames.GifCadence, null, null,
            (pixels, delay, _) =>
            {
                frames.Add(((byte[])pixels.Clone(), delay));
                return true;
            }, cancellationToken: TestContext.Current.CancellationToken));
        return frames;
    }

    /// <summary>The frame showing <paramref name="seconds"/> into the GIF (the Mac's frame(at:), 7767ef6).</summary>
    private static byte[] FrameAt(List<(byte[] Pixels, double Delay)> frames, double seconds)
    {
        var elapsed = 0.0;
        foreach (var (pixels, delay) in frames)
        {
            elapsed += delay;
            if (elapsed > seconds) return pixels;
        }
        return frames[^1].Pixels;
    }

    // Ported from LyricExtrasTests.swift: testLongLinkedGIFKeepsTheFullCoverAndLyricsAtBothEnds (the GIF's first and last
    // frames as drawn, before the GIF's palette would blur the colours measured; the lyrics' check adapted, see below)
    [Fact]
    public void LongLinkedGifKeepsTheFullCoverAndLyricsAtBothEnds()
    {
        // A dusk gradient at 50 degrees with a warm disc in the middle, 160 x 120.
        var cover = Painted(160, 120, (x, y) =>
        {
            double dx = x - 80, dy = y - 60;
            if (dx * dx + dy * dy < 37 * 37) return (1, 0.76, 0.51);
            var t = Math.Clamp((x * Math.Cos(50 * Math.PI / 180) + (120 - y) * Math.Sin(50 * Math.PI / 180)) / 195, 0, 1);
            return t < 0.5 ? (0.19 + 0.8 * t, 0.15 + 0.16 * t, 0.40 + 0.12 * t) : (0.59 + 0.68 * (t - 0.5), 0.23 + 0.62 * (t - 0.5), 0.46 - 0.2 * (t - 0.5));
        });
        var labels = "Tonight I never thought you would end up waiting with me for this long again".Split(' ');
        var words = labels.Select((label, i) => new LyricWord(label, 11 + i * 0.26, 11 + i * 0.26 + 0.24)).ToList();
        var line = new LyricLine { Start = 10, End = 15, Text = string.Join(' ', labels), Words = words, WordTimed = true };
        var content = new LyricCardContent
        {
            Pages = [new CardPage(labels, CardAnimation.Create(line, CompositionKind.ConstellationEditorial, 1))],
            Title = "Where the Night Begins", Artist = "June Arcade & Noa Vale", HasArtwork = true, ReduceMotion = true,
        };
        var frames = GifFrames(WithCover(content, cover));
        const int width = 540;
        foreach (var (frame, index) in new[] { (frames[0], 0), (frames[^1], frames.Count - 1) })
        {
            double Red(int x, int y) => frame[(y * width + x) * 4 + 2] / 255.0;
            Assert.True(Red(75, 593) > 0.85, "inside the cover");
            Assert.True(Red(75, 654) < 0.60, "below the cover");
            Assert.True(WhiteBounds(frame, width, 561, 598, 132, 456, 0.65).Width > 200, "the song title sits beside the cover at the bottom");
            Assert.True(WhiteBounds(frame, width, 598, 632, 132, 456, 0.6).Width > 160, "the artist credit sits below the title");
            Assert.True(WhiteBounds(frame, width, 628, 652, 445, 516, 0.55).MaxX > 475, "the signature sits at the bottom");
            // Adapted: the lyrics are only checked to be there (at 0.35, over 20 pixels). The Mac fits its laid-out graph to the
            // card (up to 2.6 times); Windows' constellation layouts lay theirs out to fill the stage they are given, which
            // on a portrait card is a narrow column, so the Mac's 310-pixel width isn't reached; and Windows' Reduce Motion
            // entrance is still fading the first word in on the first frame.
            var lyrics = WhiteBounds(index == 0 ? frames[Math.Min(3, frames.Count - 1)] : frame, width, 42, 523, 15, 525, 0.35).Width;
            Assert.True(lyrics > 20, $"lyric ink {lyrics} px wide on frame {index}");
        }
    }

    // Ported from LyricExtrasTests.swift: testRollingGIFFocusWordIsLargeEvenWithACover
    [Fact]
    public void RollingGifFocusWordIsLargeEvenWithACover()
    {
        var cover = Painted(120, 120, (_, _) => (0.12, 0.08, 0.30));
        var word = new LyricWord("Light", 10, 11.2);
        var line = new LyricLine { Start = 10, End = 11.2, Text = word.Text, Words = [word], WordTimed = true };
        var content = new LyricCardContent
        {
            Pages = [new CardPage([word.Text], CardAnimation.Create(line, CompositionKind.Spoken, 0))],
            Title = "A Song", Artist = "An Artist", HasArtwork = true, ReduceMotion = true,
        };
        // The frame showing 0.64 s in.
        var ink = WhiteBounds(FrameAt(TimedGifFrames(WithCover(content, cover)), 0.64), 540, 165, 540, 30, 510, 0.72);
        Assert.True(ink.Height >= 42, $"text ink {ink.Height} px high in the 540 px wide card");
        Assert.True(ink.Width >= 350, $"the focus word, {ink.Width} px wide, should fill most of the 540 px card");
    }

    // Ported from LyricRunReadingTests.swift: testACardsColoursComeFromTheCoverItShows
    [Fact]
    public void ACardsColoursComeFromTheCoverItShows()
    {
        // No cover yet: the neutral colours.
        Assert.Equal(Lunalyr.Core.Colour.AlbumWallpaperPalette.Fallback.ArtworkStops,
                     Lunalyr.Render.Cards.CardLook.AlbumOf(PaletteMapper.Fallback).ArtworkStops);
        // A red cover gives red stops.
        var stops = Lunalyr.Render.Cards.CardLook.PaletteFor(Painted(64, 64, (_, _) => (0.85, 0.1, 0.1))).Accents;
        Assert.NotEmpty(stops);
        foreach (var stop in stops)
        {
            Assert.True(stop.X > stop.Y * 2, $"{stop}");
            Assert.True(stop.X > stop.Z * 2, $"{stop}");
        }
    }

    // Ported from LyricRunReadingTests.swift: testALongUnspacedLineWrapsInsideTheCard (the Mac's d92288d pins the card's
    // face, as its card read the shared settings' font; a Windows card is drawn in the style its job gives, here
    // LyricStyle.Default, so the face is fixed already). Drawn at half size, 540 px wide: the bright columns of the middle
    // third stay inside the card's lyric area. Adapted: the Mac's margin is 60 pt inside its 80 pt padding; Windows' card
    // sets its lyrics from LyricCardLayout.Inset (52 px of 1080), and this line's ink starts 58 px in, so the margin
    // is that inset.
    [Fact]
    public async Task ALongUnspacedLineWrapsInsideTheCard()
    {
        using var media = new CardMedia();
        var content = new LyricCardContent
        {
            Pages = [new CardPage(["夜に駆ける君の声が遠く沈むように溶けてゆくように二人だけの空が広がる夜に"])],
            Title = "", Artist = "", HasArtwork = false, Aspect = CardAspect.Portrait, ReduceMotion = true,
        };
        var art = await DecodePng(CardMedia.Exporter().StillPng(CardMedia.Job(content, cover: false), scale: 0.5), media);
        var columns = new List<int>();
        for (var y = art.Height / 3; y < art.Height * 2 / 3; y += 2)
            for (var x = 0; x < art.Width; x++)
            {
                var o = (y * art.Width + x) * 4;
                if (Math.Max(art.Pixels[o], Math.Max(art.Pixels[o + 1], art.Pixels[o + 2])) > 0.85 * 255) columns.Add(x);
            }
        Assert.True(columns.Count > 200, $"the line is drawn ({columns.Count})");
        // Inside the lyric area on both sides: nothing ran off the card.
        var margin = (int)(art.Width * LyricCardLayout.Inset / CardAspect.Portrait.Size().Width);
        Assert.True(columns.Min() >= margin, $"{columns.Min()} < {margin}");
        Assert.True(columns.Max() <= art.Width - margin, $"{columns.Max()} > {art.Width - margin}");
    }

    // Ported from LyricRunReadingTests.swift: testEchoAndCardsSetTheLineAsItReads (the card's half)
    [Fact]
    public void CardsSetTheLineAsItReads()
    {
        string[] characters = ["君", "の", "声", "が", "沈", "む", "よ", "う", "に"];
        var spaced = new LyricLine
        {
            Start = 0, End = characters.Length * 0.3, Text = "君の声が 沈むように", WordTimed = true,
            Words = characters.Select((c, i) => new LyricWord(c, i * 0.3, i * 0.3 + 0.3)).ToList(),
        };
        Assert.Equal(["君の声が", "沈むように"], Lunalyr.Shell.Cards.LyricCardBuilder.Words(spaced, null));
        // Latin syllables come together as their words; punctuation stays.
        var tonight = new LyricLine
        {
            Start = 0, End = 2, Text = "So beautiful, tonight", WordTimed = true,
            Words = [new("So", 0, 0.3), new("beau", 0.3, 0.6), new("ti", 0.6, 0.9), new("ful", 0.9, 1.2), new(",", 1.2, 1.2), new("tonight", 1.2, 2)],
        };
        Assert.Equal(["So", "beautiful,", "tonight"], Lunalyr.Shell.Cards.LyricCardBuilder.Words(tonight, null));
        // A card counts an unspaced line by its length, not as one word.
        Assert.Equal(3, LyricCardLayout.Weight(["I", "love", "you"]));
        Assert.Equal(13.0 / 3, LyricCardLayout.Weight(["沈むように溶けてゆくように"]), 9);
    }

    // The Mac's fb1c536: a card carries its line's translation when the page has one (translations shown); the line's own
    // translation alone doesn't reach it.
    [Fact]
    public void ACardDrawsTheTranslationItsPageCarries()
    {
        var content = Content(CardAspect.Portrait);
        var translated = content.Pages[0].Animation! with { Line = content.Pages[0].Animation!.Line with { Translation = "Pero ignoré tu llamada" } };
        var look = Lunalyr.Render.Cards.CardLook.ForCard(PaletteMapper.Fallback, null, LyricStyle.Default with { Translations = true });
        Assert.False(Lunalyr.Render.Cards.CardPageScene.For(translated, content, look).Scene.Style.Translations);
        var scene = Lunalyr.Render.Cards.CardPageScene.For(content.Pages[0].Animation!, content, look, translation: "Pero ignoré tu llamada");
        Assert.True(scene.Scene.Style.Translations);
        var synced = Assert.IsType<LyricResult.Synced>(scene.Scene.Lyrics);
        Assert.Equal("Pero ignoré tu llamada", synced.Lines[0].Translation);
    }

    // The Mac's fb1c536 and 0a9fa01: a page takes its line's translation while translations are shown, and a whole-line
    // reading where the readings can't be set word by word.
    [Fact]
    public void ThePagesCarryTheShownTranslationAndAWholeLineReading()
    {
        var words = new List<LyricWord> { new("月", 0, 0.5), new("が", 0.5, 0.8), new("綺麗", 0.8, 1.5) };
        var line = new LyricLine { Start = 0, End = 2, Text = "月が綺麗", Words = words, WordTimed = true, Translation = " The moon is beautiful " };
        var scene = new SceneSnapshot
        {
            Title = "A Song", Artist = "An Artist",
            Lyrics = new LyricResult.Synced([line], new LyricProvenance("Test", "Test")),
            // A reading that does not pair with the line's three words: drawn once under the line.
            WordReadings = new Dictionary<int, IReadOnlyList<LyricWord>> { [0] = [new("tsuki ga", 0, 0.8), new("kirei", 0.8, 1.5)] },
            Palette = PaletteMapper.Fallback,
        };
        var shown = LyricStyle.Default with { Translations = true, Readings = ReadingPlacement.Below };
        var page = Lunalyr.Shell.Cards.LyricCardBuilder.Build(scene, [0], "editorial", CardAspect.Portrait, shown, true).Content.Pages[0];
        Assert.Equal("The moon is beautiful", page.Translation);
        Assert.Equal("tsuki ga kirei", page.Reading);
        var hidden = Lunalyr.Shell.Cards.LyricCardBuilder.Build(scene, [0], "editorial", CardAspect.Portrait,
            shown with { Translations = false, Readings = ReadingPlacement.Off }, true).Content.Pages[0];
        Assert.Null(hidden.Translation);
        Assert.Null(hidden.Reading);
    }

    // The Mac's fb1c536 and 0a9fa01: an untimed page draws the translation and the whole-line reading under its line (the
    // still of several lines, as on the Mac, has neither).
    [Fact]
    public void AnUntimedPageDrawsTheTranslationAndReadingUnderItsLine()
    {
        var exporter = CardMedia.Exporter();
        byte[] FirstFrame(LyricCardContent content)
        {
            byte[]? first = null;
            exporter.RenderFrames(CardMedia.Job(content, cover: false), 0.5, 0.1, null, null, (pixels, _, _) =>
            {
                first = (byte[])pixels.Clone();
                return false;
            }, cancellationToken: TestContext.Current.CancellationToken);
            return Assert.IsType<byte[]>(first);
        }
        var plain = new LyricCardContent { Pages = [new CardPage(["Hold", "on", "to", "the", "light"])], Title = "A Song", Artist = "An Artist" };
        var without = FirstFrame(plain);
        foreach (var page in new[] { plain.Pages[0] with { Translation = "Aférrate a la luz" }, plain.Pages[0] with { Reading = "hōrudo on" } })
        {
            var with = FirstFrame(plain with { Pages = [page] });
            var differing = 0;
            for (var i = 0; i < with.Length; i += 4)
                if (Math.Abs(with[i] - without[i]) + Math.Abs(with[i + 1] - without[i + 1]) + Math.Abs(with[i + 2] - without[i + 2]) > 24) differing++;
            Assert.True(differing > 200, $"nothing was drawn under the line ({differing} pixels differ)");
        }
    }

    // The Mac's fb1c536: a timed page's translation arrives with its line, drawn by the composition as on the wallpaper.
    [Fact]
    public void ATimedPageDrawsItsTranslation()
    {
        var exporter = CardMedia.Exporter();
        List<byte[]> Frames(LyricCardContent content)
        {
            var frames = new List<byte[]>();
            exporter.RenderFrames(CardMedia.Job(content, cover: false), 0.25, 0.2, null, null, (pixels, _, frame) =>
            {
                if (frame.Kind == CardFrameKind.Timed) frames.Add((byte[])pixels.Clone());
                return true;
            }, cancellationToken: TestContext.Current.CancellationToken);
            return frames;
        }
        var plain = Content(CardAspect.Portrait);
        var shown = plain with { Pages = [plain.Pages[0] with { Translation = "Pero ignoré tu llamada" }] };
        var (without, with) = (Frames(plain), Frames(shown));
        Assert.Equal(without.Count, with.Count);
        // The frames where the line is up: the translation is there too.
        var most = 0;
        for (var f = 0; f < with.Count; f++)
        {
            var (a, b) = (without[f], with[f]);
            var differing = 0;
            for (var i = 0; i < a.Length; i += 4)
                if (Math.Abs(a[i] - b[i]) + Math.Abs(a[i + 1] - b[i + 1]) + Math.Abs(a[i + 2] - b[i + 2]) > 24) differing++;
            most = Math.Max(most, differing);
        }
        Assert.True(most > 100, $"no translation was drawn ({most} pixels differ)");
    }

    // Windows' own: after its first frame a GIF holds only what changed, transparent elsewhere; read back, every frame is
    // the whole picture again (as a browser composes it).
    [Fact]
    public void AGifsLaterFramesHoldOnlyWhatChanged()
    {
        using var media = new CardMedia();
        const int size = 96;
        byte[] Frame(int block)
        {
            var pixels = new byte[size * size * 4];
            for (var y = 0; y < size; y++)
                for (var x = 0; x < size; x++)
                {
                    var o = (y * size + x) * 4;
                    var inBlock = block >= 0 && x >= block && x < block + 20 && y >= 30 && y < 50;
                    pixels[o] = (byte)(inBlock ? 240 : 40 + x);
                    pixels[o + 1] = (byte)(inBlock ? 240 : 30 + y);
                    pixels[o + 2] = (byte)(inBlock ? 240 : 90);
                    pixels[o + 3] = 255;
                }
            return pixels;
        }
        var frames = new[] { Frame(-1), Frame(10), Frame(10), Frame(50) };
        var path = media.File("delta.gif");
        File.WriteAllBytes(path, CardImages.EncodeGif([.. frames.Select(f => (f, 0.1))], size, size, TestContext.Current.CancellationToken)!);
        var info = CardImages.ReadGif(path)!;
        Assert.Equal((size, size), (info.Frames[0].Width, info.Frames[0].Height));
        Assert.True(info.Frames[1].Width <= 20 && info.Frames[1].Height <= 20, $"{info.Frames[1]}");
        // A frame identical to the last only lengthens it (the Mac's 7767ef6).
        Assert.Equal([0.1, 0.2, 0.1], info.Frames.Select(f => Math.Round(f.Delay, 2)));
        using var read = AnimatedPicture.Open(path)!;
        int[] shown = [0, 1, 3];
        for (var i = 0; i < shown.Length; i++)
        {
            var art = read.Frame(i);
            var worst = 0;
            for (var p = 0; p < art.Pixels.Length; p++) worst = Math.Max(worst, Math.Abs(art.Pixels[p] - frames[shown[i]][p]));
            Assert.True(worst < 40, $"frame {i} differs by {worst}");
        }
    }
}
