// "Sung sweep": how far the sung colour has filled a word. Ported from the Mac's SpokenTypographyView.swift
// (RollingTokenState.sweep and its progress(_:), aa22c91: a word fills over its own time, a run of parts part by part by
// each part's share of the label) and ScatteredLyricText.swift's SungText tint (aa22c91: the tint is that progress when
// the ink sweeps). Scattered's own progress expression (ScatteredLyricText.swift line 704) is on an a99fd65 line and was
// not used; the same formula comes from the Spoken lines above. A line sung as one uses LyricPhraseTiming.Sweep, which
// Windows already had.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Colour;

public static class SungSweep
{
    /// <summary>How far through <paramref name="word"/> the singing is, 0…1.</summary>
    public static double Progress(LyricWord word, double time)
    {
        ArgumentNullException.ThrowIfNull(word);
        return Math.Min(Math.Max((time - word.Start) / Math.Max(word.End - word.Start, 0.001), 0), 1);
    }

    /// <summary>
    /// How far the sung colour has filled a run: each token fills its share of the label (<see cref="EditorialRun.Boundaries"/>)
    /// as it is sung, so a glued run fills part by part.
    /// </summary>
    public static double Progress(EditorialRun run, IReadOnlyList<EditorialToken> tokens, double time)
    {
        ArgumentNullException.ThrowIfNull(run);
        ArgumentNullException.ThrowIfNull(tokens);
        if (!run.IsGlued || run.Boundaries.Length != run.TokenCount + 1) return Progress(run.Source, time);
        var total = 0.0;
        for (var offset = 0; offset < run.TokenCount; offset++)
            total += (run.Boundaries[offset + 1] - run.Boundaries[offset]) * Progress(tokens[run.TokenStart + offset].Source, time);
        return Math.Min(Math.Max(total, 0), 1);
    }

    /// <summary>How far a rolling word has filled: part by part, by each part's share, when it has parts.</summary>
    public static double Progress(RollingWord token, double time)
    {
        ArgumentNullException.ThrowIfNull(token);
        if (token.Parts.Count <= 1 || token.Boundaries.Count != token.Parts.Count + 1) return Progress(token.Source, time);
        var total = 0.0;
        for (var offset = 0; offset < token.Parts.Count; offset++)
            total += (token.Boundaries[offset + 1] - token.Boundaries[offset]) * Progress(token.Parts[offset], time);
        return Math.Min(Math.Max(total, 0), 1);
    }

    /// <summary>How far a line has filled: to its end when word-timed, else over its estimated words' time.</summary>
    public static double Progress(LyricLine line, double time) => Motion.LyricPhraseTiming.Sweep(line, time);

    /// <summary>
    /// The span of a label <paramref name="width"/> wide (centred on 0) the sung colour covers at <paramref name="tint"/>,
    /// from the leading edge in the reading direction.
    /// </summary>
    public static (double From, double To) Span(double width, double tint, bool rightToLeft)
    {
        var t = Math.Min(Math.Max(tint, 0), 1);
        if (t >= 1) return (double.NegativeInfinity, double.PositiveInfinity);
        return rightToLeft ? (width / 2 - width * t, double.PositiveInfinity) : (double.NegativeInfinity, -width / 2 + width * t);
    }

    // ---- The Mac's Test Build 177 (the owner: "apple music also does a thing where the bit thats being sung is risen a
    // little"; "grey to white as in the word is grey until its swept white") ----

    /// <summary>How far a word sung in Sung sweep rises, in ems of its size.</summary>
    public const double LiftEms = 0.06;

    /// <summary>The shortest time a word's rise takes, seconds: a quick word still rises smoothly.</summary>
    public const double LiftMinimumDuration = 0.15;

    /// <summary>
    /// A sung word's rise (the Mac's <c>SungLift</c>), as a y offset in ems (negative is up): −0.06 em ×
    /// smoothstep((time − start) / max(0.15, end − start)). It rises as the word is sung and stays up. Only in Sung
    /// sweep, and none under Reduce Motion. Drawn only: the layout never moves for it.
    /// </summary>
    public static double Lift(LyricColourMode mode, bool reduceMotion, double start, double end, double time)
    {
        if (mode != LyricColourMode.SungSweep || reduceMotion) return 0;
        // A word whose end isn't known rises over 0.3 s (the Mac's end ?? start + 0.3).
        if (!double.IsFinite(end)) end = start + 0.3;
        return -LiftEms * Easing.Smoothstep((time - start) / Math.Max(LiftMinimumDuration, end - start));
    }

    /// <summary>The shortest time a stage word's wipe takes, seconds.</summary>
    public const double StageMinimumDuration = 0.12;

    /// <summary>
    /// How far the white has wiped across a stage word (Torque, Fable, Hinge, Mosaic's big word, Portal): clamp((time −
    /// start) / max(0.12, end − start)). Its grey stays under the white until it is 1.
    /// </summary>
    public static double StageProgress(double start, double end, double time)
    {
        var progress = (time - start) / Math.Max(StageMinimumDuration, end - start);
        return double.IsNaN(progress) ? 0 : Math.Clamp(progress, 0, 1);
    }
}
