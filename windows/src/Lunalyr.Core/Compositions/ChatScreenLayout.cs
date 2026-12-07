// The chat screen's layout and words (the Mac's ChatScreen in ChatScreen.swift, Test Builds 180–191): Lunalyr's own
// code, ported as it is. On Windows the sidebar lists the songs Lunalyr showed recently (the owner, 7 Dec 2026: there is
// no queue to show as Up next, and no search or Play next).

using System.Text;
using Lunalyr.Core.Colour;

namespace Lunalyr.Core.Compositions;

/// <summary>
/// Where the chat screen's parts sit on a display (the Mac's <c>ChatScreen.Layout</c>), in points from the display's
/// top-left corner.
/// </summary>
/// <param name="Sidebar">Down the left, when shown.</param>
/// <param name="Header">Across the rest of the top: the song's cover, name and seek bar, and the player's buttons.</param>
/// <param name="Pane">Under the header: the chat, where the wallpaper's lyrics thread docks.</param>
/// <param name="Compact">The sidebar folded to covers.</param>
public readonly record struct ChatScreenParts(RectD? Sidebar, RectD Header, RectD Pane, bool Compact);

/// <summary>
/// The chat screen: the wallpaper laid out like a chat app's desktop screen, shown where the wallpaper's lyrics use the
/// Text messages layout. Recently played is the list of conversations down the left, the song playing is the
/// conversation open, with its cover and seek bar at the top, and the chat under it holds the lyrics' thread. It takes
/// the structure of a chat app only: no app's name, logo or icons.
/// </summary>
public static class ChatScreenLayout
{
    /// <summary>The header's height, points.</summary>
    public const double HeaderHeight = 96;

    /// <summary>The sidebar folds to covers below this display width, points.</summary>
    public const double CompactWidth = 900;

    public const double SidebarWidth = 320;
    public const double CompactSidebarWidth = 76;

    /// <summary>
    /// Where the parts sit on a display <paramref name="width"/> × <paramref name="height"/> points big, below
    /// <paramref name="top"/> (the Mac's menu bar; on Windows a taskbar along the top) and above
    /// <paramref name="bottom"/> (Windows' own: the taskbar along the foot, which the Mac's dock leaves to the sidebar
    /// and chat): the sidebar down the left (when shown), the header across the rest of the top, and the chat under it.
    /// </summary>
    public static ChatScreenParts Layout(double width, double height, double top, bool sidebarShown, double bottom = 0)
    {
        width = Math.Max(0, width);
        height = Math.Max(0, height);
        var compact = width < CompactWidth;
        var side = sidebarShown ? Math.Min(width, compact ? CompactSidebarWidth : SidebarWidth) : 0;
        top = Math.Max(0, Math.Min(top, height));
        var foot = Math.Max(top, height - Math.Max(0, bottom));
        RectD? sidebar = sidebarShown ? new RectD(0, top, side, foot - top) : null;
        var rest = Math.Max(0, width - side);
        var header = new RectD(side, top, rest, Math.Min(HeaderHeight, foot - top));
        var headerFoot = header.Y + header.Height;
        var pane = new RectD(side, headerFoot, rest, Math.Max(0, foot - headerFoot));
        return new ChatScreenParts(sidebar, header, pane, compact);
    }

    /// <summary>
    /// A part's rectangle in pixels (Windows' own, for the Mac's <c>ChatChromeController.frame(of:on:)</c>): the
    /// layout's points times <paramref name="scale"/>, from the display's top-left pixel
    /// (<paramref name="originX"/>, <paramref name="originY"/>), each edge rounded, so parts that meet in points meet in
    /// pixels.
    /// </summary>
    public static (int Left, int Top, int Right, int Bottom) Pixels(RectD rect, double scale, int originX = 0, int originY = 0) =>
        (originX + (int)Math.Round(rect.X * scale), originY + (int)Math.Round(rect.Y * scale),
         originX + (int)Math.Round((rect.X + rect.Width) * scale), originY + (int)Math.Round((rect.Y + rect.Height) * scale));

    /// <summary>The seek bar's label: m:ss (the Mac's <c>ChatScreen.clock</c>).</summary>
    public static string Clock(double seconds)
    {
        var s = double.IsFinite(seconds) ? (long)Math.Max(0, Math.Floor(seconds)) : 0;
        return $"{s / 60}:{s % 60:00}";
    }

    /// <summary>
    /// A stand-in cover's hue, 0…1, for a song with no artwork: picked from its title (FNV-1a over its UTF-8), so the
    /// same song keeps the same colours (the Mac's <c>ChatScreen.hue(for:)</c>, with its seed: the offset basis less its
    /// last digit, so a song keeps the colours it has on the Mac).
    /// </summary>
    public static double Hue(string text)
    {
        var hash = 1469598103934665603UL;
        foreach (var b in Encoding.UTF8.GetBytes(text ?? ""))
            hash = unchecked((hash ^ b) * 1099511628211UL);
        return hash % 360 / 360.0;
    }

    /// <summary>
    /// A conversation's last line for a song in Recently played: its artist, and how long ago it played
    /// (<paramref name="position"/> 0 is the song before the one playing). Windows' own, after the Mac's Up next wording
    /// ("Mara Quill · next", "· after 1 song").
    /// </summary>
    public static string PlayedDetail(string? artist, int position)
    {
        var when = position <= 0 ? "before this" : position == 1 ? "1 song before" : $"{position} songs before";
        return string.IsNullOrEmpty(artist) ? when : $"{artist} · {when}";
    }

