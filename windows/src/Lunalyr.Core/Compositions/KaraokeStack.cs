// What hangs under a karaoke line, and the rows' spacing for a whole song: ported from the Mac's KaraokeReadings.swift
// (063c541; Lunalyr's own lines). The romanisation sits under its line at half size and is wiped with it; the
// translation under that, 0.4 of the line's size, never wiped; backing words under those. Stage and Neon part their rows
// by the deepest stack any line of the song hangs under itself, worked out once per song (so they never jump while it
// plays), and Band moves its line up to keep its next line clear. Sub-lines come in after their line: the romanisation
// 60 ms later and the translation 120 ms, each rising 0.08 of the type size as it fades in (none of that with Reduce
// Motion).

using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions;

/// <summary>What hangs under a line, in type sizes below its baseline (the Mac's <c>KaraokeStack</c>).</summary>
public readonly record struct KaraokeStack
{
    /// <summary>The romanisation's baseline (Stage, Neon; Band's is 0.6).</summary>
    public const double ReadingDrop = KaraokeType.Drop.Reading;
    /// <summary>The translation's, below the romanisation's, or under the line alone.</summary>
    public const double TranslationGap = KaraokeType.Drop.TranslationGap, TranslationAlone = 0.58;
    /// <summary>The backing line's, below the romanisation's, below the translation's, or under the line alone.</summary>
    public const double BackingAfterReading = 0.55, BackingAfterTranslation = 0.58, BackingAlone = 0.66;
    /// <summary>How far each one's ink reaches below its baseline.</summary>
    public const double LeadDepth = 0.22, ReadingInk = 0.12, TranslationInk = 0.10, BackingInk = 0.17;
    /// <summary>From a stack's lowest ink to the next row's baseline: its capitals (kana and kanji reach about 0.84) and a gap.</summary>
    public const double Clearance = 0.90;

    /// <summary>Each sub-line's baseline under the line's.</summary>
    public double Reading { get; }
    public double Translation { get; }
    public double Backing { get; }
    /// <summary>The lowest sub-line's baseline (0 for none).</summary>
    public double Deepest { get; }
    /// <summary>Where the stack's lowest ink ends.</summary>
    public double Depth { get; }

    public KaraokeStack(bool reading, bool translation, bool backing, double readingDrop = ReadingDrop, double translationGap = TranslationGap)
    {
        Reading = readingDrop;
        Translation = 0;
        Backing = BackingAlone;
        Depth = LeadDepth;
        double y = 0;
        if (reading)
        {
            y = readingDrop;
            Depth = y + ReadingInk;
        }
        if (translation)
        {
            y = reading ? y + translationGap : TranslationAlone;
            Translation = y;
            Depth = y + TranslationInk;
        }
        if (backing)
        {
            y = reading || translation ? y + (translation ? BackingAfterTranslation : BackingAfterReading) : BackingAlone;
            Backing = y;
            Depth = y + BackingInk;
        }
        Deepest = y;
    }

    /// <summary>A line with nothing under it.</summary>
    public static KaraokeStack Bare { get; } = new(false, false, false);
}

/// <summary>The rows' spacing for a whole song: the deepest stack any line hangs under itself (the Mac's <c>KaraokeStackPlan</c>).</summary>
public sealed record KaraokeStackPlan
{
    /// <summary>Each sung line's stack, by its index in the song's lines.</summary>
    public IReadOnlyDictionary<int, KaraokeStack> Stacks { get; }
    /// <summary>Some line has a reading, a translation or backing words.</summary>
    public bool Spaced { get; }
    public double Depth { get; }
    public double Deepest { get; }

    public KaraokeStackPlan(IReadOnlyDictionary<int, KaraokeStack> stacks, bool spaced)
    {
        ArgumentNullException.ThrowIfNull(stacks);
        Stacks = stacks;
        Spaced = spaced;
        Depth = stacks.Count > 0 ? stacks.Values.Max(s => s.Depth) : KaraokeStack.LeadDepth;
        Deepest = stacks.Count > 0 ? stacks.Values.Max(s => s.Deepest) : 0;
    }

    /// <summary>Rows part by this many type sizes: 1.85 with sub-lines (1.42 without), or more when a stack would reach the next row's capitals.</summary>
    public double Pitch => Math.Max(Spaced ? 1.85 : 1.42, Depth + KaraokeStack.Clearance);

    /// <summary>The bottom row is lifted by this many type sizes for its stack.</summary>
    public double BottomDrop => Math.Max(Spaced ? KaraokeStack.ReadingDrop : 0, Deepest);

    /// <summary>The stack of line <paramref name="row"/> (bare when it has none).</summary>
    public KaraokeStack StackOf(int row) => Stacks.TryGetValue(row, out var stack) ? stack : KaraokeStack.Bare;

