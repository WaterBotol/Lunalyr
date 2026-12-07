using System.Globalization;
using Lunalyr.Core.Karaoke.Night;
using Lunalyr.Core.Karaoke.ScoreScreen;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Tests.Karaoke.ScoreScreen;

/// <summary>The Mac's KaraokeScoreFixture (KaraokeScoreSnapshots.swift): a song, scores, ranking entries and cards.</summary>
internal static class KaraokeScoreFixture
{
    public static readonly CultureInfo Culture = CultureInfo.GetCultureInfo("en-GB");
    public static readonly TimeZoneInfo TimeZone = TimeZoneInfo.Utc;
    /// <summary>Sunday 30 November 2025, 21:00 UTC; the night began at 18:00.</summary>
    public static readonly DateTimeOffset Now = DateTimeOffset.FromUnixTimeSeconds(1_764_536_400);
    public static readonly DateTimeOffset Tonight = Now.AddHours(-3);

    public static DateTimeOffset DaysAgo(double days) => Now.AddSeconds(-days * 86_400);

    public static LyricLine Line(string text, double start, double hold)
    {
        var words = new List<LyricWord>();
        var cursor = start;
        var tokens = text.Split(' ');
        for (var i = 0; i < tokens.Length; i++)
        {
            var last = i == tokens.Length - 1;
            words.Add(new LyricWord(tokens[i], cursor, cursor + (last ? hold : 0.28)));
            cursor += last ? hold : 0.32;
        }
        return new LyricLine { Start = start, End = cursor + 0.3, Text = text, Words = words, WordTimed = true };
    }

    public static readonly IReadOnlyList<LyricLine> Lines = MakeLines();

    private static List<LyricLine> MakeLines()
    {
        var lines = new List<LyricLine> { Line("City lights are calling out my name", 3.0, 1.6) };
        lines.Add(Line("Every window burning gold tonight", lines[0].End + 0.2, 1.8));
        lines.Add(Line("Now we're singing all the way home", lines[1].End + 0.2, 1.5));
        lines.Add(Line("Every mile was worth the wait", lines[2].End + 0.2, 1.8));
        return lines;
    }

    public static KaraokeScore Score(int total, bool melody = false) => new()
    {
        Presence = new(28, KaraokeScoring.PresencePoints),
        Timing = new(24, KaraokeScoring.TimingPoints),
        Steadiness = new(23, KaraokeScoring.SteadinessPoints),
        Expression = new(total - 75, KaraokeScoring.ExpressionPoints),
        Pitch = new(0, 0),
        PitchDetail = new KaraokePitchDetail { MelodyShare = melody ? 0.6 : 0 },
        Details = new KaraokeScoreDetails { VoicedShare = 0.9 },
    };

    public static KaraokeRankingEntry Entry(int score, string title, IReadOnlyList<string> singers, DateTimeOffset date, Guid? id = null) =>
        new(id ?? Guid.NewGuid(), score, title, "", singers, date);

    public static readonly Guid NewEntryId = Guid.Parse("00000000-0000-0000-0000-0000000000AA");

    public static KaraokeEndCard Card(int mics, bool melody = false)
    {
        KaraokeSongResult.Mic[] scored = mics == 1
            ? [new("0", 0, "Lead", Score(97, melody))]
            : [new("0", 0, "Lead", Score(93, melody)), new("1", 1, "Alto", Score(99, melody))];
        var result = KaraokeSongResult.Of(scored)!;
        var fresh = Entry(result.Total, "City Lights", result.SingerNames, Now.AddSeconds(-60), NewEntryId);
        KaraokeRankingEntry[] entries =
        [
            Entry(98, "Neon Harbour", ["Alto"], DaysAgo(8)),
            Entry(97, "Midnight Ferry", ["Lead", "Alto"], DaysAgo(8.1)),
            fresh,
            Entry(94, "Paper Moon Radio", ["Lead", "Alto"], Now.AddSeconds(-1800)),
            Entry(91, "Static Bloom", ["Alto"], DaysAgo(21)),
            Entry(88, "Harbour Lights", ["Bass"], DaysAgo(3)),
        ];
        return KaraokeEndCard.Make(result, fresh, entries, Now, Tonight, Culture, TimeZone);
    }

    public static KaraokeNightStats Stats(int singers, bool upNext = true, bool beforeChange = false)
    {
        KaraokeSingerNight[] all =
        [
            new("Lead", 0, 14, 3, 95, DaysAgo(8), false, null, 86, new KaraokeNoteRange(48, 62)),
            new("Alto", 1, beforeChange ? 10 : 11, beforeChange ? 2 : 3, beforeChange ? 97 : 99, beforeChange ? DaysAgo(8) : Now,
                !beforeChange, beforeChange ? null : 97, 90, beforeChange ? new KaraokeNoteRange(60, 69) : new KaraokeNoteRange(60, 74)),
            new("Bass", 2, 6, 1, 89, DaysAgo(21), false, null, 81, new KaraokeNoteRange(52, 65)),
        ];
        var shown = all.Take(singers).ToList();
        return new KaraokeNightStats(Now, 7, shown, upNext ? "Neon Harbour" : null,
                                     KaraokeNoteRange.Scale(shown.Where(s => s.Range is not null).Select(s => s.Range!.Value)));
    }

    /// <summary>Points every 10 ms from <paramref name="start"/>, one per MIDI value (null: unvoiced).</summary>
    public static IReadOnlyList<KaraokeLivePoint> Points(IEnumerable<double?> midis, double start = 0, double step = 0.01) =>
        [.. midis.Select((m, i) => new KaraokeLivePoint(start + i * step, m is null ? null : 0, m))];

    public static IEnumerable<double?> Repeat(double? midi, int count) => Enumerable.Repeat(midi, count);
}
