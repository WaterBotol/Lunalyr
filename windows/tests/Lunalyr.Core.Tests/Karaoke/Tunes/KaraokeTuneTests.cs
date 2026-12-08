using System.Text;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Karaoke.Tunes;
using static Lunalyr.Core.Tests.Karaoke.Tunes.KaraokeTuneFixtures;

namespace Lunalyr.Core.Tests.Karaoke.Tunes;

/// <summary>A song's tune known ahead: learning it, UltraStar charts, placing them, keeping them.</summary>
public sealed class KaraokeTuneTests : IDisposable
{
    private readonly List<TempFolder> _folders = [];

    public void Dispose()
    {
        foreach (var folder in _folders)
        {
            folder.Dispose();
        }
    }

    private KaraokeTuneStore Store()
    {
        var folder = new TempFolder();
        _folders.Add(folder);
        return new KaraokeTuneStore(folder.Path);
    }

    private static KaraokeTune LearnedTune(IReadOnlyList<KaraokeTuneNote> notes, double duration = 200, IReadOnlyList<IReadOnlyList<double>>? heard = null,
                                           string title = "Neon Harbour") =>
        new() { Source = KaraokeTuneSource.Learned, Title = title, Artist = "The Lanterns", Duration = duration, Notes = notes, Heard = heard };

    // MARK: Learning

    // Ported from KaraokeTuneTests.swift: testNotesAreLearnedFromWhatWasHeard
    [Fact]
    public void NotesAreLearnedFromWhatWasHeard()
    {
        // A held note with vibrato, a step, a breath, a leap, then a blip.
        var heard = Frames(1, 2, t => 60.2 + 0.5 * Math.Sin(2 * Math.PI * 5.6 * t));
        heard.AddRange(Frames(2, 2.5, _ => 62.2));
        heard.AddRange(Frames(3, 3.5, _ => 62.2));
        heard.AddRange(Frames(3.5, 4, _ => 70.2));
        heard.AddRange(Frames(5, 5.04, _ => 50));
        var notes = KaraokeTune.NotesOf(heard, shift: 0.5);
        Assert.Equal([60.0, 62, 62, 70], notes.Select(n => Math.Round(n.Midi, MidpointRounding.AwayFromZero)));
        Assert.Equal(0.5, notes[0].Start, 0.02);
        Assert.Equal(1.5, notes[1].Start, 0.1);
        Assert.Equal(3.0, notes[3].Start, 0.02);
        Assert.Equal(62.2, notes[1].Midi, 0.05);
        // Frames that weren't confident teach nothing.
        var unsure = heard.Select(f => f with { Confident = false }).ToList();
        Assert.Empty(KaraokeTune.NotesOf(unsure));
        Assert.Empty(KaraokeTune.NotesOf([]));
    }

    // MARK: Charts

    public const string Text = """
        #TITLE:Neon Harbour
        #ARTIST:The Lanterns
        #BPM:300,5
        #GAP:1500
        : 0 4 0 Ne
        * 4 4 2 on
        : 8 2 4 ~
        F 12 4 0 hey
        - 20
        R 24 4 0  yo
        : 30 6 -3  night
        E
        : 99 4 0 after
        """;

    // Ported from KaraokeTuneTests.swift: testAChartIsRead
    [Fact]
    public void AChartIsRead()
    {
        var chart = KaraokeUltraStar.Chart(Text);
        var beat = 60 / (300.5 * 4);
        Assert.Equal("Neon Harbour", chart.Title);
        Assert.Equal("The Lanterns", chart.Artist);
        Assert.Equal([60.0, 62, 64, 57], chart.Notes.Select(n => n.Midi));
        Assert.Equal(1.5 + 4 * beat, chart.Notes[1].Start, 1e-9);
        Assert.Equal(1.5 + 8 * beat, chart.Notes[1].End, 1e-9);
        Assert.Equal([1.5, 1.5 + 24 * beat], chart.Phrases);
        Assert.Equal(5, chart.Syllables.Count);
        // Windows line ends, a byte-order mark, and an old encoding.
        var windows = Text.Replace("\n", "\r\n", StringComparison.Ordinal).Replace("Neon", "Néon", StringComparison.Ordinal);
        byte[] marked = [0xEF, 0xBB, 0xBF, .. Encoding.UTF8.GetBytes(windows)];
        Assert.Equal(chart.Notes, KaraokeUltraStar.Chart(marked).Notes);
        var latin = windows.Select(c => c == 'é' ? (byte)0xE9 : (byte)c).ToArray();
        var old = KaraokeUltraStar.Chart(latin);
        Assert.Equal("Néon Harbour", old.Title);
        Assert.Equal(chart.Notes, old.Notes);
    }

