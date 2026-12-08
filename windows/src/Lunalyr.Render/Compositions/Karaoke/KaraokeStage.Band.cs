// Karaoke's look Band (the Mac's KaraokeLooks.swift drawBand and drawBandLines, cf423e4 and 2f93017; Lunalyr's own
// lines): a dark band across the foot while a verse is up, the line being sung centred in it with the next one smaller
// under it; the sung letters gold. Lines roll up onto the focus (with Reduce Motion they cross-fade).

using Lunalyr.Core.Compositions;

namespace Lunalyr.Render.Compositions;

internal sealed partial class KaraokeStage
{
    /// <summary>Band's band, as a share of the layer's height at the shipped size.</summary>
    public const double BandShare = 0.27;
    /// <summary>Band's romanisation sits this far under its line (type sizes).</summary>
    public const double BandReadingDrop = 0.6;
    /// <summary>Above Band's line, the band keeps this much room (type sizes).</summary>
    public const double BandHeadroom = 1.05;
    /// <summary>Band's next line is set at this share of the type size.</summary>
    public const double BandNextShare = KaraokeLayout.BandNextShare;
    /// <summary>Band's and Scroll's shadow under their letters.</summary>
    private const double BandShadow = 0.25;

    /// <summary>
    /// Where Band sets the line being sung: halfway down the band, or higher when the song's deepest stack under it would
    /// reach the next line's capitals (that line is set at <see cref="BandNextShare"/>, its baseline at 0.82 of the band).
    /// </summary>
    public static double BandMain(double top, double foot, double type, KaraokeStackPlan plan) => KaraokeLayout.BandMain(top, foot, type, plan);

    private void DrawBand()
    {
        var type = TypeFor(KaraokeLook.Band);
        var foot = Height;
        var bandTop = Height * (1 - BandShare * Math.Sqrt(Math.Max(0, _f.LyricScale)));
        // The band: dark, its top edge soft, while any verse is up. A song whose stacks move the line up takes the band
        // up with it.
        var main = BandMain(bandTop, foot, type, PlanFor(band: true));
        var fillTop = Math.Min(bandTop, main - type * BandHeadroom);
        // A song with backing on the lane: the band reaches over it, all song long.
        if (Schedule.Lane.Items.Count > 0)
        {
            var lane = main - type * KaraokeBackingLane.Rise(KaraokeLook.Band);
            fillTop = Math.Min(fillTop, lane - type * KaraokeBackingLane.Size * 1.15);
        }
        var level = 0.0;
        foreach (var line in Schedule.Lines) level = Math.Max(level, KaraokeSchedule.VersePresence(line, _time));
        if (level > 0.001)
        {
            var soft = Height * 0.05;
            var top = fillTop - soft;
            var height = Height - top;
            var a = At(0, top);
            var b = At(Width, Height);
            _paint.Transform = System.Numerics.Matrix3x2.Identity;
            _paint.VerticalGradient(new Vortice.RawRectF(a.X, a.Y, b.X, b.Y),
            [
                (0, new System.Numerics.Vector4(0, 0, 0, 0)),
                ((float)(soft / height), new System.Numerics.Vector4(0, 0, 0, (float)(0.88 * level))),
                (1, new System.Numerics.Vector4(0, 0, 0, (float)(0.95 * level))),
            ]);
        }
        if (Schedule.Focus(_time) is not { } focus) return;
        var nextBaseline = bandTop + (foot - bandTop) * 0.82;
        foreach (var (at, roll, weight) in KaraokeLooks.Arrangements(Schedule, focus, KaraokeLook.Band, _time, _f.ReduceMotion))
            DrawBandLines(type, at, roll, weight, main, nextBaseline);
        DrawLane(KaraokeLook.Band, type, main);
        DrawCountdowns(type, BandGold, null, _ => KaraokeCountdown.BadgeCentre(Width / 2 - type * KaraokeCountdown.Radius, main, type));
    }

    private void DrawBandLines(double type, int focus, double roll, double weight, double main, double next)
    {
        var lines = Schedule.Lines;
        var room = Width * 0.84;
        var margin = (Width - room) / 2;
        const double small = BandNextShare;
        for (var ordinal = Math.Max(0, focus - 1); ordinal <= Math.Min(lines.Count - 1, focus + 1); ordinal++)
        {
            var line = lines[ordinal];
            var (text, words) = LeadOf(line);
            var piece = Piece(PieceKind.Line, line.Row, 0, text, words, type, KaraokeType.Role.Lyric, line.Start, line.End, false);
            // -1 above (leaving), 0 the line being sung, 1 the next.
            var position = ordinal - focus + (1 - roll);
            var shrink = position <= 0 ? 1 : 1 - (1 - small) * Math.Min(1, position);
            var fit = (piece is null ? 1 : Math.Min(1, room / Math.Max(piece.Width, 1))) * shrink;
            var baseline = position <= 0 ? main + position * type * 1.2 : main + (next - main) * Math.Min(1, position);
            var presence = position < 0 ? Math.Max(0, 1 + position * 2.2) : position > 1 ? Math.Max(0, 2 - position) : 1;
            presence *= KaraokeSchedule.VersePresence(line, _time) * weight;
            if (!(presence > 0.002)) continue;
            if (Schedule.Backing.TryGetValue(line.Row, out var only) && only.Lead.Words.Count == 0)
            {
                // A line of only backing words: set where the lead would be, sung or previewed.
                DrawBacking(line, piece, 0, baseline, fit, type, 0, margin, Align.Centre, presence, shrink, neon: false);
                continue;
            }
            if (piece is null) continue;
            var upcoming = Math.Abs(position) >= 0.5 && position > 0;
            var unsung = upcoming ? Unsung with { W = 0.62f } : Unsung;
            var sung = SungFor(line.Row, BandGold);
            var x = (Width - piece.Width * fit) / 2;
            var wipe = position <= 0.5 ? piece.WipeAt(_time) : piece.Unwiped;
            // Going as the line rolls away, not all at once.
            DrawVoiceGlow(piece, At(x, baseline), fit, presence * Math.Max(0, 1 - Math.Abs(position) * 2), sung);
            _paint.Paint(piece, At(x, baseline), fit, presence, wipe, unsung, sung, BandShadow, weighted: false);
            if (!(position > -0.5 && position < 0.5)) continue;
            var near = presence * (1 - Math.Abs(position) * 2);
            var hasReading = false;
            if (ReadingOf(line) is var (readingText, readingWords))
            {
                var reading = Piece(PieceKind.Reading, line.Row, 0, readingText, readingWords, type * KaraokeType.Share.Reading,
                                    KaraokeType.Role.Reading, line.Start, line.End, false);
                if (reading is not null)
                {
                    hasReading = true;
                    var readingFit = Math.Min(fit, room / Math.Max(reading.Width, 1));
                    _paint.Paint(reading, At((Width - reading.Width * readingFit) / 2, baseline + type * BandReadingDrop * fit), readingFit, near,
                                 reading.WipeAt(_time), unsung, sung, BandShadow, weighted: false);
                }
            }
            if (!KaraokeBackingLane.UnderLine(Schedule, line.Row, KaraokeLook.Band)) continue;
            DrawBacking(line, piece, x, baseline, fit, type,
                        hasReading ? type * fit * (BandReadingDrop + KaraokeType.Share.Reading * 1.1) : type * 0.66 * fit,
                        margin, Align.Centre, near, shrink, neon: false);
        }
    }
}
