// Ported from the Mac's MusicVideoTitleMatch.swift (Lunalyr's own code; no line of the Verso import).

using System.Text;
using System.Text.RegularExpressions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Ranking;

namespace Lunalyr.Core.MusicVideo;

/// <summary>
/// Whether a video is <em>this song</em>, not just this artist. A video title is cut at its separators (- – — | : and
/// quotes); the artist's segments, bracketed and trailing qualifiers ("(Official Music Video)", "[4K]", "Remastered",
/// "ft. …") are dropped, and what is left must equal the song title under the same treatment (<see cref="Normal"/>).
/// "Love" is not "Cherry Flavored Love" or "Lovesick". Live, concert and fan uploads are refused outright: a date, a
/// "Venue, City" segment, or words such as live, concert, tour, 4K, fancam or pro-shot.
/// </summary>
public static partial class MusicVideoTitleMatch
{
    /// <summary>Words (whole, any case) that mark a live or fan upload. Allowed when the song's own title has them.</summary>
    public static readonly IReadOnlyList<string> LiveWords =
        ["live", "concert", "tour", "4k", "fancam", "fan cam", "pro shot", "proshot", "pro-shot"];

    /// <summary>Words a qualifier segment may be made of, alone or together.</summary>
    private static readonly HashSet<string> QualifierWords = new(StringComparer.Ordinal)
    {
        "official", "music", "video", "videos", "mv", "hd", "hq", "4k", "1080p", "720p", "uhd", "remastered", "remaster",
        "version", "explicit", "clean", "uncensored", "edit", "visual", "visualizer", "visualiser", "audio", "lyric",
        "lyrics", "new", "single", "premiere",
    };

    /// <summary>
    /// The song's titles to look for, best first: as the player names it, then its plain title without the version part
    /// ("Feel So Close - Radio Edit" → "Feel So Close"), whose official video is usually the one an edit or an extended
    /// cut shares. Not for a version with a recording of its own (live, acoustic, remix, sped up, a language version:
    /// <see cref="VersionTags"/>): its video, if any, names it (the Mac's titleVersions, 20 Nov 2026).
    /// </summary>
    public static IReadOnlyList<string> TitleVersions(string title)
    {
        var plain = PlainTitle(title);
        if (plain.Length == 0 || SongKey(plain) == SongKey(title) || !VersionTags.Tags(title).IsSubsetOf(SharedVideoTags))
            return [title];
        return [title, plain];
    }

    /// <summary>Version tags whose song shares the plain title's video.</summary>
    public static readonly IReadOnlySet<string> SharedVideoTags = new HashSet<string>(["edit", "extended"], StringComparer.Ordinal);

    /// <summary>The title without brackets or anything after its first " - ".</summary>
    public static string PlainTitle(string title)
    {
        var plain = StripBrackets(title);
        var dash = PlainDash().Match(plain);
        if (dash.Success) plain = plain[..dash.Index];
        return plain.Trim();
    }

    /// <summary>Which of the song's titles (<see cref="TitleVersions"/>) a video names: 0 for the title as given, 1 for its
    /// plain title, null for neither.</summary>
    public static int? MatchedVersion(string videoTitle, string songTitle, string artist)
    {
        var versions = TitleVersions(songTitle);
        for (var i = 0; i < versions.Count; i++)
        {
            if (Matches(videoTitle, versions[i], artist)) return i;
        }
        return null;
    }

    /// <summary>The parts of a title in quotation marks: 「」『』“” and "", and the Chinese title marks 【】 and 《》.</summary>
    public static IReadOnlyList<string> Quoted(string title) =>
        [.. QuotedParts().Matches(title).Select(m => m.Groups.Values.Skip(1).First(g => g.Success).Value)];

    /// <summary>The song title as compared: brackets, "feat." credits and qualifier segments removed, then <see cref="Normal"/>.</summary>
    public static string SongKey(string title) => Core(title, []);

