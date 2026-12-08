using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.Scoring;
using static Lunalyr.Core.Tests.Karaoke.Scoring.KaraokeScoringFixtures;

namespace Lunalyr.Core.Tests.Karaoke.Scoring;

/// <summary>
/// The scoring model with several picked mics, driven with fake inputs, a fake host clock and a fake player: gating, one
/// session per pick, the live board, the one score, the ranking, and the song's end.
/// </summary>
public class KaraokeMultiMicModelTests
{
    /// <summary>Karaoke's pause before a song's end (the Mac's KaraokeSongEndRule.lead).</summary>
    private const double EndLead = KaraokeScoringModel.EndPauseLead;

    private double _host;
    private bool _enabled = true;
    private List<KaraokeMicPick> _picks = [new("usb", Name: "Lead"), new("interface", 1)];
    private readonly Dictionary<string, List<FakeInput>> _inputs = [];
    private HashSet<string> _failing = [];
    private KaraokeNowPlaying? _playing;
    private readonly KaraokeRanking _ranking = new();
    private readonly TestDispatcher _dispatcher = new();

    private KaraokeScoringModel Model() => new(new KaraokeScoringModel.Options
    {
        Enabled = () => _enabled,
        Picks = () => _picks,
        MakeInput = pick =>
        {
            var input = new FakeInput();
            if (_failing.Contains(pick.Id)) input.StartError = new KaraokeMicrophoneException("The microphone isn't connected.");
            if (!_inputs.TryGetValue(pick.Id, out var list)) _inputs[pick.Id] = list = [];
            list.Add(input);
            return input;
        },
        NowPlaying = () => _playing,
        Ranking = _ranking,
        Dispatcher = _dispatcher,
        HostNow = () => _host,
        WallNow = () => _host,
    });

    private void Play(KaraokeScoringModel model, double time, bool playing = true, string song = "a")
    {
        _host = time + 1000;
        if (_playing is { } now) _playing = now with { Position = time };
        model.Update(song, Song, time, playing);
    }

    private FakeInput Input(string id)
    {
        Assert.True(_inputs.TryGetValue(id, out var list), id);
        return list![^1];
    }

    /// <summary>The whole song sung (or not) into <paramref name="input"/>.</summary>
    private static void Sing(FakeInput input, Singer? singer = null)
    {
        foreach (var frame in Perform(Song, singer ?? new Singer()))
            input.OnFrame?.Invoke(new KaraokeInputFrame(frame.Time + 1000, new KaraokePitchReading(frame.Hz, 1, frame.Rms)));
    }

    /// <summary>Lets the sessions' live updates reach the model.</summary>
    private void Settle(KaraokeScoringModel model)
    {
        model.Drain();
        _dispatcher.Pump();
    }

    private static double CardStart => KaraokeSchedule.Build(Song).Lines[^1].Leave + KaraokeSchedule.LeaveSpan;

    // ---- Gating ----

    // Ported from KaraokeMultiMicModelTests.swift: testNothingListensUntilAMicIsPicked
    [Fact]
    public void Nothing_listens_until_a_mic_is_picked()
    {
        _picks = [];
        var model = Model();
        Play(model, 3);
        Assert.Empty(_inputs);
        Assert.Equal(KaraokeScoringStatus.NoMicrophone, model.Status);
        Assert.Equal("Pick at least one microphone to start scoring", model.Status.Caption);
        _picks = [new KaraokeMicPick("usb")];
        model.Refresh();
        Assert.Equal(KaraokeScoringStatus.Listening, model.Status);
        Assert.True(Input("usb").IsRunning);
        _picks = [];
        model.Refresh();
        Assert.False(Input("usb").IsRunning); // the last pick removed closes it
        Assert.Equal(KaraokeScoringStatus.NoMicrophone, model.Status);
        _enabled = false;
        model.Refresh();
        Assert.Equal(KaraokeScoringStatus.Off, model.Status);
    }

