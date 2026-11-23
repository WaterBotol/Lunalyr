namespace Lunalyr.App.Player;

// Where the card's parts are (for the keyboard's focus and UI Automation). (The Mac's card also has search and the queue
// in its right-hand column; Windows has no player search: the owner removed it, 14 Nov 2026. The film button and align
// mode's parts went with the Mac's 7d536c0.)
internal sealed partial class CardPainter
{
    /// <summary>Where a part is, in DIPs, from the layout.</summary>
    public static RectF PartRect(CardPart part) => part switch
    {
        CardPart.Cover => CardLayout.CoverRect,
        CardPart.Previous => CardLayout.PreviousRect,
        CardPart.PlayPause => CardLayout.PlayRect,
        CardPart.Next => CardLayout.NextRect,
        CardPart.SeekBar => new RectF(CardLayout.ColumnLeft, CardLayout.SeekRowTop, CardLayout.ColumnWidth, CardLayout.BarBand),
        CardPart.TimeLabel => new RectF(CardLayout.TimesRect.Right - 64, CardLayout.TimesRect.Y, 64, CardLayout.TimesHeight),
        _ => default,
    };
}
