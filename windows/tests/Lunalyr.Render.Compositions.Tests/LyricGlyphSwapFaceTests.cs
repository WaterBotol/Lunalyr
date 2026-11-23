using Lunalyr.Tools.CompositionPreview;

namespace Lunalyr.Render.Compositions.Tests;

/// <summary>
/// Only a lyric face without accents has its letters written plainly (LyricGlyphSwap): the faces Windows ships with
/// accents are left alone, as DirectWrite reports their glyphs.
/// </summary>
[Collection(GpuCollection.Name)]
public sealed class LyricGlyphSwapFaceTests : IDisposable
{
    private readonly Offscreen _stage = new(64, 64);

    public void Dispose() => _stage.Dispose();

    // Ported from LyricGlyphSwapTests.swift: testAFaceWithAccentsNeedsNoSwap (the Mac's Charter, Avenir Next Condensed
    // and Rockwell are Windows' Segoe UI, Georgia and Arial here; a family not installed resolves to Segoe UI)
    [Fact]
    public void AFaceWithAccentsNeedsNoSwap()
    {
        using var kit = new TextKit(_stage.Dc, _stage.DWrite);
        foreach (var family in new[] { "Segoe UI", "Georgia", "Arial", "Segoe UI Variable Display", "No Such Family 1234" })
            Assert.Null(kit.GlyphSwap(family));
    }

    /// <summary>A face without accented letters (Windows' icon face, standing in for a pixel face) is swapped.</summary>
    [Fact]
    public void AFaceWithoutAccentsIsSwapped()
    {
        using var kit = new TextKit(_stage.Dc, _stage.DWrite);
        using var fonts = _stage.DWrite.GetSystemFontCollection(false);
        if (!fonts.FindFamilyName("Segoe MDL2 Assets", out _)) return; // nothing on this PC to test against
        Assert.NotNull(kit.GlyphSwap("Segoe MDL2 Assets"));
    }
}
