// The Mac's KaraokeLyricsRound3Tests.swift drawing cases (Test Build 191's 063c541): duet colours, translations,
// voice-lit and Band's stack, drawn offscreen at 640 × 360 as the Mac renders its stage; and Windows' own case for
// Readings › Romanisation with Settings' readings off, through the lyric layer.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Platform.Readings;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions.Tests;

[Collection(GpuCollection.Name)]
public sealed class KaraokeLyricsRound3RenderTests : IDisposable
{
    private const int Width = 640, Height = 360;
    // The Mac draws these at 92 px type on 1080 lines; at 360 lines, the same share.
    private const double Type = 92.0 / 1080 * Height;
    private readonly Offscreen _stage = new(Width, Height);
    private readonly TextKit _kit;

    public KaraokeLyricsRound3RenderTests()
    {
        _kit = new TextKit(_stage.Dc, _stage.DWrite);
        _kit.SetFamily("");
    }

    public void Dispose()
    {
        _kit.Dispose();
        _stage.Dispose();
    }

    /// <summary>The Mac's <c>line(_:_:_:)</c>: its words share the line's time evenly, each 0.02 s short of the next.</summary>
    private static LyricLine Line(string text, double start, double end)
    {
        var tokens = text.Split(' ');
        var step = (end - start) / tokens.Length;
        return new LyricLine
        {
            Start = start, End = end + 0.3, Text = text, WordTimed = true,
            Words = [.. tokens.Select((token, index) => new LyricWord(token, start + index * step, start + (index + 1) * step - 0.02))],
        };
    }

    /// <summary>The stage drawn by itself at <paramref name="time"/> over black: its pixels, BGRA.</summary>
    private byte[] Render(IReadOnlyList<LyricLine> lines, double time, KaraokeLook look = KaraokeLook.Stage, KaraokeVoiceLight? voice = null,
                          KaraokeDuetParts parts = KaraokeDuetParts.Off, KaraokeReadingsMode readings = KaraokeReadingsMode.Off,
                          Action<KaraokeStage>? drawn = null)
    {
        using var stage = new KaraokeStage();
        stage.Prepare(lines, row => KaraokeText.For(lines[row], null, null, RomanizationDisplay.Off)
                                    with { Translation = KaraokeText.TranslationFor(lines[row], readings, look) });
        var frame = new KaraokeFrame(Vector2.Zero, new Vector2(Width, Height), Math.Round(Type), look, DuetParts: parts, Voice: voice);
        var dc = _stage.Dc;
        dc.Target = _stage.Target;
        dc.BeginDraw();
        dc.Transform = Matrix3x2.Identity;
        dc.Clear(new Color4(0, 0, 0, 1));
        stage.Draw(dc, _kit, frame, time);
        dc.EndDraw().CheckError();
        drawn?.Invoke(stage);
        dc.Target = null;
        return _stage.Pixels();
    }

    /// <summary>The pixels within <paramref name="tolerance"/> (0–255) of <paramref name="colour"/> in every channel.</summary>
    private static List<(int X, int Y)> Matching(byte[] pixels, Vector4 colour, int tolerance)
    {
        var (r, g, b) = ((int)Math.Round(colour.X * 255), (int)Math.Round(colour.Y * 255), (int)Math.Round(colour.Z * 255));
        var found = new List<(int, int)>();
        for (var i = 0; i < pixels.Length; i += 4)
            if (Math.Abs(pixels[i + 2] - r) <= tolerance && Math.Abs(pixels[i + 1] - g) <= tolerance && Math.Abs(pixels[i] - b) <= tolerance)
                found.Add((i / 4 % Width, i / 4 / Width));
        return found;
    }

    private static int Differing(byte[] a, byte[] b)
    {
        var count = 0;
        for (var i = 0; i < a.Length; i += 4)
            if (Math.Abs(a[i] - b[i]) + Math.Abs(a[i + 1] - b[i + 1]) + Math.Abs(a[i + 2] - b[i + 2]) > 60) count++;
        return count;
    }

    // ---- Duet colours ----

