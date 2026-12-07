// Karaoke's duet colours (the Mac's KaraokeLyricOptions.swift KaraokeDuet, Test Build 191's 063c541): which lines are
// sung in the duet colour. Main lines keep the look's own sung colour (Stage's blue, Neon's glow, Band's gold, Scroll's
// sung colour).

using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Compositions;

public static class KaraokeDuet
{
    /// <summary>
    /// Each line that sings in <paramref name="duet"/>, by its index in <paramref name="lines"/>: with
    /// <see cref="KaraokeDuetParts.FromLyrics"/> the duet's lines and the lines both sing (the owner chose plain duet
    /// colour for those), with <see cref="KaraokeDuetParts.AlternateLines"/> the bottom row's lines; none with
    /// <see cref="KaraokeDuetParts.Off"/>.
    /// </summary>
    public static IReadOnlyDictionary<int, KaraokeRgb> Colours(IReadOnlyList<LyricLine> lines, KaraokeSchedule schedule,
                                                               KaraokeDuetParts parts, KaraokeRgb duet)
    {
        ArgumentNullException.ThrowIfNull(lines);
        ArgumentNullException.ThrowIfNull(schedule);
        var colours = new Dictionary<int, KaraokeRgb>();
        switch (parts)
        {
            case KaraokeDuetParts.FromLyrics:
                for (var i = 0; i < lines.Count; i++)
                    if (lines[i].Part is LyricPart.Duet or LyricPart.Both) colours[i] = duet;
                break;
            case KaraokeDuetParts.AlternateLines:
                foreach (var line in schedule.Lines)
                    if (line.StageRow == 1) colours[line.Row] = duet;
                break;
        }
        return colours;
    }
}