    // Ported from KaraokeMultiMicModelTests.swift: testEachPickHasItsOwnSessionAndMacOSIsAskedOnce
    [Fact]
    public void Each_pick_has_its_own_session_and_windows_is_asked_once()
    {
        var model = Model();
        Play(model, 1, playing: false);
        Assert.Empty(_inputs); // paused: nothing opened
        Play(model, 1);
        FakeInput usb = Input("usb"), second = Input("interface#1");
        Assert.Equal(_picks[0], usb.StartedWith);
        Assert.Equal(_picks[1], second.StartedWith);
        Assert.True(usb.IsRunning && second.IsRunning);
        Assert.Equal(1, usb.Asked + second.Asked); // one permission covers every device
        Assert.Equal(KaraokeScoringStatus.Listening, model.Status);
        Play(model, 2, playing: false);
        Assert.False(usb.IsRunning || second.IsRunning); // pausing closes every mic
        Play(model, 2);
        Assert.True(usb.IsRunning && second.IsRunning);
        Assert.All(_inputs.Values, list => Assert.Single(list)); // the same song keeps its sessions
    }

    // Ported from KaraokeMultiMicModelTests.swift: testARenameKeepsTheSessionAndAnAddedPickJoins
    [Fact]
    public void A_rename_keeps_the_session_and_an_added_pick_joins()
    {
        var model = Model();
        Play(model, 3);
        _picks[1] = _picks[1] with { Name = "Alto" };
        Play(model, 3.1);
        Assert.Single(_inputs["interface#1"]); // renamed: the same session
        Assert.True(Input("interface#1").IsRunning);
        Assert.Equal(["Lead", "Alto"], model.Live.Mics.Select(m => m.Name));
        _picks.Add(new KaraokeMicPick("interface", 2));
        Play(model, 3.2);
        Assert.True(Input("interface#2").IsRunning); // an added pick opens at once
        Assert.Equal(["Lead", "Alto", "Mic 3"], model.Live.Mics.Select(m => m.Name));
        Assert.Equal([0, 1, 2], model.Live.Mics.Select(m => m.Index));
        _picks.RemoveAt(0);
        Play(model, 3.3);
        Assert.False(Input("usb").IsRunning); // a removed pick closes
        Assert.Equal(["interface#1", "interface#2"], model.Live.Mics.Select(m => m.Id));
    }

    // Ported from KaraokeMultiMicModelTests.swift: testAMicThatFailsLeavesTheOthersListening
    [Fact]
    public void A_mic_that_fails_leaves_the_others_listening()
    {
        _failing = ["interface#1"];
        var model = Model();
        Play(model, 3);
        Assert.True(Input("usb").IsRunning);
        Assert.Equal(KaraokeScoringStatus.Listening, model.Status);
        Assert.Null(model.Live.Mics[0].Failure);
        Assert.Equal("Mic 2: The microphone isn't connected.", model.Live.Mics[1].Failure);
        _failing = ["usb", "interface#1"];
        Play(model, 0.5, song: "b");
        Assert.Equal(KaraokeScoringStatus.Failed("Lead: The microphone isn't connected."), model.Status);
    }

    // Ported from KaraokeMultiMicModelTests.swift: testAMicThatStopsIsReopenedOnItsOwn
    [Fact]
    public void A_mic_that_stops_is_reopened_on_its_own()
    {
        var model = Model();
        Play(model, 3);
        FakeInput usb = Input("usb"), second = Input("interface#1");
        usb.Stop(); // unplugged
        Play(model, 3.1);
        Assert.True(usb.IsRunning); // reopened
        Assert.True(second.IsRunning);
        for (var attempt = 2; attempt <= KaraokeScoringModel.MaximumRestarts + 1; attempt++)
        {
            usb.Stop();
            Play(model, 3 + attempt * 0.1);
        }
        Assert.False(usb.IsRunning); // given up after MaximumRestarts restarts
        Assert.True(second.IsRunning); // the other mic carries on
        Assert.Equal(KaraokeScoringStatus.Listening, model.Status);
        Assert.NotNull(model.Live.Mics[0].Failure);
    }

    // ---- Live ----

