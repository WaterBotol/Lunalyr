// How a video playing in a browser is read as a song: the Mac's System Now Playing reading of browser videos (Test Build
// 179, from the Mac's 29 Nov handoff notes; the Mac commit is not yet available). The word list, the separators and the
// channel suffixes are the notes' own. Windows only: a browser session that reports an album is left as it reports (see
// Normalize).

namespace Lunalyr.Core.NowPlaying;

/// <summary>
/// A browser video's title read as "Artist - Title", with the notes a video title carries dropped: bracketed notes
/// ("(Official Video)", "[Karaoke]"), anything after " | ", a trailing "karaoke version" / "instrumental version" /
/// "off vocal", and the channel's " - Topic" or "VEVO".
/// </summary>
public static class BrowserMediaTitle
{
    /// <summary>The separators between artist and title. The one that comes first in the title is used.</summary>
    public static IReadOnlyList<string> Separators { get; } = [" - ", " – ", " — "];

    /// <summary>A bracketed note is dropped when it holds any of these, as whole words (case ignored).</summary>
    public static IReadOnlyList<string> NoteWords { get; } =
    [
        "karaoke", "instrumental", "inst.", "off vocal", "lyrics", "lyric", "official", "video", "audio", "mv", "m/v",
        "sing along", "backing track", "hd", "4k", "visualizer", "visualiser",
    ];

    /// <summary>Trailing phrases dropped from a title (each optionally followed by "version"), as whole words.</summary>
    private static readonly string[] TrailingPhrases = ["karaoke version", "instrumental version", "karaoke", "instrumental", "off vocal"];

    private static readonly (char Open, char Close)[] Brackets = [('(', ')'), ('[', ']'), ('【', '】'), ('（', '）')];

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
    /// A browser video's title and channel read as (artist, title). The title is cut at " | "; when it then holds a
    /// separator (<see cref="Separators"/>) the left part replaces the channel. Bracketed notes and the trailing karaoke
    /// phrases are dropped, and the channel's " - Topic" or "VEVO". Each side falls back to what was reported when it
    /// would come out empty.
    /// </summary>
    public static (string Artist, string Title) Read(string title, string channel)
    {
        ArgumentNullException.ThrowIfNull(title);
        ArgumentNullException.ThrowIfNull(channel);
        var text = title.Trim();
        var pipe = text.IndexOf(" | ", StringComparison.Ordinal);
        if (pipe > 0) text = text[..pipe];

        var artist = channel.Trim();
        if (Split(text) is { } split)
        {
            artist = split.Left;
            text = split.Right;
        }

        var cleanTitle = DropTrailingPhrases(DropNotes(text));
        var cleanArtist = CleanChannel(DropNotes(artist));
        return (cleanArtist.Length > 0 ? cleanArtist : channel.Trim(), cleanTitle.Length > 0 ? cleanTitle : title.Trim());
    }

    /// <summary>"Artist - Title" split at the separator that comes first; null when there is none or a side is empty.</summary>
    public static (string Left, string Right)? Split(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        var at = -1;
        var length = 0;
        foreach (var separator in Separators)
        {
            var i = text.IndexOf(separator, StringComparison.Ordinal);
            if (i >= 0 && (at < 0 || i < at))
            {
                at = i;
                length = separator.Length;
            }
        }

        if (at <= 0) return null;
        var left = text[..at].Trim();
        var right = text[(at + length)..].Trim();
        return left.Length == 0 || right.Length == 0 ? null : (left, right);
    }

    /// <summary>Drops every bracketed note that holds one of <see cref="NoteWords"/>; other brackets stay.</summary>
    public static string DropNotes(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        var result = text;
        foreach (var (open, close) in Brackets)
        {
            var from = 0;
            while (from < result.Length)
            {
                var start = result.IndexOf(open, from);
                if (start < 0) break;
                var end = result.IndexOf(close, start + 1);
                if (end < 0) break;
                if (IsNote(result[(start + 1)..end]))
                {
                    result = result[..start].TrimEnd() + (end + 1 < result.Length ? " " + result[(end + 1)..].TrimStart() : "");
                    result = result.Trim();
                    from = Math.Max(0, start - 1);
                }
                else
                {
                    from = end + 1;
                }
            }
        }

        return Squeeze(result);
    }

    /// <summary>Whether a bracket's content is a video note (holds one of <see cref="NoteWords"/> as a whole word).</summary>
    public static bool IsNote(string content)
    {
        ArgumentNullException.ThrowIfNull(content);
        foreach (var word in NoteWords)
            if (FindWord(content, word, 0) >= 0) return true;
        return false;
    }

    /// <summary>Drops a trailing "karaoke (version)", "instrumental (version)" or "off vocal", with the separator before it.</summary>
    public static string DropTrailingPhrases(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        var result = text.TrimEnd();
        foreach (var phrase in TrailingPhrases)
        {
            if (result.Length <= phrase.Length || !result.EndsWith(phrase, StringComparison.OrdinalIgnoreCase)) continue;
            var start = result.Length - phrase.Length;
            if (char.IsLetterOrDigit(result[start - 1])) continue; // part of a longer word
            var kept = result[..start].TrimEnd(' ', '-', '–', '—', '/', '~', ':', '·');
            if (kept.Length > 0) return kept;
        }

        return result;
    }

    /// <summary>The channel without YouTube's " - Topic" or a trailing "VEVO" ("TaylorSwiftVEVO" → "TaylorSwift").</summary>
    public static string CleanChannel(string channel)
    {
        ArgumentNullException.ThrowIfNull(channel);
        var result = channel.Trim();
        if (result.EndsWith(" - Topic", StringComparison.OrdinalIgnoreCase)) result = result[..^" - Topic".Length].TrimEnd();
        if (result.Length > 4 && result.EndsWith("VEVO", StringComparison.OrdinalIgnoreCase)) result = result[..^4].TrimEnd();
        return result;
    }

    // The first whole-word occurrence of word in text at or after from, case ignored, or -1. A boundary is only asked of
    // a word's end that is a letter or digit, so "inst." and "m/v" match as written.
    private static int FindWord(string text, string word, int from)
    {
        while (from <= text.Length - word.Length)
        {
            var i = text.IndexOf(word, from, StringComparison.OrdinalIgnoreCase);
            if (i < 0) return -1;
            var end = i + word.Length;
            var startOk = !char.IsLetterOrDigit(word[0]) || i == 0 || !char.IsLetterOrDigit(text[i - 1]);
            var endOk = !char.IsLetterOrDigit(word[^1]) || end == text.Length || !char.IsLetterOrDigit(text[end]);
            if (startOk && endOk) return i;
            from = i + 1;
        }

        return -1;
    }

    private static string Squeeze(string text)
    {
        var trimmed = text.Trim();
        while (trimmed.Contains("  ", StringComparison.Ordinal)) trimmed = trimmed.Replace("  ", " ", StringComparison.Ordinal);
        return trimmed;
    }
}
