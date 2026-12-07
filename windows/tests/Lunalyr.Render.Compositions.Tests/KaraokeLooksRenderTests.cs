// Karaoke's looks drawn offscreen (the Mac's KaraokeLooksTests.swift drawing tests, cf423e4, 96abb8e, 2f93017 and
// 23fe510): the stage drawn by itself at 960 × 540 over black, as the Mac's tests render KaraokeStage. Its own faces
// stand in for the Mac's Helvetica Bold.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Tools.CompositionPreview;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions.Tests;

[Collection(GpuCollection.Name)]
public sealed class KaraokeLooksRenderTests : IDisposable
{
    private const int Width = 960, Height = 540;
    private readonly Offscreen _stage = new(Width, Height);
    private readonly TextKit _kit;

    private static readonly KaraokeLook[] Looks = [KaraokeLook.Stage, KaraokeLook.Neon, KaraokeLook.Band, KaraokeLook.Scroll];

    public KaraokeLooksRenderTests()
    {
        _kit = new TextKit(_stage.Dc, _stage.DWrite);
        _kit.SetFamily("");
    }

    public void Dispose()
    {
        _kit.Dispose();
        _stage.Dispose();
    }

    /// <summary>The Mac's <c>line(_:_:_:tokens:)</c>: its words share the line's time evenly, each 0.02 s short of the next.</summary>
    private static LyricLine Line(string text, double start, double end, string[]? tokens = null)
    {
        tokens ??= text.Split(' ');
        var step = (end - start) / tokens.Length;
        return new LyricLine
        {
            Start = start, End = end + 0.3, Text = text, WordTimed = true,
            Words = [.. tokens.Select((token, index) => new LyricWord(token, start + index * step, start + (index + 1) * step - 0.02))],
        };
    }

    /// <summary>Four English lines, a 5 s break, two Japanese lines with romaji.</summary>
    private static LyricLine[] Song =>
    [
        Line("City lights are calling", 4, 6.6), Line("Every window burning gold", 7, 9.6),
        Line("I can hear the train", 10, 12.6), Line("Running through the night", 13, 15.6),
        new() { Start = 15.9, End = 21, Text = "", IsInstrumental = true },
        Line("夜空に光る星", 21, 23.6, ["夜空", "に", "光る", "星"]),
        Line("君の名前", 24, 26.6, ["君", "の", "名前"]),
    ];

    private static Dictionary<int, IReadOnlyList<LyricWord>> Readings(IReadOnlyList<LyricLine> song)
    {
        IReadOnlyList<LyricWord> Romaji(int row, string[] texts) =>
            [.. song[row].Words.Zip(texts, (word, text) => new LyricWord(text, word.Start, word.End))];
        return new() { [5] = Romaji(5, ["yozora", "ni", "hikaru", "hoshi"]), [6] = Romaji(6, ["kimi", "no", "namae"]) };
    }

    /// <summary>The stage in <paramref name="look"/> at <paramref name="time"/> over black: its pixels, BGRA.</summary>
    private byte[] Render(KaraokeLook look, double time, IReadOnlyList<LyricLine>? lines = null, bool reduceMotion = false,
                          (Vector4 Unsung, Vector4 Sung)? colours = null)
    {
        lines ??= Song;
        var readings = lines.Count == Song.Length ? Readings(lines) : [];
        using var stage = new KaraokeStage();
        stage.Prepare(lines, row => KaraokeText.For(lines[row], readings.GetValueOrDefault(row), null, RomanizationDisplay.Below));
        // The Mac's tests draw at karaoke scale 1 (the stage's own, not the lyric layer's two thirds at the shipped size).
        var type = Math.Round(KaraokeLayout.TypeShare * Height, MidpointRounding.AwayFromZero);
        var frame = new KaraokeFrame(Vector2.Zero, new Vector2(Width, Height), type, look, reduceMotion, colours?.Unsung, colours?.Sung);
        var dc = _stage.Dc;
        dc.Target = _stage.Target;
        dc.BeginDraw();
        dc.Transform = Matrix3x2.Identity;
        dc.Clear(new Color4(0, 0, 0, 1));
        stage.Draw(dc, _kit, frame, time);
        dc.EndDraw().CheckError();
        dc.Target = null;
        return _stage.Pixels();
    }

    /// <summary>Pixels brighter than half (every other column, as the Mac counts), and the topmost row holding one.</summary>
    private static (int Count, int? Top) Bright(byte[] pixels)
    {
        var count = 0;
        int? top = null;
        for (var y = 0; y < Height; y++)
        for (var x = 0; x < Width; x += 2)
        {
            var i = (y * Width + x) * 4;
            if (Math.Max(pixels[i], Math.Max(pixels[i + 1], pixels[i + 2])) <= 127) continue;
            count++;
            top ??= y;
        }
        return (count, top);
    }

