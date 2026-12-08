using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Karaoke.Tunes;
using Lunalyr.Core.Lyrics;
using static Lunalyr.Core.Karaoke.Scoring.KaraokeScoringModel;
using static Lunalyr.Core.Tests.Karaoke.Scoring.KaraokeScoringFixtures;
using static Lunalyr.Core.Tests.Karaoke.Tunes.KaraokeTuneFixtures;

namespace Lunalyr.Core.Tests.Karaoke.Tunes;

/// <summary>
/// The notes known ahead in the scoring model (the Mac's KaraokeTuneTests.swift model cases, 2388a67): on Windows from an
/// UltraStar chart only, since no tune is learned. Fake inputs, a fake host clock and a fake player, the store in a temp
/// folder; nothing is heard.
/// </summary>
public sealed class KaraokeTuneModelTests : IDisposable
{
    private const string Title = "Neon Harbour", Artist = "The Lanterns";
    private readonly IReadOnlyList<LyricLine> _song = SongOf(3);
    private readonly TempFolder _folder = new();
    private readonly List<FakeInput> _inputs = [];
    private readonly TestDispatcher _dispatcher = new();
    private double _host = 1000;
    private string _title = Title;

    public void Dispose() => _folder.Dispose();

    private double End => KaraokeSchedule.Build(_song).Lines[^1].Leave + KaraokeSchedule.LeaveSpan;

    private KaraokeScoringModel Model(KaraokeTuneStore store) => new(new Options
    {
        Enabled = () => true,
        Picks = () => [new KaraokeMicPick("mic")],
        MakeInput = _ =>
        {
            var input = new FakeInput();
            _inputs.Add(input);
            return input;
        },
        NowPlaying = () => new KaraokeNowPlaying(_title, Artist, 300, Math.Max(0, _host - 1000)),
        Dispatcher = _dispatcher,
        HostNow = () => _host,
        WallNow = () => _host,
        Guides = store,
    });

    private void Play(KaraokeScoringModel model, double time, string song = "a")
    {
        _host = 1000 + time;
        model.Update(song, _song, time, playing: true);
    }

    private void Sing(KaraokeScoringModel model, string song)
    {
        Play(model, 0.5, song);
        foreach (var frame in Perform(_song, new Singer()))
            _inputs[^1].OnFrame?.Invoke(new KaraokeInputFrame(frame.Time + 1000, new KaraokePitchReading(frame.Hz, 1, frame.Rms)));
        model.Drain();
        _dispatcher.Pump();
    }

    // Ported from KaraokeTuneTests.swift: testATuneHeardOnceIsKnownAheadTheNextTime
    // (Windows learns no tune, so the song's notes come from an UltraStar chart added between the two plays.)
    [Fact]
    public void A_chart_added_for_the_song_is_known_ahead_and_judges_Pitch()
    {
        var store = new KaraokeTuneStore(_folder.Path);
        var model = Model(store);
        Sing(model, "a");
        // Nothing known the first time.
        Assert.Null(model.Live.Guide);
        Assert.Equal(KaraokeGuideStatus.None, model.GuideStatus);
        Play(model, End + 0.1);
        Assert.False(model.ReferenceNote().StartsWith("an UltraStar chart", StringComparison.Ordinal), model.ReferenceNote());

        // A chart of the song is added: the model looks again on its own thread.
        Assert.True(store.AddChart(ChartOf(_song, late: 0, jitter: 0.03), (Title, Artist)));
        model.GuidesChanged();
        Assert.Equal(KaraokeGuideStatus.None, model.GuideStatus);
        _dispatcher.Pump();
        Assert.Equal(KaraokeGuideStatus.Chart, model.GuideStatus);

        // Again, with no system audio: the notes are known, the strip has them, and Pitch is judged by them.
        Sing(model, "b");
        Assert.Equal(KaraokeGuideStatus.Chart, model.GuideStatus);
        var guide = model.Live.Guide;
        Assert.NotNull(guide);
        Assert.NotEmpty(guide);
        var time = model.Live.Time;
        Assert.All(guide, note => Assert.True(note.End >= time - GuideBehind && note.Start <= time + GuideAhead));
        // In the octave nearest the window.
        Assert.True(Math.Abs(guide[0].Midi - model.Live.View.Centre) <= 14, $"{guide[0].Midi} {model.Live.View.Centre}");
        // The chart's own notes (60 to 64), moved by whole octaves only.
        Assert.All(guide, note => Assert.InRange(((note.Midi - 60) % 12 + 12) % 12, 0, 4.001));
        Play(model, End + 0.1, "b");
        var score = model.Result?.Mics.FirstOrDefault()?.Score;
        Assert.NotNull(score);
        Assert.Equal(1, score.PitchDetail.MelodyShare);
        Assert.StartsWith("an UltraStar chart was used; ", model.ReferenceNote(), StringComparison.Ordinal);

        // Another song knows nothing.
        _title = "Another";
        Play(model, 0.5, "c");
        Assert.Equal(KaraokeGuideStatus.None, model.GuideStatus);
        Assert.Null(model.Live.Guide);
    }

    // Windows' own, for the Mac's GuideStatus.chartDoesNotFit: a chart by the song's name whose timing fits nowhere is
    // left out, and the strip and Pitch go on without it.
    [Fact]
    public void A_chart_whose_timing_doesnt_fit_is_left_out()
    {
        var store = new KaraokeTuneStore(_folder.Path);
        Assert.True(store.AddChart(ChartOf(SongOf(103), late: 0, jitter: 0.03), (Title, Artist)));
        var model = Model(store);
        Sing(model, "a");
        Assert.Equal(KaraokeGuideStatus.ChartDoesNotFit(learned: false), model.GuideStatus);
        Assert.Null(model.Live.Guide);
        Play(model, End + 0.1);
        Assert.False(model.ReferenceNote().StartsWith("an UltraStar chart", StringComparison.Ordinal), model.ReferenceNote());
        // Cleared: nothing by that name any more.
        store.Clear();
        model.GuidesChanged();
        _dispatcher.Pump();
        Assert.Equal(KaraokeGuideStatus.None, model.GuideStatus);
    }
}
