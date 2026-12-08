// Karaoke scoring on screen, drawn (U6): the live strip (B, one shared grid), the D3 end card, the night stats (N1 ·
// Columns) and the scrim under them. Re-implemented for Direct2D from the Mac's KaraokeScoreStrip.swift,
// KaraokeScoreCards.swift and KaraokeScoreView.swift (0dfd93e, 76f2319; Lunalyr's own lines): the same layout in 1080p
// px scaled by the layer's height, the same beats (Core's KaraokeScoreMotion), the same words. Differences, all in how a
// pixel is made: SwiftUI's blur filters on a fresh trail become wider, fainter strokes; the type's soft shadow is one
// shadow behind the whole group (KaraokeOverlayInk.Shadowed); the faces are Windows' (see KaraokeOverlayInk). Each frame
// is a pure function of the state handed in. When the song's notes are known ahead (an UltraStar chart that fits it,
// KaraokeLiveBoard.Guide; the Mac's 2388a67), "now" moves towards the middle at the same speed and the notes come in from
// the right as pale bars on their lanes, in place of the melody as heard.

using System.Globalization;
using System.Numerics;
using Lunalyr.Core.Karaoke.Night;
using Lunalyr.Core.Karaoke.ScoreScreen;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Karaoke.Tunes;
using Lunalyr.Core.Motion;
using Vortice.DirectWrite;

namespace Lunalyr.Render.Compositions;

internal static class KaraokeScoreDrawing
{
    /// <summary>D3's one accent: a light blue, lighter than karaoke blue.</summary>
    public static readonly Vector4 Accent = new(0.45f, 0.66f, 1.0f, 1);
    /// <summary>The strip's dark edge under its white lines (the Mac's stage <c>unsungEdge</c>).</summary>
    public static readonly Vector4 Edge = new(0.04f, 0.05f, 0.09f, 1);
    /// <summary>The scrim: black over everything, then a vignette from clear at 300 px to black 0.6 at 1150 px.</summary>
    public const double ScrimOpacity = 0.42, VignetteFrom = 300, VignetteTo = 1150, VignetteOpacity = 0.6;
    /// <summary>The type's shadow.</summary>
    public const double ShadowOpacity = 0.5, ShadowRadius = 18;
    /// <summary>Leader dots: 4 px every 14 px, white at 0.45; the side margin.</summary>
    public const double Dot = 4, Pitch = 14, DotOpacity = 0.45, Margin = 150;

    private static Vector4 White(double alpha) => new(1, 1, 1, (float)Math.Clamp(alpha, 0, 1));

    public static Vector4 Colour(KaraokeSwatch swatch, double alpha = 1) =>
        new((float)swatch.Red, (float)swatch.Green, (float)swatch.Blue, (float)Math.Clamp(alpha, 0, 1));

    private static Vector4 Faded(Vector4 colour, double opacity) => colour with { W = (float)(colour.W * Math.Clamp(opacity, 0, 1)) };

    // ---- The scrim ----

    public static void Scrim(KaraokeOverlayInk ink, float w, float h, double opacity)
    {
        if (!(opacity > 0.002)) return;
        var s = h / 1080;
        ink.Layered(opacity, () =>
        {
            ink.FillRect(0, 0, w, h, new Vector4(0, 0, 0, (float)ScrimOpacity));
            ink.Vignette(new Vortice.RawRectF(0, 0, w, h), new Vector2(w / 2, h / 2), (float)(VignetteFrom * s), (float)(VignetteTo * s),
                         new Vector4(0, 0, 0, (float)VignetteOpacity));
        });
    }

    // ---- Type on a baseline, in 1080p px ----

    private enum Anchor { Leading, Centre, Trailing }

    private static OverlayText Caps(KaraokeOverlayInk ink, string text, double size, float s, FontWeight weight = FontWeight.SemiBold, double tracking = 0.12) =>
        ink.Set(text.ToUpper(CultureInfo.CurrentCulture), OverlayFace.Sans, (float)(size * s), weight, tracking: tracking);

    private static OverlayText Italic(KaraokeOverlayInk ink, string text, double size, float s) =>
        ink.Set(text, OverlayFace.Serif, (float)(size * s), FontWeight.Regular, italic: true);

    private static OverlayText Figures(KaraokeOverlayInk ink, string text, double size, float s, FontWeight weight) =>
        ink.Set(text, OverlayFace.Figures, (float)(size * s), weight);

    /// <summary>Draws <paramref name="text"/> with its baseline at <paramref name="baseline"/> (1080p px, + <paramref name="dy"/>); x in px. Returns its width.</summary>
    private static float Put(KaraokeOverlayInk ink, OverlayText text, float x, double baseline, float s, Vector4 colour, double opacity = 1,
                             double dy = 0, Anchor anchor = Anchor.Leading)
    {
        var left = anchor switch { Anchor.Centre => x - text.Width / 2, Anchor.Trailing => x - text.Width, _ => x };
        if (opacity > 0.002) ink.Draw(text, left, (float)((baseline + dy) * s), Faded(colour, opacity));
        return text.Width;
    }

    private static void Leader(KaraokeOverlayInk ink, float from, float to, double baseline, float s, double progress, double opacity, double dy = 0)
    {
        var dot = (float)(Dot * s);
        var step = (float)(Pitch * s);
        if (!(to - from > dot) || !(progress > 0) || !(opacity > 0.002)) return;
        var end = from + (to - from) * (float)Math.Min(1, progress);
        for (var x = from + dot; x + dot <= end; x += step)
            ink.FillDisc(new Vector2(x + dot / 2, (float)((baseline + dy) * s) - dot / 2), dot / 2, White(DotOpacity * opacity));
    }