    // Ported from KaraokeTuneTests.swift: testDuetsAndRelativeCharts
    [Fact]
    public void DuetsAndRelativeCharts()
    {
        const string duet = "#TITLE:A\n#ARTIST:B\n#BPM:300\nP1\n: 0 4 0 a\n- 8\n: 10 4 1 b\nP2\n: 2 4 7 c\nE";
        Assert.Equal([60.0, 67, 61], KaraokeUltraStar.Chart(duet).Notes.Select(n => n.Midi));
        const string relative = "#TITLE:A\n#ARTIST:B\n#BPM:300\n#RELATIVE:yes\n: 0 4 0 a\n- 8 10\n: 0 4 1 b\n- 6 8\n: 1 4 2 c\nE";
        Assert.Equal([0.0, 10, 19], KaraokeUltraStar.Chart(relative).Notes.Select(n => Math.Round(n.Start / 0.05, MidpointRounding.AwayFromZero)));
    }

    // Ported from KaraokeTuneTests.swift: testWhatIsNoChartIsRefused
    [Fact]
    public void WhatIsNoChartIsRefused()
    {
        static KaraokeChartFailure? Failure(string text)
        {
            try
            {
                KaraokeUltraStar.Chart(text);
                return null;
            }
            catch (KaraokeChartException e)
            {
                return e.Failure;
            }
        }
        Assert.Equal(KaraokeChartFailure.NotAChart, Failure("Dear diary"));
        Assert.Equal(KaraokeChartFailure.NotAChart, Failure(""));
        Assert.Equal(KaraokeChartFailure.NotAChart, Failure("- a list\n- of things"));
        Assert.Equal(KaraokeChartFailure.NoTiming, Failure("#TITLE:A\n: 0 4 0 a\nE"));
        Assert.Equal(KaraokeChartFailure.NoTiming, Failure("#TITLE:A\n#BPM:0\n: 0 4 0 a\nE"));
        Assert.Equal(KaraokeChartFailure.NoTiming, Failure("#TITLE:A\n#BPM:nan\n: 0 4 0 a\nE"));
        Assert.Equal(KaraokeChartFailure.NoNotes, Failure("#TITLE:A\n#BPM:300\nF 0 4 0 a\nE"));
        Assert.Equal(KaraokeChartFailure.ChangesSpeed, Failure("#TITLE:A\n#BPM:300\n: 0 4 0 a\nB 8 200\nE"));
        Assert.Null(Failure("#TITLE:A\n#BPM:300\n: x y z a\n: 1e99 4 0 b\n: 0 4 0 c\nE"));
    }

    // MARK: Placing a chart

    // Ported from KaraokeTuneTests.swift: testAChartOfTheSongIsPlacedWithinAFewHundredths
    [Fact]
    public void AChartOfTheSongIsPlacedWithinAFewHundredths()
    {
        for (ulong seed = 1; seed <= 12; seed++)
        {
            foreach (var wordTimed in new[] { true, false })
            {
                var lines = SongOf(seed, wordTimed: wordTimed);
                var chart = ChartOf(lines, late: seed * 2.1 - 13, jitter: 0.05, seed: seed);
                var fit = KaraokeChartFit.Best(chart, new KaraokeScoringSong(lines));
                Assert.NotNull(fit);
                Assert.True(fit.Value.Accepted, $"seed {seed}, words {wordTimed}: {fit}");
                Assert.True(Math.Abs(fit.Value.Offset - (13 - seed * 2.1)) <= 0.05, $"seed {seed}, words {wordTimed}: {fit}");
            }
        }
    }

