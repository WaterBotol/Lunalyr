// Where the chat screen's sidebar and header put their contents (the Mac's ChatSidebar and ChatHeader in
// ChatScreenView.swift, Test Builds 180–191: Lunalyr's own code, its SwiftUI stacks set out as fixed points), shared by
// the painter that draws them and the windows that take their clicks.

namespace Lunalyr.Core.Compositions;

/// <summary>What a point in the chat screen's chrome is over.</summary>
public enum ChatChromePart
{
    None,
    /// <summary>The sidebar's own button: hides it.</summary>
    HideSidebar,
    /// <summary>The header's button while the sidebar is hidden: shows it.</summary>
    ShowSidebar,
    Previous,
    PlayPause,
    Next,
    /// <summary>The seek bar: click or drag to seek.</summary>
    Seek,
    /// <summary>The header's full-screen button, last in its row (the Mac's Test Builds 192–203: ChatFullScreen).</summary>
    FullScreen,
}

/// <summary>
/// The chrome's contents in points, from the top-left corner of the sidebar or of the header. Windows has no queue or
/// search (the owner): the sidebar lists Recently played, with no search box; its rows show, they don't play.
/// </summary>
public static class ChatChromeGeometry
{
    // ---- Shared ----

    /// <summary>An icon button's square (the Mac's <c>ChatIconButton</c>: a 17 pt symbol in 30 × 30).</summary>
    public const double Button = 30;

    public const double IconSize = 17;

    /// <summary>The panels' fill, white at this level (the Mac's <c>Color(white: 0.05)</c>), and their divider's opacity.</summary>
    public const double PanelWhite = 0.05, DividerOpacity = 0.1;

    // ---- Sidebar ----

    /// <summary>The sidebar's padding and its title's type ("Recently played", 20 pt bold).</summary>
    public const double SidebarPadding = 18, SidebarTitleSize = 20;

    /// <summary>Where the list starts under the title row (the Mac's search box and played strip are gone).</summary>
    public const double ListTop = SidebarPadding + Button + 10;

    /// <summary>A conversation row: 68 pt tall, a 52 pt cover 16 pt in, its words 12 pt beyond.</summary>
    public const double RowHeight = 68, RowPadding = 16, RowCover = 52, RowGap = 12;

    /// <summary>A row's title (15 pt, semibold when it is the song playing) and its last line (13 pt).</summary>
    public const double RowTitleSize = 15, RowDetailSize = 13;

    /// <summary>The folded sidebar's covers: 48 pt, 12 pt apart, under its button.</summary>
    public const double CompactCover = 48, CompactGap = 12;

    /// <summary>The sidebar's hide button, at the end of its title row (or at the top of the folded sidebar).</summary>
    public static RectD HideButton(double width, bool compact) => compact
        ? new RectD((width - Button) / 2, SidebarPadding, Button, Button)
        : new RectD(width - SidebarPadding - Button, SidebarPadding - 4, Button, Button);

    /// <summary>The <paramref name="index"/>th row of the list (0: the song playing).</summary>
    public static RectD Row(double width, int index) => new(0, ListTop + index * RowHeight, width, RowHeight);

    /// <summary>The folded sidebar's <paramref name="index"/>th cover.</summary>
    public static RectD CompactCoverAt(double width, int index) =>
        new((width - CompactCover) / 2, SidebarPadding + Button + 14 + 6 + index * (CompactCover + CompactGap), CompactCover, CompactCover);

    // ---- Header ----

    /// <summary>The header's padding, the gap between its parts, and the player's buttons' gap.</summary>
    public const double HeaderPadding = 18, HeaderGap = 14, ControlGap = 18;

    /// <summary>The song's cover (54 pt, ringed while a song plays).</summary>
    public const double HeaderCover = 54;

    /// <summary>The song's name (17 pt semibold), its artist (13 pt) and the seek bar's clock (11 pt).</summary>
    public const double HeaderTitleSize = 17, HeaderArtistSize = 13, ClockSize = 11;

    /// <summary>The seek bar's track: 260 pt long, 3 pt thick, in a 14 pt band, with a 10 pt knob.</summary>
    public const double SeekWidth = 260, SeekThickness = 3, SeekBand = 14, SeekKnob = 10;

    /// <summary>
    /// The room each clock label takes beside the bar (Windows' own: the Mac sizes the label to its text; a fixed
    /// column keeps the bar still as the minutes tick over and lets the windows hit-test without measuring type).
    /// </summary>
    public const double ClockColumn = 34, ClockGap = 8;

    /// <summary>The header's show-sidebar button, first in the row while the sidebar is hidden.</summary>
    public static RectD ShowButton(double height) => new(HeaderPadding, (height - Button) / 2, Button, Button);