    /// <summary>A figure counting, rolling up inside its own box: a value between whole numbers rolls the next one in from below.</summary>
    private static void Rolling(KaraokeOverlayInk ink, double value, double size, FontWeight weight, float x, double baseline, float s, double opacity)
    {
        if (!(opacity > 0.002)) return;
        var whole = Math.Floor(value);
        var frac = value - whole;
        var n = (int)whole;
        var top = (float)((baseline - size * 0.80) * s);
        var bottom = (float)((baseline + size * 0.06) * s);
        ink.Dc.PushAxisAlignedClip(new Vortice.RawRectF(x - (float)(size * s), top, x + (float)(size * s * 6), bottom), Vortice.Direct2D1.AntialiasMode.PerPrimitive);
        try
        {
            var roll = size * 1.2;
            Put(ink, Figures(ink, n.ToString(CultureInfo.InvariantCulture), size, s, weight), x, baseline - frac * roll, s, White(1), opacity);
            if (frac > 0.001)
                Put(ink, Figures(ink, (n + 1).ToString(CultureInfo.InvariantCulture), size, s, weight), x, baseline + (1 - frac) * roll, s, White(1), opacity);
        }
        finally
        {
            ink.Dc.PopAxisAlignedClip();
        }
    }

    private static void Lifted(KaraokeOverlayInk ink, float h, KaraokeExit exit, Action draw)
    {
        var s = h / 1080;
        var saved = ink.Transform;
        ink.Transform = Matrix3x2.CreateTranslation(0, -(float)(exit.Lift * s)) * saved;
        try
        {
            ink.Shadowed(ShadowOpacity, (float)(ShadowRadius * s), 0, () => ink.Layered(exit.Content, draw));
        }
        finally
        {
            ink.Transform = saved;
        }
    }

    // ---- The end card (D3) ----

    public static void Card(KaraokeOverlayInk ink, KaraokeCardState state, float w, float h) =>
        Lifted(ink, h, state.Exit, () =>
        {
            CardLeft(ink, state.Card, state.Motion, w, h);
            CardRanking(ink, state.Card, state.Motion, w, h);
        });

    private static void CardLeft(KaraokeOverlayInk ink, KaraokeEndCard card, KaraokeMotion motion, float w, float h)
    {
        var s = h / 1080;
        var left = (float)(Margin * s);
        var room = w * 0.47f - left;
        // Who sang: tracked capitals, each over a rule in their mic's colour, scaled down together to fit.
        var names = motion.Progress(KaraokeCardTimeline.Names.Start, KaraokeCardTimeline.Names.Duration, settle: true);
        var namesRise = motion.Rise(names, KaraokeCardTimeline.NameRise);
        var parts = new List<(OverlayText Text, Vector4 Colour, Vector4? Rule)>();
        for (var i = 0; i < card.Singers.Count; i++)
        {
            if (i > 0) parts.Add((Italic(ink, "  &  ", 36, s), White(0.7), null));
            parts.Add((Caps(ink, card.Singers[i].Name, 34, s, tracking: 0.16), White(1), Colour(KaraokeMicSwatch.Colour(card.Singers[i].ColourIndex))));
        }
        var total = parts.Sum(p => p.Text.Width);
        var fit = total > room && total > 0 ? room / total : 1;
        var saved = ink.Transform;
        ink.Transform = Matrix3x2.CreateScale(fit, new Vector2(left, (float)(215 * s))) * saved;
        var x = left;
        foreach (var (text, colour, rule) in parts)
        {
            Put(ink, text, x, 215, s, colour, names, namesRise);
            if (rule is { } r) ink.FillRect(x, (float)((215 + 16 + namesRise) * s), (float)(40 * s), (float)(3 * s), Faded(r, names));
            x += text.Width;
        }
        ink.Transform = saved;
        // The song, in italics.
        var song = motion.Progress(KaraokeCardTimeline.Song.Start, KaraokeCardTimeline.Song.Duration, settle: true);
        var title = ink.Fitted(card.Song, OverlayFace.Serif, 56 * s, room, italic: true);
        Put(ink, Italic(ink, title, 56, s), left, 298, s, White(0.9), song, motion.Rise(song, KaraokeCardTimeline.NameRise));
        // The score counting up, then "/100" landing.
        var finalText = Figures(ink, card.Total.ToString(CultureInfo.InvariantCulture), 400, s, FontWeight.Thin);
        var counting = motion.Age is null || motion.Reduced ? 1 : motion.Progress(KaraokeCardTimeline.CountUp.Start, KaraokeCardTimeline.CountUp.Duration);
        var scoreIn = motion.Age is { } age && !motion.Reduced
            ? Math.Clamp((age - KaraokeCardTimeline.CountUp.Start) / KaraokeCardTimeline.ScoreFade, 0, 1)
            : motion.Progress(0, 0);
        var shown = card.Total * counting;
        var shownWidth = Figures(ink, ((int)Math.Floor(shown)).ToString(CultureInfo.InvariantCulture), 400, s, FontWeight.Thin).Width;
        Rolling(ink, shown, 400, FontWeight.Thin, left + finalText.Width - shownWidth, 655, s, scoreIn);
        var slash = motion.Progress(KaraokeCardTimeline.Slash.Start, KaraokeCardTimeline.Slash.Duration, settle: true);
        var slashX = left + finalText.Width + 6 * s;
        var scale = motion.Reduced ? 1 : 1 + KaraokeCardTimeline.SlashScale * (1 - slash);
        ink.Transform = Matrix3x2.CreateScale((float)scale, new Vector2(slashX, (float)(655 * s))) * saved;
        Put(ink, Figures(ink, "/100", 400 * 0.23, s, FontWeight.Black), slashX, 655, s, White(1), slash, -motion.Rise(slash, KaraokeCardTimeline.SlashDrop));
        ink.Transform = saved;
        // "— New  No. 3 of the last thirty days".
        if (card.PlaceLine is { } place)
        {
            var rule = motion.Progress(KaraokeCardTimeline.NewRule.Start, KaraokeCardTimeline.NewRule.Duration);
            ink.FillRect(left, (float)((766 - 11) * s), (float)(56 * s * rule), 2 * s, Accent);
            var next = motion.Progress(KaraokeCardTimeline.NewText.Start, KaraokeCardTimeline.NewText.Duration);
            var slide = -(float)(motion.Rise(next, KaraokeCardTimeline.NewSlide) * s);
            var x0 = left + (float)((56 + 16) * s) + slide;
            var newWidth = Put(ink, Italic(ink, "New", 36, s), x0, 766, s, Accent, next);
            Put(ink, Caps(ink, place, 26, s, FontWeight.Medium, 0.1), x0 + newWidth + 16 * s, 765, s, White(1), next);
        }
        var foot = motion.Progress(KaraokeCardTimeline.Footnote.Start, KaraokeCardTimeline.Footnote.Duration);
        Put(ink, Caps(ink, card.Footnote, 22, s, FontWeight.Regular, 0.1), left, 818, s, White(0.6), foot);
    }

