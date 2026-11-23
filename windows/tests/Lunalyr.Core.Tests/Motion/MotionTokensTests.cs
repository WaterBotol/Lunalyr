using Lunalyr.Core.Compositions;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Tests.Motion;

/// <summary>The live lyric timings read the motion tokens (the Mac's MotionTokensTests).</summary>
public class MotionTokensTests
{
    // Ported from MotionTokensTests.swift: testTheLyricMotionUsesTheTokens
    /// <summary>The live lyric timings are the tokens, so neither drifts from the other.</summary>
    [Fact]
    public void TheLyricMotionUsesTheTokens()
    {
        Assert.Equal(WallpaperMotion.WordExit, LyricMotion.WordExit);
        Assert.Equal(WallpaperMotion.WordExitStagger, LyricMotion.WordExitStagger);
        Assert.Equal(WallpaperMotion.ExitSpan, LyricPhraseTiming.ExitSpan);
        Assert.Equal(WallpaperMotion.LineExit, LyricPhraseTiming.ExitDuration);
        // Windows' own counterpart of the Mac's preview ramps (LyricLayerView's previewLevel and previewOpacity).
        Assert.Equal(WallpaperMotion.PreviewRamp, LineFlow.PreviewRamp);
    }

    /// <summary>The token values, as the Mac's MotionTokens.swift has them.</summary>
    [Fact]
    public void TheLyricTokensMatchTheMac()
    {
        Assert.Equal(0.40, WallpaperMotion.WordExit);
        Assert.Equal(0.14, WallpaperMotion.WordExitStagger);
        Assert.Equal(0.22, WallpaperMotion.LineAttack);
        Assert.Equal(0.16, WallpaperMotion.PreviewRamp);
        Assert.Equal(0.70, WallpaperMotion.ExitSpan);
        Assert.Equal(0.46, WallpaperMotion.LineExit);
    }

    /// <summary>A word-timed line's attack is the token: its progress has settled exactly one attack after its start.</summary>
    [Fact]
    public void AWordTimedLinesAttackIsTheToken()
    {
        var line = new Lunalyr.Core.Lyrics.LyricLine { Start = 10, End = 14, Text = "a line", WordTimed = true };
        Assert.Equal(1, new LyricPhraseTiming(line, 20, 10 + WallpaperMotion.LineAttack).Progress, 1e-9);
        Assert.True(new LyricPhraseTiming(line, 20, 10 + WallpaperMotion.LineAttack / 2).Progress < 1);
    }
}