    /// <summary>The video title's song part, compared the same way, with the artist's own segments removed.</summary>
    public static string VideoKey(string title, string artist) => Core(title, ArtistParts(artist));

    /// <summary>
    /// The song and the video name the same song. Also tried with segments that are the artist beside qualifiers or the
    /// artist's name in another script dropped ("米津玄師 MV「Lemon」", "IVE 아이브 'I AM' MV", "周杰倫 Jay Chou"). Or the
    /// song is a quoted part with only the artist before it: "YOASOBI「咲き誇れ」Official Music Video /
    /// NHK連続テレビ小説『ブラッサム』主題歌" quotes its song, then goes on about the tie-in, whose own quoted name is not it (the
    /// Mac, 20 Nov 2026); "Dayglow - How I Made "Hot Rod"" is about the song, not its video (Windows' own). Traditional
    /// and simplified Chinese compare as one (<see cref="ChineseScripts"/>).
    /// </summary>
    /// <remarks>
    /// A Windows addition, after Windows' live miss for "告白气球" (20 Nov 2026): Chinese uploads name the song in 【】 or
    /// 《》, often beside its name in another script: "周杰倫 Jay Chou (特別演出: 派偉俊)【告白氣球 Love Confession】Official
    /// MV". Only qualifiers may follow a 【】 title, so "【告白氣球 Love Confession】MV花絮 Making of" and another singer's
    /// "【告白氣球 Love Confession】女生Rap版 - 蔡佩軒" on the same results page are not the song's video.
    /// </remarks>
    public static bool Matches(string videoTitle, string songTitle, string artist)
    {
        var song = SongKey(songTitle);
        if (song.Length == 0) return false;
        var artists = ArtistParts(artist);
        if (MatchesAsWritten(videoTitle, song, songTitle, artists)) return true;
        foreach (var title in BilingualTitles(videoTitle, artists))
        {
            if (MatchesAsWritten(title, song, songTitle, artists)) return true;
        }
        return false;
    }

    private static bool MatchesAsWritten(string videoTitle, string song, string songTitle, IReadOnlyList<string> artists)
    {
        if (Core(videoTitle, artists) == song || Core(videoTitle, artists, loose: true) == song) return true;
        foreach (Match quote in QuotedParts().Matches(videoTitle))
        {
            if (Core(videoTitle[..quote.Index], artists, loose: true).Length != 0) continue;
            var inside = quote.Groups.Values.Skip(1).First(g => g.Success).Value;
            if (videoTitle[quote.Index] is '【' or '《')
            {
                if (videoTitle[quote.Index] == '【' && Core(videoTitle[(quote.Index + quote.Length)..], artists, loose: true).Length != 0) continue;
                if (NamesSong(inside, song, songTitle, artists)) return true;
            }
            else if (Core(inside, artists) == song)
            {
                return true;
            }
        }
        return false;
    }

    /// <summary>
    /// The title read with each name that has its other script beside it in brackets taken one way, then the other
    /// (Windows' own, after its live miss for "밤편지", 20 Nov 2026): "[MV] IU(아이유) _ Through the Night(밤편지)" is read as
    /// "IU _ Through the Night" (brackets dropped, as always) and as "아이유 _ 밤편지". A pair naming the artist is read as
    /// the artist's name either way, so a song and its artist listed in different scripts still match. A pair is a name
    /// in Latin letters with a name in another script in brackets right after it, or the reverse; brackets holding both,
    /// or neither ("(Live)" after "Love"), are left alone. None when the title has no such pair.
    /// </summary>
    private static IEnumerable<string> BilingualTitles(string title, IReadOnlyList<string> artists)
    {
        var pairs = BilingualPairs(title);
        if (pairs.Count == 0) yield break;
        foreach (var inner in new[] { false, true })
        {
            var text = new StringBuilder();
            var at = 0;
            foreach (var pair in pairs)
            {
                text.Append(title, at, pair.Start - at);
                var name = artists.Contains(Folded(pair.Inner)) ? pair.Inner
                    : artists.Contains(Folded(pair.Outer)) ? pair.Outer
                    : inner ? pair.Inner : pair.Outer;
                text.Append(' ').Append(name).Append(' ');
                at = pair.End;
            }
            text.Append(title, at, title.Length - at);
            yield return text.ToString();
        }
    }

