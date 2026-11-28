using Lunalyr.Core.Compositions;

namespace Lunalyr.Core.Tests.Compositions;

/// <summary>Cutout's label turns over onto its word like a flap (the Mac's 8d24cad, the owner's pick of 26 Nov 2026).</summary>
public class CutoutLabelFlipTests
{
    // Ported from HighlightExitTests.swift: testCutoutLabelFlipsOnAndCarriesOnOver
    [Fact]
    public void CutoutLabelFlipsOnAndCarriesOnOver()
    {
        // Edge on and unseen before the onset, a little past flat with the spring, flat when it lands, and on over as
        // it leaves.
        var before = RollingLabel.Label(0, 0, reduceMotion: false);
        Assert.Equal(-90, before.Flip);
        Assert.Equal(0, before.Opacity, 9);
        // Always the word's full width: no more press from the leading edge.
        Assert.Equal(1, before.Width);
        Assert.True(RollingLabel.Flip(1.06, 0, reduceMotion: false) > 0, "a little past");
        var landed = RollingLabel.Label(1, 0, reduceMotion: false);
        Assert.Equal(0, landed.Flip);
        Assert.Equal(1, landed.Opacity, 9);
        Assert.Equal(90, RollingLabel.Flip(1, 1, reduceMotion: false)); // carries on over
        var last = -91.0;
        for (var step = 0; step <= 20; step++)
        {
            var leaving = step / 20.0;
            var flip = RollingLabel.Flip(1, leaving, reduceMotion: false);
            Assert.True(flip >= last, "one way round");
            last = flip;
        }
    }

    // Windows' own: the strength a turning label is drawn at (the Mac's labelFlipOpacity), and the word's colour on it.
    [Fact]
    public void ALabelIsUnseenEdgeOnAndWholeFromAbout37DegreesOffFlat()
    {
        Assert.Equal(0, RollingLabel.FlipOpacity(-90), 9);
        Assert.Equal(0, RollingLabel.FlipOpacity(90), 9);
        Assert.Equal(1, RollingLabel.FlipOpacity(0), 9);
        Assert.Equal(1, RollingLabel.FlipOpacity(-36.9), 3);
        Assert.Equal(0.5, RollingLabel.FlipOpacity(60), 9);
        // The word takes the label's text colour once the label is past the switch, and none while it is edge on.
        Assert.Equal(1, RollingLabel.Label(1, 0, reduceMotion: false).TextOpacity(0.4), 9);
        Assert.Equal(0, RollingLabel.Label(0.1, 0, reduceMotion: false).TextOpacity(0.4), 9);
        // Under Reduce Motion it is flat, so only its hold fades it.
        Assert.Equal(0.75, RollingLabel.Label(0, 0.25, reduceMotion: true).Opacity, 9);
        Assert.False(RollingLabel.Label(0, 0.25, reduceMotion: true).Turned);
    }
}
