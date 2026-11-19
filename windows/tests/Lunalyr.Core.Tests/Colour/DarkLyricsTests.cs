using Lunalyr.Core.Colour;

namespace Lunalyr.Core.Tests.Colour;

/// <summary>Dark lyrics on light wallpapers (the Mac's next/tester-fixes 8a52096, 15 Nov 2026).</summary>
public class DarkLyricsTests
{
    private static double Luminance(SrgbColour c) => Perceptual.Luminance(Perceptual.ToOkLab(new Double3(c.R, c.G, c.B)));

    [Fact]
    public void ADeepColourReachesTheRatioWithItsMarginAndKeepsItsHue()
    {
        var pink = ColourHex.ToOkLab("#F28FAD")!.Value;
        var deep = Perceptual.Deep(pink, 0.6);
        Assert.True(Perceptual.Luminance(deep) <= (0.6 + 0.05) / (3 * 1.15) - 0.05 + 1e-6);
        Assert.True(LyricHighlight.HueDistance(deep.Hue, pink.Hue) < 0.2);
        Assert.Equal(0, Perceptual.Deep(pink, 0.05).L, 3); // no colour can be dark enough: black
    }

    // Not ported: the Mac's switch test (TheSwitchHasHysteresisAndFadesOverSixTenthsOfASecond). Windows' lyrics are always
    // light (the owner, 19 Nov 2026: "get rid of those types of lyrics and make it a limitation so the user wont do it");
    // a wallpaper too bright for them is dimmed behind them instead.
    [Theory]
    [InlineData(LyricColourMode.AlbumDrift)]
    [InlineData(LyricColourMode.Standard)]
    [InlineData(LyricColourMode.SungSweep)]
    public void LyricsStayLightWhateverIsBehindThem(LyricColourMode mode)
    {
        var director = new LyricInkDirector();
        for (var t = 0.0; t < 2; t += 0.1)
        {
            var ink = director.Ink(new LyricInkInputs(mode) { Backdrop = 0.2, Unbacked = 0.9 }, t);
            Assert.Equal(0, ink.Dark);
            Assert.True(Luminance(ink.Sample(0.3).Rest) > 0.4);
        }
    }

    [Theory]
    [InlineData(0.25)]
    [InlineData(0.34)]
    [InlineData(0.45)]
    [InlineData(0.8)]
    [InlineData(1.0)]
    public void ABrightWallpaperIsDimmedToTheCeilingBehindTheLyrics(double behind)
    {
        var dim = LyricBackdrop.LimitDim(behind);
        Assert.InRange(dim, 0.001, 1);
        Assert.Equal(LyricBackdrop.LightLyricsCeiling, LyricLegibility.Darkened(behind, dim), 6);
    }

    [Theory]
    [InlineData(0.0)]
    [InlineData(0.1)]
    [InlineData(0.2)]
    public void AWallpaperDarkEnoughIsLeftAlone(double behind) => Assert.Equal(0, LyricBackdrop.LimitDim(behind));

    [Fact]
    public void FloatingLyricsStayLight()
    {
        var ink = new LyricInkDirector().Ink(new LyricInkInputs(LyricColourMode.AlbumDrift) { Backdrop = 0.2, Unbacked = null }, 0);
        Assert.Equal(0, ink.Dark);
    }
}