    private readonly record struct BilingualPair(int Start, int End, string Outer, string Inner);

    private static List<BilingualPair> BilingualPairs(string title)
    {
        var pairs = new List<BilingualPair>();
        for (var open = title.IndexOf('('); open >= 0; open = title.IndexOf('(', open + 1))
        {
            var close = title.IndexOf(')', open + 1);
            if (close < 0) break;
            var inner = title[(open + 1)..close].Trim();
            if (inner.Contains('(')) continue;
            var innerLatin = inner.Any(char.IsAsciiLetter);
            var innerOther = inner.Any(c => c > '\u007F' && char.IsLetter(c));
            if (innerLatin == innerOther) continue;
            var start = open;
            while (start > 0 && NameContinues(title[start - 1], latin: !innerLatin)) start--;
            var outer = title[start..open].Trim();
            if (innerLatin ? !outer.Any(c => c > '\u007F' && char.IsLetter(c)) : !outer.Any(char.IsAsciiLetter)) continue;
            if (pairs.Count > 0 && start < pairs[^1].End) continue;
            pairs.Add(new BilingualPair(open - title[start..open].TrimStart().Length, close + 1, outer, inner));
        }
        return pairs;
    }

    /// <summary>
    /// A name in Latin letters goes on through letters, digits, spaces and ' ’ &amp; . , ! ?; a name in another script
    /// through anything outside ASCII but brackets and quotes, and digits and spaces. Either stops at a separator.
    /// </summary>
    private static bool NameContinues(char c, bool latin)
    {
        if (c == ' ' || char.IsAsciiDigit(c)) return true;
        if (latin) return char.IsAsciiLetter(c) || c is '\'' or '’' or '&' or '.' or ',' or '!' or '?';
        return c > '\u007F' && "「」『』【】《》“”‘’（）［］｜・".IndexOf(c) < 0;
    }

    /// <summary>
    /// A Chinese title mark's contents name the song: the song alone, or beside its name in another script, Latin
    /// letters beside a title in Chinese, Japanese or Korean, or the reverse ("告白氣球 Love Confession" for "告白气球" or for
    /// "Love Confession"). Not with a version tag the song doesn't have ("告白氣球 Piano Version").
    /// </summary>
    private static bool NamesSong(string inside, string song, string songTitle, IReadOnlyList<string> artists)
    {
        var key = Core(inside, artists);
        if (key == song) return true;
        if (key.Length <= song.Length || !VersionTags.Tags($"({inside})").IsSubsetOf(VersionTags.Tags(songTitle))) return false;
        string other;
        if (key.StartsWith(song, StringComparison.Ordinal)) other = key[song.Length..];
        else if (key.EndsWith(song, StringComparison.Ordinal)) other = key[..^song.Length];
        else return false;
        return OtherScript(song, other);
    }

    /// <summary>
    /// <paramref name="other"/> is written wholly in another script than <paramref name="name"/>: no Latin letters or
    /// digits beside a Latin name, only Latin beside a name with none.
    /// </summary>
    private static bool OtherScript(string name, string other) =>
        other.Length > 0 && (name.Any(char.IsAscii) ? !other.Any(char.IsAscii) : !name.Any(char.IsAscii) && other.All(char.IsAscii));

