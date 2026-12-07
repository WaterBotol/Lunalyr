// Karaoke's title (the Mac's KaraokeTitle.swift, 9787454 and 6d50ea5; Lunalyr's own lines): the song's title and
// artist as a card in the middle until the first line comes, a rule in the look's own colour drawn out under them; then
// (or throughout) a small "Title · Artist" in a top corner. Timing is Core's KaraokeTitle; drawn on the wallpaper only.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Motion;
using Lunalyr.Render.Compositions.Karaoke;

namespace Lunalyr.Render.Compositions;

/// <summary>What the karaoke title shows and where.</summary>
/// <param name="Title">The song's title (nothing is drawn without one).</param>
/// <param name="Artist">The song's artist, or empty.</param>
/// <param name="Mode">Card, corner, both or neither.</param>
/// <param name="Corner">Which top corner.</param>
/// <param name="TopInset">Room kept clear at the layer's top (none on Windows' wallpaper: the taskbar is at the foot).</param>
internal readonly record struct KaraokeTitleFrame(string Title, string Artist, KaraokeTitleMode Mode, KaraokeTitleCorner Corner, double TopInset = 0);

internal sealed partial class KaraokeStage
{
    /// <summary>The title card's dark border round its rule (the Mac's <c>unsungEdge</c>).</summary>
    private static readonly Vector4 RuleEdge = new(0.03f, 0.04f, 0.10f, 1);

    /// <summary>When the song's first line starts to appear (the card goes before it), or null for no lines.</summary>
    public double? FirstAppear => Schedule.Lines.Count > 0 ? Schedule.Lines[0].Appear : null;

    /// <summary>Draws the title card and corner title over the stage at <paramref name="time"/>, its rule in the frame's look's colour.</summary>
    public void DrawTitle(Vortice.Direct2D1.ID2D1DeviceContext dc, TextKit kit, in KaraokeFrame frame, in KaraokeTitleFrame title, double time)
    {
        if (string.IsNullOrWhiteSpace(title.Title)) return;
        _paint.Ensure(dc);
        _kit = kit;
        _fonts ??= new KaraokeFonts(kit.DWrite);
        _frame++;
        _time = time;
        _f = frame;
        var saved = dc.Transform;
        try
        {
            DrawTitleCard(title, KaraokeLooks.Drawn(frame.Look));
        }
        finally
        {
            dc.Transform = saved;
        }
        LetGo();
    }

    private void DrawTitleCard(in KaraokeTitleFrame title, KaraokeLook look)
    {
        var h = Height;
        var end = KaraokeTitle.CardEnd(FirstAppear, title.Mode);
        var card = KaraokeTitle.Card(_time, end);
        if (card > 0.002)
        {
            var lift = (1 - Easing.Smoothstep(_time / KaraokeTitle.Rise)) * h * KaraokeTitle.RiseShare;
            var big = Piece(PieceKind.Title, 0, 0, title.Title, [], Math.Max(12, Math.Round(h * KaraokeType.Size.Title, MidpointRounding.AwayFromZero)),
                            KaraokeType.Role.Lyric, 0, 1, false);
            var room = Width * KaraokeTitle.CardRoom;
            var baseline = h * KaraokeTitle.TitleBaseline + lift;
            if (big is not null)
            {
                var fit = Math.Min(1, room / Math.Max(big.Width, 1));
                _paint.Paint(big, At((Width - big.Width * fit) / 2, baseline), fit, card, big.Unwiped, Unsung, Unsung, KaraokeType.ShadowOpacity);
            }
            if (!string.IsNullOrWhiteSpace(title.Artist)
                && Piece(PieceKind.Title, 0, 1, title.Artist, [], Math.Max(10, Math.Round(h * KaraokeType.Size.Artist, MidpointRounding.AwayFromZero)),
                         KaraokeType.Role.Lyric, 0, 1, false) is { } small)
            {
                var fit = Math.Min(1, room / Math.Max(small.Width, 1));
                _paint.Paint(small, At((Width - small.Width * fit) / 2, baseline + h * KaraokeTitle.ArtistDrop), fit, card, small.Unwiped,
                             Unsung, Unsung, KaraokeType.ShadowOpacity);
            }
            // The rule, drawn out as the card arrives.
            var width = Width * KaraokeTitle.RuleShare * Easing.Smoothstep((_time - KaraokeTitle.RuleFrom) / KaraokeTitle.RuleSpan);
            var y = baseline + h * KaraokeTitle.RuleDrop;
            var thick = Math.Max(2, h * KaraokeTitle.RuleThickness);
            if (width > 1)
            {
                _paint.Transform = Matrix3x2.Identity;
                var accent = Accent(look);
                _paint.Layered(card, () =>
                {
                    var a = At(Width / 2 - width / 2 - 2, y - 2);
                    _paint.RoundedRect(new Vortice.RawRectF(a.X, a.Y, a.X + (float)(width + 4), a.Y + (float)(thick + 4)), 3, RuleEdge);
                    var b = At(Width / 2 - width / 2, y);
                    _paint.RoundedRect(new Vortice.RawRectF(b.X, b.Y, b.X + (float)width, b.Y + (float)thick), 2, accent);
                });
            }
        }
        var corner = KaraokeTitle.Corner(_time, end, title.Mode);
        if (!(corner > 0.002)) return;
        var cornerSize = Math.Max(10, Math.Round(h * KaraokeType.Size.Corner, MidpointRounding.AwayFromZero));
        if (Piece(PieceKind.Title, 1, 0, KaraokeTitle.CornerText(title.Title, title.Artist), [], cornerSize, KaraokeType.Role.Lyric, 0, 1, false)
            is not { } line)
            return;
        var side = Width * KaraokeTitle.CornerSide;
        var cornerFit = Math.Min(1, Width * KaraokeTitle.CornerRoom / Math.Max(line.Width, 1));
        var top = Math.Max(h * KaraokeTitle.CornerTop, title.TopInset + h * KaraokeType.Size.Corner + h * 0.012);
        var x = title.Corner == KaraokeTitleCorner.TopLeading ? side : Width - side - line.Width * cornerFit;
        _paint.Paint(line, At(x, top), cornerFit, corner * KaraokeTitle.CornerOpacity, line.Unwiped, Unsung, Unsung, KaraokeType.ShadowOpacity);
    }
}