    // Ported from KaraokeMultiMicModelTests.swift: testEveryMicIsPublishedTogetherOnOneWindow
    [Fact]
    public void Every_mic_is_published_together_on_one_window()
    {
        var model = Model();
        Play(model, 0.5);
        var published = 0;
        model.LiveChanged += (_, _) => published++;
        // Lead sings the melody; Mic 2 the same an octave up, for 5 s.
        foreach (var frame in Perform(Song, new Singer()).Where(f => f.Time < 5))
        {
            Input("usb").OnFrame?.Invoke(new KaraokeInputFrame(frame.Time + 1000, new KaraokePitchReading(frame.Hz, 1, frame.Rms)));
            Input("interface#1").OnFrame?.Invoke(new KaraokeInputFrame(frame.Time + 1000, new KaraokePitchReading(frame.Hz * 2, 1, frame.Rms)));
        }
        Settle(model);
        var board = model.Live;
        Assert.Equal(2, board.Mics.Count);
        var low = board.Mics[0].State.Trail.Where(p => p.Midi is not null).Select(p => p.Midi!.Value).ToList();
        var high = board.Mics[1].State.Trail.Where(p => p.Midi is not null).Select(p => p.Midi!.Value).ToList();
        Assert.NotEmpty(low);
        Assert.NotEmpty(high);
        Assert.Equal(12, high.Max() - low.Max(), 0.5); // Mic 2 an octave up, in absolute notes
        Assert.True(board.View.Started);
        // Both voices inside the 30-semitone window, which sits between them.
        Assert.True(low[^1] >= board.View.Low);
        Assert.True(high[^1] <= board.View.High);
        Assert.Empty(board.View.Chevrons);
        // Two sessions each sending ~33 updates a second: the board still goes out at most once per PublishInterval, as one mic's would.
        Assert.True(published > 0);
        Assert.True(published <= 4, $"{published}: 5 s of two mics delivered at once: a handful of publishes");
    }

    // ---- The one score and the ranking ----

    // Ported from KaraokeMultiMicModelTests.swift: testTheSongScoresTheMeanOfTheMicsThatSangAndIsRanked
    [Fact]
    public void The_song_scores_the_mean_of_the_mics_that_sang_and_is_ranked()
    {
        _picks.Add(new KaraokeMicPick("idle"));
        _playing = new KaraokeNowPlaying("City Lights", "Band", 240, 0);
        var model = Model();
        Play(model, 0.5);
        Sing(Input("usb"));
        Sing(Input("interface#1"), new Singer { Offset = 0.15, Jitter = 0.2, Seed = 3 });
        Sing(Input("idle"), new Singer { Silent = true });
        Play(model, CardStart + 0.1);
        var result = model.Result;
        Assert.NotNull(result);
        Assert.Equal(3, result!.Mics.Count);
        Assert.Equal(["usb", "interface#1"], result.Singers.Select(m => m.Id)); // the idle mic didn't sing
        Assert.Equal(KaraokeSongResult.Combined([.. result.Singers.Select(m => m.Score.Total)]), result.Total);
        Assert.Equal("Lead & Mic 2", result.Who);
        foreach (var id in new[] { "usb", "interface#1", "idle" }) Assert.False(Input(id).IsRunning);
        var entry = model.RankedEntry;
        Assert.NotNull(entry);
        Assert.Equal([entry], _ranking.Entries);
        Assert.Equal(result.Total, entry!.Score);
        Assert.Equal("City Lights", entry.Title);
        Assert.Equal("Band", entry.Artist);
        Assert.Equal(["Lead", "Mic 2"], entry.Singers);
        Assert.Equal(1, _ranking.Rank(entry.Id));
        Play(model, CardStart + 1);
        Assert.Single(_ranking.Entries); // once
    }

    // Ported from KaraokeMultiMicModelTests.swift: testNobodySangNoCardNoRanking
    [Fact]
    public void Nobody_sang_no_card_no_ranking()
    {
        var model = Model();
        Play(model, 0.5);
        Sing(Input("usb"), new Singer { Silent = true });
        Play(model, CardStart + 0.1);
        Assert.Null(model.Result);
        Assert.Null(model.RankedEntry);
        Assert.Empty(_ranking.Entries);
    }

    // ---- The song's end (Karaoke pauses before it; the track no longer changes) ----

    // Ported from KaraokeMultiMicModelTests.swift: testTheCardComesInAtThePauseAndTheMicsCloseAfterTheLastLine
    [Fact]
    public void The_card_comes_in_at_the_pause_and_the_mics_close_after_the_last_line()
    {
        // The owner, 1 Dec 2026: the card comes in "at the pause", not as the last line goes. The mics still close and the song is scored then.
        var duration = CardStart + 40;
        _playing = new KaraokeNowPlaying("Long Outro", "Band", duration, 0);
        _picks = [new KaraokeMicPick("usb")];
        var model = Model();
        Play(model, 0.5);
        Sing(Input("usb"));
        model.Drain();
        // The last line gone: scored, ranked, mics closed, but no card in the outro.
        Play(model, CardStart + 0.1);
        Assert.NotNull(model.Result);
        Assert.False(Input("usb").IsRunning); // the mics close after the last line
        Assert.Single(_ranking.Entries);
        Assert.Null(model.CardStart); // no card while the outro plays
        Play(model, duration - 5);
        Assert.Null(model.CardStart);
        // Karaoke's pause at the end: the card is in.
        var stop = duration - EndLead;
        Play(model, stop, playing: false);
        model.SongReachedEnd();
        Assert.NotNull(model.CardStart);
        var card = model.CardStart!.Value;
        Assert.Equal(stop - KaraokeScoringModel.EndCardSettle, card, 1e-9);
        Assert.Equal(1, Lunalyr.Core.Karaoke.ScoreScreen.KaraokeInterlude.CardOpacity(stop, card, true));
        Assert.Single(_ranking.Entries); // still once
    }

