// Who sings a line in a duet (the Mac's LyricsFetcher.Line.Part, Test Build 191's 063c541). Set from the lyrics' own
// singer marks by the TTML and Lyrics+ parsers (LyricParts.cs: the first declared person is the main part, any other
// person the duet part, a group both); null when the source names no singers or only one. LyricLine's Equals
// (LyricModels.cs) and the saved lyrics carry it. Read by Karaoke's duet colours (KaraokeDuet) and Road's lanes.

namespace Lunalyr.Core.Lyrics;

/// <summary>Which singer a duet line is theirs (the Mac's <c>main</c>, <c>duet</c>, <c>both</c>).</summary>
public enum LyricPart
{
    /// <summary>The main singer's line.</summary>
    Main,
    /// <summary>The other singer's line.</summary>
    Duet,
    /// <summary>A line both sing.</summary>
    Both,
}

public sealed partial record LyricLine
{
    /// <summary>Who sings the line, when the lyrics say (null when they don't).</summary>
    public LyricPart? Part { get; init; }
}
