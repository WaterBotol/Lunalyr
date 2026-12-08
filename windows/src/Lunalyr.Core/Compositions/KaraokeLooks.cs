// The timing of Karaoke's looks beside Stage, ported from the Mac's KaraokeLooks.swift (cf423e4, 2f93017; Lunalyr's own
// lines). Neon keeps Stage's two rows and timing. Band and Scroll keep a verse's lines up from when the verse comes in
// until a linger after its last line, and roll from line to line as each is sung: the line in focus, the roll onto it,
// the verse's fades, and when anything moves. Scroll's words rise as they are sung. Pure; the renderer draws them.

using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions;

public sealed partial class KaraokeSchedule
{
    /// <summary>Band and Scroll: a line takes the focus this long before it is sung (once the line before has been sung).</summary>
    public const double FocusLead = 0.35;
    /// <summary>Band and Scroll: a verse fades in, and out after its last line's linger.</summary>
    public const double VerseFadeIn = 0.3, VerseFadeOut = 0.4;

    /// <summary>How long the roll from one line to the next takes: Band 0.38 s, Scroll 0.45 s.</summary>
    public static double RollDuration(KaraokeLook look) => look == KaraokeLook.Band ? 0.38 : 0.45;

    /// <summary>The line sung now, or the next one to be sung (Band, Scroll); null for a song with nothing to sing.</summary>
    public int? Focus(double time)
    {
        if (Lines.Count == 0) return null;
        var focus = 0;
        for (var k = 0; k < Lines.Count; k++)
            if (TakesFocus(Lines[k], k > 0 ? Lines[k - 1] : null) <= time) focus = k;
        return focus;
    }

    /// <summary>
    /// When a line becomes the one in focus: <see cref="FocusLead"/> before it is sung, but not before the line before
    /// has been sung (unless that leaves it under 0.05 s); a verse's first line when its verse comes in.
    /// </summary>
    public static double TakesFocus(in KaraokeLine line, KaraokeLine? previous)
    {
        if (ArrivesInPlace(line, previous)) return line.VerseAppear;
        var early = line.Start - FocusLead;
        if (previous is not { } before) return early;
        return Math.Max(early, Math.Min(before.End, line.Start - 0.05));
    }

    /// <summary>A verse's first line, once the verse before has gone, comes in where it is sung rather than rolling up from below.</summary>
    public static bool ArrivesInPlace(in KaraokeLine line, KaraokeLine? previous) =>
        previous is not { } before || before.VerseLeave <= line.VerseAppear + 0.05;

    /// <summary>How far the roll onto line <paramref name="focus"/> has gone at <paramref name="time"/>, 0–1 (1 for a line that arrives in place).</summary>
    public double Roll(int focus, double time, double duration)
    {
        KaraokeLine? previous = focus > 0 ? Lines[focus - 1] : null;
        if (ArrivesInPlace(Lines[focus], previous)) return 1;
        return Easing.Smoothstep((time - TakesFocus(Lines[focus], previous)) / duration);
    }

    /// <summary>Band and Scroll: how present <paramref name="line"/>'s verse is at <paramref name="time"/>, 0–1.</summary>
    public static double VersePresence(in KaraokeLine line, double time) =>
        Easing.Smoothstep((time - line.VerseAppear) / VerseFadeIn) * (1 - Easing.Smoothstep((time - line.VerseLeave) / VerseFadeOut));

    /// <summary>
    /// Whether anything moves at <paramref name="time"/> in <paramref name="look"/> (the Mac's <c>moves(at:look:)</c>):
    /// Stage and Neon as <see cref="IsActive(double)"/>; Band and Scroll also while a verse fades and while they roll, and
    /// Scroll while its last word is still rising; the backing lane's arrivals and counts in Stage, Neon and Band. Text
    /// messages, which this build does not draw, moves as Stage.
    /// </summary>
    public bool Moves(double time, KaraokeLook look) => IsActive(time, look);

    /// <summary>The windows something moves in, for <paramref name="look"/> (Stage's for Neon and Text messages).</summary>
    private void AddWindows(List<(double From, double To)> windows, KaraokeLook look)
    {
        if (look is not (KaraokeLook.Band or KaraokeLook.Scroll))
        {
            AddStageWindows(windows);
            return;
        }
        if (KaraokeBackingLane.HasLane(look)) Lane.AddWindows(windows);
        var duration = RollDuration(look);
        // Scroll's lift runs at least 0.15 s from a word's start.
        var tail = look == KaraokeLook.Scroll ? 0.2 : 0.05;
        for (var k = 0; k < Lines.Count; k++)
        {
            var line = Lines[k];
            KaraokeLine? previous = k > 0 ? Lines[k - 1] : null;
            windows.Add((line.WipeFrom - PaceLead, line.SungUntil + tail));
            windows.Add((line.VerseAppear - PaceLead, line.VerseAppear + VerseFadeIn + 0.05));
            windows.Add((line.VerseLeave - PaceLead, line.VerseLeave + VerseFadeOut + 0.05));
            if (line.Countdown is not null) windows.Add((line.Countdown.Value - PaceLead, line.Start + 0.25));
            if (!ArrivesInPlace(line, previous))
            {
                var from = TakesFocus(line, previous);
                windows.Add((from - PaceLead, from + duration + 0.05));
            }
        }
    }
}

/// <summary>Constants and small rules of the looks beside Stage.</summary>
public static class KaraokeLooks
{
    /// <summary>How far a word rises as it is sung (Scroll), as a share of the size.</summary>
    public const double LiftHeight = 0.06;

    /// <summary>
    /// A word's rise (Scroll): 0 before it is sung from <paramref name="start"/>, rising to 1 over its span (at least
    /// <paramref name="least"/> seconds), then 1.
    /// </summary>
    public static double Lift(double start, double end, double time, double least = 0.15) =>
        Easing.Smoothstep((time - start) / Math.Max(least, end - start));

    /// <summary>
    /// The arrangements drawn for the line in <paramref name="focus"/>: rolled part way, or, with Reduce Motion, the one
    /// before and this one cross-faded (each at rest, weighted by the roll).
    /// </summary>
    public static IReadOnlyList<(int Focus, double Roll, double Weight)> Arrangements(KaraokeSchedule schedule, int focus,
        KaraokeLook look, double time, bool reduceMotion)
    {
        ArgumentNullException.ThrowIfNull(schedule);
        var roll = schedule.Roll(focus, time, KaraokeSchedule.RollDuration(look));
        if (!reduceMotion || roll >= 1 || focus <= 0) return [(focus, roll, 1)];
        return [(focus - 1, 1, 1 - roll), (focus, 1, roll)];
    }

    /// <summary>Which looks this build draws and offers (Text messages waits for its layout).</summary>
    public static IReadOnlyList<KaraokeLook> Offered { get; } = [KaraokeLook.Stage, KaraokeLook.Neon, KaraokeLook.Band, KaraokeLook.Scroll];

    /// <summary>The look drawn for <paramref name="look"/>: itself, or Stage for a look this build cannot draw.</summary>
    public static KaraokeLook Drawn(KaraokeLook look) => look == KaraokeLook.TextMessages ? KaraokeLook.Stage : look;
}
