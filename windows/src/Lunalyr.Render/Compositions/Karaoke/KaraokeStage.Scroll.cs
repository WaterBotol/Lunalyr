// Karaoke's look Scroll (the Mac's KaraokeLooks.swift drawScroll and drawScrollLines, cf423e4, 96abb8e and 23fe510;
// Lunalyr's own lines): the song's lines in a column from the left, the one being sung full size at 0.70 of the height,
// the others smaller above and below; each word rises a little as it is sung. Its colours are the layer's lyric colours
// as picked (the Sung sweep's grey and white by default).

using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;

namespace Lunalyr.Render.Compositions;

internal sealed partial class KaraokeStage
{
    /// <summary>Scroll's left margin, as a share of the width.</summary>
    public const double ScrollMargin = 0.075;
    /// <summary>Scroll's letters' shadow.</summary>
    private const double ScrollShadow = 0.65;

    /// <summary>Scroll's colours when none are given: the Sung sweep's unsung grey (OKLab L 0.68) and white.</summary>
    public static readonly Vector4 ScrollDefaultRest = LyricInks.Vector(Perceptual.ToColour(new OkLab(LyricInk.SweepGrey, 0, 0))),
                                   ScrollDefaultSung = new(1, 1, 1, 1);

    /// <summary>Where Scroll sets the line in focus.</summary>
    public static double ScrollFocusBaseline(double height) => height * 0.70;

    private void DrawScroll()
    {
        if (Schedule.Focus(_time) is not { } focus) return;
        var type = TypeFor(KaraokeLook.Scroll);
        foreach (var (at, roll, weight) in KaraokeLooks.Arrangements(Schedule, focus, KaraokeLook.Scroll, _time, _f.ReduceMotion))
            DrawScrollLines(type, at, roll, weight);
        // Scroll's sung colour is often white, which a badge can't show: its badge is karaoke blue.
        DrawCountdowns(type, KaraokeBlue, null, _ => KaraokeCountdown.BadgeCentre(Width * ScrollMargin, ScrollFocusBaseline(Height), type));
    }

    private void DrawScrollLines(double type, int focus, double roll, double weight)
    {
        var lines = Schedule.Lines;
        var rest = _f.ScrollRest ?? ScrollDefaultRest;
        var lineSung = _f.ScrollSung ?? ScrollDefaultSung;
        var margin = Width * ScrollMargin;
        var room = Width * 0.62;
        const double small = 0.6;
        // The line in focus sits with its baseline here; the others step by a pitch.
        var focusBaseline = ScrollFocusBaseline(Height);
        var pitchBig = type * 1.55;
        var pitchSmall = type * small * 1.6;
        var readingRoom = HasReadings || Schedule.Backing.Count > 0 ? type * 0.55 : 0;
        for (var ordinal = Math.Max(0, focus - 2); ordinal <= Math.Min(lines.Count - 1, focus + 3); ordinal++)
        {
            var line = lines[ordinal];
            var (text, words) = LeadOf(line);
            var piece = Piece(PieceKind.Line, line.Row, 0, text, words, type, KaraokeType.Role.Lyric, line.Start, line.End, false);
            var position = ordinal - focus + (1 - roll);
            // Full size in focus, `small` a step away.
            var grow = Math.Max(0, 1 - Math.Abs(position));
            var shrink = small + (1 - small) * grow;
            var fit = (piece is null ? 1 : Math.Min(1, room / Math.Max(piece.Width, 1))) * shrink;
            var offset = position >= 0
                ? Math.Min(1, position) * (pitchBig + readingRoom) + Math.Max(0, position - 1) * pitchSmall
                : -Math.Min(1, -position) * pitchSmall * 1.15 - Math.Max(0, -position - 1) * pitchSmall;
            var baseline = focusBaseline + offset;
            var presence = KaraokeSchedule.VersePresence(line, _time) * weight;
            presence *= position < 0 ? Math.Max(0, 1 - -position * 0.55) : position > 2 ? Math.Max(0, 3 - position) : 1;
            presence *= position < -1 ? Math.Max(0, 2 + position) : 1;
            if (!(presence > 0.002)) continue;
            if (Schedule.Backing.TryGetValue(line.Row, out var only) && only.Lead.Words.Count == 0)
            {
                // A line of only backing words: set where the lead would be, sung or previewed.
                DrawBacking(line, piece, margin, baseline, fit, type, 0, margin, Align.Leading, presence, shrink, neon: false);
                continue;
            }
            if (piece is null) continue;
            var wipes = position < 0.5;
            // A duet line is sung in the duet colour.
            var partSung = SungFor(line.Row, lineSung);
            var sung = position < -0.5 ? partSung with { W = partSung.W * 0.55f } : partSung;
            var shape = Math.Abs(position) < 0.5 ? VoiceLit(piece, At(margin, baseline), fit, presence, partSung, motion: true) : null;
            double[]? lifts = null;
            if (!_f.ReduceMotion && wipes)
            {
                lifts = new double[piece.Spans.Length];
                for (var i = 0; i < lifts.Length; i++) lifts[i] = KaraokeLooks.Lift(piece.Spans[i].Start, piece.Spans[i].End, _time);
            }
            _paint.Paint(piece, At(margin, baseline), fit, presence, wipes ? piece.WipeAt(_time) : piece.Unwiped, rest, sung, ScrollShadow,
                         weighted: false, lifts, shape);
            if (!(Math.Abs(position) < 0.6)) continue;
            var near = presence * (1 - Math.Abs(position) * 1.6);
            var hasReading = false;
            if (ReadingOf(line) is var (readingText, readingWords))
            {
                var reading = Piece(PieceKind.Reading, line.Row, 0, readingText, readingWords, type * KaraokeType.Share.Reading,
                                    KaraokeType.Role.Reading, line.Start, line.End, false);
                if (reading is not null)
                {
                    hasReading = true;
                    var readingFit = Math.Min(fit, room / Math.Max(reading.Width, 1));
                    _paint.Paint(reading, At(margin, baseline + type * 0.58 * fit), readingFit, near, reading.WipeAt(_time), rest, sung,
                                 ScrollShadow, weighted: false);
                }
            }
            DrawBacking(line, piece, margin, baseline, fit, type,
                        hasReading ? type * fit * (0.58 + KaraokeType.Share.Reading * 1.1) : type * 0.66 * fit,
                        margin, Align.Leading, near, shrink, neon: false);
        }
    }
}