    private static void CardRanking(KaraokeOverlayInk ink, KaraokeEndCard card, KaraokeMotion motion, float w, float h)
    {
        var s = h / 1080;
        var left = w - (float)(880 * s);
        var right = left + (float)(738 * s);
        var header = motion.Progress(KaraokeCardTimeline.Header.Start, KaraokeCardTimeline.Header.Duration);
        Put(ink, Caps(ink, "Top scores · last thirty days", 26, s, tracking: 0.18), left, 222, s, White(1), header);
        var light = motion.Progress(KaraokeCardTimeline.Light.Start, KaraokeCardTimeline.Light.Duration);
        for (var index = 0; index < card.Rows.Count; index++)
        {
            var row = card.Rows[index];
            var start = KaraokeCardTimeline.RowsStart + index * KaraokeCardTimeline.RowStagger;
            var k = motion.Progress(start, KaraokeCardTimeline.Row, settle: true);
            var dots = motion.Progress(start + KaraokeCardTimeline.LeaderDelay, KaraokeCardTimeline.Leader);
            var baseline = 310 + index * 110.0;
            var dy = motion.Rise(k, KaraokeCardTimeline.RowRise);
            // This song's row lights last: a soft accent wash blooms once.
            if (row.IsNew && motion.Age is not null && !motion.Reduced)
            {
                var bloom = Math.Max(0, Math.Sin(Math.PI * Math.Min(1, light)));
                if (bloom > 0.002)
                    ink.HorizontalGradient(left - 20 * s, (float)((baseline - 62 + dy) * s), 760 * s, 110 * s,
                                           Faded(Accent, KaraokeCardTimeline.WashPeak * bloom), Faded(Accent, 0));
            }
            Put(ink, Figures(ink, row.Rank.ToString(CultureInfo.InvariantCulture), 30, s, FontWeight.Thin), left, baseline, s, White(0.7), k, dy);
            var score = row.Score.ToString(CultureInfo.InvariantCulture);
            var scoreText = Figures(ink, score, 44, s, FontWeight.Light);
            var lit = row.IsNew ? light : 0;
            Put(ink, scoreText, right, baseline, s, White(1), k * (1 - lit), dy, Anchor.Trailing);
            var newWidth = 0f;
            if (row.IsNew) newWidth = Put(ink, Figures(ink, score, 44, s, FontWeight.Black), right, baseline, s, Accent, k * lit, dy, Anchor.Trailing);
            var titleX = left + 44 * s;
            var tonight = Italic(ink, "tonight", 28, s);
            var tonightWidth = row.Tonight ? tonight.Width + 14 * s : 0;
            var weight = row.IsNew ? FontWeight.SemiBold : FontWeight.Regular;
            var titleRoom = right - Math.Max(scoreText.Width, newWidth) - 60 * s - tonightWidth - titleX;
            var title = ink.Fitted(row.Title, OverlayFace.Serif, 42 * s, titleRoom, weight);
            var x = titleX + Put(ink, ink.Set(title, OverlayFace.Serif, 42 * s, weight), titleX, baseline, s, White(1), k, dy);
            if (row.Tonight)
            {
                x += 14 * s;
                x += Put(ink, tonight, x, baseline, s, Accent, k, dy);
            }
            Leader(ink, x + 14 * s, right - Math.Max(scoreText.Width, newWidth) - 14 * s, baseline - 6, s, dots, k, dy);
            Put(ink, Caps(ink, row.Detail, 22, s, FontWeight.Regular, 0.08), titleX, baseline + 36, s, White(0.65), k, dy);
        }
    }

    // ---- The night stats (N1 · Columns) ----

    public static void Stats(KaraokeOverlayInk ink, KaraokeStatsState state, float w, float h, CultureInfo? culture = null, TimeZoneInfo? zone = null) =>
        Lifted(ink, h, state.Exit, () => StatsContent(ink, state, w, h, culture, zone));

    private static void StatsContent(KaraokeOverlayInk ink, KaraokeStatsState state, float w, float h, CultureInfo? culture, TimeZoneInfo? zone)
    {
        var s = h / 1080;
        var stats = state.Stats;
        var motion = state.Motion;
        var left = (float)(Margin * s);
        var across = w / s - 2 * Margin;
        var header = motion.Progress(KaraokeStatsTimeline.Header.Start, KaraokeStatsTimeline.Header.Duration);
        var headWidth = Put(ink, Italic(ink, "Night stats", 60, s), left, KaraokeNightStatsLayout.HeaderBaseline, s, White(1), header);
        var line = $"{KaraokeNightStats.Day(stats.Date, culture, zone)} · {KaraokeNightStats.SoFar(stats.SongsTonight)}";
        Put(ink, Caps(ink, line, 24, s, FontWeight.Medium, 0.14), left + headWidth + 28 * s, KaraokeNightStatsLayout.HeaderBaseline, s, White(0.7), header);
        Put(ink, Caps(ink, "Each singer · last thirty days", 22, s, FontWeight.Regular, 0.14), left, KaraokeNightStatsLayout.SubBaseline, s, White(0.55), header);
        var columns = KaraokeNightStatsLayout.Columns(stats.Singers.Count, across);
        for (var i = 0; i < columns.Count; i++)
        {
            var singer = stats.Singers[i];
            var was = state.Previous?.Singers.FirstOrDefault(p => p.Name == singer.Name);
            Column(ink, state, singer, was, left + (float)(columns[i].X * s), columns[i].Width, s, i * KaraokeStatsTimeline.ColumnStagger, culture, zone);
        }
        var footer = motion.Progress(KaraokeStatsTimeline.Footer.Start, KaraokeStatsTimeline.Footer.Duration);
        if (stats.UpNext is { } next)
        {
            var upWidth = Put(ink, Caps(ink, "Up next", 22, s, FontWeight.SemiBold, 0.16), left, KaraokeNightStatsLayout.FooterBaseline, s, White(0.75), footer);
            var fitted = ink.Fitted(next, OverlayFace.Serif, 34 * s, (float)(across * s * 0.5), italic: true);
            Put(ink, Italic(ink, fitted, 34, s), left + upWidth + 14 * s, KaraokeNightStatsLayout.FooterBaseline, s, White(1), footer);
        }
        Put(ink, Caps(ink, $"Saved on this PC for {KaraokeRanking.KeptDays} days", 22, s, FontWeight.Regular), w - left,
            KaraokeNightStatsLayout.FooterBaseline, s, White(0.55), footer, anchor: Anchor.Trailing);
    }