    /// <summary>A live, concert or fan recording, unless the song's own title says so.</summary>
    public static bool IsLiveOrFanUpload(string title, string songTitle)
    {
        var name = " " + LyricQuery.Normalize(title) + " ";
        var song = " " + LyricQuery.Normalize(songTitle) + " ";
        foreach (var word in LiveWords)
        {
            var normal = " " + LyricQuery.Normalize(word) + " ";
            if (name.Contains(normal, StringComparison.Ordinal) && !song.Contains(normal, StringComparison.Ordinal)) return true;
        }
        if (DayMonthYear().IsMatch(title) || YearMonthDay().IsMatch(title)) return true;
        // " - Republik, Honolulu": a separate segment naming a place.
        var songCore = SongKey(songTitle);
        return Segments(StripBrackets(title)).Any(s => s.Contains(',') && SongKey(s) != songCore);
    }

    /// <summary>
    /// Whether the video title names the artist, or one of the credit's names (Windows' own, 21 Nov 2026: a label's
    /// channel carries many artists' videos, so its upload counts only when its title says whose it is). A name in Latin
    /// letters must be whole words ("IU" in "[MV] IU(아이유) _ …", not in "Liquid"); a name with none may sit anywhere,
    /// as names in Chinese, Japanese and Korean are often written up against the title ("周杰倫【告白氣球】"). A name
    /// written only in another script than the artist's ("아이유" for "IU") is not known to be theirs.
    /// </summary>
    public static bool NamesArtist(string videoTitle, string artist)
    {
        var artists = ArtistParts(artist);
        if (artists.Count == 0) return false;
        var whole = Folded(videoTitle);
        var words = Words(videoTitle);
        foreach (var name in artists)
        {
            if (!name.Any(char.IsAscii))
            {
                if (whole.Contains(name, StringComparison.Ordinal)) return true;
                continue;
            }
            for (var start = 0; start < words.Count; start++)
            {
                var run = new StringBuilder();
                for (var end = start; end < words.Count && run.Length < name.Length; end++) run.Append(words[end]);
                if (run.ToString() == name) return true;
            }
        }
        return false;
    }

    /// <summary>The title's words, <see cref="Folded"/>: cut at anything but letters, marks and numbers, and where Latin
    /// letters meet another script ("IU(아이유)", "IU아이유").</summary>
    private static List<string> Words(string text)
    {
        var words = new List<string>();
        var word = new StringBuilder();
        bool? ascii = null;
        foreach (var rune in LyricTextFolding.Fold(LettersForSymbols(text ?? "")).EnumerateRunes())
        {
            if (!LyricTextFolding.IsAlphanumeric(rune) || (ascii is { } was && was != rune.IsAscii))
            {
                if (word.Length > 0) words.Add(ChineseScripts.ToSimplified(word.ToString()));
                word.Clear();
                ascii = null;
                if (!LyricTextFolding.IsAlphanumeric(rune)) continue;
            }
            word.Append(rune.ToString());
            ascii = rune.IsAscii;
        }
        if (word.Length > 0) words.Add(ChineseScripts.ToSimplified(word.ToString()));
        return words;
    }

    /// <summary>
    /// The artist credit split into its names: "A &amp; B", "A, B", "A x B", "A feat. B". Each is a channel or a title
    /// segment that may stand for the artist.
    /// </summary>
    public static IReadOnlyList<string> ArtistParts(string artist)
    {
        var parts = new List<string> { Folded(artist) };
        var split = ArtistSeparators().Replace(artist, "\u0001");
        parts.AddRange(split.Split('\u0001', StringSplitOptions.RemoveEmptyEntries).Select(Folded));
        return [.. parts.Where(p => p.Length >= 2).Distinct(StringComparer.Ordinal)];
    }

    /// <summary>
    /// Case, accents, spaces and punctuation ignored (the Mac's <c>CoverLookup.normal</c>): accents and case folded, then
    /// only letters, marks and numbers kept.
    /// </summary>
    public static string Normal(string text)
    {
        if (string.IsNullOrEmpty(text)) return "";
        var folded = LyricTextFolding.Fold(text);
        var builder = new StringBuilder(folded.Length);
        foreach (var rune in folded.EnumerateRunes())
        {
            if (LyricTextFolding.IsAlphanumeric(rune)) builder.Append(rune.ToString());
        }
        return builder.ToString();
    }

