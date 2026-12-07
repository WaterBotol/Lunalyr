// Who sings a line in a duet (the Mac's LyricsFetcher.Line.Part, Test Build 191's 063c541). A minimal stand-in added by
// Karaoke's duet colours (KaraokeDuet) until the lyric parsers mark parts (Apple's TTML agents, Lyrics+ singers): no
// parser sets it yet, and LyricLine's hand-written Equals (LyricModels.cs) and the saved lyrics do not carry it.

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