    /// <summary>The song playing's last line: its line now, else its artist, "· now" (the Mac's <c>ChatNowRow</c>).</summary>
    public static string NowDetail(string? line, string? artist) =>
        !string.IsNullOrWhiteSpace(line) ? $"{line} · now" : $"{artist} · now";

    /// <summary>A stand-in cover's letter: the title's first, upper-cased, or ♪.</summary>
    public static string Initial(string? title)
    {
        if (string.IsNullOrEmpty(title)) return "♪";
        var e = System.Globalization.StringInfo.GetTextElementEnumerator(title);
        return e.MoveNext() ? e.GetTextElement().ToUpperInvariant() : "♪";
    }

    /// <summary>A square cover's corner radius for a cover <paramref name="size"/> big (the Mac's <c>ChatCover.corner</c>).</summary>
    public static double CoverCorner(double size) => size * 0.16;
}

/// <summary>A song in the chat screen's sidebar.</summary>
/// <param name="Cover">Its cover, kept small (<see cref="RecentlyPlayed.CoverSize"/>), or null for the stand-in.</param>
public sealed record ChatSong(string Title, string Artist, CoverArt? Cover = null);

/// <summary>
/// The songs Lunalyr showed recently, newest first (Windows' sidebar in place of the Mac's Up next): each song once, the
/// one playing left out until the next starts. Kept in memory for the session. Thread-safe.
/// </summary>
public sealed class RecentlyPlayed
{
    /// <summary>How many it keeps.</summary>
    public const int Capacity = 20;

    /// <summary>The longest side of a kept cover, pixels.</summary>
    public const int CoverSize = 128;

    private readonly object _gate = new();
    private readonly List<ChatSong> _songs = [];
    private ChatSong? _playing;

    /// <summary>The songs before the one playing, newest first.</summary>
    public IReadOnlyList<ChatSong> Songs
    {
        get { lock (_gate) return [.. _songs]; }
    }

    /// <summary>The song playing, as last shown.</summary>
    public ChatSong? Playing
    {
        get { lock (_gate) return _playing; }
    }

    /// <summary>
    /// <paramref name="song"/> is playing now: the one before moves to the top of the list (a song already listed moves
    /// up rather than showing twice). True when the list changed; the same song again changes nothing.
    /// </summary>
    public bool Play(ChatSong song)
    {
        ArgumentNullException.ThrowIfNull(song);
        lock (_gate)
        {
            if (_playing is { } same && Same(same, song)) return false;
            if (_playing is { } before)
            {
                _songs.RemoveAll(s => Same(s, before));
                _songs.Insert(0, before);
            }
            _songs.RemoveAll(s => Same(s, song));
            if (_songs.Count > Capacity) _songs.RemoveRange(Capacity, _songs.Count - Capacity);
            _playing = song;
            _source = song.Cover;
            return true;
        }
    }

    /// <summary>
    /// The song playing (<paramref name="title"/> by <paramref name="artist"/>) has <paramref name="cover"/> now: it is
    /// kept small, and goes down the list with the song. True when it changed.
    /// </summary>
    public bool Cover(string title, string artist, CoverArt? cover)
    {
        lock (_gate)
        {
            if (_playing is not { } playing || !Same(playing, new ChatSong(title, artist))) return false;
            if (cover is null || ReferenceEquals(_source, cover)) return false;
            _source = cover;
            _playing = playing with { Cover = Small(cover) };
            return true;
        }
    }

    // The cover the playing song's small copy was made from.
    private CoverArt? _source;

    private static bool Same(ChatSong a, ChatSong b) =>
        string.Equals(a.Title, b.Title, StringComparison.Ordinal) && string.Equals(a.Artist, b.Artist, StringComparison.Ordinal);

    /// <summary><paramref name="cover"/> at most <see cref="CoverSize"/> pixels a side (box-averaged), so twenty stay small.</summary>
    public static CoverArt Small(CoverArt cover)
    {
        ArgumentNullException.ThrowIfNull(cover);
        var longest = Math.Max(cover.Width, cover.Height);
        if (longest <= CoverSize) return cover;
        var w = Math.Max(1, (int)Math.Round(cover.Width * (double)CoverSize / longest));
        var h = Math.Max(1, (int)Math.Round(cover.Height * (double)CoverSize / longest));
        var pixels = new byte[w * h * 4];
        var source = cover.Pixels;
        for (var y = 0; y < h; y++)
        {
            int y0 = y * cover.Height / h, y1 = Math.Max(y0 + 1, (y + 1) * cover.Height / h);
            for (var x = 0; x < w; x++)
            {
                int x0 = x * cover.Width / w, x1 = Math.Max(x0 + 1, (x + 1) * cover.Width / w);
                int b = 0, g = 0, r = 0, a = 0, n = 0;
                for (var sy = y0; sy < y1; sy++)
                {
                    var row = sy * cover.Width * 4;
                    for (var sx = x0; sx < x1; sx++)
                    {
                        var i = row + sx * 4;
                        b += source[i];
                        g += source[i + 1];
                        r += source[i + 2];
                        a += source[i + 3];
                        n++;
                    }
                }
                var o = (y * w + x) * 4;
                pixels[o] = (byte)(b / n);
                pixels[o + 1] = (byte)(g / n);
                pixels[o + 2] = (byte)(r / n);
                pixels[o + 3] = (byte)(a / n);
            }
        }
        return new CoverArt(w, h, pixels);
    }
}