    private static void Column(KaraokeOverlayInk ink, KaraokeStatsState state, KaraokeSingerNight singer, KaraokeSingerNight? was, float x,
                               double width, float s, double delay, CultureInfo? culture, TimeZoneInfo? zone)
    {
        var motion = state.Motion;
        var k = (float)KaraokeNightStatsLayout.TypeScale(width);
        var saved = ink.Transform;
        // The column's type scales about its own top-left corner.
        ink.Transform = Matrix3x2.CreateScale(k, new Vector2(x, (float)(KaraokeNightStatsLayout.NameBaseline * s))) * saved;
        try
        {
            var changing = state.ChangeAge is not null && was is not null && !motion.Reduced;
            var change = state.ChangeAge ?? 0;
            var name = motion.Progress(KaraokeStatsTimeline.Name.Start + delay, KaraokeStatsTimeline.Name.Duration, settle: true);
            var rise = motion.Rise(name, KaraokeStatsTimeline.NameRise);
            var colour = Colour(KaraokeMicSwatch.Colour(singer.ColourIndex));
            var upper = singer.Name.ToUpper(CultureInfo.CurrentCulture);
            var fitted = ink.Fitted(upper, OverlayFace.Sans, 36 * s, (float)(width * s / k), FontWeight.SemiBold, tracking: 0.16);
            Put(ink, ink.Set(fitted, OverlayFace.Sans, 36 * s, FontWeight.SemiBold, tracking: 0.16), x, KaraokeNightStatsLayout.NameBaseline, s, White(1), name, rise);
            ink.FillRect(x, (float)((KaraokeNightStatsLayout.NameBaseline + 17 + rise) * s), 48 * s, 4 * s, Faded(colour, name));
            Put(ink, Italic(ink, KaraokeNightStats.TonightLine(singer.Tonight), 30, s), x, KaraokeNightStatsLayout.TonightBaseline, s, White(0.75), name, rise);
            // The best, counting up (or rolling on from the last figure), then "BEST".
            var value = (double)singer.Best;
            if (motion.Age is not null && !motion.Reduced)
            {
                if (changing) value = was!.Best + (singer.Best - was.Best) * KaraokeEasing.EaseOut(change / KaraokeStatsTimeline.Recount);
                else value *= motion.Progress(KaraokeStatsTimeline.CountUp.Start, KaraokeStatsTimeline.CountUp.Duration);
            }
            var bestWidth = Figures(ink, singer.Best.ToString(CultureInfo.InvariantCulture), KaraokeNightStatsLayout.BestSize, s, FontWeight.Thin).Width;
            var figure = motion.Age is { } age && !motion.Reduced
                ? Math.Clamp((age - KaraokeStatsTimeline.CountUp.Start) / 0.2, 0, 1)
                : motion.Progress(0, 0);
            var valueWidth = Figures(ink, ((int)Math.Floor(value)).ToString(CultureInfo.InvariantCulture), KaraokeNightStatsLayout.BestSize, s, FontWeight.Thin).Width;
            Rolling(ink, value, KaraokeNightStatsLayout.BestSize, FontWeight.Thin, x + bestWidth - valueWidth, KaraokeNightStatsLayout.BestBaseline, s, figure);
            var best = motion.Progress(KaraokeStatsTimeline.Best.Start, KaraokeStatsTimeline.Best.Duration, settle: true);
            Put(ink, Caps(ink, "Best", 30, s, FontWeight.Black, 0.06), x + bestWidth + 14 * s, KaraokeNightStatsLayout.BestBaseline, s, White(1), best,
                -motion.Rise(best, KaraokeStatsTimeline.BestDrop));
            // "— New  UP FROM 97", or when the best was set.
            var newRule = motion.Progress(KaraokeStatsTimeline.NewRule.Start, KaraokeStatsTimeline.NewRule.Duration);
            var newText = motion.Progress(KaraokeStatsTimeline.NewText.Start, KaraokeStatsTimeline.NewText.Duration);
            if (changing && singer.UpFrom != was!.UpFrom)
            {
                newRule = KaraokeEasing.EaseOut((change - KaraokeStatsTimeline.NewAgain) / KaraokeStatsTimeline.NewAgainDuration);
                newText = newRule;
            }
            var accentBaseline = KaraokeNightStatsLayout.AccentBaseline;
            if (singer.UpFrom is { } from)
            {
                ink.FillRect(x, (float)((accentBaseline - 10) * s), (float)(40 * s * newRule), 2 * s, Accent);
                var newWidth = Put(ink, Italic(ink, "New", 32, s), x + 52 * s, accentBaseline, s, Accent, newText);
                Put(ink, Caps(ink, $"Up from {from}", 22, s, FontWeight.Medium), x + 52 * s + newWidth + 12 * s, accentBaseline - 1, s, White(1), newText);
            }
            else
            {
                var set = singer.BestTonight ? "Set tonight" : $"Set {KaraokeNightStats.ShortDay(singer.BestDate, culture, zone)}";
                Put(ink, Caps(ink, set, 22, s, FontWeight.Regular), x, accentBaseline - 1, s, White(0.6), newText);
            }
            // Average, Songs, Range tonight, with leader dots.
            var rowWidth = (float)(Math.Min(KaraokeNightStatsLayout.LeaderWidth, width / k) * s);
            (string Label, string Value, double Size)[] rows =
            [
                ("Average", singer.Average.ToString(CultureInfo.InvariantCulture), 42),
                ("Songs", singer.Songs.ToString(CultureInfo.InvariantCulture), 42),
                ("Range tonight", singer.Range?.Text ?? "—", 38),
            ];
            for (var i = 0; i < rows.Length; i++)
            {
                var start = KaraokeStatsTimeline.RowsStart + delay + i * KaraokeStatsTimeline.RowStagger;
                var p = motion.Progress(start, KaraokeStatsTimeline.Row, settle: true);
                var dy = motion.Rise(p, KaraokeStatsTimeline.RowRise);
                var baseline = KaraokeNightStatsLayout.Rows[i];
                var labelWidth = Put(ink, Caps(ink, rows[i].Label, 22, s, FontWeight.Medium), x, baseline, s, White(0.75), p, dy);
                var shownWidth = Put(ink, Figures(ink, rows[i].Value, rows[i].Size, s, FontWeight.Light), x + rowWidth, baseline + 4, s, White(1), p, dy, Anchor.Trailing);
                Leader(ink, x + labelWidth + 12 * s, x + rowWidth - shownWidth - 12 * s, baseline - 4, s,
                       motion.Progress(start + KaraokeStatsTimeline.LeaderDelay, KaraokeStatsTimeline.Leader), p, dy);
            }
            // The range on the shared scale.
            var presence = motion.Progress(KaraokeStatsTimeline.RowsStart + delay + 2 * KaraokeStatsTimeline.RowStagger, KaraokeStatsTimeline.Row, settle: true);
            var grow = motion.Progress(KaraokeStatsTimeline.Span.Start + delay, KaraokeStatsTimeline.Span.Duration, settle: true);
            var range = singer.Range;
            if (changing && was!.Range is { } old && singer.Range is { } now)
            {
                var t = Easing.Settle(change, KaraokeStatsTimeline.SpanMove);
                range = new KaraokeNoteRange((int)Math.Round(old.Low + (now.Low - old.Low) * t, MidpointRounding.AwayFromZero),
                                             (int)Math.Round(old.High + (now.High - old.High) * t, MidpointRounding.AwayFromZero));
                grow = 1;
            }
            Range(ink, range, state.Stats.Scale, colour, x, rowWidth, s, grow, presence);
        }
        finally
        {
            ink.Transform = saved;
        }
    }