    // Ported from KaraokeTuneTests.swift: testAnotherSongsChartIsNotUsed
    [Fact]
    public void AnotherSongsChartIsNotUsed()
    {
        for (ulong seed = 1; seed <= 20; seed++)
        {
            foreach (var wordTimed in new[] { true, false })
            {
                var other = ChartOf(SongOf(seed + 100), late: 0, jitter: 0.03);
                var fit = KaraokeChartFit.Best(other, new KaraokeScoringSong(SongOf(seed, wordTimed: wordTimed)));
                Assert.NotNull(fit);
                Assert.False(fit.Value.Accepted, $"seed {seed}, words {wordTimed}: {fit}");
            }
        }
        // The same song at another speed (a live take) fits nowhere either.
        var lines = SongOf(3);
        var chart = ChartOf(lines, late: 0, jitter: 0);
        var slower = chart with { Phrases = [.. chart.Phrases.Select(p => p * 1.04)], Syllables = [.. chart.Syllables.Select(s => s * 1.04)] };
        Assert.False(KaraokeChartFit.Best(slower, new KaraokeScoringSong(lines))!.Value.Accepted);
        Assert.Null(KaraokeChartFit.Best(slower, new KaraokeScoringSong([.. lines.Take(3)])));
    }

    // MARK: Keeping

    // Ported from KaraokeTuneTests.swift: testLearnedTunesAreKeptPerRecording
    [Fact]
    public void LearnedTunesAreKeptPerRecording()
    {
        var store = Store();
        static KaraokeTune Guide(double seconds, double duration = 200) => LearnedTune([new(10, 10 + seconds, 60)], duration);
        Assert.True(store.KeepLearned(Guide(20)));
        Assert.True(store.KeepLearned(Guide(15)), "another listen");
        Assert.Equal(2, store.Learned("Neon Harbour", "The Lanterns", 200)?.Listens.Count);
        Assert.Equal(20, store.Learned("neon harbour", "The Lanterns", 201)?.Seconds ?? 0, 0.05);
        Assert.Null(store.Learned("Neon Harbour", "The Lanterns", 240));
        Assert.Null(store.Learned("Another", "The Lanterns", 200));
        Assert.True(store.KeepLearned(Guide(5, duration: 240)), "another version has its own");
        Assert.False(store.KeepLearned(new KaraokeTune { Source = KaraokeTuneSource.Learned, Title = "x", Artist = "y", Duration = 9 }));
        Assert.Equal(2, store.Learned("Neon Harbour", "The Lanterns", 200)?.Listens.Count);
        Assert.Equal(2, store.LearnedCount);
        Assert.Equal(2, new KaraokeTuneStore(store.Folder).LearnedCount);
        store.Clear();
        Assert.Equal(0, store.LearnedCount);
        Assert.Null(store.Learned("Neon Harbour", "The Lanterns", 240));
    }

    // MARK: Several listens

    /// <summary>Notes of a little tune, <paramref name="late"/> seconds late.</summary>
    private static List<KaraokeTuneNote> Listen(double late = 0, int[]? skipping = null, Dictionary<int, double>? wrong = null)
    {
        double[] tune = [60, 62, 64, 65, 67, 65, 64, 62, 60, 67];
        return [.. Enumerable.Range(0, tune.Length).Where(k => skipping?.Contains(k) != true)
            .Select(k => new KaraokeTuneNote(10 + k + late, 10.8 + k + late, wrong?.GetValueOrDefault(k, tune[k]) ?? tune[k]))];
    }

    private static List<double> Rounded(IEnumerable<KaraokeTuneNote> notes) =>
        [.. notes.Select(n => Math.Round(n.Midi, MidpointRounding.AwayFromZero))];

