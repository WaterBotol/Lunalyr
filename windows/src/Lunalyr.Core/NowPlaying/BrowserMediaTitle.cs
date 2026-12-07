// How a video playing in a browser is read as a song: the Mac's System Now Playing reading of browser videos
// (SystemNowPlayingFilter.videoSong: Test Build 179's a0868de, with the five fixes of 26a72b7), its word list, dashes,
// bracket rule, trailing phrases, note joins and channel suffixes as the Mac's code has them. Windows only: a browser
// session that reports an album is left as it reports (see Normalize), and a side that would come out empty falls back
// to what was reported (the Mac's filter then drops the reading as not a song; Windows has no such filter for a session
// it follows).

using System.Text.RegularExpressions;

namespace Lunalyr.Core.NowPlaying;

/// <summary>
/// A browser video's title read as "Artist - Title", with the notes a video title carries dropped: bracketed notes
/// ("(Official Video)", "[Karaoke]", "［MV］"), anything after " | ", a trailing "karaoke version" / "instrumental
/// version" / "off vocal", whatever dash or slash a dropped note leaves behind, and the channel's " - Topic" or "VEVO".
/// </summary>
public static partial class BrowserMediaTitle
{
    /// <summary>
    /// The dashes between artist and title: whichever of them comes first in the title ends the artist (the Mac's
    /// 26a72b7). Artists rarely have a spaced dash in their name, while titles often do ("Song - Live"), so "A — B - C"
    /// is A's "B - C".
    /// </summary>
    public static IReadOnlyList<string> Separators { get; } = [" - ", " – ", " — "];

    /// <summary>A bracketed note is dropped when it holds any of these, as whole words (case ignored).</summary>
    public static IReadOnlyList<string> NoteWords { get; } =
    [
        "karaoke", "instrumental", "inst.", "off vocal", "lyrics", "lyric", "official", "video", "audio", "mv", "m/v",
        "sing along", "backing track", "hd", "4k", "visualizer", "visualiser",
    ];

    /// <summary>Trailing phrases dropped from a title, case ignored, the first that matches each time (the Mac's list and order).</summary>
    private static readonly string[] TrailingPhrases = [" karaoke version", " karaoke", " instrumental version", " instrumental", " off vocal"];

    /// <summary>
    /// What a dropped note can leave hanging at either end ("Song -", "Song /"): besides white space, the marks that join
    /// a note to a title (the Mac's <c>videoNoteJoins</c>). Not tildes, which Japanese titles wrap around words
    /// ("～English ver.～").
    /// </summary>
    private const string NoteJoins = "-–—/／|｜:：";

    /// <summary>The channel suffixes dropped, each in turn, as written (the Mac's).</summary>
    private static readonly string[] ChannelSuffixes = [" - Topic", "VEVO"];

    // A bracketed note, with the spaces before it: opened by ( [ 【 （ or ［ and closed by ) ] 】 ） or ］ (the Mac's pattern).
    [GeneratedRegex(@"\s*[\(\[【（［]([^\)\]】）］]*)[\)\]】）］]", RegexOptions.CultureInvariant)]
    private static partial Regex Bracketed();

    /// <summary>
    /// <paramref name="track"/> read as a song when it comes from a browser (<see cref="MediaSourceKind.Browser"/>) and
    /// reports no album; otherwise, or when the reading would leave the title or the artist empty, the track as
    /// reported. The album check is Windows' own: the Mac reads only videos from the system's Now Playing this way, while
    /// on Windows Spotify, YouTube Music or Apple Music in a browser tab are browser sessions too, and they report an
    /// album along with a real title (which may well hold " - ", as "Song - Remastered 2011").
    /// </summary>
    public static MediaTrackInfo Normalize(MediaTrackInfo track, MediaSourceKind source)
    {
        ArgumentNullException.ThrowIfNull(track);
        if (source != MediaSourceKind.Browser || !string.IsNullOrWhiteSpace(track.AlbumTitle)) return track;
        var (artist, title) = Read(track.Title, track.Artist);
        return artist == track.Artist && title == track.Title ? track : track with { Artist = artist, Title = title };
    }

