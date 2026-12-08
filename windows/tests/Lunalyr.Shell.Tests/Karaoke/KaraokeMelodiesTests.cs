// Karaoke Controls › Song Melodies' store and actions (the Mac's KaraokeMelodiesSection.swift, 2388a67), against a store
// in a temp folder, a fake song, a launcher that only records, and a fake scoring model's hooks: no browser opens, nothing
// is heard or played.

using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Karaoke.Tunes;
using Lunalyr.Core.Lyrics;
using Lunalyr.Shell.Flyout;
using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Tests.Fakes;

namespace Lunalyr.Shell.Tests.Karaoke;

public sealed class KaraokeMelodiesTests : IDisposable
{
    private const string Chart = "#TITLE:Neon Harbour\n#ARTIST:The Lanterns\n#BPM:300\n: 0 4 0 a\n: 4 4 2 b\nE";
    private const string Nameless = "#BPM:300\n: 0 4 0 a\n: 4 4 2 b\nE";

    private readonly TempFolder _store = new();
    private readonly TempFolder _files = new();
    private readonly RecordingLauncher _launcher = new();
    private KaraokeSongNow _song = KaraokeSongNow.None;
    private KaraokeGuideStatus _status = KaraokeGuideStatus.None;
    private int _looks;

    public void Dispose()
    {
        _store.Dispose();
        _files.Dispose();
    }

    private sealed class RecordingLauncher : IUrlLauncher
    {
        public List<Uri> Opened { get; } = [];

        public bool Launch(Uri url)
        {
            Opened.Add(url);
            return true;
        }
    }

    private sealed class QueueDispatcher : IKaraokeDispatcher
    {
        private readonly System.Collections.Concurrent.ConcurrentQueue<Action> _queue = new();
        public int Waiting => _queue.Count;
        public void Post(Action action) => _queue.Enqueue(action);
        public void PostAfter(double seconds, Action action) => _queue.Enqueue(action);

        public void Pump()
        {
            for (var guard = 0; guard < 10_000 && _queue.TryDequeue(out var action); guard++) action();
        }
    }

    private KaraokeMelodies Melodies() =>
        new(new KaraokeTuneStore(_store.Path), () => _song, _launcher, () => _status, () => Interlocked.Increment(ref _looks));

    private string File(string name, string text)
    {
        var path = Path.Combine(_files.Path, name);
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        System.IO.File.WriteAllText(path, text);
        return path;
    }

    private static KaraokeSongNow Playing(string title, string artist) =>
        new("song", [], 10, true, new KaraokeNowPlaying(title, artist, 200, 10));

    // Windows' own, for the Mac's Find Charts on USDB: USDB's site opens only when asked, through the launcher.
    [Fact]
    public void USDBOpensOnlyWhenAsked()
    {
        var melodies = Melodies();
        Assert.Empty(_launcher.Opened);
        Assert.True(melodies.FindCharts());
        Assert.Equal([new Uri("https://usdb.animux.de/")], _launcher.Opened);
    }

    // Windows' own, for the Mac's add(forSong:) and the header's count: charts added from files and folders, the model told
    // to look again each time, and what happened said in the section's words.
    [Fact]
    public async Task ChartsAreAddedAndTheModelLooksAgain()
    {
        var melodies = Melodies();
        var changed = 0;
        melodies.Changed += (_, _) => Interlocked.Increment(ref changed);
        Assert.Null(melodies.Count);
        Assert.False(melodies.CanClear);

        Assert.Equal("1 chart added.", await melodies.AddAsync([File("a.txt", Chart)]));
        Assert.Equal(1, _looks);
        Assert.Equal("1 chart", melodies.Count);
        Assert.True(melodies.CanClear);
        Assert.True(changed > 0);
        Assert.Single(melodies.Store.Charts("Neon Harbour", "The Lanterns"));

        // A folder: the charts in it and in the folders inside it; one that doesn't name its song isn't added.
        File(Path.Combine("library", "b", "b.txt"), Chart.Replace("Neon Harbour", "Night Ferry", StringComparison.Ordinal));
        File(Path.Combine("library", "c", "c.txt"), Nameless);
        var result = await melodies.AddAsync([Path.Combine(_files.Path, "library")]);
        Assert.StartsWith("1 chart added. Not added: c.txt doesn’t name its song", result, StringComparison.Ordinal);
        Assert.Equal(2, _looks);
        Assert.Equal("2 charts", melodies.Count);
    }

