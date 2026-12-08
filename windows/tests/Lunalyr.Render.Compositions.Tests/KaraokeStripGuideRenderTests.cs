// The live strip with the song's notes known ahead (the Mac's 2388a67, KaraokeStripDrawing.drawGuide; N8 on Windows,
// from an UltraStar chart): drawn by itself offscreen from a made-up board, nothing heard or played.

using System.Numerics;
using Lunalyr.Core.Karaoke.ScoreScreen;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Karaoke.Tunes;
using Lunalyr.Tools.CompositionPreview;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions.Tests;

[Collection(GpuCollection.Name)]
public sealed class KaraokeStripGuideRenderTests : IDisposable
{
    private const int Width = 960, Height = 540;
    private const double Time = 30;
    private readonly Offscreen _stage = new(Width, Height);
    private readonly KaraokeOverlayInk _ink;

    public KaraokeStripGuideRenderTests()
    {
        _ink = new KaraokeOverlayInk(_stage.DWrite);
        _ink.Ensure(_stage.Dc);
    }

    public void Dispose()
    {
        _ink.Dispose();
        _stage.Dispose();
    }

    private byte[] Strip(KaraokeLiveBoard board)
    {
        var dc = _stage.Dc;
        dc.Target = _stage.Target;
        dc.BeginDraw();
        dc.Transform = Matrix3x2.Identity;
        dc.Clear(new Color4(0, 0, 0, 1));
        KaraokeScoreDrawing.Strip(_ink, new KaraokeStripState(board, Time), Width, Height, reduced: false);
        dc.EndDraw().CheckError();
        dc.Target = null;
        return _stage.Pixels();
    }

    /// <summary>
    /// Where song time <paramref name="t"/> on note <paramref name="midi"/> lands on screen: along the strip as the
    /// drawing places it, then leaned with the strip (a shear about its foot).
    /// </summary>
    private static (int X, int Y) At(double t, double midi, bool guided)
    {
        var (x, y, width, height) = KaraokeStripLayout.Rect(Width, Height);
        var lane = height / KaraokeViewFollow.Span;
        var py = y + height / 2 - (midi - KaraokeViewFollow.StartCentre) * lane;
        var px = x + KaraokeStripLayout.X(t, Time, width, Height * KaraokeStripLayout.Gutter, guided);
        var k = Math.Tan(KaraokeStripLayout.Lean * Math.PI / 180);
        return ((int)Math.Round(px + (y + height - py) * k), (int)Math.Round(py));
    }

    /// <summary>The mean of R + G + B over the 3 × 3 pixels around <paramref name="at"/>.</summary>
    private static double Light(byte[] pixels, (int X, int Y) at)
    {
        var sum = 0.0;
        for (var dy = -1; dy <= 1; dy++)
        for (var dx = -1; dx <= 1; dx++)
        {
            var i = ((at.Y + dy) * Width + at.X + dx) * 4;
            sum += pixels[i] + pixels[i + 1] + pixels[i + 2];
        }
        return sum / 9;
    }

    /// <summary>The most R + G + B along the row of <paramref name="at"/>, within 3 px of it.</summary>
    private static int Peak(byte[] pixels, (int X, int Y) at)
    {
        var most = 0;
        for (var dx = -3; dx <= 3; dx++)
        {
            var i = (at.Y * Width + at.X + dx) * 4;
            most = Math.Max(most, pixels[i] + pixels[i + 1] + pixels[i + 2]);
        }
        return most;
    }

    // Windows' own, for the Mac's 2388a67 strip (it has no test of the drawing): the notes ahead come in from the right as
    // pale bars on their lanes, dimmer once sung past, the note being sung split at "now"; and in their place the melody
    // as heard is not drawn.
    [Fact]
    public void TheNotesAheadArePaleBarsDimmerOncePast()
    {
        KaraokeTuneNote[] notes = [new(Time - 1.5, Time - 0.5, 63), new(Time + 1, Time + 2, 63.4), new(Time - 0.5, Time + 0.5, 70)];
        var heard = Enumerable.Range(0, 200).Select(i => new KaraokeReferencePoint(Time - 2 + i * 0.01, 56, 1)).ToList();
        var bare = Strip(new KaraokeLiveBoard { Guide = [] });
        var guided = Strip(new KaraokeLiveBoard { Guide = notes, Reference = heard });

        var ahead = At(Time + 1.5, 63, guided: true);
        var past = At(Time - 1, 63, guided: true);
        var (aheadLight, pastLight) = (Light(guided, ahead) - Light(bare, ahead), Light(guided, past) - Light(bare, past));
        // White at 0.42 and at 0.16 over the strip: about 0.42·765 − the ground's share, and 0.16·765.
        Assert.True(aheadLight > 200, $"the note ahead: {aheadLight}");
        Assert.True(pastLight is > 50 and < 160, $"the note sung past: {pastLight}");
        Assert.True(aheadLight > pastLight * 2, $"{aheadLight} ahead, {pastLight} past");
        // On its lane (63.4 rounds to 63), not between lanes.
        Assert.True(Light(guided, At(Time + 1.5, 64, guided: true)) - Light(bare, At(Time + 1.5, 64, guided: true)) < 20);

        // The note being sung: dim behind "now", bright ahead of it.
        var behindNow = At(Time - 0.25, 70, guided: true);
        var aheadOfNow = At(Time + 0.25, 70, guided: true);
        Assert.True(Light(guided, aheadOfNow) - Light(guided, behindNow) > 100,
                    $"{Light(guided, aheadOfNow)} ahead of now, {Light(guided, behindNow)} behind it");

        // The melody as heard isn't drawn when the notes ahead are known; without them it is.
        var line = At(Time - 1, 56, guided: true);
        Assert.True(Light(guided, line) - Light(bare, line) < 20, "no melody as heard under the notes ahead");
        var unguided = Strip(new KaraokeLiveBoard { Reference = heard });
        var plain = Strip(KaraokeLiveBoard.Empty);
        var heardLine = At(Time - 1, 56, guided: false);
        Assert.True(Light(unguided, heardLine) - Light(plain, heardLine) > 40, "the melody as heard, without notes ahead");
    }

    // Windows' own: "now" moves to the middle only while the notes ahead are known (even none in reach just now).
    [Fact]
    public void NowMovesToTheMiddleOnlyWithTheNotesAhead()
    {
        var plain = Strip(KaraokeLiveBoard.Empty);
        var guided = Strip(new KaraokeLiveBoard { Guide = [] });
        var guidedNow = At(Time, 66, guided: true);
        var unguidedNow = At(Time, 66, guided: false);
        // The "now" line, white, where it belongs in each.
        Assert.True(Peak(guided, guidedNow) > Peak(plain, guidedNow) + 150, $"{Peak(guided, guidedNow)} at the guided now, {Peak(plain, guidedNow)} without");
        Assert.True(Peak(plain, unguidedNow) > Peak(guided, unguidedNow) + 150, $"{Peak(plain, unguidedNow)} at now, {Peak(guided, unguidedNow)} guided");
    }
}
