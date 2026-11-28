// The arrival-only compositions (Spoken, Cascade, Cutout) and Cutout's labels. Which compositions roll and which
// curves each takes are described in docs/compositions/shared.md and spoken.md (re-implemented from behaviour); the
// label's turn, padding, hold and calm colour and its tile (RollingUnit.labelFlip, label, tilePadding, labelHold,
// SpokenTypographyView.calmLabel, CutoutTile in the Mac app) are Lunalyr's own and ported.

using Lunalyr.Core.Colour;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions;

public static class RollingCompositions
{
    /// <summary>Word-timed lines roll one word at a time instead of being set as a line: Spoken, Cascade and Cutout.</summary>
    public static bool ArrivalOnly(this CompositionKind composition) =>
        composition is CompositionKind.Spoken or CompositionKind.Cascade or CompositionKind.Cutout;

    /// <summary>The rolling curves a composition takes: Spoken the fan, Cascade the column, Cutout the collage.</summary>
    public static RollingStyle RollingStyle(this CompositionKind composition) => composition switch
    {
        CompositionKind.Cascade => Motion.RollingStyle.Column,
        CompositionKind.Cutout => Motion.RollingStyle.Collage,
        _ => Motion.RollingStyle.Fan,
    };
}

/// <summary>Cutout's album-colour label behind a word.</summary>
public static class RollingLabel
{
    /// <summary>The room a label's own tilt takes on the stack, degrees.</summary>
    public const double Tilt = 1.2;

    /// <summary>The tile's tilt as drawn, degrees (it leans the other way from the room kept for it): the cutout
    /// tile's, which the Mac shares between labels and highlight tiles.</summary>
    public const double DrawnTilt = CutoutTile.Tilt;

    /// <summary>The tile's corner radius, points (the cutout tile's).</summary>
    public const double CornerRadius = CutoutTile.CornerRadius;

    /// <summary>The least padding round a labelled word (and its reading), points.</summary>
    public const double PaddingX = 11, PaddingY = 3;

    /// <summary>
    /// A label's padding round its word (the Mac's <c>RollingUnit.tilePadding</c>, Lunalyr's own): in proportion to
    /// the type, so a label on a large stage is not a tight sliver; at least <see cref="PaddingX"/> by
    /// <see cref="PaddingY"/> points. <paramref name="pointSize"/> and the result are pixels; <paramref name="scale"/>
    /// is pixels per point.
    /// </summary>
    public static (double X, double Y) TilePadding(double pointSize, double scale) =>
        (Math.Max(PaddingX * scale, pointSize * 0.26), Math.Max(PaddingY * scale, pointSize * 0.08));

    /// <summary>
    /// How much of a label is left as its word steps back from focus (the Mac's <c>RollingUnit.labelHold</c>): whole
    /// until it is a third of the way to the next rank, gone by then. Only the word in focus wears its label.
    /// </summary>
    public static double Hold(double rank) => 1 - Easing.Smoothstep((rank - 0.35) / 0.65);

    /// <summary>
    /// A label's colour (the Mac's <c>calmLabel</c>): the highlight's own tile at the same lightness and hue, with its
    /// chroma eased back in OKLab, so a stack of labels on a dark stage reads as coloured paper rather than a row of
    /// warnings. Lightness is kept, so the text set on it stays as legible.
    /// </summary>
    public static OkLab Calm(OkLab tile) => OkLab.FromLch(tile.L, tile.Chroma * 0.78, tile.Hue);

    /// <summary>Padding at each side of an unlabelled rolling word, points.</summary>
    public const double PlainPaddingX = 2;

    /// <summary>
    /// How far a "Cutout · Highlight" tile reaches past an unlabelled rolling unit on each side, points: a label's
    /// padding past the plain word's (the Mac's <c>RollingUnit.labelReach</c>), so the tile is a label's size.
    /// </summary>
    public const double ReachX = 9, ReachY = 3;