    // Windows' own, for the Mac's "Add for This Song…": the chart is the playing song's whatever it calls itself; with
    // nothing playing there is no song to add it for.
    [Fact]
    public async Task AChartIsAddedForTheSongPlaying()
    {
        var melodies = Melodies();
        Assert.Null(melodies.Song());
        _song = Playing("夜の港", "ランタンズ");
        Assert.Equal(("夜の港", "ランタンズ"), melodies.Song());
        Assert.Equal("1 chart added.", await melodies.AddAsync([File("nameless.txt", Nameless)], melodies.Song()));
        Assert.Single(melodies.Store.Charts("夜の港", "ランタンズ"));
        Assert.Equal("Play the song first, then add its chart.", KaraokeMelodiesCopy.PlayFirst);
    }

    // Windows' own, for the Mac's Clear Melodies: every chart kept goes, the files chosen stay, and the model looks again.
    [Fact]
    public async Task ClearRemovesTheChartsKeptOnly()
    {
        var melodies = Melodies();
        var chosen = File("a.txt", Chart);
        await melodies.AddAsync([chosen]);
        await melodies.ClearAsync();
        Assert.Equal(2, _looks);
        Assert.Null(melodies.Count);
        Assert.False(melodies.CanClear);
        Assert.Empty(melodies.Store.Charts("Neon Harbour", "The Lanterns"));
        Assert.True(System.IO.File.Exists(chosen));
    }

    // Windows' own: Song Melodies wired to scoring: its store is the one the model looks charts up in, and adding a chart
    // has the model look again on its own thread, where the playing song's chart is then found.
    [Fact]
    public async Task SongMelodiesAreWiredToScoring()
    {
        var dispatcher = new QueueDispatcher();
        var store = new KaraokeTuneStore(_store.Path);
        var settings = new AppSettings { Karaoke = true, KaraokeScoring = true }.Normalized();
        LyricLine[] lines = [new() { Start = 2, End = 4, Text = "we sing the night" }, new() { Start = 5, End = 7, Text = "under the moon" }];
        _song = new KaraokeSongNow("song", lines, 3, true, new KaraokeNowPlaying("Neon Harbour", "The Lanterns", 200, 3));
        using var service = new KaraokeScoringService(new KaraokeScoringService.Wiring
        {
            Settings = () => settings,
            UpdateSettings = _ => { },
            Song = () => _song,
            MakeInput = () => throw new InvalidOperationException("no microphone in this test"),
            Dispatcher = dispatcher,
            Ticks = false,
            Guides = store,
        });
        var melodies = KaraokeMelodies.For(service, () => _song, _launcher);
        Assert.NotNull(melodies);
        Assert.Same(store, melodies.Store);
        Assert.Same(store, service.Guides);
        service.Tick();
        dispatcher.Pump();
        Assert.Equal(KaraokeGuideStatus.None, service.Model.GuideStatus);
        Assert.Null(melodies.Status);

        await melodies.AddAsync([File("a.txt", Chart)]);
        // Posted to the model's thread, not done on the caller's.
        Assert.True(dispatcher.Waiting > 0);
        dispatcher.Pump();
        Assert.NotEqual(KaraokeGuideStatus.None, service.Model.GuideStatus);
        Assert.NotNull(melodies.Status);
    }

    // Windows' own, for the Mac's status line: what the song being scored has of them, from the model; nothing said
    // when it has none. Windows learns no tune, so the caption doesn't say it does.
    [Fact]
    public void TheStatusLineIsTheModels()
    {
        var melodies = Melodies();
        Assert.Null(melodies.Status);
        _status = KaraokeGuideStatus.Chart;
        Assert.Equal("This song: notes from your UltraStar chart.", melodies.Status);
        _status = KaraokeGuideStatus.ChartDoesNotFit(learned: false);
        Assert.Equal("This song: your chart’s timing doesn’t fit this version, so it isn’t used.", melodies.Status);
        Assert.DoesNotContain("learns", KaraokeMelodiesCopy.Caption, StringComparison.Ordinal);
        // No scoring, no section.
        Assert.Null(KaraokeMelodies.For(null, () => _song, _launcher));
    }
}