    /// <summary>Pixels within <paramref name="tolerance"/> (0–255) of <paramref name="colour"/> in every channel.</summary>
    private static int Count(byte[] pixels, Vector4 colour, int tolerance = 2)
    {
        var (r, g, b) = ((int)Math.Round(colour.X * 255), (int)Math.Round(colour.Y * 255), (int)Math.Round(colour.Z * 255));
        var found = 0;
        for (var i = 0; i < pixels.Length; i += 4)
            if (Math.Abs(pixels[i + 2] - r) <= tolerance && Math.Abs(pixels[i + 1] - g) <= tolerance && Math.Abs(pixels[i] - b) <= tolerance)
                found++;
        return found;
    }

    // Ported from KaraokeLooksTests.swift: testEveryLookDrawsAnEnglishAndAJapaneseLineWithRomaji
    [Fact]
    public void EveryLookDrawsAnEnglishAndAJapaneseLineWithRomaji()
    {
        foreach (var look in Looks)
        {
            foreach (var time in new[] { 2.2, 6.8, 8.9, 19.4, 22.4 })
                Assert.True(Bright(Render(look, time)).Count > 200, $"{look} at {time}");
            // Mid roll with Reduce Motion: drawn, cross-faded.
            Assert.True(Bright(Render(look, 6.8, reduceMotion: true)).Count > 100, $"{look}");
            Assert.Equal(0, Bright(Render(look, 17.5)).Count);
            Assert.Equal(0, Bright(Render(look, 5, lines: [])).Count);
        }
    }

    // Ported from KaraokeLooksTests.swift: testReduceMotionKeepsScrollsWordsFromRising
    [Fact]
    public void ReduceMotionKeepsScrollsWordsFromRising()
    {
        // Line one half sung: its first words have risen, unless Reduce Motion.
        var lifted = Bright(Render(KaraokeLook.Scroll, 5.3)).Top;
        var level = Bright(Render(KaraokeLook.Scroll, 5.3, reduceMotion: true)).Top;
        Assert.NotNull(lifted);
        Assert.NotNull(level);
        Assert.True(lifted < level, $"{lifted} vs {level}");
    }

    // Ported from KaraokeLooksTests.swift: testScrollDrawsTheGivenColoursAsPicked
    [Fact]
    public void ScrollDrawsTheGivenColoursAsPicked()
    {
        var rest = new Vector4(0.85f, 0.2f, 0.25f, 1);
        var sung = new Vector4(0.2f, 0.8f, 0.4f, 1);
        var pixels = Render(KaraokeLook.Scroll, 5.3, colours: (rest, sung));
        // Whole letters' insides in exactly the colour: not darkened.
        Assert.True(Count(pixels, rest) > 100, "the rest colour, as picked");
        Assert.True(Count(pixels, sung) > 100, "the sung colour, as picked");
    }

    // Ported from KaraokeLooksTests.swift: testScrollsDefaultIsTheSungSweepsGreyAndWhite
    [Fact]
    public void ScrollsDefaultIsTheSungSweepsGreyAndWhite()
    {
        var rest = KaraokeStage.ScrollDefaultRest;
        var lab = Lunalyr.Core.Colour.Perceptual.ToOkLab(new Lunalyr.Core.Colour.Double3(rest.X, rest.Y, rest.Z));
        Assert.Equal(Lunalyr.Core.Colour.LyricInk.SweepGrey, lab.L, 2);
        Assert.Equal(0, lab.Chroma, 2);
        Assert.Equal(Vector4.One, KaraokeStage.ScrollDefaultSung);
        // Drawn so when none are given: the grey ahead of the wipe, white behind it.
        var pixels = Render(KaraokeLook.Scroll, 5.3);
        Assert.True(Count(pixels, rest) > 100, "the grey");
        Assert.True(Count(pixels, Vector4.One) > 100, "white");
    }

    // Ported from KaraokeLooksTests.swift: testTheCountdownsNumberFadesWithItsBadge
    [Fact]
    public void TheCountdownsNumberFadesWithItsBadge()
    {
        // 0.1 s after the line starts the badge is fading: no pure white ring or numeral left (Band: the sung line is gold).
        Assert.True(Count(Render(KaraokeLook.Band, 3.5, [Line("go", 4, 5)]), Vector4.One) > 20);
        Assert.Equal(0, Count(Render(KaraokeLook.Band, 4.1, [Line("go", 4.0, 4.05)]), Vector4.One));
    }