    [Fact]
    public void ADuetLineIsWipedInCoralAsPicked()
    {
        LyricLine[] lines = [Line("HHHH HHHH", 1, 2) with { Part = LyricPart.Duet }];
        var coral = new Vector4((float)KaraokeRgb.Coral.Red, (float)KaraokeRgb.Coral.Green, (float)KaraokeRgb.Coral.Blue, 1);
        var duet = Render(lines, 2.5, parts: KaraokeDuetParts.FromLyrics);
        // The sung letters are filled with coral exactly.
        Assert.True(Matching(duet, coral, 2).Count > 50, $"{Matching(duet, coral, 2).Count}");
        Assert.True(Matching(duet, KaraokeStage.Sung, 2).Count < 5);
        // A main line, or parts off, keeps the look's own colour (Band's gold here).
        var band = Render(lines, 2.5, KaraokeLook.Band);
        Assert.True(Matching(band, KaraokeStage.BandGold, 2).Count > 50);
        Assert.True(Matching(band, coral, 2).Count < 5);
    }

    // ---- Translations ----

    [Fact]
    public void StageSetsTheTranslationUnderItsLineNeverWipedAndBandDoesNot()
    {
        LyricLine[] plain = [Line("HHHH HHHH", 1, 2)];
        LyricLine[] translated = [plain[0] with { Translation = "Night sky over the town" }];
        var without = Render(plain, 1.5, readings: KaraokeReadingsMode.Translation);
        var with = Render(translated, 1.5, readings: KaraokeReadingsMode.Translation);
        Assert.True(Differing(without, with) > 200, $"{Differing(without, with)}");
        // White and never wiped, though its line is half sung.
        var lowest = Matching(with, KaraokeStage.Sung, 30).Max(p => p.Y);
        Assert.True(Matching(with, KaraokeStage.Unsung, 20).Count(p => p.Y > lowest + 4) > 30, "the translation is white below the line");
        // Readings › Romanisation shows none, nor does Band.
        Assert.Equal(0, Differing(Render(plain, 1.5), Render(translated, 1.5)));
        Assert.Equal(0, Differing(Render(plain, 1.5, KaraokeLook.Band, readings: KaraokeReadingsMode.Both),
                                  Render(translated, 1.5, KaraokeLook.Band, readings: KaraokeReadingsMode.Both)));
        // Neon sets it as an unlit tube.
        Assert.True(Differing(Render(plain, 1.5, KaraokeLook.Neon, readings: KaraokeReadingsMode.Both),
                              Render(translated, 1.5, KaraokeLook.Neon, readings: KaraokeReadingsMode.Both)) > 200);
    }

    // ---- Voice-lit ----

    // Ported from KaraokeLyricsRound3Tests.swift: testWithReduceMotionTheGlowOnlyAddsLight
    [Fact]
    public void WithReduceMotionTheGlowOnlyAddsLight()
    {
        LyricLine[] lines = [Line("HHHH HHHH", 1, 3)];
        var plain = Render(lines, 2.5);
        var voice = new KaraokeVoiceLight(0.9) { Vibrato = 0.8, Motion = false };
        var lit = Render(lines, 2.5, voice: voice);
        int brighter = 0, darker = 0;
        for (var i = 0; i < plain.Length; i += 4)
        {
            var changes = new[] { lit[i] - plain[i], lit[i + 1] - plain[i + 1], lit[i + 2] - plain[i + 2] };
            if (changes.Any(c => c < -3)) darker++;
            if (changes.Any(c => c > 13)) brighter++;
        }
        // Letter colours are never darkened; the word being sung lights.
        Assert.Equal(0, darker);
        Assert.True(brighter > 100, $"{brighter}");
        // Nothing sung yet, or a gap: nothing lit.
        Assert.Equal(0, Differing(Render(lines, 0.5), Render(lines, 0.5, voice: voice)));
        Assert.Equal(0, Differing(Render(lines, 6), Render(lines, 6, voice: voice)));
    }

