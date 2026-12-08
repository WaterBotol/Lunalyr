// Karaoke's look Neon (the Mac's KaraokeLooks.swift drawNeon, cf423e4; Lunalyr's own lines): Stage's two rows and timing,
// both rows centred. Unsung letters are a white tube round a dark core; the wipe lights them hot pink with a glow.

using Lunalyr.Core.Compositions;

namespace Lunalyr.Render.Compositions;

internal sealed partial class KaraokeStage
{
    private void DrawNeon()
    {
        var type = TypeFor(KaraokeLook.Neon);
        var margin = Width * MarginShare;
        var room = Width - 2 * margin;
        // Stage's rows: spaced by the song's deepest stack.
        var plan = PlanFor(band: false);
        var (top, bottom) = plan.Baselines(Height, type, 0);
        foreach (var line in Schedule.Lines)
        {
            if (_time < line.Appear - SetAhead || _time > line.Leave + KaraokeSchedule.LeaveSpan + 0.05) continue;
            var (text, words) = LeadOf(line);
            var piece = Piece(PieceKind.Line, line.Row, 0, text, words, type, KaraokeType.Role.Lyric, line.Start, line.End, true);
            var presence = line.Presence(_time);
            if (!(presence > 0.002)) continue;
            // A duet line glows in the duet colour.
            var glow = SungFor(line.Row, NeonGlow);
            var baseline = line.StageRow == 0 ? top : bottom;
            var fit = piece is null ? 1 : Math.Min(1, room / Math.Max(piece.Width, 1));
            var x = piece is null ? Width / 2 : (Width - piece.Width * fit) / 2;
            if (piece is not null)
            {
                // The voice's glow only: Neon's tubes are not swelled or bent.
                VoiceLit(piece, At(x, baseline), fit, presence, glow, motion: false);
                _paint.PaintNeon(piece, At(x, baseline), fit, presence, piece.WipeAt(_time), glow);
            }
            var stack = plan.StackOf(line.Row);
            if (piece is not null && ReadingOf(line) is var (readingText, readingWords))
            {
                var reading = Piece(PieceKind.Reading, line.Row, 0, readingText, readingWords, type * KaraokeType.Share.Reading,
                                    KaraokeType.Role.Reading, line.Start, line.End, true);
                if (reading is not null)
                {
                    var readingFit = Math.Min(fit, room / Math.Max(reading.Width, 1));
                    var y = baseline + type * stack.Reading + type * KaraokeSubLines.Drop(line, 1, _time, _f.ReduceMotion);
                    _paint.PaintNeon(reading, At((Width - reading.Width * readingFit) / 2, y), readingFit,
                                     KaraokeSubLines.Presence(line, 1, _time, _f.ReduceMotion), reading.WipeAt(_time), glow);
                }
            }
            if (piece is not null && TranslationPiece(line, type, neon: true) is { } translation)
            {
                // An unlit tube: never wiped.
                var setFit = Math.Min(fit, room / Math.Max(translation.Width, 1));
                var y = baseline + type * stack.Translation + type * KaraokeSubLines.Drop(line, 2, _time, _f.ReduceMotion);
                _paint.PaintNeon(translation, At((Width - translation.Width * setFit) / 2, y), setFit,
                                 KaraokeSubLines.Presence(line, 2, _time, _f.ReduceMotion), translation.Unwiped, glow);
            }
            if (KaraokeBackingLane.UnderLine(Schedule, line.Row, KaraokeLook.Neon))
                DrawBacking(line, piece, x, baseline, fit, type, type * stack.Backing, margin, Align.Centre, presence, 1, neon: true);
        }
        DrawLane(KaraokeLook.Neon, type, top);
        DrawCountdowns(type, NeonGlow, NeonGlow, line => KaraokeCountdown.BadgeCentre(Width / 2 - type * KaraokeCountdown.Radius,
                                                                                     line.StageRow == 0 ? top : bottom, type));
    }
}
