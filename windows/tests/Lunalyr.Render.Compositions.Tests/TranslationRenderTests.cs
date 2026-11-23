using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics;
using Lunalyr.Platform.Readings;
using Lunalyr.Render.Compositions.Stage;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;

namespace Lunalyr.Render.Compositions.Tests;

/// <summary>
/// Show translations under lyrics, drawn offscreen in every layout: a line's translation from the lyric source is drawn
/// under it (over the foot of a rolling stage), only while translations are shown, and frames that draw it allocate
/// nothing once the line is set.
/// </summary>
[Collection(GpuCollection.Name)]
public sealed class TranslationRenderTests : IDisposable
{
    private const int Width = 960, Height = 540;
    private const float Scale = 1;
    private readonly Offscreen _stage = new(Width, Height);
    private static readonly Vector4 Background = Fixtures.Night.Base;

    public void Dispose() => _stage.Dispose();

    public static TheoryData<string> Layouts() =>
    [
        "editorial", "spoken", "cascade", "cutout", "scattered", "constellation", "constellationEditorial", "echo",
        .. StageRenderTests.Ids,
    ];

    private IRenderLayer Layer(string id)
    {
        var breaker = IcuWordBreaker.TryCreate();
        IRenderLayerFactory[] factories =
        [
            new EditorialFactory(breaker, Logger.Null), new SpokenFactory(breaker, Logger.Null), new CascadeFactory(breaker, Logger.Null),
            new CutoutFactory(breaker, Logger.Null), new ScatteredFactory(breaker, Logger.Null),
            new ConstellationFactory(breaker, Logger.Null), new ConstellationEditorialFactory(breaker, Logger.Null),
            new EchoFactory(breaker, Logger.Null), .. StageFactories.All(breaker, Logger.Null),
        ];
        var layer = factories.Single(factory => factory.Id == id).Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), Scale);
        return layer;
    }

    private static readonly string[] English =
        ["In the time passing by", "I remember you", "On the screen we gazed at so wistfully, the two of us", "were laughing"];

    /// <summary>The Japanese fixture with an English translation on each sung line, readings off, translations shown.</summary>
    internal static SceneSnapshot Translated(bool wordTimed = true, bool shown = true)
    {
        var scene = ExtrasFixtures.JapaneseSyllables();
        var synced = Assert.IsType<LyricResult.Synced>(scene.Lyrics);
        var sung = 0;
        var lines = synced.Lines.Select(line => line.IsInstrumental ? line
            : line with { Translation = English[sung++ % English.Length], WordTimed = wordTimed && line.WordTimed }).ToList();
        return scene with
        {
            Lyrics = new LyricResult.Synced(lines, synced.Provenance),
            Style = scene.Style with { Readings = ReadingPlacement.Off, Translations = shown },
        };
    }

    private byte[] Frame(IRenderLayer layer, SceneSnapshot scene, double time)
    {
        _stage.Render(layer, scene, time, 100, Scale, Background);
        return _stage.Pixels();
    }

    private (byte[] With, byte[] Without) Pair(string id, SceneSnapshot scene, double until)
    {
        using var with = Layer(id);
        using var without = Layer(id);
        var off = scene with { Style = scene.Style with { Translations = false } };
        for (var t = until - 2; t < until; t += 1.0 / 15) { Frame(with, scene, t); Frame(without, off, t); }
        return (Frame(with, scene, until), Frame(without, off, until));
    }

    private static int Differing(byte[] a, byte[] b, int fromRow = 0)
    {
        var differing = 0;
        for (var i = fromRow * Width * 4; i < a.Length; i += 4)
            if (Math.Abs(a[i] - b[i]) + Math.Abs(a[i + 1] - b[i + 1]) + Math.Abs(a[i + 2] - b[i + 2]) > 24) differing++;
        return differing;
    }

    [Theory]
    [MemberData(nameof(Layouts))]
    public void ATranslationIsDrawnUnderItsLineOnlyWhileShown(string id)
    {
        // "I remember you" under あなたを思い出す, well into the line.
        var (a, b) = Pair(id, Translated(), 21.4);
        var differing = Differing(a, b);
        Assert.True(differing > 60, $"{id}: no translation was drawn ({differing} pixels differ)");
    }

    private static int DifferingRows(byte[] a, byte[] b, int fromRow, int toRow)
    {
        var differing = 0;
        for (var i = fromRow * Width * 4; i < Math.Min(a.Length, toRow * Width * 4); i += 4)
            if (Math.Abs(a[i] - b[i]) + Math.Abs(a[i + 1] - b[i + 1]) + Math.Abs(a[i + 2] - b[i + 2]) > 24) differing++;
        return differing;
    }

    private static SceneSnapshot Placed(TranslationPlacement place)
    {
        var scene = Translated();
        return scene with { Style = scene.Style with { TranslationPlacement = place } };
    }

    // The Mac's 5783d638: Translation sits under or over its line, or at the bottom or top of the screen.
    [Theory]
    [InlineData("editorial", TranslationPlacement.Above)]
    [InlineData("editorial", TranslationPlacement.Bottom)]
    [InlineData("editorial", TranslationPlacement.Top)]
    [InlineData("spoken", TranslationPlacement.Above)]
    [InlineData("spoken", TranslationPlacement.Top)]
    [InlineData("hinge", TranslationPlacement.Above)]
    [InlineData("hinge", TranslationPlacement.Top)]
    [InlineData("cutout", TranslationPlacement.Bottom)]
    public void EveryPlaceDrawsTheTranslation(string id, TranslationPlacement place)
    {
        var (a, b) = Pair(id, Placed(place), 21.4);
        var differing = Differing(a, b);
        Assert.True(differing > 60, $"{id} {place}: no translation was drawn ({differing} pixels differ)");
    }

    [Theory]
    [InlineData("editorial")]
    [InlineData("spoken")]
    [InlineData("hinge")]
    public void ChangingThePlaceOnALiveLayerDrawsAsAFreshOne(string id)
    {
        // The place is part of the style, so a change sets the line again: the translation is not left under the line too.
        using var live = Layer(id);
        using var fresh = Layer(id);
        var below = Placed(TranslationPlacement.Below);
        var bottom = Placed(TranslationPlacement.Bottom);
        for (var t = 19.4; t < 20.4; t += 1.0 / 15) Frame(live, below, t);
        for (var t = 20.4; t < 21.4; t += 1.0 / 15) { Frame(live, bottom, t); Frame(fresh, bottom, t); }
        Assert.Equal(0, Differing(Frame(live, bottom, 21.4), Frame(fresh, bottom, 21.4)));
    }

    [Theory]
    [InlineData("editorial")]
    [InlineData("hinge")]
    public void AtTheScreensEdgeTheTranslationSitsThere(string id)
    {
        // At the top, the frames differ in the stage's top fifth; at the bottom, in its bottom fifth.
        var (topWith, topWithout) = Pair(id, Placed(TranslationPlacement.Top), 21.4);
        Assert.True(DifferingRows(topWith, topWithout, 0, Height / 5) > 60, $"{id}: nothing was drawn at the top");
        var (bottomWith, bottomWithout) = Pair(id, Placed(TranslationPlacement.Bottom), 21.4);
        Assert.True(DifferingRows(bottomWith, bottomWithout, Height * 4 / 5, Height) > 60, $"{id}: nothing was drawn at the bottom");
    }

    [Theory]
    [InlineData("editorial")]
    [InlineData("spoken")]
    [InlineData("hinge")]
    public void ALineTimedLineShowsItsTranslationToo(string id)
    {
        var (a, b) = Pair(id, Translated(wordTimed: false), 21.4);
        Assert.True(Differing(a, b) > 60, $"{id}: no translation was drawn under a line-timed line");
    }

    [Theory]
    [InlineData("spoken")]
    [InlineData("cascade")]
    [InlineData("cutout")]
    public void ARollingStageDrawsItsTranslationOverItsFoot(string id)
    {
        // The words keep clear of the band and the translation rests in it: the frames differ in the stage's foot.
        var (a, b) = Pair(id, Translated(), 21.4);
        var band = LineTranslations.RollingBand(ViewportMetrics.For(Width, Height, Scale).BaseSize, 1, true);
        var foot = (int)(Height - (Height - ViewportMetrics.For(Width, Height, Scale).Stage.Height) / 2 - band);
        Assert.True(Differing(a, b, foot) > 60, $"{id}: nothing was drawn in the translation band");
    }

    [Theory]
    [InlineData("editorial")]
    [InlineData("spoken")]
    [InlineData("hinge")]
    public void ASongWithoutTranslationsDrawsAsBefore(string id)
    {
        // Translations shown, but the song has none: nothing moves, no band is kept.
        var plain = ExtrasFixtures.JapaneseSyllables();
        var scene = plain with { Style = plain.Style with { Readings = ReadingPlacement.Off } };
        var shown = scene with { Style = scene.Style with { Translations = true } };
        using var with = Layer(id);
        using var without = Layer(id);
        for (var t = 19.4; t < 21.4; t += 1.0 / 15) { Frame(with, shown, t); Frame(without, scene, t); }
        Assert.Equal(0, Differing(Frame(with, shown, 21.4), Frame(without, scene, 21.4)));
    }

    [Theory]
    [MemberData(nameof(Layouts))]
    public void FramesWithATranslationDoNotAllocate(string id)
    {
        using var layer = Layer(id);
        var scene = Translated();
        for (var t = 19.0; t < 21.0; t += 1.0 / 30) _stage.Render(layer, scene, t, t, Scale, Background);
        // Line setup is spread over frames: let it finish, so what follows only draws.
        _stage.Settle(layer, scene, 19.0, Scale, Background);
        var before = GC.GetAllocatedBytesForCurrentThread();
        for (var t = 19.0; t < 21.0; t += 1.0 / 60) _stage.Render(layer, scene, t, t, Scale, Background);
        Assert.Equal(0, GC.GetAllocatedBytesForCurrentThread() - before);
    }

    /// <summary>The fixture with every sung line's translation <paramref name="text"/>.</summary>
    private static SceneSnapshot TranslatedAs(string text, TranslationPlacement place = TranslationPlacement.Below)
    {
        var placed = Placed(place);
        var synced = Assert.IsType<LyricResult.Synced>(placed.Lyrics);
        return placed with
        {
            Lyrics = new LyricResult.Synced(synced.Lines.Select(line => line.IsInstrumental ? line : line with { Translation = text })
                .ToList(), synced.Provenance),
        };
    }

    // The Mac's 9c6468b: a translation wider than its line reaches past it instead of making the sung words smaller.
    // Both translations take two lines, so the stacks are as tall; only the long one is wider than the line.
    [Theory]
    [InlineData("editorial")]
    [InlineData("scattered")]
    public void ALongTranslationDoesNotShrinkItsLine(string id)
    {
        const string narrow = "I remember\nyou";
        const string wide = "And every single word you ever said to me keeps on ringing in my head tonight, "
            + "over and over again, it never stops, not even for a moment";
        var (a, b) = Pair(id, TranslatedAs(narrow), 21.4);
        var (c, d) = Pair(id, TranslatedAs(wide), 21.4);
        Assert.True(Differing(a, b) > 60 && Differing(c, d) > 60, $"{id}: no translation was drawn");
        // The words, over the middle of the stage, are drawn the same either way.
        Assert.Equal(0, DifferingRows(a, c, 0, Height / 2));
    }

    // The Mac's 9c6468b: a translation takes at most two lines under its line, as on a rolling stage.
    [Fact]
    public void ATranslationUnderItsLineTakesAtMostTwoLines()
    {
        const string two = "And every single word you ever said to me keeps on ringing in my head tonight, "
            + "over and over again, it never stops, not even for a moment";
        var (a, _) = Pair("editorial", TranslatedAs(two), 21.4);
        var (b, _) = Pair("editorial", TranslatedAs(two + ", " + two + ", " + two), 21.4);
        // Cut after its second line, the longer one leaves the stack as tall, so the words sit where they did.
        Assert.Equal(0, DifferingRows(a, b, 0, Height / 2));
    }

    /// <summary>
    /// How far a translation at <paramref name="place"/> leans: the mean column of what it draws in its top third, less
    /// that in its bottom third (in pixels; positive leans right at the top, as italics do).
    /// </summary>
    private double LeanOf(string id, string text, TranslationPlacement place)
    {
        var (with, without) = Pair(id, TranslatedAs(text, place), 21.4);
        var from = place == TranslationPlacement.Bottom ? Height * 3 / 4 : Height / 2;
        int top = int.MaxValue, bottom = -1;
        for (var y = from; y < Height; y++)
        for (var x = 0; x < Width; x++)
            if (Differs(with, without, x, y)) { top = Math.Min(top, y); bottom = Math.Max(bottom, y); }
        Assert.True(bottom > top, $"{id}: no translation was drawn");
        var third = (bottom - top) / 3;
        double MeanX(int y0, int y1)
        {
            double sum = 0, count = 0;
            for (var y = y0; y <= y1; y++)
            for (var x = 0; x < Width; x++)
                if (Differs(with, without, x, y)) { sum += x; count++; }
            return count > 0 ? sum / count : double.NaN;
        }
        return MeanX(top, top + third) - MeanX(bottom - third, bottom);
    }

    private static bool Differs(byte[] a, byte[] b, int x, int y)
    {
        var i = (y * Width + x) * 4;
        return Math.Abs(a[i] - b[i]) + Math.Abs(a[i + 1] - b[i + 1]) + Math.Abs(a[i + 2] - b[i + 2]) > 24;
    }

    // The Mac's 6460b62: a translation leans about 11°, so it never reads as a whole-line reading; only in scripts written
    // with italics, so a Chinese one stands upright. Vertical strokes show it plainly.
    [Theory]
    [InlineData("editorial", TranslationPlacement.Bottom)]
    [InlineData("hinge", TranslationPlacement.Bottom)]
    [InlineData("scattered", TranslationPlacement.Bottom)]
    public void ALatinTranslationLeansAndAChineseOneStandsUpright(string id, TranslationPlacement place)
    {
        var latin = LeanOf(id, "l l l l l l l l l l l l", place);
        var chinese = LeanOf(id, "丨丨丨丨丨丨丨丨丨丨丨丨", place);
        Assert.True(latin > 1, $"{id}: a Latin translation stood upright ({latin:F2} px)");
        Assert.True(Math.Abs(chinese) < 0.6, $"{id}: a Chinese translation leaned ({chinese:F2} px)");
    }

    /// <summary>How much brighter than the background rows <paramref name="from"/> to <paramref name="to"/> are.</summary>
    private static double Lit(byte[] frame, int from, int to)
    {
        double lit = 0;
        var background = (Background.X + Background.Y + Background.Z) * 255 / 3;
        for (var i = from * Width * 4; i < to * Width * 4; i += 4) lit += Math.Max(0, (frame[i] + frame[i + 1] + frame[i + 2]) / 3.0 - background);
        return lit;
    }

    // The Mac's 6370deb: Echo quiets its repeats on the side an edge translation sits at, so the translation reads over
    // them instead of over reversed ghost text: the mirrored repeats under the line with it at the bottom, the rising ones
    // over the line with it at the top.
    [Fact]
    public void EchoQuietsItsRepeatsOnTheTranslationsSide()
    {
        var metrics = ViewportMetrics.For(Width, Height, Scale);
        // Between the stage's middle (and the line there) and where an edge translation sits.
        var stageTop = (int)((Height - metrics.Stage.Height) / 2 + metrics.BaseSize * 1.5);
        var stageFoot = (int)((Height + metrics.Stage.Height) / 2 - metrics.BaseSize * 1.5);
        var middle = Height / 2;
        var bottom = Pair("echo", Placed(TranslationPlacement.Bottom), 21.4).With;
        var top = Pair("echo", Placed(TranslationPlacement.Top), 21.4).With;
        double above(byte[] f) => Lit(f, stageTop, middle - (int)metrics.BaseSize);
        double below(byte[] f) => Lit(f, middle + (int)metrics.BaseSize, stageFoot);
        Assert.True(below(bottom) < below(top) * 0.8, $"below the line: {below(bottom):F0} with the translation there, {below(top):F0} without");
        Assert.True(above(top) < above(bottom) * 0.8, $"above the line: {above(top):F0} with the translation there, {above(bottom):F0} without");
    }

    [Theory]
    [InlineData("editorial")]
    [InlineData("hinge")]
    public void FramesWithATranslationAtTheScreensEdgeDoNotAllocate(string id)
    {
        // The slot at the edge gathers the lines' translations each frame (the Mac's EdgeTranslations.slot) in place.
        using var layer = Layer(id);
        var scene = Placed(TranslationPlacement.Bottom);
        for (var t = 19.0; t < 21.0; t += 1.0 / 30) _stage.Render(layer, scene, t, t, Scale, Background);
        _stage.Settle(layer, scene, 19.0, Scale, Background);
        var before = GC.GetAllocatedBytesForCurrentThread();
        for (var t = 19.0; t < 21.0; t += 1.0 / 60) _stage.Render(layer, scene, t, t, Scale, Background);
        Assert.Equal(0, GC.GetAllocatedBytesForCurrentThread() - before);
    }

    /// <summary>The song title card kept on screen for the whole song, in its shipped place and size, low on the left.</summary>
    private static SceneSnapshot Kept(SceneSnapshot scene, bool keep = true) => scene with
    {
        Title = "Sample Song",
        Artist = "Sample Singer",
        Style = scene.Style with
        {
            OpeningTitle = true, OpeningTitleKeep = keep,
            OpeningTitlePlacement = OpeningTitlePlacement.From(0.03317977241847826, 0.045021890096618396, 0.8931764417736521),
        },
    };

    /// <summary>From the kept card's top down, across where translations run (centred on the stage).</summary>
    private static (int Left, int Top, int Right, int Bottom) CardRows()
    {
        var metrics = ViewportMetrics.For(Width, Height, Scale);
        var placement = Kept(Translated()).Style.OpeningTitlePlacement;
        var box = OpeningTitle.Box(Width, Height, metrics.BaseSize, Scale, placement);
        var span = metrics.Stage.Width * LineTranslations.Width;
        return ((int)((Width - span) / 2), (int)box.Y, (int)((Width + span) / 2), Height);
    }

    private static int DifferingIn(byte[] a, byte[] b, (int Left, int Top, int Right, int Bottom) box)
    {
        var differing = 0;
        for (var y = Math.Max(0, box.Top); y < Math.Min(Height, box.Bottom); y++)
        for (var x = Math.Max(0, box.Left); x < Math.Min(Width, box.Right); x++)
        {
            var i = (y * Width + x) * 4;
            if (Math.Abs(a[i] - b[i]) + Math.Abs(a[i + 1] - b[i + 1]) + Math.Abs(a[i + 2] - b[i + 2]) > 24) differing++;
        }
        return differing;
    }

    // The Mac's dcd6b9a: with the song title card kept on screen, a translation at the stage's foot (at the bottom of the
    // screen, or in a rolling stage's band) keeps above the card's top; with the card not kept, it runs where it did, lower.
    [Theory]
    [InlineData("editorial", TranslationPlacement.Bottom)]
    [InlineData("hinge", TranslationPlacement.Bottom)]
    [InlineData("spoken", TranslationPlacement.Below)]
    [InlineData("cascade", TranslationPlacement.Below)]
    public void TranslationsAtTheFootKeepClearOfAKeptTitleCard(string id, TranslationPlacement place)
    {
        var box = CardRows();
        // Long translations, as wide as translations run (the Mac's TitleCardClearanceRenderTests).
        var placed = Placed(place);
        var synced = Assert.IsType<LyricResult.Synced>(placed.Lyrics);
        var scene = placed with
        {
            Lyrics = new LyricResult.Synced(synced.Lines.Select(line => line.IsInstrumental ? line : line with
            {
                Translation = "Y cada palabra que me dijiste sigue resonando dentro de mi cabeza esta noche, una y otra vez, sin parar",
            }).ToList(), synced.Provenance),
        };
        var (keptWith, keptWithout) = Pair(id, Kept(scene), 21.4);
        Assert.True(Differing(keptWith, keptWithout) > 60, $"{id} {place}: no translation was drawn");
        var under = DifferingIn(keptWith, keptWithout, box);
        Assert.True(under < 20, $"{id} {place}: the translation ran under the kept card ({under} pixels differ there)");
        // The card not kept (it has left by now): the translation sits low, where the card would be.
        var (with, without) = Pair(id, Kept(scene, keep: false), 21.4);
        Assert.True(DifferingIn(with, without, box) > 60, $"{id} {place}: the translation never reached the card's place");
    }

    // The Mac's dcd6b9a: a translation under its line keeps clear of a kept title card too. A stage layout's line, with its
    // translation, fills the stage to its foot: kept, it is fitted to the stage less the card's claim and lifted. Two
    // translations of one shape are compared, so only the translations' own pixels differ.
    [Theory]
    [InlineData("hinge")]
    [InlineData("fable")]
    public void ATranslationUnderItsLineKeepsClearOfAKeptTitleCard(string id)
    {
        const string one = "Y cada palabra que me dijiste sigue resonando dentro de mi cabeza esta noche, una y otra vez, sin parar";
        var other = string.Join(' ', one.Split(' ').Reverse());
        var box = CardRows();
        byte[] Drawn(string text, bool keep)
        {
            using var layer = Layer(id);
            var scene = Kept(TranslatedAs(text), keep);
            for (var t = 19.4; t < 21.4; t += 1.0 / 15) Frame(layer, scene, t);
            return Frame(layer, scene, 21.4);
        }
        var kept = DifferingIn(Drawn(one, true), Drawn(other, true), box);
        Assert.True(kept < 20, $"{id}: the translation ran under the kept card ({kept} pixels differ there)");
        var free = DifferingIn(Drawn(one, false), Drawn(other, false), box);
        Assert.True(free > 60, $"{id}: the translation never reached the card's place");
    }

    [Fact]
    public void FramesWithAPaddedTranslationUnderAKeptCardDoNotAllocate()
    {
        // The layer asks every frame whether a line has a translation (to keep its foot clear, or hand it to the slot at
        // the edge): a translation with spaces round it is not trimmed to find out.
        foreach (var place in new[] { TranslationPlacement.Below, TranslationPlacement.Bottom })
        {
            using var layer = Layer("editorial");
            var scene = Kept(TranslatedAs("  I remember you  ", place));
            for (var t = 19.0; t < 21.0; t += 1.0 / 30) _stage.Render(layer, scene, t, t, Scale, Background);
            _stage.Settle(layer, scene, 19.0, Scale, Background);
            var before = GC.GetAllocatedBytesForCurrentThread();
            for (var t = 19.0; t < 21.0; t += 1.0 / 60) _stage.Render(layer, scene, t, t, Scale, Background);
            Assert.Equal(0, GC.GetAllocatedBytesForCurrentThread() - before);
        }
    }

    /// <summary>Writes frames to look at (not run by default): set LUNALYR_TRANSLATION_SHOTS to a folder.</summary>
    [Fact]
    public void ShotsForAPersonToLookAt()
    {
        if (Environment.GetEnvironmentVariable("LUNALYR_TRANSLATION_SHOTS") is not { Length: > 0 } folder) return;
        Directory.CreateDirectory(folder);
        foreach (var (id, wordTimed) in new[] { ("editorial", true), ("spoken", true), ("hinge", true), ("editorial", false) })
        {
            using var layer = Layer(id);
            var scene = Translated(wordTimed);
            for (var t = 19.4; t <= 21.4; t += 1.0 / 15) Frame(layer, scene, t);
            _stage.SavePng(Path.Combine(folder, $"translation-{id}{(wordTimed ? "" : "-line")}.png"));
        }
    }
}