    /// <summary>
    /// A browser video's title and channel read as (artist, title), as the Mac's <c>videoSong</c>, in order: the title is
    /// cut at " | "; its bracketed video notes are dropped wherever they are, the artist's side included, and with them
    /// any dash, slash, bar or colon left at either end; when it then holds a dash (<see cref="Separators"/>, the first
    /// in the title) with something before it, that part replaces the channel; a bare trailing karaoke phrase is dropped,
    /// again and again, with what joined it. The artist loses " - Topic" or "VEVO". Each side falls back to what was
    /// reported when it would come out empty.
    /// </summary>
    public static (string Artist, string Title) Read(string title, string channel)
    {
        ArgumentNullException.ThrowIfNull(title);
        ArgumentNullException.ThrowIfNull(channel);
        var name = title.Trim();
        var pipe = name.IndexOf(" | ", StringComparison.Ordinal);
        if (pipe >= 0) name = name[..pipe];
        name = DropNotes(name);

        var artist = channel.Trim();
        if (Split(name) is { } split)
        {
            artist = split.Left;
            name = split.Right;
        }

        var cleanTitle = DropTrailingPhrases(name).Trim();
        var cleanArtist = CleanChannel(artist).Trim();
        return (cleanArtist.Length > 0 ? cleanArtist : channel.Trim(), cleanTitle.Length > 0 ? cleanTitle : title.Trim());
    }

    /// <summary>
    /// "Artist - Title" split at whichever of <see cref="Separators"/> comes first in the text; null when it holds none,
    /// or nothing stands before it.
    /// </summary>
    public static (string Left, string Right)? Split(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        int at = -1, length = 0;
        foreach (var separator in Separators)
        {
            var found = text.IndexOf(separator, StringComparison.Ordinal);
            if (found >= 0 && (at < 0 || found < at)) (at, length) = (found, separator.Length);
        }
        if (at < 0) return null;
        var left = text[..at].Trim();
        return left.Length == 0 ? null : (left, text[(at + length)..]);
    }

    /// <summary>
    /// Drops every bracketed note that holds one of <see cref="NoteWords"/>, with the spaces before it, and then, if any
    /// was dropped, the dashes, slashes, bars and colons left at either end; other brackets stay.
    /// </summary>
    public static string DropNotes(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        var dropped = false;
        var kept = Bracketed().Replace(text, match =>
        {
            if (!IsNote(match.Groups[1].Value)) return match.Value;
            dropped = true;
            return "";
        });
        return dropped ? TrimJoins(kept) : text;
    }

    /// <summary>
    /// Whether a bracket's content is a video note: it holds one of <see cref="NoteWords"/> with no ASCII letter or digit
    /// right before or after it, once lowercased (the Mac's <c>(^|[^a-z0-9])word($|[^a-z0-9])</c>).
    /// </summary>
    public static bool IsNote(string content)
    {
        ArgumentNullException.ThrowIfNull(content);
        var inner = content.ToLowerInvariant();
        foreach (var word in NoteWords)
        {
            for (var i = inner.IndexOf(word, StringComparison.Ordinal); i >= 0; i = inner.IndexOf(word, i + 1, StringComparison.Ordinal))
            {
                var end = i + word.Length;
                if ((i == 0 || !IsAsciiAlphanumeric(inner[i - 1])) && (end == inner.Length || !IsAsciiAlphanumeric(inner[end])))
                    return true;
            }
        }

        return false;
    }

    /// <summary>
    /// Drops a trailing " karaoke version", " karaoke", " instrumental version", " instrumental" or " off vocal", case
    /// ignored, again and again (so "Song Instrumental - Karaoke" loses both), each time with the dash, slash, bar or
    /// colon it leaves at either end.
    /// </summary>
    public static string DropTrailingPhrases(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        var result = text;
        while (Array.Find(TrailingPhrases, phrase => result.EndsWith(phrase, StringComparison.OrdinalIgnoreCase)) is { } phrase)
            result = TrimJoins(result[..^phrase.Length]);
        return result;
    }

    /// <summary>
    /// The artist without YouTube's " - Topic" or a trailing "VEVO" ("TaylorSwiftVEVO" → "TaylorSwift"), as written and
    /// only when something is left.
    /// </summary>
    public static string CleanChannel(string channel)
    {
        ArgumentNullException.ThrowIfNull(channel);
        var result = channel;
        foreach (var suffix in ChannelSuffixes)
            if (result.Length > suffix.Length && result.EndsWith(suffix, StringComparison.Ordinal)) result = result[..^suffix.Length];
        return result.Trim();
    }

    /// <summary><paramref name="text"/> without white space and <see cref="NoteJoins"/> at either end.</summary>
    private static string TrimJoins(string text)
    {
        int start = 0, end = text.Length;
        while (start < end && IsJoin(text[start])) start++;
        while (end > start && IsJoin(text[end - 1])) end--;
        return text[start..end];
    }

    private static bool IsJoin(char c) => char.IsWhiteSpace(c) || NoteJoins.Contains(c);

    private static bool IsAsciiAlphanumeric(char c) => c is >= 'a' and <= 'z' or >= '0' and <= '9';
}
