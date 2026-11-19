using Lunalyr.Core.Colour;
using Lunalyr.Render.Backgrounds;
using Lunalyr.Render.Backgrounds.Gpu;
using Lunalyr.Render.Diagnostics;
using Lunalyr.Render.Scene;
using Vortice.Direct2D1;
using Vortice.DirectWrite;
using System.Numerics;

namespace Lunalyr.Render.Tests.Backgrounds;

/// <summary>
/// The owner, 19 Nov 2026: lyrics murky over every wallpaper. With a pale cover the album-colour estimate called Windows'
/// dark GPU effects bright, so the lyrics turned dark over them. The lyrics now take the wallpaper as drawn behind the
/// stage (StageMeter), on WARP here as the Settings picture draws it.
/// </summary>
public sealed class StageMeterTests : IDisposable
{
    private const int Width = 320, Height = 180;
    private readonly OffscreenSurface _surface = new(Width, Height);

    public void Dispose() => _surface.Dispose();

    // A pale cover (GpuEffectsPreview's "bright"): the album-colour estimate calls it light enough for dark lyrics.
    private static Palette Pale { get; } = PaletteMapper.FromAlbum(new AlbumWallpaperPalette(
    [
        new(0.14, 0.32, 0.98), new(0.93, 0.28, 0.97), new(0.55, 0.3, 0.97), new(0.12, 0.25, 0.99), new(0.85, 0.2, 0.98),
        new(0.5, 0.25, 0.96), new(0.16, 0.3, 0.97), new(0.95, 0.25, 0.96), new(0.58, 0.28, 0.98),
    ]));

    /// <summary>Stands in for the lyrics: remembers what the frame said is behind the stage.</summary>
    private sealed class Lyrics : IRenderLayer
    {
        public double? Behind { get; private set; }
        public bool IsAnimating => true;
        public void CreateResources(ID2D1DeviceContext dc, IDWriteFactory dwrite, Vector2 size, float scale) { }
        public void Resize(Vector2 size, float scale) { }
        public void Render(in FrameContext frame) => Behind = frame.StageUnbacked;
        public void ReleaseResources() { }
        public void Dispose() { }
    }

    private (double? Behind, double Drawn) Measure(string id, bool playing = true)
    {
        IRenderLayerFactory[] all = [new GradientLayerFactory(new BackgroundOptions()), new ColourLayerFactory(new BackgroundOptions()), .. GpuBackgrounds.Factories(new BackgroundOptions())];
        var factory = all.Single(f => f.Id == id);
        using var background = factory.Create();
        var lyrics = new Lyrics();
        _surface.Prepare(background);
        // A song's title on the stage: the light-lyrics limit applies only while something shows there.
        var scene = new SceneSnapshot { Palette = Pale, Title = playing ? "Song" : null };
        // Colours settle first; the meter reads its sample back one measurement later.
        for (var t = 0.0; t < 6; t += 0.25) _surface.Draw([background, lyrics], scene, double.NaN, false, t, 0.25, measureStage: true);
        var pixels = _surface.ReadPixels();
        double total = 0;
        var count = 0;
        for (var y = Height * 25 / 100; y < Height * 75 / 100; y++)
            for (var x = Width * 15 / 100; x < Width * 85 / 100; x++, count++)
            {
                var i = (y * Width + x) * 4;
                total += 0.2126 * Linear(pixels[i + 2]) + 0.7152 * Linear(pixels[i + 1]) + 0.0722 * Linear(pixels[i]);
            }
        return (lyrics.Behind, total / count);
    }

    private static double Linear(byte channel)
    {
        var c = channel / 255.0;
        return c <= 0.04045 ? c / 12.92 : Math.Pow((c + 0.055) / 1.055, 2.4);
    }

    [Theory]
    [InlineData("shader.aurora")]
    [InlineData("shader.plasma")]
    [InlineData("shader.liquid")]
    [InlineData("shader.lightTrails")]
    public void LyricsStayLightOverADarkEffectWhateverTheCover(string id)
    {
        Assert.True(Pale.TextUnbacked > Core.Colour.LyricInkDirector.DarkAbove); // the estimate alone said dark lyrics
        var (behind, drawn) = Measure(id);
        Assert.NotNull(behind);
        Assert.InRange(behind!.Value, 0, LyricInkDirector.LightBelow);
        Assert.InRange(behind.Value, drawn - 0.05, drawn + 0.05);
    }

    [Theory]
    [InlineData("pattern.flowField")]
    [InlineData("pattern.spiralArms")]
    [InlineData("pattern.moire")]
    public void APatternIsTakenAsBrightAsItIsDrawn(string id)
    {
        var (behind, drawn) = Measure(id);
        Assert.NotNull(behind);
        Assert.InRange(behind!.Value, drawn - 0.05, drawn + 0.05);
        Assert.True(behind.Value < Pale.TextUnbacked!.Value - 0.15); // well under the estimate
    }

