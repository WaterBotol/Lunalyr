// How a video playing in a browser is read as a song: the Mac's System Now Playing reading of browser videos (Test Build
// 179, SystemNowPlayingFilter.videoSong in the Mac's commit a0868de), its word list, separators, bracket rule, trailing
// phrases and channel suffixes as the Mac's code has them. Windows only: a browser session that reports an album is left
// as it reports (see Normalize), and a side that would come out empty falls back to what was reported (the Mac's
// filter then drops the reading as not a song; Windows has no such filter for a session it follows).

using System.Text.RegularExpressions;

namespace Lunalyr.Core.NowPlaying;

/// <summary>
/// A browser video's title read as "Artist - Title", with the notes a video title carries dropped: bracketed notes
/// ("(Official Video)", "[Karaoke]"), anything after " | ", a trailing "karaoke version" / "instrumental version" /
/// "off vocal", and the channel's " - Topic" or "VEVO".
/// </summary>
public static partial class BrowserMediaTitle
{
    /// <summary>
    /// The separators between artist and title, tried in this order: the first of them the title holds is used (the
    /// Mac's order, not the one that comes first in the title).
    /// </summary>
    public static IReadOnlyList<string> Separators { get; } = [" - ", " – ", " — "];

    /// <summary>A bracketed note is dropped when it holds any of these, as whole words (case ignored).</summary>
    public static IReadOnlyList<string> NoteWords { get; } =
    [
        "karaoke", "instrumental", "inst.", "off vocal", "lyrics", "lyric", "official", "video", "audio", "mv", "m/v",
        "sing along", "backing track", "hd", "4k", "visualizer", "visualiser",
    ];

    /// <summary>Trailing phrases dropped from a title, case ignored, each in turn (the Mac's list and order).</summary>
    private static readonly string[] TrailingPhrases = [" karaoke version", " karaoke", " instrumental version", " instrumental", " off vocal"];

    /// <summary>The channel suffixes dropped, each in turn, as written (the Mac's).</summary>
    private static readonly string[] ChannelSuffixes = [" - Topic", "VEVO"];

    // A bracketed note, with the spaces before it: opened by ( [ or 【 and closed by ) ] or 】 (the Mac's pattern).
    [GeneratedRegex(@"\s*[\(\[【]([^\)\]】]*)[\)\]】]", RegexOptions.CultureInvariant)]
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
    /// A browser video's title and channel read as (artist, title), as the Mac's <c>videoSong</c>: the title is cut at
    /// " | "; when it then holds a separator (<see cref="Separators"/>, in their order) with something before it, that
    /// part replaces the channel. The title's bracketed notes and trailing karaoke phrases are dropped, and the artist's
    /// " - Topic" or "VEVO". Each side falls back to what was reported when it would come out empty.
    /// </summary>
    public static (string Artist, string Title) Read(string title, string channel)
    {
        ArgumentNullException.ThrowIfNull(title);
        ArgumentNullException.ThrowIfNull(channel);
        var name = title.Trim();
        var pipe = name.IndexOf(" | ", StringComparison.Ordinal);
        if (pipe >= 0) name = name[..pipe];

        var artist = channel.Trim();
        if (Split(name) is { } split)
        {
            artist = split.Left;
            name = split.Right;
        }

        var cleanTitle = DropTrailingPhrases(DropNotes(name)).Trim();
        var cleanArtist = CleanChannel(artist).Trim();
        return (cleanArtist.Length > 0 ? cleanArtist : channel.Trim(), cleanTitle.Length > 0 ? cleanTitle : title.Trim());
    }

    /// <summary>
    /// "Artist - Title" split at the first of <see cref="Separators"/> the text holds (only that one is tried); null when
    /// it holds none, or nothing stands before it.
    /// </summary>
    public static (string Left, string Right)? Split(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        foreach (var separator in Separators)
        {
            var at = text.IndexOf(separator, StringComparison.Ordinal);
            if (at < 0) continue;
            var left = text[..at].Trim();
            return left.Length == 0 ? null : (left, text[(at + separator.Length)..]);
        }

        return null;
    }

    /// <summary>Drops every bracketed note that holds one of <see cref="NoteWords"/>, with the spaces before it; other brackets stay.</summary>
    public static string DropNotes(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        return Bracketed().Replace(text, match => IsNote(match.Groups[1].Value) ? "" : match.Value);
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
    /// ignored, each checked in that order (so "Song Instrumental Karaoke" loses both).
    /// </summary>
    public static string DropTrailingPhrases(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        var result = text;
        foreach (var phrase in TrailingPhrases)
            if (result.EndsWith(phrase, StringComparison.OrdinalIgnoreCase)) result = result[..^phrase.Length];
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

    private static bool IsAsciiAlphanumeric(char c) => c is >= 'a' and <= 'z' or >= '0' and <= '9';
}
