using System.Numerics;
using Lunalyr.Core.Colour;

namespace Lunalyr.Core.Tests.Colour;

/// <summary>
/// Before a visualiser's stage meter has read a frame, its backdrop is never guessed bright: a bright cover over a dark
/// scene set the first moments' lyric ink for a light scene (the Mac's VisualiserInkGuessTests, 0bed2f1). Windows'
/// lyrics are always light; the guess sets their backdrop, and the stage meter's reading takes its place once read.
/// </summary>
public class VisualiserInkGuessTests
{
    private static readonly Vector3[] Pale = [new(0.95f, 0.9f, 0.85f), new(0.9f, 0.95f, 0.9f), new(1, 0.95f, 0.8f)];

    // Ported from VisualiserInkGuessTests.swift: testAnUnmeasuredVisualiserStaysUnderTheLightInkLine
    [Fact]
    public void AnUnmeasuredVisualiserStaysUnderTheLightInkLine()
    {
        var guess = LyricBackdrop.BeforeBacking(WallpaperBackgroundMode.Visualizer, false, Pale, 0);
        Assert.True(guess <= LyricBackdrop.UnmeasuredVisualizerCeiling, $"{guess}");
        Assert.True(LyricBackdrop.LimitDim(guess) == 0, "an unmeasured visualiser is not taken as too bright for light lyrics");
    }

    // Ported from VisualiserInkGuessTests.swift: testAMeasuredVisualiserIsTakenAsMeasured
    /// <summary>
    /// The Mac passes the stage meter's reading (<c>drawn: 0.8</c>) and a bright scene can still take dark ink. Windows'
    /// reading reaches the lyrics past <c>BeforeBacking</c> (StageMeter, then StageLimitShade): it is taken as measured,
    /// and a scene that bright is dimmed behind the lyrics to the light-lyrics line rather than turning them dark.
    /// </summary>
    [Fact]
    public void AMeasuredVisualiserIsTakenAsMeasured()
    {
        const double measured = 0.8;
        var dim = LyricBackdrop.LimitDim(measured);
        Assert.True(dim > 0, "a bright scene, once read, is dimmed behind the light lyrics");
        Assert.Equal(LyricBackdrop.LightLyricsCeiling, LyricLegibility.Darkened(measured, dim), 1e-6);
    }
}