    // Ported from KaraokeLyricsRound3Tests.swift: testTheGlowNeverRunsAheadOfTheSweep
    [Fact]
    public void TheGlowNeverRunsAheadOfTheSweep()
    {
        // The glow lights what the sweep has passed, never the letters ahead.
        LyricLine[] lines = [Line("HHHHHHHHHHHH", 1, 3)];
        var plain = Render(lines, 2);
        double wipe = 0;
        var lit = Render(lines, 2, voice: new KaraokeVoiceLight(1), drawn: stage =>
        {
            var piece = stage.LinePiece(0)!;
            var margin = Width * KaraokeStage.MarginShare;
            var fit = Math.Min(1, (Width - 2 * margin) / Math.Max(piece.Width, 1));
            wipe = margin + piece.WipeAt(2) * fit;
        });
        int furthest = 0, columns = 0;
        for (var x = 0; x < Width; x++)
        {
            var changed = false;
            for (var y = 0; y < Height && !changed; y++)
            {
                var i = (y * Width + x) * 4;
                changed = lit[i] > plain[i] + 5 || lit[i + 1] > plain[i + 1] + 5 || lit[i + 2] > plain[i + 2] + 5;
            }
            if (!changed) continue;
            furthest = x;
            columns++;
        }
        // Something lights; nothing past the sweep.
        Assert.True(columns > 20, $"{columns}");
        Assert.True(furthest <= wipe + 2, $"{furthest} past {wipe}");
    }

    // ---- Band's stack ----

    [Fact]
    public void BandMovesItsLineUpOnlyForADeepStack()
    {
        const double top = 788, foot = 1080, type = 76;
        var plain = new KaraokeStackPlan(new Dictionary<int, KaraokeStack> { [0] = KaraokeStack.Bare }, false);
        Assert.Equal(top + (foot - top) * 0.5, KaraokeStage.BandMain(top, foot, type, plain));
        var deep = new KaraokeStackPlan(new Dictionary<int, KaraokeStack> { [0] = new(true, false, true, KaraokeStage.BandReadingDrop) }, true);
        var main = KaraokeStage.BandMain(top, foot, type, deep);
        var next = top + (foot - top) * 0.82;
        Assert.True(main < top + (foot - top) * 0.5);
        // The stack's ink ends above the next line's capitals.
        Assert.True(main + deep.Depth * type <= next - KaraokeStage.BandNextShare * 0.84 * type + 1e-9);
    }

    // ---- Readings with Settings' off (Windows' own) ----

    [Fact]
    public void KaraokeRomanisesWithSettingsReadingsOffFromTheReadingsWorkedOutForIt()
    {
        var logger = new Logger(LogLevel.Warn, new NullSink());
        var layer = new EditorialFactory(IcuWordBreaker.TryCreate(), logger).Create();
        try
        {
            layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), 1);
            var fixture = ExtrasFixtures.KaraokeGap();
            var scene = fixture with
            {
                Karaoke = true, Style = fixture.Style with { Readings = ReadingPlacement.Off },
                KaraokeOptions = KaraokeSceneOptions.Default with { Readings = KaraokeReadingsMode.Romanisation, Title = KaraokeTitleMode.Off },
            };
            var readings = new Dictionary<ReadingPlacement, SceneReadings>
            {
                [ReadingPlacement.Below] = new(new Dictionary<int, string> { [0] = "rantan no yoru", [1] = "negai no uta" },
                                               new Dictionary<int, IReadOnlyList<LyricWord>>()),
            };
            byte[] Frame(SceneSnapshot s)
            {
                _stage.Render(layer, s, 3.2, 100, 1, Fixtures.Night.Base, true);
                return _stage.Pixels();
            }
            var none = Frame(scene);
            var romanised = Frame(scene with { OtherReadings = readings });
            Assert.True(Differing(none, romanised) > 300, $"{Differing(none, romanised)}");
            // Readings › Off draws none, readings or not.
            var off = scene with { KaraokeOptions = scene.KaraokeOptions with { Readings = KaraokeReadingsMode.Off } };
            Assert.Equal(0, Differing(Frame(off), Frame(off with { OtherReadings = readings })));
        }
        finally
        {
            layer.Dispose();
        }
    }

    private sealed class NullSink : ILogSink
    {
        public void Write(in LogEntry entry) { }
    }
}
