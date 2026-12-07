// Backing vocals on their own line in Karaoke mode, ported from the Mac's KaraokeBacking.swift (9787454, 96abb8e;
// Lunalyr's own lines). Backing words a source writes in brackets ("calling (calling) out my name") are lifted out of
// the line: the lead is set and wiped without them, and each run of backing words is set small under the lead word it
// follows, wiped on its own times. A line made only of backing words is set where its lead would go.

using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Parsing;
using Lunalyr.Core.Lyrics.Readings;

namespace Lunalyr.Core.Compositions;

/// <summary>A run of backing words sung together, under the lead word <paramref name="Anchor"/>.</summary>
/// <param name="Anchor">The lead word it is set under: the one it follows, or the first when it comes before them all.</param>
/// <param name="Words">Its words without their brackets.</param>
public sealed record KaraokeBackingGroup(int Anchor, IReadOnlyList<LyricWord> Words, string Text)
{
    public double Start => Words.Count > 0 ? Words[0].Start : 0;
    public double End => Words.Count > 0 ? Words[^1].End : 0;
}

/// <summary>One line's backing words, lifted out of it (the Mac's <c>KaraokeBacking</c>).</summary>
/// <param name="Lead">The line without its backing words: its text, words and start are the lead's (no words for a line
/// made only of backing words).</param>
public sealed record KaraokeBacking(LyricLine Lead, IReadOnlyList<KaraokeBackingGroup> Groups)
{
    public double Start => Groups.Count > 0 ? Groups.Min(g => g.Start) : 0;
    public double End => Groups.Count > 0 ? Groups.Max(g => g.End) : 0;

    private static bool Opens(char c) => c is '(' or '（';
    private static bool Closes(char c) => c is ')' or '）';

    /// <summary><paramref name="line"/>'s backing words lifted out, or null when it has none. Only word-timed lines are split.</summary>
    public static KaraokeBacking? Lift(LyricLine line)
    {
        ArgumentNullException.ThrowIfNull(line);
        if (!line.WordTimed || !line.Words.Any(w => w.Text.Any(Opens))) return null;
        var split = BackingVocals.Split(line.Words, LyricRuns.Glue(line.Words, line.Text));
        if (split.Backing.Count == 0) return null;
        // Each run's anchor: how many lead words came before it, less one. The same walk as BackingVocals.Split, which
        // drops runs with no letters, so this does too.
        var anchors = new List<int>();
        bool inside = false, letters = false;
        int leadWords = 0, anchor = 0;
        foreach (var word in line.Words)
        {
            var opening = word.Text.Any(Opens);
            var closing = word.Text.Any(Closes);
            if (opening && !inside)
            {
                anchor = Math.Max(0, leadWords - 1);
                letters = false;
            }
            if (opening) inside = true;
            if (inside)
            {
                var bare = new string(word.Text.Where(c => !Opens(c) && !Closes(c)).ToArray());
                if (bare.Trim().Length > 0) letters = true;
            }
            else
            {
                leadWords++;
            }
            if (closing && inside)
            {
                inside = false;
                if (letters) anchors.Add(anchor);
            }
        }
        if (inside && letters) anchors.Add(anchor);
        var groups = split.Backing.Select((group, index) =>
            new KaraokeBackingGroup(index < anchors.Count ? anchors[index] : 0, group.Words, group.Text)).ToList();
        var lead = line with
        {
            Words = split.Main,
            Text = LyricRuns.Text(split.Main, split.MainGlue),
            Start = split.Main.Count > 0 ? split.Main[0].Start : line.Start,
        };
        return new KaraokeBacking(lead, groups);
    }
}