    // The owner, 19 Nov 2026: lyrics are always light, and a wallpaper too bright for them is dimmed behind them, so
    // the user can't set up one that would need dark lyrics. With a pale cover, Colour only and a pattern draw 0.34-0.45.
    [Theory]
    [InlineData("colour")]
    [InlineData("gradient")]
    [InlineData("pattern.flowField")]
    public void ABrightWallpaperEndsUpUnderTheCeilingBehindTheLyrics(string id)
    {
        var (behind, drawn) = Measure(id);
        Assert.NotNull(behind);
        Assert.InRange(drawn, 0, LyricBackdrop.LightLyricsCeiling + 0.03);
        Assert.InRange(behind!.Value, LyricBackdrop.LightLyricsCeiling - 0.03, LyricBackdrop.LightLyricsCeiling + 0.01);
    }

    // With nothing playing there are no lyrics to keep light: the wallpaper is left as it is (the backing's rule too).
    [Fact]
    public void WithNothingPlayingABrightWallpaperIsLeftAlone()
    {
        var (_, drawn) = Measure("colour", playing: false);
        Assert.True(drawn > LyricBackdrop.LightLyricsCeiling + 0.1, $"drawn {drawn:0.000}");
    }

    [Fact]
    public void TheLimitIsWantedOnlyWhereLyricsShowOnThisDesktop()
    {
        var song = new SceneSnapshot { Title = "Song" };
        Assert.True(Engine.StageLimitShade.Wanted(false, song));
        Assert.False(Engine.StageLimitShade.Wanted(false, new SceneSnapshot())); // nothing playing
        Assert.False(Engine.StageLimitShade.Wanted(true, song)); // floating only, or hidden
    }

    // Custom Mix changes the wallpaper every song: after a change the meter follows its readings as they come, so the
    // limit is not left a step short for seconds.
    [Fact]
    public void ANewWallpaperIsFollowedAtOnce()
    {
        using var meter = new Engine.StageMeter();
        meter.Note(0.08); // a dark effect
        meter.Restart(); // a pale pattern comes to the front
        meter.Note(0.2); // mid fade
        meter.Note(0.34);
        Assert.Equal(0.34, meter.Value);
    }

    // The wallpaper's own case: a swap chain's back buffer (a draw target that can't be drawn from, alpha ignored),
    // measured in the middle of its frame, read back one measurement later.
    [Theory]
    [InlineData(0.2f, 0.4f, 0.8f)]
    [InlineData(0.9f, 0.9f, 0.85f)]
    [InlineData(0.05f, 0.05f, 0.08f)]
    public void ABackBufferIsMeasuredMidFrame(float r, float g, float b)
    {
        var dc = _surface.Context;
        using var target = dc.CreateBitmap(new Vortice.Mathematics.SizeI(Width, Height), IntPtr.Zero, 0,
            new BitmapProperties1(new Vortice.DCommon.PixelFormat(Vortice.DXGI.Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Ignore), 96, 96,
                BitmapOptions.Target | BitmapOptions.CannotDraw));
        using var meter = new Engine.StageMeter();
        var saved = dc.Target;
        dc.Target = target;
        try
        {
            for (var t = 0.0; t <= 1.0; t += 0.5)
            {
                dc.BeginDraw();
                dc.Clear(new Vortice.Mathematics.Color4(r, g, b, 1));
                meter.Tick(dc, target, Width, Height, t);
                dc.EndDraw().CheckError();
            }
        }
        finally
        {
            dc.Target = saved;
        }
        static double L(float c) => c <= 0.04045 ? c / 12.92 : Math.Pow((c + 0.055) / 1.055, 2.4);
        var expected = 0.2126 * L(r) + 0.7152 * L(g) + 0.0722 * L(b);
        Assert.NotNull(meter.Value);
        Assert.Equal(expected, meter.Value!.Value, 2);
    }

    // An effect's shots move the reading a step or two every few seconds; each change of the lyrics' backdrop sets their
    // colours again, so the value holds until the brightness really changes.
    [Fact]
    public void ShotsOfOneEffectLeaveTheValueAloneARealChangeMovesIt()
    {
        using var meter = new Engine.StageMeter();
        meter.Note(0.10);
        Assert.Equal(0.10, meter.Value);
        foreach (var reading in new[] { 0.15, 0.05, 0.14, 0.06, 0.15, 0.10 }) meter.Note(reading);
        Assert.Equal(0.10, meter.Value);
        // A new wallpaper, much brighter: followed within a few readings.
        for (var i = 0; i < 4; i++) meter.Note(0.45);
        Assert.InRange(meter.Value!.Value, 0.36, 0.45);
        // Within the band but lasting (a pattern after an effect, on the dark lyrics' line): settled on within 4 s.
        meter.Note(0.40);
        var start = meter.Value!.Value;
        for (var i = 0; i < Engine.StageMeter.Lasting + 2; i++) meter.Note(start - 0.06);
        Assert.InRange(meter.Value!.Value, start - 0.07, start - 0.05);
    }

    [Fact]
    public void TheMeasuredBackdropAlsoSetsTheBacking()
    {
        // As the cover's estimate set it: the automatic backing for pastel text over what is behind.
        Assert.Equal(LyricBackdrop.Luminance(WallpaperBackgroundMode.Pattern, false, Pale.ArtworkStops, 1, pastelText: true),
                     LyricBackdrop.Backed(LyricBackdrop.BeforeBacking(WallpaperBackgroundMode.Pattern, false, Pale.ArtworkStops, 1), pastelText: true), 6);
    }
}