    // Ported from KaraokeTuneTests.swift: testListensAreMergedIntoWhatTheyAgreeOn
    [Fact]
    public void ListensAreMergedIntoWhatTheyAgreeOn()
    {
        // Two: gaps are filled, and nothing is kept where they disagree.
        var two = KaraokeTune.Merged([Listen(skipping: [2]), Listen(0.12, wrong: new() { [5] = 70 })]);
        Assert.Equal([60.0, 62, 64, 65, 67, 64, 62, 60, 67], Rounded(two));
        // Three, one 0.2 s late: an odd note out is outvoted, and one that only a single listen heard goes.
        var odd = Listen(0.2, wrong: new() { [4] = 55 });
        odd.Add(new(25, 26, 50));
        odd.Add(new(30, 30.8, 60));
        var others = new[] { Listen(), Listen(0.02) };
        foreach (var other in others)
        {
            other.Add(new(30, 30.8, 60));
        }
        var three = KaraokeTune.Merged([.. others, odd]);
        Assert.Equal([60.0, 62, 64, 65, 67, 65, 64, 62, 60, 67, 60], Rounded(three));
        Assert.Equal(10.02, three[0].Start, 0.04);
        Assert.Equal(0.8, three[4].End - three[4].Start, 0.06);
        // A listen that only covers the start has no say over the rest.
        var part = Listen().Take(3).ToList();
        Assert.Equal(10, KaraokeTune.Merged([part, part, Listen()]).Count);
        Assert.Equal(Listen(), KaraokeTune.Merged([Listen()]));
        Assert.Empty(KaraokeTune.Merged(Array.Empty<IReadOnlyList<KaraokeTuneNote>>()));
    }

    // Ported from KaraokeTuneTests.swift: testASkippedPartIsNotHeardAsSilence
    [Fact]
    public void ASkippedPartIsNotHeardAsSilence()
    {
        // Two that skipped the middle (notes 3…6), and one that heard it all.
        var gaps = Listen(skipping: [3, 4, 5, 6]);
        double[] parts = [9.0, 12.9, 17.0, 21.0];
        Assert.Equal(10, KaraokeTune.Merged([new KaraokeListen(gaps, parts), new KaraokeListen(gaps, parts), new KaraokeListen(Listen(), [9, 21])]).Count);
        // Without their parts (older files) they outvote it, as before.
        Assert.Equal(6, KaraokeTune.Merged([gaps, gaps, Listen()]).Count);
        Assert.Equal([new KaraokeSpan(9, 12.9), new KaraokeSpan(17, 21)],
                     KaraokeTune.HeardTwice([new KaraokeListen(gaps, parts), new KaraokeListen(Listen(), [9, 21])]));
        Assert.Empty(KaraokeTune.HeardTwice([new KaraokeListen(Listen(), [9, 21])]));
    }

    // Ported from KaraokeTuneTests.swift: testASongIsKnownByWhatWasHeardOfIt
    [Fact]
    public void ASongIsKnownByWhatWasHeardOfIt()
    {
        var store = Store();
        var sung = Enumerable.Range(0, 30).Select(k => 10.0 + 6 * k).Where(t => t < 190).Select(t => new KaraokeSpan(t, t + 5)).ToList();
        void Keep(double from, double to)
        {
            var notes = new List<KaraokeTuneNote>();
            for (var t = from; t < to - 1; t += 1)
            {
                notes.Add(new(t, t + 0.8, 60));
            }
            Assert.True(store.KeepLearned(LearnedTune(notes, heard: [[from, to]])));
        }
        IReadOnlyList<KaraokeSpan> Wanting() => store.Wanting("Neon Harbour", "The Lanterns", 200, sung);
        Assert.Equal(sung.Count, Wanting().Count);
        for (var k = 0; k < 3; k++)
        {
            Keep(0, 70);
        }
        Assert.Equal(sung.Count, Wanting().Count);
        Keep(0, 70);
        Assert.Equal(70, Wanting().FirstOrDefault().From, 6.0);
        Keep(60, 200);
        Assert.NotEmpty(Wanting());
        Keep(60, 200);
        Assert.Empty(Wanting());
        Assert.Equal(KaraokeTune.MostTakes, store.Learned("Neon Harbour", "The Lanterns", 200)?.Takes?.Count);
    }