    /// <summary>
    /// <see cref="Normal"/> with traditional Chinese written in simplified form, as titles and names are compared here:
    /// "周杰倫【告白氣球】" names "告白气球" by "周杰伦" (<see cref="ChineseScripts"/>); a symbol written for a letter is read
    /// as that letter first (<see cref="LettersForSymbols"/>).
    /// </summary>
    public static string Folded(string text) => ChineseScripts.ToSimplified(Normal(LettersForSymbols(text)));

    /// <summary>
    /// A symbol written for a letter, read as that letter (the Mac's <c>lettersForSymbols</c>; "Ke$ha" was read "keha",
    /// not "kesha"): a <c>$</c> next to a letter on either side is an s ("Ke$ha", "A$AP", "$uicideboy$", "Ty Dolla
    /// $ign"), and a <c>!</c> or <c>@</c> with letters on both sides an i or an a ("P!nk"). Anywhere else they stay, and
    /// go with the other punctuation: "Mamma Mia!" is still "Mamma Mia", and "$5" stays as it is.
    /// </summary>
    public static string LettersForSymbols(string text)
    {
        if (string.IsNullOrEmpty(text) || text.AsSpan().IndexOfAny("$!@") < 0) return text ?? "";
        var builder = new StringBuilder(text.Length);
        for (var i = 0; i < text.Length; i++)
        {
            var c = text[i];
            if (c is '$' or '!' or '@')
            {
                bool before = LetterBefore(text, i), after = LetterAfter(text, i);
                if (c == '$' && (before || after)) { builder.Append('s'); continue; }
                if (c != '$' && before && after) { builder.Append(c == '!' ? 'i' : 'a'); continue; }
            }
            builder.Append(c);
        }
        return builder.ToString();

        static bool LetterBefore(string s, int i) =>
            i > 0 && (char.IsLowSurrogate(s[i - 1])
                ? i > 1 && Rune.TryCreate(s[i - 2], s[i - 1], out var rune) && Rune.IsLetter(rune)
                : char.IsLetter(s[i - 1]));

        static bool LetterAfter(string s, int i) =>
            i + 1 < s.Length && Rune.TryGetRuneAt(s, i + 1, out var rune) && Rune.IsLetter(rune);
    }

    // ---- Pieces ----

    private static string Core(string title, IReadOnlyList<string> artists, bool loose = false)
    {
        var kept = new StringBuilder();
        // "M/V", as K-pop titles write it, is the qualifier "MV".
        var text = SlashMv().Replace(title, "MV");
        foreach (var segment in Segments(StripBrackets(text)))
        {
            var cleaned = StripCredits(segment);
            var normal = Folded(cleaned);
            if (normal.Length == 0 || artists.Contains(normal) || IsQualifier(cleaned)) continue;
            if (loose && IsLooseArtistSegment(cleaned, artists)) continue;
            kept.Append(normal);
        }
        var key = kept.ToString();
        // "The Weeknd Blinding Lights": the artist written without a separator.
        foreach (var artist in artists.OrderByDescending(a => a.Length))
        {
            if (key.Length <= artist.Length) continue;
            if (key.StartsWith(artist, StringComparison.Ordinal)) key = key[artist.Length..];
            else if (key.EndsWith(artist, StringComparison.Ordinal)) key = key[..^artist.Length];
        }
        // A title that is only brackets ("(Interlude)") keeps them.
        return key.Length == 0 && artists.Count == 0 ? Folded(text) : key;
    }