    /// <summary>
    /// The plan for <paramref name="schedule"/>'s lines: per line, whether it shows a reading, a translation and backing
    /// words (<paramref name="hasReading"/> and <paramref name="hasTranslation"/> by the line's index), with Band's
    /// <paramref name="readingDrop"/> where given. With a backing <paramref name="lane"/> (Stage, Neon, Band) backing words
    /// hang under no line but one made only of them (<see cref="KaraokeBackingLane.UnderLine"/>).
    /// </summary>
    public static KaraokeStackPlan For(KaraokeSchedule schedule, Func<int, bool> hasReading, Func<int, bool> hasTranslation,
                                       double readingDrop = KaraokeStack.ReadingDrop, bool lane = false)
    {
        ArgumentNullException.ThrowIfNull(schedule);
        ArgumentNullException.ThrowIfNull(hasReading);
        ArgumentNullException.ThrowIfNull(hasTranslation);
        var stacks = new Dictionary<int, KaraokeStack>();
        var spaced = false;
        foreach (var line in schedule.Lines)
        {
            var reading = hasReading(line.Row);
            var translation = hasTranslation(line.Row);
            var backing = schedule.Backing.TryGetValue(line.Row, out var lifted) && (!lane || lifted.Lead.Words.Count == 0);
            spaced = spaced || reading || translation || backing;
            stacks[line.Row] = new KaraokeStack(reading, translation, backing, readingDrop);
        }
        return new KaraokeStackPlan(stacks, spaced);
    }

    /// <summary>Where Stage's and Neon's two rows sit (top, bottom) in a layer <paramref name="height"/> tall.</summary>
    public (double Top, double Bottom) Baselines(double height, double type, double footInset)
    {
        var bottom = height - height * KaraokeLayout.FootShare - type * BottomDrop - Math.Max(0, footInset);
        return (bottom - type * Pitch, bottom);
    }
}

/// <summary>Readings, translations and the sub-lines' arrival.</summary>
public static class KaraokeSubLines
{
    /// <summary>The romanisation comes in this long after its line, the translation twice that.</summary>
    public const double Stagger = KaraokeSchedule.SubStagger;
    /// <summary>Each rises this share of the type size to its baseline as it fades in.</summary>
    public const double Rise = 0.08;

    /// <summary>
    /// How present sub-line <paramref name="order"/> (1 the romanisation, 2 the translation) of <paramref name="line"/> is:
    /// its line's presence, its arrival <paramref name="order"/> staggers later. With Reduce Motion, the line's own.
    /// </summary>
    public static double Presence(in KaraokeLine line, int order, double time, bool reduceMotion)
    {
        if (reduceMotion) return line.Presence(time);
        var arrive = Easing.Smoothstep((time - line.Appear - Stagger * order) / KaraokeSchedule.ArriveSpan);
        var leave = 1 - Easing.Smoothstep((time - line.Leave) / (line.Replaced ? KaraokeSchedule.ReplacedSpan : KaraokeSchedule.LeaveSpan));
        return arrive * leave;
    }

    /// <summary>How far below its baseline sub-line <paramref name="order"/> still is as it comes in, in type sizes.</summary>
    public static double Drop(in KaraokeLine line, int order, double time, bool reduceMotion)
    {
        if (reduceMotion) return 0;
        var arrive = Easing.Smoothstep((time - line.Appear - Stagger * order) / KaraokeSchedule.ArriveSpan);
        return (1 - arrive) * Rise;
    }

    /// <summary>
    /// <paramref name="readings"/> without the ones inside a backing word's time (a word's reading keeps its word's
    /// times): the backing words' readings belong to the backing line.
    /// </summary>
    public static IReadOnlyList<LyricWord> LeadReadings(IReadOnlyList<LyricWord> readings, KaraokeBacking? backing)
    {
        ArgumentNullException.ThrowIfNull(readings);
        if (backing is null) return readings;
        var spans = backing.Groups.SelectMany(g => g.Words).ToList();
        return [.. readings.Where(r => !spans.Any(s => r.Start >= s.Start - 0.001 && r.End <= s.End + 0.001))];
    }

    /// <summary>The romanisation shown under a line, joined, and its words: none when it reads the same as the line.</summary>
    public static (string Text, IReadOnlyList<LyricWord> Words)? Reading(IReadOnlyList<LyricWord>? readings, KaraokeBacking? backing, string lineText)
    {
        if (readings is not { Count: > 0 }) return null;
        var words = LeadReadings(readings, backing);
        var joined = string.Join(' ', words.Select(w => w.Text.Trim()).Where(t => t.Length > 0));
        return LyricReadingPairs.IsDistinct(joined, lineText) ? (joined, words) : null;
    }
}