    // Ported from KaraokeTuneTests.swift: testTheOddListenGoesOnceThereAreEnough
    [Fact]
    public void TheOddListenGoesOnceThereAreEnough()
    {
        var store = Store();
        var junk = Listen().Select(n => n with { Midi = n.Midi + 5 }).ToList();
        store.KeepLearned(LearnedTune(junk));
        foreach (var late in new[] { 0, 0.01, 0.02, 0.03 })
        {
            store.KeepLearned(LearnedTune(Listen(late)));
        }
        var kept = store.Learned("Neon Harbour", "The Lanterns", 200);
        Assert.NotNull(kept);
        Assert.Equal(KaraokeTune.MostTakes, kept.Takes?.Count);
        Assert.DoesNotContain(kept.Takes!, take => take.SequenceEqual(junk));
        Assert.Equal(Listen().Select(n => n.Midi), Rounded(kept.Notes));
    }

    // Ported from KaraokeTuneTests.swift: testNotesAreSavedSmallAndOldOnesStillLoad
    [Fact]
    public void NotesAreSavedSmallAndOldOnesStillLoad()
    {
        const string old = """{"source":"learned","title":"Neon Harbour","artist":"The Lanterns","duration":200,"phrases":[],"syllables":[],"notes":[{"start":12.345678,"end":12.9,"midi":60.12345}]}""";
        var read = KaraokeTuneJson.Decode(Encoding.UTF8.GetBytes(old));
        Assert.Equal([new KaraokeTuneNote(12.345678, 12.9, 60.12345)], read.Notes);
        var again = KaraokeTuneJson.Decode(KaraokeTuneJson.Encode(read));
        Assert.Equal(12.346, again.Notes[0].Start, 1e-9);
        Assert.Equal(12.9, again.Notes[0].End, 1e-9);
        Assert.Equal(60.12, again.Notes[0].Midi, 1e-9);
        // A long song with many notes, heard four times: what the welcome says.
        var notes = Enumerable.Range(0, 500).Select(k =>
        {
            var start = 10 + k * 0.4713;
            return new KaraokeTuneNote(start, start + 0.3071, 55.1234 + k % 17);
        }).ToList();
        var whole = LearnedTune(notes, duration: 245) with { Takes = [notes, notes, notes, notes] };
        Assert.True(KaraokeTuneJson.Encode(whole).Length < 55_000);
    }

    // Ported from KaraokeTuneTests.swift: testATuneSavedByBuild194StillLoads
    [Fact]
    public void ATuneSavedByBuild194StillLoads()
    {
        var store = Store();
        Assert.True(store.KeepLearned(LearnedTune(Listen())));
        var file = Directory.GetFiles(store.Folder).Single();
        File.WriteAllText(file.Replace("-200.json", ".json", StringComparison.Ordinal),
                          """{"source":"learned","title":"Neon Harbour","artist":"The Lanterns","duration":200,"phrases":[],"syllables":[],"notes":[{"start":10,"end":11,"midi":60}]}""");
        File.Delete(file);
        Assert.Single(store.Learned("Neon Harbour", "The Lanterns", 200)!.Notes);
        Assert.Single(store.Learned("Neon Harbour", "The Lanterns", 200)!.Listens);
        Assert.True(store.KeepLearned(LearnedTune(Listen())));
        Assert.Equal(2, store.Learned("Neon Harbour", "The Lanterns", 200)?.Takes?.Count);
    }

    // Ported from KaraokeTuneTests.swift: testOnlyTheLinesOwnStretchesAreLearned
    [Fact]
    public void OnlyTheLinesOwnStretchesAreLearned()
    {
        var song = new KaraokeScoringSong(Song);
        var end = song.Lines[^1].End + 30;
        // A voice and a synth lead that never stops, the lyrics 0.2 s ahead.
        var found = KaraokeTune.Learned("a", "b", end, Frames(0, end, _ => 60), song, shift: 0.2, framesShift: 0);
        Assert.NotNull(found.Tune);
        Assert.True(found.Tune.Notes[^1].End <= song.Lines[^1].End - 0.2 + KaraokeTune.LineTail + 0.02);
        Assert.True(found.Tune.Notes[0].Start >= song.Lines[0].Start - 0.2 - KaraokeTune.LineLead - 0.02);
        Assert.Null(KaraokeTune.Learned("a", "b", end, Frames(0, end, _ => 60), new KaraokeScoringSong([]), 0, 0).Tune);
    }

