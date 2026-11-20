// The official-video ranking, ported from the Mac's MusicVideoCore.swift (YouTubeSearchPage.officialVideos, channel(isOf:),
// lengthSeconds; Lunalyr's own code). Filled, as on the Mac, from YouTube's own results page (YouTubeSearchPage.cs), or
// from the YouTube Data API with the owner's key (YouTubeDataApi.cs) when that page isn't available or the owner prefers it.

using System.Globalization;
using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.MusicVideo;

/// <summary>One video in a search's results.</summary>
/// <param name="VerifiedArtist">
/// The channel carries YouTube's verified-artist badge (the music note), from the results page's <c>ownerBadges</c>. The
/// Data API has no field for it, so its results never carry it.
/// </param>
/// <param name="Duration">The video's length in seconds, when known.</param>
/// <param name="Views">YouTube-style view count ("12M views"), when known.</param>
/// <param name="Uploaded">How long ago it was uploaded ("3 years ago"), when known.</param>
/// <param name="ArtTrack">
/// An upload YouTube made from the recording, a still picture over the audio: its description starts "Provided to
/// YouTube by" (Windows' own, 20 Nov 2026: "Through the Night (밤편지)" on IU's own channel is one).
/// </param>
public sealed record YouTubeVideoResult(string VideoId, string Title, string Channel, bool VerifiedArtist = false,
    double? Duration = null, string? Views = null, string? Uploaded = null, bool ArtTrack = false)
{
    /// <summary>Whether a description is an art track's ("Provided to YouTube by …").</summary>
    public static bool IsArtTrackDescription(string? description) =>
        description is not null && description.TrimStart().StartsWith("Provided to YouTube by", StringComparison.OrdinalIgnoreCase);
}

public static class YouTubeSearch
{
    /// <summary>What the automatic lookup searches for: "&lt;artist&gt; &lt;title&gt; official music video".</summary>
    public static string Query(string title, string artist) => $"{artist} {title} official music video";

    /// <summary>An upload this close to the song's length plays it from its first second: no intro to guess.</summary>
    public const double LengthMatch = 2.0;

    /// <summary>
    /// Words in a title that mark an upload as something other than the video (whole words, any case): audio and art
    /// tracks, lyric and visualiser uploads, live, cover and edited versions. Allowed when the song's own title has them.
    /// </summary>
    public static readonly IReadOnlyList<string> ExcludedWords =
    [
        "lyric", "lyrics", "audio", "official audio", "audio only", "art track", "visualizer", "visualiser", "live", "cover",
        "karaoke", "instrumental", "reaction", "remix", "sped up", "slowed", "8d", "nightcore", "tutorial",
        // Windows' own (20 Nov 2026): a label's or the artist's teaser, making-of or dance practice titles the song like
        // its video ("[Teaser] IU(아이유) _ Through the Night(밤편지)", "【告白氣球 Love Confession】MV花絮 Making of").
        "teaser", "trailer", "making of", "behind the scenes", "practice", "choreography",
    ];

    /// <summary>
    /// Channels of labels and distributors that put out their artists' official videos, which the artist's own
    /// channel may not carry (Windows' own, 20 Nov 2026: IU's "Through the Night (밤편지)" video is on 1theK; her channel
    /// has the art track). Compared as <see cref="MusicVideoTitleMatch.Folded"/>, at the start of the channel's name. A
    /// label's upload counts only when its title names the artist (<see cref="MusicVideoTitleMatch.NamesArtist"/>):
    /// another of its artists may have a song of the same name.
    /// </summary>
    public static readonly IReadOnlyList<string> LabelChannels =
        ["1thek", "stonemusicentertainment", "hybelabels", "smtown", "jypentertainment"];