    // Ported from KaraokeMultiMicModelTests.swift: testTheCardIsInByTheEndEvenWhenThePauseNeverComes
    [Fact]
    public void The_card_is_in_by_the_end_even_when_the_pause_never_comes()
    {
        // When the pause lands after the track has moved on, the card is still in by the song's last moments (the stage keeps it over the next song).
        var duration = CardStart + 40;
        _playing = new KaraokeNowPlaying("Long Outro", "Band", duration, 0);
        _picks = [new KaraokeMicPick("usb")];
        var model = Model();
        Play(model, 0.5);
        Sing(Input("usb"));
        model.Drain();
        Play(model, CardStart + 0.1);
        Play(model, duration - 3);
        Assert.Null(model.CardStart); // not yet
        var due = duration - EndLead - KaraokeScoringModel.EndCardSettle + 0.05;
        Play(model, due);
        Assert.NotNull(model.CardStart);
        Assert.Equal(due, model.CardStart!.Value, 1e-9); // in where the pause would have put it
        Assert.Single(_ranking.Entries);
    }

    // Ported from KaraokeMultiMicModelTests.swift: testASongKaraokeWontPauseGetsItsCardAsTheLastLineGoes
    [Fact]
    public void A_song_karaoke_wont_pause_gets_its_card_as_the_last_line_goes()
    {
        foreach (var now in new KaraokeNowPlaying?[] { new("Radio", "", 0, 0, IsStream: true), new("Jingle", "", 20, 0), null })
        {
            _playing = now;
            _picks = [new KaraokeMicPick("usb")];
            var model = Model();
            Play(model, 0.5);
            Sing(Input("usb"));
            model.Drain();
            Play(model, CardStart + 0.1);
            Assert.True(model.CardStart is not null, $"{now}");
            Assert.Equal(CardStart, model.CardStart!.Value, 1e-9);
        }
    }

    // Ported from KaraokeMultiMicModelTests.swift: testASongThatStopsAtItsEndBeforeTheCardStillGetsItOnce
    [Fact]
    public void A_song_that_stops_at_its_end_before_the_card_still_gets_it_once()
    {
        // The song ends half a second before the card would come in.
        var duration = CardStart - 0.5;
        Assert.True(duration >= KaraokeScoringModel.ShortestSong);
        _playing = new KaraokeNowPlaying("Late Ending", "Band", duration, 0);
        _picks = [new KaraokeMicPick("usb")];
        var model = Model();
        Play(model, 0.5);
        Sing(Input("usb"));
        model.Drain();
        Play(model, duration - 1.5);
        Assert.Null(model.Result); // not yet
        // Karaoke's pause, 0.75 s before the end: song time stops here.
        var stop = duration - EndLead;
        Play(model, stop, playing: false);
        Assert.NotNull(model.Result);
        Assert.True(model.Result!.Total >= 85);
        Assert.False(Input("usb").IsRunning);
        Assert.NotNull(model.CardStart);
        var card = model.CardStart!.Value;
        Assert.Equal(stop - KaraokeScoringModel.EndCardSettle, card, 1e-9);
        // The card is in while the song stands at its end.
        Assert.Equal(1, Lunalyr.Core.Karaoke.ScoreScreen.KaraokeInterlude.CardOpacity(stop, card, true));
        Assert.Single(_ranking.Entries);
        // Still paused, the pause's own signal, then play goes on past the old card time: still one.
        Play(model, stop, playing: false);
        model.SongReachedEnd();
        Play(model, stop + 0.3);
        Play(model, CardStart + 0.2);
        Assert.Single(_ranking.Entries); // exactly once per play-through
        // Played again from the start: a new play-through, a new score.
        Play(model, 0.2);
        Assert.Null(model.Result);
        Sing(Input("usb"));
        model.Drain();
        Play(model, stop, playing: false);
        Assert.NotNull(model.Result);
        Assert.Equal(2, _ranking.Entries.Count);
    }