    /// <summary>The shared scale: a hairline with octave ticks and their names, and the singer's span in their colour with white-ringed ends.</summary>
    private static void Range(KaraokeOverlayInk ink, KaraokeNoteRange? range, KaraokeNoteRange scale, Vector4 colour, float x, float width, float s,
                              double grow, double opacity)
    {
        if (!(opacity > 0.002)) return;
        ink.Layered(opacity, () =>
        {
            var y = (float)(KaraokeNightStatsLayout.RangeY * s);
            var span = Math.Max(1, scale.High - scale.Low);
            float Px(double note) => x + (float)((note - scale.Low) / span) * width;
            ink.Line(new Vector2(x, y), new Vector2(x + width, y), White(0.3), Math.Max(1, s), round: false);
            for (var note = scale.Low; note <= scale.High; note += 12)
            {
                ink.Line(new Vector2(Px(note), y - 7 * s), new Vector2(Px(note), y + 7 * s), White(0.5), Math.Max(1, s), round: false);
                Put(ink, Caps(ink, KaraokeNoteName.Name(note), 22, s, FontWeight.Regular, 0.06), Px(note), KaraokeNightStatsLayout.RangeLabels, s, White(0.55),
                    anchor: Anchor.Centre);
            }
            if (range is not { } r || !(grow > 0.001)) return;
            var a = Px(r.Low);
            var b = a + (Px(r.High) - a) * (float)Math.Min(1, grow);
            if (!(b > a + 0.5f)) return;
            ink.FillRounded(a, y - 4 * s, b - a, 8 * s, 4 * s, colour);
            foreach (var end in (float[])[a, b])
            {
                ink.FillDisc(new Vector2(end, y), 5 * s, White(1));
                ink.FillDisc(new Vector2(end, y), 3 * s, colour);
            }
        });
    }

    // ---- The live strip ----

    public static void Strip(KaraokeOverlayInk ink, KaraokeStripState state, float w, float h, bool reduced)
    {
        if (!(state.Opacity > 0.002)) return;
        var s = h / 1080;
        var saved = ink.Transform;
        var based = Matrix3x2.CreateTranslation((float)(state.Offset * s), 0) * saved;
        try
        {
            ink.Layered(state.Opacity, () => StripContent(ink, state, w, h, s, based, reduced));
        }
        finally
        {
            ink.Transform = saved;
        }
    }