    // Ported from KaraokeTuneTests.swift: testChartsAreAddedFromFilesAndFolders
    [Fact]
    public void ChartsAreAddedFromFilesAndFolders()
    {
        var store = Store();
        using var source = new TempFolder();
        // A folder per song, as UltraStar libraries keep them.
        var song = Path.Combine(source.Path, "The Lanterns - Neon Harbour");
        Directory.CreateDirectory(song);
        File.WriteAllText(Path.Combine(song, "a.txt"), Text);
        File.WriteAllText(Path.Combine(source.Path, "b.txt"), "Dear diary");
        File.WriteAllText(Path.Combine(source.Path, "c.md"), "not looked at");
        var result = store.AddCharts([source.Path]);
        Assert.Equal(1, result.Added);
        Assert.Equal(["b.txt isn’t an UltraStar chart"], result.Problems);
        Assert.Equal(1, store.ChartCount);
        Assert.Single(store.Charts("Neon Harbour (2011 Remaster)", "The Lanterns"));
        Assert.Empty(store.Charts("Neon Harbour", "Someone Else"));
        Assert.Empty(store.Charts("Harbour", "The Lanterns"));
        // Added for the song playing: a title spelled another way.
        Assert.Equal(1, store.AddCharts([Path.Combine(song, "a.txt")], ("夜の港", "ランタンズ")).Added);
        Assert.Single(store.Charts("夜の港", "ランタンズ"));
        Assert.Equal(2, store.ChartCount);
    }

    // Ported from KaraokeTuneTests.swift: testTheControlsSayWhatHappened
    [Fact]
    public void TheControlsSayWhatHappened()
    {
        Assert.Null(KaraokeMelodiesCopy.Count(learned: 0, charts: 0));
        Assert.Equal("12 learned, 1 chart", KaraokeMelodiesCopy.Count(learned: 12, charts: 1));
        Assert.Equal("2 charts added.", KaraokeMelodiesCopy.Added(2, []));
        Assert.Equal("1 chart added. Not added: b.txt has no notes.", KaraokeMelodiesCopy.Added(1, ["b.txt has no notes"]));
        Assert.Null(KaraokeMelodiesCopy.Status(KaraokeGuideStatus.None));
        Assert.NotNull(KaraokeMelodiesCopy.Status(KaraokeGuideStatus.ChartDoesNotFit(learned: true)));
        Assert.Equal("https://usdb.animux.de/", KaraokeMelodiesCopy.Site);
    }

    // MARK: Judging

    // Ported from KaraokeTuneTests.swift: testLearnedNotesFillInWhereNothingWasHeard
    [Fact]
    public void LearnedNotesFillInWhereNothingWasHeard()
    {
        var guide = new KaraokeTune
        {
            Source = KaraokeTuneSource.Learned, Title = "", Artist = "", Duration = 60, Notes = [new(1, 2, 60), new(5, 6, 64)],
        };
        var heard = new KaraokeMelody.Reference(Frames(1, 2, _ => 61));
        var filled = guide.Reference(heard);
        Assert.All(filled.In(1.1, 1.9), f => Assert.Equal(61, f.Midi));
        Assert.All(filled.In(5.1, 5.9), f => Assert.Equal(64, f.Midi));
        Assert.Equal(80, filled.In(5.1, 5.9).Count(), 2.0);
        var chart = guide with { Source = KaraokeTuneSource.Chart };
        Assert.All(chart.Reference(heard).In(1.1, 1.9), f => Assert.Equal(60, f.Midi));
        Assert.Equal(200, chart.Reference(null).ConfidentCount, 2.0);
    }
}