    /// <summary>The song's cover.</summary>
    public static RectD Cover(double height, bool sidebarHidden)
    {
        var x = HeaderPadding + (sidebarHidden ? Button + HeaderGap : 0);
        return new RectD(x, (height - HeaderCover) / 2, HeaderCover, HeaderCover);
    }

    /// <summary>Where the song's words start: right of its cover.</summary>
    public static double TextLeft(double height, bool sidebarHidden)
    {
        var cover = Cover(height, sidebarHidden);
        return cover.X + cover.Width + HeaderGap;
    }

    /// <summary>
    /// The previous, play/pause and next buttons, from the header's trailing padding, or left of the full-screen button
    /// when <paramref name="fullScreen"/> shows it (the header row's gap apart).
    /// </summary>
    public static RectD Control(double width, double height, ChatChromePart part, bool fullScreen = false)
    {
        var index = part switch { ChatChromePart.Previous => 0, ChatChromePart.PlayPause => 1, _ => 2 };
        var left = width - HeaderPadding - (fullScreen ? Button + HeaderGap : 0) - 3 * Button - 2 * ControlGap;
        return new RectD(left + index * (Button + ControlGap), (height - Button) / 2, Button, Button);
    }

    /// <summary>
    /// The full-screen button, last in the header's row (the Mac's <c>ChatIconButton</c> with
    /// <c>arrow.up.left.and.arrow.down.right</c>, or <c>arrow.down.right.and.arrow.up.left</c> while full screen).
    /// </summary>
    public static RectD FullScreenButton(double width, double height) =>
        new(width - HeaderPadding - Button, (height - Button) / 2, Button, Button);

    /// <summary>
    /// The words' block, centred in the header: the name's line, the artist's, then the seek bar 3 pt below (a line
    /// box is 1.25 times its type; the stack's spacing is 2 pt).
    /// </summary>
    public static (double Title, double Artist, double Seek) TextRows(double height, bool artist, bool seek)
    {
        double title = HeaderTitleSize * 1.25, art = artist ? 2 + HeaderArtistSize * 1.25 : 0, bar = seek ? 2 + 3 + SeekBand : 0;
        var top = (height - (title + art + bar)) / 2;
        return (top, top + title + 2, top + title + art + (seek ? 2 + 3 : 0));
    }

    /// <summary>The seek bar's track, its band <see cref="SeekBand"/> tall, after the elapsed clock's column.</summary>
    public static RectD SeekTrack(double height, bool sidebarHidden, bool artist)
    {
        var rows = TextRows(height, artist, seek: true);
        return new RectD(TextLeft(height, sidebarHidden) + ClockColumn + ClockGap, rows.Seek, SeekWidth, SeekBand);
    }

    /// <summary>How far along the bar <paramref name="x"/> is, 0…1.</summary>
    public static double SeekShare(RectD track, double x) =>
        track.Width <= 0 ? 0 : Math.Clamp((x - track.X) / track.Width, 0, 1);

    // ---- Hit-testing ----

    /// <summary>What the point (<paramref name="x"/>, <paramref name="y"/>) in the sidebar is over.</summary>
    public static ChatChromePart SidebarHit(double width, bool compact, double x, double y) =>
        Inside(HideButton(width, compact), x, y) ? ChatChromePart.HideSidebar : ChatChromePart.None;

    /// <summary>
    /// What the point in the header is over: <paramref name="sidebarHidden"/> puts the show button first;
    /// <paramref name="seek"/> (a song with a length) and <paramref name="artist"/> place the seek bar;
    /// <paramref name="fullScreen"/> shows the full-screen button.
    /// </summary>
    public static ChatChromePart HeaderHit(double width, double height, bool sidebarHidden, bool artist, bool seek, double x, double y,
        bool fullScreen = false)
    {
        if (sidebarHidden && Inside(ShowButton(height), x, y)) return ChatChromePart.ShowSidebar;
        if (fullScreen && Inside(FullScreenButton(width, height), x, y)) return ChatChromePart.FullScreen;
        foreach (var part in (ReadOnlySpan<ChatChromePart>)[ChatChromePart.Previous, ChatChromePart.PlayPause, ChatChromePart.Next])
            if (Inside(Control(width, height, part, fullScreen), x, y)) return part;
        if (seek)
        {
            // The band takes the click a little either side of the track, as a finger-wide target.
            var track = SeekTrack(height, sidebarHidden, artist);
            if (Inside(track with { X = track.X - 6, Width = track.Width + 12 }, x, y)) return ChatChromePart.Seek;
        }
        return ChatChromePart.None;
    }

    private static bool Inside(RectD r, double x, double y) => x >= r.X && x < r.X + r.Width && y >= r.Y && y < r.Y + r.Height;
}