    private static void StripContent(KaraokeOverlayInk ink, KaraokeStripState state, float w, float h, float s, Matrix3x2 based, bool reduced)
    {
        var board = state.Board;
        var time = state.Time;
        // The song time the voices are drawn up to: a little behind now, so the notes drawn next have always come
        // already (KaraokeVoiceLag). Their place along the strip stays their own.
        var voiceTime = time - board.Lag;
        var mics = board.Mics.Select(mic => mic with
        {
            State = mic.State with { Trail = KaraokeSteadyTrail.Cut(KaraokeSteadyTrail.Steady(mic.State.Trail), voiceTime) },
        }).ToList();
        var (rx, ry, rw, rh) = KaraokeStripLayout.Rect(w, h);
        var minX = (float)rx;
        var minY = (float)ry;
        var maxY = (float)(ry + rh);
        var midY = (minY + maxY) / 2;
        var k = (float)Math.Tan(KaraokeStripLayout.Lean * Math.PI / 180);
        var leaned = new Matrix3x2(1, 0, -k, 1, k * maxY, 0) * based;
        var span = KaraokeViewFollow.Span;
        var centre = board.View.CentreAt(voiceTime);
        var lane = (float)(rh / span);
        var gutter = (float)(h * KaraokeStripLayout.Gutter);
        var plotLeft = minX + gutter;
        // With the notes ahead known, "now" moves towards the middle at the same speed.
        var guided = board.Guide is not null;
        var nowX = minX + (float)KaraokeStripLayout.X(time, time, rw, gutter, guided);
        var line = Math.Max(2, (float)(h * KaraokeStripLayout.Line));
        float Y(double midi) => midY - (float)(midi - centre) * lane;
        float X(double t) => minX + (float)KaraokeStripLayout.X(t, time, rw, gutter, guided);
        Vector2 Place(Vector2 p) => new(p.X + (maxY - p.Y) * k, p.Y);
        var lowNote = (int)Math.Floor(centre - span / 2);
        var highNote = (int)Math.Ceiling(centre + span / 2);

        // Lanes: the sharps' rows a shade darker, a hairline between rows, a firmer one under each C.
        ink.Transform = leaned;
        ink.Dc.PushAxisAlignedClip(new Vortice.RawRectF(minX, minY, minX + (float)rw, maxY), Vortice.Direct2D1.AntialiasMode.PerPrimitive);
        try
        {
            for (var note = lowNote; note <= highNote; note++)
            {
                var top = Y(note) - lane / 2;
                if (KaraokeNoteName.IsSharp(note)) ink.FillRect(minX, top, (float)rw, lane, new Vector4(0, 0, 0, 0.07f));
                var isC = KaraokeNoteName.PitchClass(note) == 0;
                var ruleY = top + lane;
                ink.Line(new Vector2(minX, ruleY), new Vector2(minX + (float)rw, ruleY), Faded(Edge, isC ? 0.45 : 0.16), isC ? 2.4f : 1.4f, round: false);
                ink.Line(new Vector2(minX, ruleY), new Vector2(minX + (float)rw, ruleY), White(isC ? 0.42 : 0.10), isC ? 1.2f : 0.7f, round: false);
            }
            foreach (var edgeY in (float[])[minY, maxY])
            {
                ink.HorizontalGradient(minX, edgeY - 0.75f, (float)rw / 2, 1.5f, White(0), White(0.55));
                ink.HorizontalGradient(minX + (float)rw / 2, edgeY - 0.75f, (float)rw / 2, 1.5f, White(0.55), White(0));
            }
        }
        finally
        {
            ink.Dc.PopAxisAlignedClip();
        }

        // Note names in the gutter: C, E and G large, the rest small and faint (upright, at their leaned place).
        ink.Transform = based;
        var labelSize = Math.Min(lane * 0.92f, h * 0.024f);
        for (var note = lowNote; note <= highNote; note++)
        {
            var cy = Y(note);
            if (!(cy > minY + lane * 0.3f) || !(cy < maxY - lane * 0.3f)) continue;
            var pc = KaraokeNoteName.PitchClass(note);
            var big = pc is 0 or 4 or 7;
            var weight = pc == 0 ? FontWeight.Heavy : big ? FontWeight.Bold : FontWeight.Medium;
            var opacity = big ? 1 : KaraokeNoteName.IsSharp(note) ? 0.5 : 0.64;
            var text = ink.Set(NoteLabel(note), OverlayFace.Rounded, Math.Max(8, labelSize * (big ? 1 : 0.62f)), weight);
            var at = Place(new Vector2(minX + 4, cy));
            ink.Draw(text, at.X + 0.6f, at.Y + text.Ascent * 0.36f + 0.6f, new Vector4(0, 0, 0, 0.6f));
            ink.Draw(text, at.X, at.Y + text.Ascent * 0.36f, White(opacity));
        }

        // The song's notes known ahead as pale bars, or else its melody as heard, faint white; then each mic's trail;
        // the "now" line.
        ink.Transform = leaned;
        ink.Dc.PushAxisAlignedClip(new Vortice.RawRectF(plotLeft, minY - 1, minX + (float)rw, maxY + 1), Vortice.Direct2D1.AntialiasMode.PerPrimitive);
        try
        {
            if (board.Guide is { } guide) Guide(ink, guide, time, lane, Y, X);
            else Reference(ink, board, time, line, Y, X);
            foreach (var mic in mics) Trail(ink, mic, voiceTime, lane, line, Y, X);
        }
        finally
        {
            ink.Dc.PopAxisAlignedClip();
        }
        var nowTop = new Vector2(nowX, minY - lane * 0.3f);
        var nowFoot = new Vector2(nowX, maxY + lane * 0.3f);
        ink.Line(nowTop, nowFoot, Faded(Edge, 0.8), line * 0.5f * 2.6f);
        ink.Line(nowTop, nowFoot, White(0.9 * 0.8), line * 0.5f);

        Heads(ink, mics, voiceTime, minY, maxY, lane, line, X(voiceTime), h, s, centre, span, Y, Place, leaned, based, reduced,
              guided ? h * (float)KaraokeStripLayout.GuidedNoteLift : 0);
    }

    private static string NoteLabel(int note) =>
        "CCDDEFFGGAAB"[KaraokeNoteName.PitchClass(note)] + (KaraokeNoteName.IsSharp(note) ? "♯" : "") + KaraokeNoteName.Octave(note).ToString(CultureInfo.InvariantCulture);

    /// <summary>The notes known ahead: pale bars on their lanes, dimmer once past "now" (a note being sung is split there).</summary>
    private static void Guide(KaraokeOverlayInk ink, IReadOnlyList<KaraokeTuneNote> notes, double time, float lane, Func<double, float> y, Func<double, float> x)
    {
        var height = lane * (float)KaraokeStripLayout.BarShare;
        var now = x(time);
        foreach (var note in notes)
        {
            var left = x(note.Start);
            var width = Math.Max(height * 0.6f, x(note.End) - left - 1);
            var top = y(Math.Round(note.Midi, MidpointRounding.AwayFromZero)) - height / 2;
            var radius = Math.Min(height, width) / 2;
            if (left + width <= now || left >= now)
            {
                ink.FillRounded(left, top, width, height, radius, White(left >= now ? KaraokeStripLayout.GuideAhead : KaraokeStripLayout.GuidePast));
                continue;
            }
            // The note being sung, split at "now": each half through a mask that leans with the strip, so the cut runs
            // along the "now" line.
            foreach (var past in (bool[])[true, false])
            {
                var half = past ? new Vortice.RawRectF(left - 1, top - 1, now, top + height + 1)
                    : new Vortice.RawRectF(now, top - 1, left + width + 1, top + height + 1);
                using var factory = ink.Dc.Factory;
                using var mask = factory.CreateRectangleGeometry(half);
                var parameters = new Vortice.Direct2D1.LayerParameters1
                {
                    ContentBounds = half, GeometricMask = mask, MaskAntialiasMode = Vortice.Direct2D1.AntialiasMode.PerPrimitive,
                    MaskTransform = Matrix3x2.Identity, Opacity = 1, LayerOptions = Vortice.Direct2D1.LayerOptions1.None,
                };
                ink.Dc.PushLayer(ref parameters, null);
                try
                {
                    ink.FillRounded(left, top, width, height, radius, White(past ? KaraokeStripLayout.GuidePast : KaraokeStripLayout.GuideAhead));
                }
                finally
                {
                    ink.Dc.PopLayer();
                }
            }
        }
    }