    // Ported from KaraokeMultiMicModelTests.swift: testThePauseAtTheEndFinishesWhateverTheLyricOffset
    [Fact]
    public void The_pause_at_the_end_finishes_whatever_the_lyric_offset()
    {
        // A lyric offset of −0.5 s: lyric time is behind the player, and the player's position is the one compared with the duration.
        var duration = CardStart + 0.2;
        _playing = new KaraokeNowPlaying("Offset", "", duration, 0);
        _picks = [new KaraokeMicPick("usb")];
        var model = Model();
        Play(model, 0.5);
        Sing(Input("usb"));
        model.Drain();
        _host = 2000;
        _playing = _playing.Value with { Position = duration - 0.75 };
        model.Update("a", Song, duration - 1.25, false);
        Assert.NotNull(model.Result); // the player is 0.75 s from its end
        Assert.Single(_ranking.Entries);
        // And with no player position at all, Karaoke's pause signal does it.
        _playing = null;
        Play(model, 0.2, song: "b");
        Sing(Input("usb"));
        model.Drain();
        Play(model, duration - 1.25, playing: false, song: "b");
        Assert.Null(model.Result);
        model.SongReachedEnd();
        Assert.NotNull(model.Result);
        model.SongReachedEnd();
        Assert.Equal(2, _ranking.Entries.Count);
    }

    // Ported from KaraokeMultiMicModelTests.swift: testStreamsAndUnknownLengthsNeverEndEarly
    [Fact]
    public void Streams_and_unknown_lengths_never_end_early()
    {
        _picks = [new KaraokeMicPick("usb")];
        _playing = new KaraokeNowPlaying("Radio", "", 0, 0, IsStream: true);
        var model = Model();
        Play(model, 0.5);
        Assert.True(Input("usb").IsRunning);
        Assert.Null(model.Result);
        _playing = new KaraokeNowPlaying("Jingle", "", 12, 0);
        Play(model, 11.5);
        Assert.True(Input("usb").IsRunning); // a track too short for Karaoke's pause
        // A new song while the player still reports the last one's end position: lyric time is at the start, so it doesn't end.
        _playing = new KaraokeNowPlaying("Next", "", 200, 0);
        Play(model, 0.5, song: "next");
        _playing = _playing.Value with { Position = 239.5 };
        model.Update("next", Song, 0.6, true);
        Assert.Null(model.Result);
        Assert.True(Input("usb").IsRunning); // still listening
        Assert.False(KaraokeScoringModel.AtEnd(new KaraokeNowPlaying("", "", 240, double.NaN)));
        Assert.True(KaraokeScoringModel.AtEnd(new KaraokeNowPlaying("", "", 240, 239.1)));
        Assert.False(KaraokeScoringModel.AtEnd(new KaraokeNowPlaying("", "", 240, 238.9)));
    }

    // Windows' own: the loudest mic on the board is the voice that lights the lyrics.
    [Fact]
    public void The_loudest_mic_is_the_live_voice()
    {
        var quiet = new KaraokeLiveState { Time = 5, Level = 0.02, Voiced = true, Trail = [new(4.99, 0, 60)] };
        var loud = new KaraokeLiveState
        {
            Time = 5, Level = 0.2, Voiced = true, Trail = [new(4.98, 0, 67), new(4.99, null, null)],
            Events = [new KaraokeTechniqueEvent(KaraokeTechnique.Vibrato, 4.5, 3.8, 6.0, 30)],
        };
        var board = new KaraokeLiveBoard { Mics = [new("a", 0, "Lead", quiet), new("b", 1, "Alto", loud)] };
        var sample = KaraokeScoringModel.VoiceSample(board);
        Assert.NotNull(sample);
        Assert.Equal(0.2, sample!.Rms);
        Assert.Equal([67.0], sample.Trail.Select(p => p.Midi));
        Assert.Equal(0.5, sample.Vibrato, 1e-9);
        Assert.Equal(6.0, sample.VibratoRate);
        // A vibrato 1.5 s old no longer counts; nobody heard yet is no sample.
        var stale = board with { Mics = [new("b", 1, "Alto", loud with { Time = 6.1 })] };
        Assert.Equal(0, KaraokeScoringModel.VoiceSample(stale)!.Vibrato);
        Assert.Null(KaraokeScoringModel.VoiceSample(KaraokeLiveBoard.Empty));
    }
}