    // Ported from KaraokeLooksTests.swift: testEveryLookDrawsTheBackingLineAndTheCountdown
    [Fact]
    public void EveryLookDrawsTheBackingLineAndTheCountdown()
    {
        LyricLine[] backed = [Line("City lights are calling (calling) out my name", 4, 6.6), Line("Every window burning gold (gold)", 7, 9.6)];
        LyricLine[] alone = [Line("sing it now", 4, 6), Line("(ooh ooh)", 6.5, 8)];
        foreach (var look in Looks)
        {
            // The backing "calling" is sung by 6.0.
            Assert.True(Count(Render(look, 6.0, backed), KaraokeStage.BackingAqua, 3) > 20, $"{look}: the sung backing in aqua");
            // A line of only backing words, in focus and partly sung.
            Assert.True(Count(Render(look, 7.6, alone), KaraokeStage.BackingAqua, 3) > 20, $"{look}: a line of only backing words");
            // ...and before it, as the next line, it is up too (unsung grey).
            var (waiting, without) = (Bright(Render(look, 5.0, alone)).Count, Bright(Render(look, 5.0, [alone[0]])).Count);
            Assert.True(waiting > without + 50, $"{look}: the backing line waits like any other ({waiting} vs {without})");
            // 1.2 s: the 3 is up, before any line has come in.
            Assert.True(Bright(Render(look, 1.2)).Count > 100, $"{look}: the countdown");
        }
    }

    // Windows' own: the countdown's badge is each look's accent (Stage's and Scroll's karaoke blue, Neon's pink, Band's gold).
    [Fact]
    public void EachLooksBadgeIsItsAccent()
    {
        foreach (var (look, accent) in new[] { (KaraokeLook.Stage, KaraokeStage.KaraokeBlue), (KaraokeLook.Neon, KaraokeStage.NeonGlow),
                                              (KaraokeLook.Band, KaraokeStage.BandGold), (KaraokeLook.Scroll, KaraokeStage.KaraokeBlue) })
        {
            Assert.Equal(accent, KaraokeStage.Accent(look));
            Assert.True(Count(Render(look, 1.2), accent, 3) > 200, $"{look}");
        }
    }

    // Windows' own (the owner's choice of 7 Dec 2026): karaoke's faces are the bundled M PLUS Rounded 1c, ExtraBold for the
    // lines and Bold for readings, its licence beside it, and a Japanese line's kana and kanji are set in it too.
    [Fact]
    public void TheRoundedFaceIsBundledWithItsLicence()
    {
        var folder = Path.Combine(AppContext.BaseDirectory, "Fonts");
        Assert.Contains("SIL Open Font License", File.ReadAllText(Path.Combine(folder, "OFL.txt")), StringComparison.Ordinal);
        using var fonts = new Karaoke.KaraokeFonts(_stage.DWrite);
        Assert.True(fonts.Bundled);
        using var line = fonts.Layout("City lights", KaraokeType.Role.Lyric, KaraokeType.Script.Latin, 40, "en-us", false);
        Assert.Equal(KaraokeType.RoundedFamily, line.FontFamilyName);
        line.GetFontWeight(0, out var lineWeight, out _);
        Assert.Equal(Vortice.DirectWrite.FontWeight.ExtraBold, lineWeight);
        using var reading = fonts.Layout("yozora", KaraokeType.Role.Reading, KaraokeType.Script.Japanese, 20, "ja-jp", false);
        reading.GetFontWeight(0, out var readingWeight, out _);
        Assert.Equal(Vortice.DirectWrite.FontWeight.Bold, readingWeight);
        using var japanese = fonts.Layout("夜空に光る星", KaraokeType.Role.Lyric, KaraokeType.Script.Japanese, 40, "ja-jp", false);
        Assert.Equal(KaraokeType.RoundedFamily, japanese.GetFontFamilyName(0, out _));
        Assert.Equal(KaraokeType.RoundedFamily, japanese.GetFontFamilyName(2, out _));
        // Without the files, the stand-in.
        using var none = new Karaoke.KaraokeFonts(_stage.DWrite, Path.Combine(folder, "missing"));
        Assert.False(none.Bundled);
        using var standIn = none.Layout("City lights", KaraokeType.Role.Lyric, KaraokeType.Script.Latin, 40, "en-us", false);
        Assert.Equal(KaraokeType.FallbackFamily, standIn.FontFamilyName);
    }
}