    private static void Reference(KaraokeOverlayInk ink, KaraokeLiveBoard board, double time, float line, Func<double, float> y, Func<double, float> x)
    {
        var points = board.Reference.Where(p => p.Time >= time - KaraokeStripLayout.Seconds - 0.2 && p.Time <= time).ToList();
        if (points.Count < 2) return;
        var width = Math.Max(1.5f, line * (float)KaraokeStripLayout.ReferenceWidth);
        for (var i = 1; i < points.Count; i++)
        {
            var a = points[i - 1];
            var b = points[i];
            if (b.Time - a.Time > KaraokeStripLayout.ReferenceGap || KaraokeSteadyTrail.Leaps(a.Midi, b.Midi)) continue;
            var strength = KaraokeStripLayout.ReferenceOpacity * Math.Clamp((a.Confidence + b.Confidence) / 2, 0, 1);
            if (strength > 0.01) ink.Line(new Vector2(x(a.Time), y(a.Midi)), new Vector2(x(b.Time), y(b.Midi)), White(strength), width);
        }
    }

    /// <summary>
    /// One mic: its held notes as bars, a thin line for the rest, the part being sung glowing; all in its colour.
    /// <paramref name="voiceTime"/> is the time the voices are drawn up to.
    /// </summary>
    private static void Trail(KaraokeOverlayInk ink, KaraokeMicLive mic, double voiceTime, float lane, float line, Func<double, float> y, Func<double, float> x)
    {
        var trail = mic.State.Trail;
        if (trail.Count < 2) return;
        var colour = Colour(KaraokeMicSwatch.Colour(mic.Index));
        var bars = KaraokeHeldNotes.Bars(trail);
        var inBar = new bool[trail.Count];
        foreach (var bar in bars)
            for (var i = bar.First; i <= bar.Last; i++) inBar[i] = true;
        var thin = new List<List<Vector2>>();
        var fresh = new List<List<Vector2>>();
        List<Vector2>? run = null, freshRun = null;
        for (var i = 0; i < trail.Count; i++)
        {
            if (trail[i].Midi is not { } m)
            {
                run = null;
                freshRun = null;
                continue;
            }
            // A leap is two notes: never a line up or down the lanes between them.
            var leapt = i > 0 && trail[i - 1].Midi is { } before && KaraokeSteadyTrail.Leaps(before, m);
            if (leapt)
            {
                run = null;
                freshRun = null;
            }
            var p = new Vector2(x(trail[i].Time), y(m));
            var isFresh = voiceTime - trail[i].Time < KaraokeStripLayout.Fresh;
            if (inBar[i])
            {
                if (run is not null)
                {
                    run.Add(p);
                    if (isFresh) freshRun?.Add(p);
                }
                run = null;
                freshRun = null;
                continue;
            }
            if (run is null)
            {
                run = [];
                if (i > 0 && !leapt && inBar[i - 1] && trail[i - 1].Midi is { } previous) run.Add(new Vector2(x(trail[i - 1].Time), y(previous)));
                run.Add(p);
                thin.Add(run);
                freshRun = [p];
                fresh.Add(freshRun);
            }
            else
            {
                run.Add(p);
                if (isFresh) freshRun!.Add(p);
                else
                {
                    freshRun = [p];
                    fresh.Add(freshRun);
                }
            }
        }
        var thinWidth = Math.Max(1.5f, line * 0.62f);
        var height = lane * (float)KaraokeStripLayout.BarShare;
        foreach (var bar in bars)
        {
            var end = Math.Min(bar.End, voiceTime);
            var left = x(bar.Start);
            var top = y(bar.Lane) - height / 2;
            var width = Math.Max(height, x(end) - left);
            var isFresh = voiceTime - end < KaraokeStripLayout.Fresh;
            ink.FillRounded(left, top + line * 0.3f, width, height, height / 2, new Vector4(0, 0, 0, 0.25f));
            ink.FillRounded(left, top, width, height, height / 2, isFresh ? White(1) : Edge);
            var inset = line * 0.55f;
            if (isFresh)
            {
                ink.FillRounded(left - line, top - line, width + 2 * line, height + 2 * line, height / 2 + line, Faded(colour, 0.35));
                ink.FillRounded(left + inset, top + inset, width - 2 * inset, height - 2 * inset, (height - 2 * inset) / 2, colour);
            }
            else
            {
                ink.FillRounded(left + inset, top + inset, width - 2 * inset, height - 2 * inset, (height - 2 * inset) / 2, colour);
                ink.StrokeRounded(left + inset, top + inset, width - 2 * inset, height - 2 * inset, (height - 2 * inset) / 2, White(0.75), 1);
            }
        }
        ink.Polyline(thin, Edge, thinWidth * 2.6f);
        ink.Polyline(thin, colour, thinWidth);
        ink.Polyline(fresh, Faded(colour, 0.35), line * 2.4f * 1.6f);
        ink.Polyline(fresh, colour, thinWidth * 1.3f);
    }

