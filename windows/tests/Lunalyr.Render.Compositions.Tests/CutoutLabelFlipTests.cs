using System.Numerics;

namespace Lunalyr.Render.Compositions.Tests;

/// <summary>Cutout's label turning over like a flap (<see cref="SpokenLayer.LabelFlip"/>, the Mac's <c>LabelFlip</c>).</summary>
public class CutoutLabelFlipTests
{
    /// <summary>Where <paramref name="point"/> of a label of <paramref name="size"/> (top-left origin) lands turned
    /// <paramref name="degrees"/> about its middle.</summary>
    private static Vector2 Project(Vector2 size, double degrees, Vector2 point)
    {
        var p = Vector4.Transform(new Vector4(point, 0, 1), SpokenLayer.LabelFlip(degrees, size / 2, size.Y));
        return new Vector2(p.X / p.W, p.Y / p.W);
    }

    // Ported from HighlightExitTests.swift: testCutoutLabelFlipIsMeasuredOnTheLabelsOwnHeight
    [Fact]
    public void CutoutLabelFlipIsMeasuredOnTheLabelsOwnHeight()
    {
        // Where a corner of the label lands at a turn, as a share of the label: the same for a short label and a tall
        // one (a reading under the word, a script reaching high and low), and for a short word and a long one, so every
        // label turns the same way to the eye.
        static Vector2 Corner(Vector2 size, double degrees, Vector2 point) => Project(size, degrees, point) / size;
        foreach (var degrees in new[] { -60.0, -30, 10, 45, 75 })
        foreach (var unit in new[] { new Vector2(0, 0), new Vector2(1, 0), new Vector2(0, 1), new Vector2(1, 1) })
        {
            var small = new Vector2(240, 60);
            var reference = Corner(small, degrees, unit * small);
            foreach (var size in new[] { new Vector2(240, 110), new Vector2(720, 60), new Vector2(96, 40) })
            {
                var other = Corner(size, degrees, unit * size);
                Assert.True(Math.Abs(other.Y - reference.Y) < 1e-6, $"{size} at {degrees}°: {other.Y} against {reference.Y}");
                Assert.True(Math.Abs(other.X - reference.X) < 1e-6, $"{size} at {degrees}°: {other.X} against {reference.X}");
            }
        }
        // Flat is no change at all; turned, the near edge swells and the far one narrows.
        Assert.Equal(new Vector2(10, 5), Project(new Vector2(100, 40), 0, new Vector2(10, 5)));
        var label = new Vector2(200, 50);
        var top = Project(label, 40, new Vector2(0, 0));
        var bottom = Project(label, 40, new Vector2(0, 50));
        Assert.True(Math.Abs(top.X - bottom.X) > 1, $"{top} {bottom}");
        Assert.True(bottom.Y - top.Y < 50, "turned, the label is shorter");
    }

    // Windows' own: the band a turned label covers across its word (where the word takes the label's text colour).
    [Fact]
    public void ATurnedLabelCoversALevelBandShorterThanItself()
    {
        var (top, bottom) = SpokenLayer.LabelBand(0, 60);
        Assert.Equal(-30, top, 4);
        Assert.Equal(30, bottom, 4);
        foreach (var degrees in new[] { -80.0, -45, 20, 60 })
        {
            (top, bottom) = SpokenLayer.LabelBand(degrees, 60);
            Assert.True(bottom - top < 60, $"{degrees}°: {top}…{bottom}");
            // The band is where the turned label's edges land.
            var size = new Vector2(240, 60);
            Assert.Equal(Project(size, degrees, new Vector2(0, 0)).Y - 30, Math.Min(top, bottom), 3);
        }
        // Edge on, it is a sliver.
        (top, bottom) = SpokenLayer.LabelBand(-89, 60);
        Assert.True(bottom - top < 3, $"{top}…{bottom}");
    }
}