    /// <summary>A segment that is the artist plus qualifier words ("米津玄師 MV"), or the artist plus their name in another
    /// script ("IVE 아이브", "周杰倫 Jay Chou").</summary>
    private static bool IsLooseArtistSegment(string segment, IReadOnlyList<string> artists)
    {
        var words = LyricQuery.Normalize(LettersForSymbols(segment)).Split(' ', StringSplitOptions.RemoveEmptyEntries);
        var rest = ChineseScripts.ToSimplified(string.Concat(words.Where(w => !QualifierWords.Contains(w))));
        if (rest.Length == 0) return false;
        foreach (var artist in artists)
        {
            if (rest == artist) return true;
            string other;
            if (rest.StartsWith(artist, StringComparison.Ordinal)) other = rest[artist.Length..];
            else if (rest.EndsWith(artist, StringComparison.Ordinal)) other = rest[..^artist.Length];
            else continue;
            // Their name in another script: anything but Latin beside any name, or Latin beside a name with none.
            if (other.Length > 0 && (!other.Any(char.IsAscii) || OtherScript(artist, other))) return true;
        }
        return false;
    }

    /// <summary>
    /// Cut at separators: dashes, bars, colons and underscores with spaces ("IU(아이유) _ Through the Night"), double quotes, Japanese corner brackets 「」『』, and single
    /// quotes that open or close a quotation ("BLACKPINK - 'Shut Down' MV"), not apostrophes.
    /// </summary>
    private static List<string> Segments(string text) =>
        [.. SegmentSeparators().Replace(text, "\u0001").Split('\u0001').Select(s => s.Trim()).Where(s => s.Length > 0)];

    private static string StripBrackets(string text)
    {
        var result = text;
        result = Parentheses().Replace(result, " ");
        result = SquareBrackets().Replace(result, " ");
        result = Braces().Replace(result, " ");
        result = LenticularBrackets().Replace(result, " ");
        return result;
    }

    /// <summary>"Song ft. Someone" → "Song".</summary>
    private static string StripCredits(string text) => Credits().Replace(text, "");

    private static bool IsQualifier(string segment)
    {
        var words = LyricQuery.Normalize(segment).Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (words.Length == 0) return true;
        return words.All(w => QualifierWords.Contains(w) || (w.Length == 4 && w.All(char.IsAsciiDigit)));
    }

    [GeneratedRegex(@"\b\d{1,2}[/.\-]\d{1,2}[/.\-]\d{2,4}\b")]
    private static partial Regex DayMonthYear();

    [GeneratedRegex(@"\b\d{4}[/.\-]\d{1,2}[/.\-]\d{1,2}\b")]
    private static partial Regex YearMonthDay();

    [GeneratedRegex(@"\s*(?:,|&|\+|/|\bx\b|\band\b|\bfeat\.?|\bft\.?|\bfeaturing\b|\bwith\b)\s*", RegexOptions.IgnoreCase)]
    private static partial Regex ArtistSeparators();

    [GeneratedRegex(@"(?<![A-Za-z0-9])[Mm]/[Vv](?![A-Za-z0-9])")]
    private static partial Regex SlashMv();

    [GeneratedRegex(@"\s+[-–—|:_]\s+|\s*[|“”""«»「」『』]\s*|\s+[-–—]|[-–—]\s+|:\s+|(?:^|\s)['‘](?=\S)|(?<=\S)['’](?:\s|$)")]
    private static partial Regex SegmentSeparators();

    [GeneratedRegex(@"\([^()]*\)")]
    private static partial Regex Parentheses();

    [GeneratedRegex(@"\[[^\[\]]*\]")]
    private static partial Regex SquareBrackets();

    [GeneratedRegex(@"\{[^{}]*\}")]
    private static partial Regex Braces();

    [GeneratedRegex(@"【[^【】]*】")]
    private static partial Regex LenticularBrackets();

    [GeneratedRegex(@"\s+(?:feat\.?|ft\.?|featuring|prod\.?(?:\s+by)?)\s+.*$", RegexOptions.IgnoreCase)]
    private static partial Regex Credits();

    [GeneratedRegex(@"\s[-–—]\s")]
    private static partial Regex PlainDash();

    [GeneratedRegex(@"「([^「」]+)」|『([^『』]+)』|“([^“”]+)”|""([^""]+)""|【([^【】]+)】|《([^《》]+)》")]
    private static partial Regex QuotedParts();
}