    /// <summary>
    /// The highlight tile behind an unlabelled rolling unit (its word and reading, <paramref name="width"/> ×
    /// <paramref name="height"/> pixels with their own padding), centred on the unit: the whole unit and
    /// <see cref="ReachX"/> × <see cref="ReachY"/> points more at each side. <paramref name="scale"/> is pixels per point.
    /// </summary>
    public static RectD HighlightRect(double width, double height, double scale)
    {
        double x = ReachX * scale, y = ReachY * scale;
        return new RectD(-width / 2 - x, -height / 2 - y, width + 2 * x, height + 2 * y);
    }

    /// <summary>
    /// The part of a tile's <paramref name="rect"/> the press has reached (<paramref name="share"/>, 0…1), from the
    /// word's leading edge: where the word and its reading take the colour set on the tile.
    /// </summary>
    public static RectD Pressed(RectD rect, double share, bool rightToLeft)
    {
        var width = rect.Width * Math.Min(1, Math.Max(0, share));
        return rightToLeft ? rect with { X = rect.X + rect.Width - width, Width = width } : rect with { Width = width };
    }

    /// <summary>The eye's distance from a turning label, in label heights (the Mac's <c>LabelFlip.distance</c>).</summary>
    public const double FlipDistance = 2.4;

    /// <summary>
    /// How far a label has turned, in degrees about the line across its middle (the Mac's <c>RollingUnit.labelFlip</c>):
    /// edge on (−90) before its word's onset, turned over onto the word with its spring (<paramref name="arrival"/> up to
    /// 1.06: a little past, then back), and on over to +90 as it leaves (<paramref name="leaving"/>, 0…1). With Reduce
    /// Motion it is simply there and fades in with its word.
    /// </summary>
    public static double Flip(double arrival, double leaving, bool reduceMotion)
    {
        if (reduceMotion) return 0;
        var arrived = Math.Min(1.06, Math.Max(0, arrival));
        return -90 * (1 - arrived) + 90 * Easing.Smoothstep(leaving);
    }

    /// <summary>A turning label's strength (the Mac's <c>labelFlipOpacity</c>): gone while it is edge on, whole from
    /// about 37° off flat.</summary>
    public static double FlipOpacity(double degrees) => Easing.Smoothstep((Math.Cos(degrees * Math.PI / 180) - 0.2) / 0.6);

    /// <summary>
    /// A label at <paramref name="arrival"/> and <paramref name="leaving"/> (the Mac's <c>RollingUnit.label</c>): always
    /// the word's full width, turned by <see cref="Flip"/>, at a leaving highlight's strength times its turn's.
    /// <paramref name="leaving"/> is how far it has lifted away as its word steps back (<c>1 −</c> <see cref="Hold"/>,
    /// held up by the exit from the next word's onset: the Mac's <c>labelLeaving</c>).
    /// </summary>
    public static LabelPose Label(double arrival, double leaving, bool reduceMotion)
    {
        var e = Math.Min(1, Math.Max(0, leaving));
        var flip = Flip(arrival, leaving, reduceMotion);
        return new LabelPose(1, (1 - e) * FlipOpacity(flip), flip, e);
    }
}

/// <summary>Cutout's label on one frame (the Mac's <c>RollingUnit.Tile</c> for a label).</summary>
/// <param name="Width">Its width as a share of its word: always whole (labels are not pressed on).</param>
/// <param name="Opacity">Its strength: its hold times its turn's.</param>
/// <param name="Flip">Its turn about its middle, degrees (<see cref="RollingLabel.Flip"/>).</param>
/// <param name="Leaving">How far it has lifted away, 0…1.</param>
public readonly record struct LabelPose(double Width, double Opacity, double Flip, double Leaving)
{
    /// <summary>Whether it is turned at all (the Mac leaves a turn under 0.01° flat).</summary>
    public bool Turned => Math.Abs(Flip) > 0.01;

    /// <summary>How much of the colour set on the label the word shows, with the ink's switch at
    /// <paramref name="switchAt"/>: switched in about a frame, eased back over the exit's band as it leaves.</summary>
    public double TextOpacity(double switchAt) =>
        LyricHighlightTiming.TextOpacity(Opacity, switchAt, Leaving > 0 ? LyricHighlightTiming.ExitTextBand : LyricHighlightTiming.SwitchWidth);
}
