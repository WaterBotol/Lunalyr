// Karaoke mode's layout (the Mac's Test Build 178, from its handoff notes of 29 Nov 2026, checked against the Mac's
// commit 39988e5, KaraokeStage.typeSize and baselines): two rows at the foot of the lyric layer, the top one from the left margin, the bottom one ending
// at the right margin, as karaoke rooms set them. Units are the caller's (pixels on Windows).

namespace Lunalyr.Core.Compositions;

/// <summary>Where the karaoke stage sets its two rows in a lyric layer.</summary>
public static class KaraokeLayout
{
    /// <summary>The type size as a share of the layer's height, at the size slider's middle.</summary>
    public const double TypeShare = KaraokeType.Size.Stage;
    /// <summary>The smallest type size.</summary>
    public const double SmallestType = 12;
    /// <summary>The side margins as a share of the layer's width, each side.</summary>
    public const double MarginShare = 0.07;
    /// <summary>The bottom row's baseline above the layer's foot, as a share of its height.</summary>
    public const double FootShare = 0.085;
    /// <summary>The rows' baselines apart, in type sizes, without and with readings.</summary>
    public const double RowGap = 1.42, RowGapWithReadings = 1.85;
    /// <summary>A reading's size, and its baseline under its line's, in type sizes.</summary>
    public const double ReadingShare = 0.5, ReadingDrop = 0.62;

    /// <summary>
    /// The type size in a layer <paramref name="height"/> tall: <c>max(12, round(0.085 × H × s))</c> with
    /// <c>s = clamp(lyricScale / 1.5, 0.6, 1.4)</c>.
    /// </summary>
    /// <param name="lyricScale">The size slider (the Mac's <c>lyricScale</c>, 1 by default).</param>
    public static double TypeSize(double height, double lyricScale) =>
        Math.Max(SmallestType, Math.Round(TypeShare * Math.Max(0, height) * Scale(lyricScale), MidpointRounding.AwayFromZero));

    /// <summary>
    /// <paramref name="look"/>'s type size (the Mac's <c>KaraokeStage.typeSize(_:height:scale:)</c>, cf423e4): Stage's and
    /// Neon's as <see cref="TypeSize(double, double)"/>, Band's 0.07 and Scroll's 0.075 of the height (KaraokeType.Size).
    /// </summary>
    public static double TypeSize(KaraokeLook look, double height, double lyricScale)
    {
        var share = look switch
        {
            KaraokeLook.Band => KaraokeType.Size.Band,
            KaraokeLook.Scroll => KaraokeType.Size.Scroll,
            _ => KaraokeType.Size.Stage,
        };
        return Math.Max(SmallestType, Math.Round(share * Math.Max(0, height) * Scale(lyricScale), MidpointRounding.AwayFromZero));
    }

    /// <summary>
    /// The user's lyric size against the shipped one (1.5), within reason: <c>clamp(lyricScale / 1.5, 0.6, 1.4)</c> (the
    /// Mac's <c>LyricLayer.karaokeScale</c>, 39988e5).
    /// </summary>
    public static double Scale(double lyricScale) =>
        Math.Clamp(double.IsFinite(lyricScale) ? lyricScale / ShippedLyricScale : 1 / ShippedLyricScale, 0.6, 1.4);

    /// <summary>The shipped size slider (the Mac's <c>ShippedDefaults.lyricScale</c>).</summary>
    public const double ShippedLyricScale = 1.5;

    /// <summary>
    /// The type size in the floating lyrics (a Windows adaptation, not in the Mac's notes): the floating window is sized
    /// around its own text size, a few lines tall, where 0.085 of its height would set the lines at a dozen pixels; the
    /// lines take that text size (<paramref name="textSize"/>, in pixels) instead, never under 12.
    /// </summary>
    public static double FloatingTypeSize(double textSize) =>
        Math.Max(SmallestType, double.IsFinite(textSize) ? Math.Round(textSize, MidpointRounding.AwayFromZero) : SmallestType);

    /// <summary>Each side's margin in a layer <paramref name="width"/> wide.</summary>
    public static double Margin(double width) => MarginShare * width;

    /// <summary>The room between the margins.</summary>
    public static double Room(double width) => width - 2 * Margin(width);

    /// <summary>How far a line <paramref name="lineWidth"/> wide is scaled to fit between the margins: never up.</summary>
    public static double Fit(double width, double lineWidth) =>
        lineWidth > 0 ? Math.Min(1, Room(width) / lineWidth) : 1;

    /// <summary>
    /// A row's left x for a line <paramref name="drawnWidth"/> wide as drawn (fitted): the top row (0) starts at the left
    /// margin, the bottom row (1) ends at the right margin.
    /// </summary>
    public static double RowX(int stageRow, double width, double drawnWidth) =>
        stageRow == 0 ? Margin(width) : width - Margin(width) - drawnWidth;

    /// <summary>
    /// The two rows' baselines in a layer <paramref name="height"/> tall: the bottom one 0.085 × H above the foot, less
    /// a reading's drop when the song has readings and <paramref name="footInset"/> (a title card kept at the foot); the
    /// top one 1.42 type sizes above it, or 1.85 with readings.
    /// </summary>
    public static (double Top, double Bottom) Baselines(double height, double typeSize, bool readings, double footInset)
    {
        var bottom = height - FootShare * height - (readings ? ReadingDrop * typeSize : 0) - Math.Max(0, footInset);
        return (bottom - typeSize * (readings ? RowGapWithReadings : RowGap), bottom);
    }

    /// <summary>A reading's type size under a line set at <paramref name="typeSize"/>.</summary>
    public static double ReadingSize(double typeSize) => ReadingShare * typeSize;

    /// <summary>A reading's baseline under a line's <paramref name="baseline"/>.</summary>
    public static double ReadingBaseline(double baseline, double typeSize) => baseline + ReadingDrop * typeSize;

    /// <summary>How far a reading <paramref name="readingWidth"/> wide is scaled: no more than its line's fit, and to fit the room.</summary>
    public static double ReadingFit(double lineFit, double width, double readingWidth) =>
        readingWidth > 0 ? Math.Min(lineFit, Room(width) / readingWidth) : lineFit;

    /// <summary>Band's next line is set at this share of the type size (the Mac's <c>KaraokeStage.bandNextShare</c>).</summary>
    public const double BandNextShare = 0.62;

    /// <summary>
    /// Where Band sets the line being sung: halfway down the band (<paramref name="top"/> to <paramref name="foot"/>), or
    /// higher when the song's deepest stack under it would reach the next line's capitals (that line is set at
    /// <see cref="BandNextShare"/>, its baseline at 0.82 of the band). The Mac's <c>KaraokeStage.bandMain</c>.
    /// </summary>
    public static double BandMain(double top, double foot, double type, KaraokeStackPlan plan)
    {
        ArgumentNullException.ThrowIfNull(plan);
        var main = top + (foot - top) * 0.50;
        var next = top + (foot - top) * 0.82;
        var needed = type * (plan.Depth + BandNextShare * 0.84 + 0.06);
        return Math.Min(main, next - needed);
    }
}