    /// <summary>
    /// Heads just behind "now" (at <paramref name="voiceTime"/>, where the lines end), with their note; chevrons for
    /// voices outside; one mic's pop-ups.
    /// </summary>
    private static void Heads(KaraokeOverlayInk ink, IReadOnlyList<KaraokeMicLive> mics, double voiceTime, float minY, float maxY, float lane, float line,
                              float nowX, float h, float s, double centre, double span, Func<double, float> y, Func<Vector2, Vector2> place,
                              Matrix3x2 leaned, Matrix3x2 based, bool reduced, float noteLift)
    {
        var low = centre - span / 2;
        var high = centre + span / 2;
        var placed = new List<float>();
        foreach (var mic in mics)
        {
            var colour = Colour(KaraokeMicSwatch.Colour(mic.Index));
            var state = mic.State;
            KaraokeLivePoint? recent = null;
            for (var i = state.Trail.Count - 1; i >= 0; i--)
                if (state.Trail[i].Midi is not null && voiceTime - state.Trail[i].Time < 0.3) { recent = state.Trail[i]; break; }
            var head = recent?.Midi;
            var voiced = recent is { } r0 && voiceTime - r0.Time < 0.05;
            var (outside, back) = KaraokeStripLayout.Outside(state.Trail, low, high, voiceTime);
            var chevron = KaraokeStripTimeline.Chevron(outside, back, reduced);
            double? chevronNote = outside is not null ? head : state.Trail.LastOrDefault(p => p.Midi is { } m && (m > high || m < low)).Midi;
            if (chevron > 0.002 && chevronNote is { } note)
                Chevron(ink, minY, maxY, lane, nowX, h, note > centre, note, colour, chevron, place, leaned, based);
            if (head is { } outOf && (outOf > high || outOf < low)) continue;
            var headY = RestingY(state.Trail, minY, maxY, y);
            var entered = KaraokeStripLayout.Entered(state.Trail) is { } began ? voiceTime - began : (double?)null;
            var scale = (float)KaraokeStripTimeline.PopScale(entered, reduced);
            var r = line * (float)KaraokeStripLayout.Head * scale;
            ink.Transform = leaned;
            var at = new Vector2(nowX, headY);
            if (voiced)
            {
                ink.FillDisc(at, r + line, White(1));
                ink.FillDisc(at, r, colour);
            }
            else
            {
                ink.StrokeDisc(at, r, Edge, line * 2);
                ink.StrokeDisc(at, r, White(0.85), line);
            }
            if (head is not { } sung) continue;
            var noteY = headY;
            foreach (var other in placed)
                if (Math.Abs(other - noteY) < h * KaraokeStripLayout.NoteSpacing)
                    noteY = other + (noteY >= other ? 1 : -1) * h * (float)KaraokeStripLayout.NoteSpacing;
            placed.Add(noteY);
            ink.Transform = based;
            Tag(ink, KaraokeNoteName.Name(sung), colour, h * (float)KaraokeStripLayout.NoteSize,
                place(new Vector2(nowX + r + (float)(KaraokeStripLayout.NoteGap * s), noteY - noteLift)), Math.Min(1, scale));
        }
        // One mic: "Long tone" and "Vibrato" rise beside its head.
        if (mics.Count != 1) return;
        var only = mics[0];
        var lastY = only.State.Trail.LastOrDefault(p => p.Midi is not null && voiceTime - p.Time < 0.3).Midi is { } lm ? y(lm)
            : RestingY(only.State.Trail, minY, maxY, y);
        var due = only.State.Events.Where(e => voiceTime - e.Time >= 0 && voiceTime - e.Time < 1.8).ToList();
        ink.Transform = based;
        for (var n = 0; n < due.Count; n++)
        {
            var age = voiceTime - due[n].Time;
            var shown = reduced
                ? Easing.Smoothstep(age / KaraokeMotion.ReducedFade) * (1 - Easing.Smoothstep((age - 1.6) / 0.18))
                : Easing.Smoothstep(age / 0.18) * (1 - Easing.Smoothstep((age - 1.4) / 0.4));
            var rise = reduced ? 0 : (float)Easing.Smoothstep(age / 0.5) * h * 0.012f;
            var title = due[n].Kind == KaraokeTechnique.LongTone ? "Long tone" : "Vibrato";
            var p = place(new Vector2(nowX + h * (float)KaraokeStripLayout.PopupStep * (n + 1),
                                      lastY - h * (float)KaraokeStripLayout.PopupLift * (n + 1) - rise));
            var text = ink.Set(title, OverlayFace.Rounded, MathF.Round(h * (float)KaraokeStripLayout.PopupSize), FontWeight.Heavy);
            Edged(ink, text, p.X - text.Width / 2, p.Y, Colour(KaraokeMicSwatch.Colour(only.Index)), shown);
        }
    }

    private static float RestingY(IReadOnlyList<KaraokeLivePoint> trail, float minY, float maxY, Func<double, float> y) =>
        (float)KaraokeStripLayout.RestingY(trail, minY, maxY, midi => y(midi));

    private static void Chevron(KaraokeOverlayInk ink, float minY, float maxY, float lane, float nowX, float h, bool up, double note, Vector4 colour,
                                double opacity, Func<Vector2, Vector2> place, Matrix3x2 leaned, Matrix3x2 based)
    {
        var edgeY = up ? minY : maxY;
        var size = lane * 0.55f + 4;
        var tip = up ? size * 0.9f : -size * 0.9f;
        ink.Transform = leaned;
        ink.Layered(opacity, () =>
            ink.Polygon([new Vector2(nowX - size, edgeY + tip), new Vector2(nowX, edgeY), new Vector2(nowX + size, edgeY + tip)], colour, White(1), 1.5f));
        ink.Transform = based;
        Tag(ink, KaraokeNoteName.Name(note), colour, h * 0.022f, place(new Vector2(nowX + size + 8, edgeY + (up ? size * 0.5f : -size * 0.5f))), opacity);
    }

    /// <summary>A note in a heavy rounded face, in <paramref name="colour"/> with a white edge, vertically centred on <paramref name="at"/>.</summary>
    private static void Tag(KaraokeOverlayInk ink, string text, Vector4 colour, float size, Vector2 at, double opacity)
    {
        var set = ink.Set(text, OverlayFace.Rounded, Math.Max(8, MathF.Round(size)), FontWeight.Heavy);
        Edged(ink, set, at.X, at.Y + size * 0.36f, colour, opacity);
    }

    /// <summary>Type in a colour with a white edge (the mic's colour drawn exactly as picked) over a soft dark one.</summary>
    private static void Edged(KaraokeOverlayInk ink, OverlayText text, float x, float baseline, Vector4 colour, double opacity)
    {
        if (!(opacity > 0.002)) return;
        ink.Layered(opacity, () =>
        {
            var edge = Math.Max(1, text.Ascent * 0.08f);
            ink.Draw(text, x, baseline + edge, new Vector4(0, 0, 0, 0.45f));
            foreach (var (dx, dy) in (ReadOnlySpan<(float, float)>)[(-edge, 0), (edge, 0), (0, -edge), (0, edge), (-edge * 0.7f, -edge * 0.7f), (edge * 0.7f, edge * 0.7f), (-edge * 0.7f, edge * 0.7f), (edge * 0.7f, -edge * 0.7f)])
                ink.Draw(text, x + dx, baseline + dy, White(1));
            ink.Draw(text, x, baseline, colour);
        });
    }
}
