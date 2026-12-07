// Karaoke mode's text per line (the Mac's Test Build 178, from its handoff notes of 29 Nov 2026, checked against the
// Mac's commit 39988e5: LyricLayer.karaokeLines and KaraokeStage's readings): the line as sung, or its reading in its place, and the reading drawn under it.

using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;

namespace Lunalyr.Core.Compositions;

/// <summary>A karaoke line's text: what is drawn and wiped, and the reading under it (null for none).</summary>
/// <param name="Text">The line's text, or with "In place of the line" its reading.</param>
/// <param name="Words">The words wiped across <paramref name="Text"/>, with their times.</param>
/// <param name="Reading">"Under the line": the reading, when it says something the line does not.</param>
/// <param name="ReadingWords">The reading's own words and times, wiped across <paramref name="Reading"/>.</param>
public sealed record KaraokeText(string Text, IReadOnlyList<LyricWord> Words, string? Reading, IReadOnlyList<LyricWord> ReadingWords)
{
    /// <summary>The translation under the line (Stage and Neon, while Readings translates): never wiped; null for none.</summary>
    public string? Translation { get; init; }

    /// <summary>
    /// <paramref name="line"/>'s karaoke text, its readings shown as <paramref name="display"/>: word by word
    /// (<paramref name="wordReadings"/>, the romanizer's entry for the line) or else one reading for the whole line
    /// (<paramref name="lineReading"/>), which is then wiped over the line's singing. "Under the line" skips a reading
    /// that is not distinct from the line (<see cref="LyricReadingPairs.IsDistinct"/>); "Off" shows none.
    /// </summary>
    public static KaraokeText For(LyricLine line, IReadOnlyList<LyricWord>? wordReadings, string? lineReading, RomanizationDisplay display)
    {
        ArgumentNullException.ThrowIfNull(line);
        var reading = display == RomanizationDisplay.Off ? null : ReadingOf(line, wordReadings, lineReading);
        if (reading is { } replaced && display == RomanizationDisplay.Replace)
            return new KaraokeText(replaced.Text, replaced.Words, null, []);
        if (reading is { } below && display == RomanizationDisplay.Below && LyricReadingPairs.IsDistinct(below.Text, line.Text))
            return new KaraokeText(line.Text, line.Words, below.Text, below.Words);
        return new KaraokeText(line.Text, line.Words, null, []);
    }

    /// <summary>
    /// How karaoke shows readings (the Mac's LyricLayerView, Test Build 191's 063c541): Settings' "In place of the line"
    /// still replaces the line; otherwise Karaoke's Readings › romanisation draws them under it, and anything else none.
    /// </summary>
    public static RomanizationDisplay DisplayFor(RomanizationDisplay settings, KaraokeReadingsMode readings) =>
        settings == RomanizationDisplay.Replace ? RomanizationDisplay.Replace
        : readings.Romanises() ? RomanizationDisplay.Below
        : RomanizationDisplay.Off;

    /// <summary>
    /// The ways karaoke shows readings for surfaces whose styles show them <paramref name="styles"/>: under the line when
    /// its Readings › romanises, even where Settings' are off (the Mac's <c>LyricsViewModel.karaokeReadingDisplays</c>,
    /// 063c541); none while Karaoke is off. <paramref name="picked"/> is Readings' own choice (null: follow Settings).
    /// </summary>
    public static IReadOnlyList<RomanizationDisplay> ReadingDisplays(IReadOnlyList<RomanizationDisplay> styles, bool karaoke,
                                                                     KaraokeReadingsMode? picked)
    {
        ArgumentNullException.ThrowIfNull(styles);
        if (!karaoke) return [];
        return [.. styles.Select(s => DisplayFor(s, KaraokeChoices.Effective(picked, s != RomanizationDisplay.Off)))];
    }

    /// <summary>
    /// <paramref name="line"/>'s translation as karaoke shows it: the source's own, while Readings translates and the
    /// look shows translations (Stage and Neon; the Mac's <c>LyricLayer.karaokeTranslations</c>). Windows has no
    /// translator of its own, so a line the source left untranslated has none.
    /// </summary>
    public static string? TranslationFor(LyricLine line, KaraokeReadingsMode readings, KaraokeLook look)
    {
        ArgumentNullException.ThrowIfNull(line);
        return readings.Translates() && ShowsTranslations(look) ? LineTranslations.Of(line) : null;
    }

    /// <summary>The looks that set a translation under the line: Stage and Neon (Band shows romaji only).</summary>
    public static bool ShowsTranslations(KaraokeLook look) => look is KaraokeLook.Stage or KaraokeLook.Neon;

    /// <summary>The line's reading as one text and its words, or null when it has none.</summary>
    private static (string Text, IReadOnlyList<LyricWord> Words)? ReadingOf(LyricLine line, IReadOnlyList<LyricWord>? wordReadings,
                                                                            string? lineReading)
    {
        if (wordReadings is { Count: > 0 })
        {
            // Its words joined with a space each, as the Mac joins them (KaraokeStage and karaokeLines, 39988e5).
            var text = new System.Text.StringBuilder();
            foreach (var word in wordReadings)
            {
                var token = word.Text.Trim();
                if (token.Length == 0) continue;
                if (text.Length > 0) text.Append(' ');
                text.Append(token);
            }
            if (text.Length > 0) return (text.ToString(), wordReadings);
        }
        if (string.IsNullOrWhiteSpace(lineReading)) return null;
        var whole = lineReading.Trim();
        return (whole, [new LyricWord(whole, line.Start, KaraokeSchedule.SingingEnd(line))]);
    }
}