    /// <summary>
    /// Candidate official videos among <paramref name="results"/>, best first. Each must be this song
    /// (<see cref="MusicVideoTitleMatch"/>), come from the artist (the channel is the artist's own, a VEVO channel, or
    /// carries the verified-artist badge; never a "- Topic" channel), and not be a live, concert or fan upload, nor any of
    /// <see cref="ExcludedWords"/>. "Official music video" ranks above "official video", above "official" or "music video";
    /// ties keep YouTube's order. Given the song's length, a video named as one that lasts as long as the song comes first.
    /// </summary>
    public static IReadOnlyList<YouTubeVideoResult> OfficialVideos(IReadOnlyList<YouTubeVideoResult> results, string title,
        string artist, double? songDuration = null)
    {
        var song = LyricQuery.Normalize(title);
        var singers = MusicVideoTitleMatch.ArtistParts(artist);
        if (song.Length == 0 || singers.Count == 0) return [];
        var ranked = new List<(YouTubeVideoResult Result, int Score, bool SameLength, int Version, int Index)>();
        for (var index = 0; index < Math.Min(12, results.Count); index++)
        {
            var result = results[index];
            var name = LyricQuery.Normalize(result.Title);
            var channel = LyricQuery.Normalize(result.Channel);
            var channelKey = MusicVideoTitleMatch.Folded(result.Channel);
            // The song title, or its plain title ("Feel So Close" for "Feel So Close - Radio Edit"), which ranks after.
            if (MusicVideoTitleMatch.MatchedVersion(result.Title, title, artist) is not { } version) continue;
            if (channel.EndsWith(" topic", StringComparison.Ordinal) || result.ArtTrack) continue;
            var ownChannel = singers.Any(s => Channel(channelKey, s));
            var vevo = channelKey.EndsWith("vevo", StringComparison.Ordinal);
            var label = LabelChannels.Any(l => channelKey.StartsWith(l, StringComparison.Ordinal));
            if (!ownChannel && !vevo && !label && !result.VerifiedArtist) continue;
            if (label && !ownChannel && !vevo && !result.VerifiedArtist && !MusicVideoTitleMatch.NamesArtist(result.Title, artist)) continue;
            if (MusicVideoTitleMatch.IsLiveOrFanUpload(result.Title, title)) continue;
            if (ExcludedWords.Any(w => ContainsWords(name, w) && !ContainsWords(song, w))) continue;
            var score = 1;
            if (ContainsWords(name, "official music video")) score += 4;
            else if (ContainsWords(name, "official video")) score += 3;
            else if (ContainsWords(name, "official") || ContainsWords(name, "music video") || ContainsWords(name, "mv")) score += 1;
            var namedAsVideo = score > 1;
            if (vevo || ownChannel) score += 1;
            var sameLength = namedAsVideo && songDuration is > 0 && result.Duration is { } length
                && Math.Abs(length - songDuration.Value) <= LengthMatch;
            ranked.Add((result, score, sameLength, version, index));
        }
        ranked.Sort((a, b) =>
        {
            if (a.SameLength != b.SameLength) return a.SameLength ? -1 : 1;
            if (a.Version != b.Version) return a.Version.CompareTo(b.Version);
            return a.Score != b.Score ? b.Score.CompareTo(a.Score) : a.Index.CompareTo(b.Index);
        });
        return [.. ranked.Select(r => r.Result)];
    }

    /// <summary>
    /// A channel named after the artist: the name itself, or starting or ending with it ("WallowsOfficial", "Ayase /
    /// YOASOBI"). A short name inside another ("IU" in "Liquid Music") is not the artist's.
    /// </summary>
    public static bool Channel(string channelKey, string artist)
    {
        if (artist.Length == 0) return false;
        return channelKey == artist || channelKey.StartsWith(artist, StringComparison.Ordinal)
            || channelKey.EndsWith(artist, StringComparison.Ordinal)
            || (artist.Length >= 5 && channelKey.Contains(artist, StringComparison.Ordinal));
    }

    /// <summary>Whole-word containment on normalised text.</summary>
    private static bool ContainsWords(string text, string words) =>
        words.Length > 0 && (" " + text + " ").Contains(" " + words + " ", StringComparison.Ordinal);

    /// <summary>"3:45" or "1:02:03" as seconds; null for anything else ("LIVE").</summary>
    public static double? LengthSeconds(string text)
    {
        var parts = text.Trim().Split(':');
        if (parts.Length is < 2 or > 3) return null;
        var total = 0.0;
        for (var i = 0; i < parts.Length; i++)
        {
            var part = parts[i];
            if (part.Length == 0 || (part.Length > 2 && i != 0) || !part.All(char.IsAsciiDigit)
                || !int.TryParse(part, NumberStyles.None, CultureInfo.InvariantCulture, out var value)) return null;
            total = total * 60 + value;
        }
        return total;
    }
}
