using Lunalyr.Core.Karaoke.Night;
using Lunalyr.Core.Karaoke.ScoreScreen;
using Lunalyr.Core.Karaoke.Scoring;
using static Lunalyr.Core.Tests.Karaoke.Scoring.KaraokeScoringFixtures;

namespace Lunalyr.Core.Tests.Karaoke.Scoring;

/// <summary>
/// Skips within a song, and the strip's smoothness (the owner, 3 Dec 2026: "if i skip back a bit of the song, scoring
/// stops working, also scoring is incredibly like choppy"). Ported from the Mac's KaraokeSkipTests.swift (fbce9a6,
/// 9caf4d5). Fake inputs, a fake host clock and a fake player; nothing is heard.
/// </summary>
public class KaraokeSkipTests
{
    private double _host;
    /// <summary>Host seconds at song time 0 now: it moves with each skip.</summary>
    private double _zero = 1000;
    private readonly List<FakeInput> _inputs = [];
    private KaraokeNowPlaying? _playing;
    private readonly KaraokeRanking _ranking = new();
    private readonly TestDispatcher _dispatcher = new();

    private static double End => LastLineGone;

    private KaraokeScoringModel Model() => new(new KaraokeScoringModel.Options
    {
        Enabled = () => true,
        Picks = () => [new KaraokeMicPick("usb")],
        MakeInput = _ =>
        {
            var input = new FakeInput();
            _inputs.Add(input);
            return input;
        },
        NowPlaying = () => _playing,
        Ranking = _ranking,
        Dispatcher = _dispatcher,
        HostNow = () => _host,
        WallNow = () => _host,
    });

    /// <summary>The stage tells the model <paramref name="time"/>; a skip when it isn't where the host clock has the song.</summary>
    private void Play(KaraokeScoringModel model, double time, bool playing = true)
    {
        _host = Math.Max(_host + 0.01, _zero + time);
        _zero = _host - time;
        if (_playing is { } now) _playing = now with { Position = time };
        model.Update("a", Song, time, playing);
    }

    private void Sing(double from, double to, Singer? singer = null)
    {
        foreach (var frame in Perform(Song, singer ?? new Singer()))
        {
            if (frame.Time < from || frame.Time >= to) continue;
            _inputs[^1].OnFrame?.Invoke(new KaraokeInputFrame(frame.Time + _zero, new KaraokePitchReading(frame.Hz, 1, frame.Rms)));
        }
    }

    private void Settle(KaraokeScoringModel model)
    {
        model.Drain();
        _dispatcher.Pump();
    }

    // ---- Skipping back ----

    // Ported from KaraokeSkipTests.swift: testASkipBackAfterTheLastLineOpensTheMicsAgainAndReplacesTheScore
    [Fact]
    public void A_skip_back_after_the_last_line_opens_the_mics_again_and_replaces_the_score()
    {
        _playing = new KaraokeNowPlaying("City Lights", "Band", End + 30, 0);
        var model = Model();
        Play(model, 0.5);
        Sing(0, End, new Singer { Silent = true });
        Sing(0, End / 2);
        model.Drain();
        Play(model, End + 0.1);
        Assert.False(_inputs[^1].IsRunning);
        var first = model.RankedEntry;
        // Back into the song: listening again, the score and the card gone.
        var back = End - 6;
        Play(model, back);
        Assert.Equal(KaraokeScoringStatus.Listening, model.Status);
        Assert.True(_inputs[^1].IsRunning);
        Assert.Null(model.Result);
        Assert.Null(model.CardStart);
        Sing(back, End);
        Settle(model);
        Assert.True(model.Live.Time > back, "the strip moves again");
        Assert.Contains(model.Live.First.Trail, p => p.Midi is not null);
        Play(model, End + 0.1);
        Assert.NotNull(model.Result);
        var second = model.RankedEntry;
        Assert.NotNull(second);
        Assert.Equal([second], _ranking.Entries); // one score a play
        Assert.NotEqual(first?.Id, second!.Id);
    }

    // Ported from KaraokeSkipTests.swift: testASmallStepBackAfterTheEndIsNoSkip
    [Fact]
    public void A_small_step_back_after_the_end_is_no_skip()
    {
        _playing = new KaraokeNowPlaying("City Lights", "Band", End + 30, 0);
        var model = Model();
        Play(model, 0.5);
        Sing(0, End);
        model.Drain();
        Play(model, End + 0.1);
        var entry = model.RankedEntry;
        Assert.NotNull(entry);
        // The player's clock put right by less than a second, and playing on after the pause at the end.
        Play(model, End - 0.4);
        Play(model, End + 0.2);
        Assert.Equal(entry, model.RankedEntry);
        // Paused, dragged about: nothing until it plays.
        Play(model, End - 8, playing: false);
        Assert.Equal(entry, model.RankedEntry);
        Play(model, End - 8);
        Assert.Null(model.RankedEntry);
        Assert.Equal([entry], _ranking.Entries); // the first score stands until there is a new one
    }

    // Ported from KaraokeSkipTests.swift: testASkipBackMidSongGoesOnListening
    [Fact]
    public void A_skip_back_mid_song_goes_on_listening()
    {
        var model = Model();
        Play(model, 0.5);
        Sing(0, 9);
        Play(model, 9);
        Play(model, 5);
        Sing(5, 7);
        Settle(model);
        Assert.Single(_inputs);
        Assert.True(_inputs[0].IsRunning);
        Assert.Equal(7, model.Live.Time, 0.05);
        var times = model.Live.First.Trail.Select(p => p.Time).ToList();
        Assert.Equal(times.Order(), times);
        Assert.True(times[^1] <= 7);
    }

    // Ported from KaraokeSkipTests.swift: testTheStripGoesOnAfterSkipsBackMidSong
    [Fact]
    public void The_strip_goes_on_after_skips_back_mid_song()
    {
        // The whole way to the strip: after a skip back mid-song it is up at full strength and the voice being sung
        // now is on it, twice over.
        var model = Model();
        var stage = new KaraokeScoreStage();
        var night = new KaraokeNight();
        KaraokeStripState? Show(double time)
        {
            stage.Feed(new KaraokeScoreStage.Facts
            {
                Song = "a", Lines = Song, Time = time, Playing = true, Wall = _host, CardStart = model.CardStart, Result = model.Result,
                Entry = model.RankedEntry, Entries = _ranking.Entries, Board = model.Live,
            }, night);
            return stage.Frame(model.Live, time, _host, model.Status == KaraokeScoringStatus.Listening, reduced: false).Strip;
        }
        Play(model, 0.5);
        Sing(0, 9);
        Play(model, 9);
        foreach (var (back, until) in new[] { (5.0, 8.0), (3.0, 6.0) })
        {
            // The player stops for a moment around a seek, and goes on.
            Play(model, back, playing: false);
            Play(model, back);
            Assert.Equal(KaraokeScoringStatus.Listening, model.Status);
            Sing(back, until);
            Settle(model);
            Play(model, until);
            var strip = Show(until);
            Assert.NotNull(strip);
            Assert.Equal(1, strip!.Opacity, 0.01);
            Assert.Equal(until, strip.Board.Time, 0.05);
            var sung = strip.Board.First.Trail.Count(p => p.Time > back && p.Midi is not null);
            Assert.True(sung > 50, $"the voice since the skip to {back}: {sung}");
            Assert.Null(model.Result);
        }
    }

    // Ported from KaraokeSkipTests.swift: testThePartSungAgainTakesThePlaceOfTheFirst
    [Fact]
    public void The_part_sung_again_takes_the_place_of_the_first()
    {
        // The part sung again counts, once; the rest of the first time still does.
        var good = Perform(Song, new Singer());
        var once = new KaraokeScorer(Song);
        foreach (var frame in good) once.Add(frame);
        var whole = once.Score();
        foreach (var (back, until) in new[] { (6.0, 9.0), (8.7, 9.0) })
        {
            var scorer = new KaraokeScorer(Song);
            // All of it sung, but back..until silent the first time.
            foreach (var frame in good) scorer.Add(frame.Time >= back && frame.Time < until ? new KaraokeFrame(frame.Time, null, 0) : frame);
            foreach (var frame in good.Where(f => f.Time >= back && f.Time < until)) scorer.Add(frame);
            var score = scorer.Score();
            Assert.Equal(whole.Total, score.Total);
            Assert.Equal(whole.Details.VoicedShare, score.Details.VoicedShare, 0.01);
            var times = scorer.Frames.Select(f => f.Time).ToList();
            Assert.Equal(times.Order(), times);
            Assert.Equal(times.Count, times.Distinct().Count());
        }
    }

    // Ported from KaraokeSkipTests.swift: testSkippingAheadOverAPartSungBeforeKeepsIt
    [Fact]
    public void Skipping_ahead_over_a_part_sung_before_keeps_it()
    {
        var good = Perform(Song, new Singer());
        var scorer = new KaraokeScorer(Song);
        foreach (var frame in good.Where(f => f.Time < 10)) scorer.Add(frame);
        foreach (var frame in good.Where(f => f.Time >= 4 && f.Time < 5)) scorer.Add(frame);
        foreach (var frame in good.Where(f => f.Time >= 8)) scorer.Add(frame);
        Assert.Equal(good.Count, scorer.Frames.Count);
        var times = scorer.Frames.Select(f => f.Time).ToList();
        Assert.Equal(times.Order(), times);
        // The strip never draws a line across the skip.
        var trail = scorer.Live.Trail;
        for (var i = 1; i < trail.Count; i++)
            if (trail[i].Time - trail[i - 1].Time > 0.3) Assert.True(trail[i - 1].Midi is null || trail[i].Midi is null);
    }

    // Ported from KaraokeSkipTests.swift: testWhatWasHeardAgainReplacesWhatWasHeardFirst
    [Fact]
    public void What_was_heard_again_replaces_what_was_heard_first()
    {
        double[] heard = [1, 2, 3, 4, 5, 2.5, 3.5, 4.2];
        Assert.Equal([1, 2, 2.5, 3.5, 4.2, 5], KaraokeHarmonyFeed.Latest(heard, x => x));
        Assert.Equal([1, 2, 3], KaraokeHarmonyFeed.Latest([1.0, 2, 3], x => x));
    }

    // Ported from KaraokeSkipTests.swift: testTheCardsTimeStartsOverAfterASkipBack
    [Fact]
    public void The_cards_time_starts_over_after_a_skip_back()
    {
        var clock = new KaraokeInterludeClock();
        clock.Update("a", true, 0);
        clock.Update("a", false, 10);
        clock.Update("a", true, 40);
        Assert.Equal(30, clock.Held(41));
        clock.RestartHold();
        Assert.Equal(0, clock.Held(45));
    }

    // ---- Choppiness ----

    // Ported from KaraokeSkipTests.swift: testTheSongClockEasesJitterAndFollowsASeek
    [Fact]
    public void The_song_clock_eases_jitter_and_follows_a_seek()
    {
        // Frames a few ms early or late, as a busy main thread makes them, don't shake the mic's times; a seek is
        // followed at once.
        var clock = new KaraokeSongClock();
        double last = double.NegativeInfinity, worst = 0;
        for (var k = 0; k < 300; k++)
        {
            var host = 100 + k / 60.0;
            var late = k % 7 == 0 ? 0.06 : k % 3 == 0 ? 0.01 : 0;
            clock.Set(k / 60.0 - late, host, true);
            var now = clock.SongTime(host + 0.001);
            Assert.NotNull(now);
            Assert.True(now > last, "never back");
            if (k > 60) worst = Math.Max(worst, Math.Abs(now!.Value - last - 1.0 / 60));
            last = now!.Value;
        }
        Assert.True(worst < 0.008, $"against 60 ms taken as they come: {worst}");
        clock.Set(2, 106, true);
        Assert.Equal(2, clock.SongTime(106) ?? -1, 9);
        clock.Set(2.1, 107, false);
        Assert.Null(clock.SongTime(107));
        clock.Set(2.2, 110, true);
        Assert.Equal(2.2, clock.SongTime(110) ?? -1, 9); // from a pause: as told
    }

    // Ported from KaraokeSkipTests.swift: testANoteFullOfPinholesIsOneNote
    [Fact]
    public void A_note_full_of_pinholes_is_one_note()
    {
        // The owner's strip blanked a note whose pitch was lost for a frame every 60 ms: every piece was under the
        // shortest stretch drawn.
        var trail = Enumerable.Range(0, 100).Select(k => new KaraokeLivePoint(k / 100.0, null, k % 6 == 5 ? null : 60)).ToList();
        Assert.All(KaraokeSteadyTrail.Steady(trail), p => Assert.NotNull(p.Midi));
        Assert.Single(KaraokeHeldNotes.Bars(KaraokeSteadyTrail.Steady(trail)));
    }

    // Ported from KaraokeSkipTests.swift: testRestsAndLeapsStayOpenAndBlipsStillGo
    [Fact]
    public void Rests_and_leaps_stay_open_and_blips_still_go()
    {
        static double? Midi(int k) => k switch
        {
            < 30 => 60,
            < 45 => null,
            < 75 => 60,
            < 78 => 72,
            < 110 => 60,
            < 114 => null,
            _ => 67,
        };
        var steady = KaraokeSteadyTrail.Steady([.. Enumerable.Range(0, 150).Select(k => new KaraokeLivePoint(k / 100.0, null, Midi(k)))]);
        Assert.All(steady.Skip(30).Take(15), p => Assert.Null(p.Midi)); // a rest of 0.15 s
        Assert.All(steady.Skip(75).Take(3), p => Assert.Equal(60, p.Midi)); // a slip of 30 ms, bridged over
        Assert.All(steady.Skip(110).Take(4), p => Assert.Null(p.Midi)); // a leap to another note
    }

    // Ported from KaraokeSkipTests.swift: testTheLineGrowsSmoothlyThoughTheMicComesInBatches
    [Fact]
    public void The_line_grows_smoothly_though_the_mic_comes_in_batches()
    {
        // Batches of a tenth of a second: once the lag has settled, what is drawn grows every frame by the time that
        // passed.
        var lag = new KaraokeVoiceLag();
        var newest = 0.0;
        var shown = new List<double>();
        for (var k = 0; k < 600; k++)
        {
            var now = 1 + k / 60.0;
            var due = Math.Floor((now - 0.03) * 10) / 10;
            if (due > newest + 1e-9)
            {
                lag.Add(now - newest);
                newest = due;
            }
            var trail = Enumerable.Range(0, (int)Math.Round(newest * 100, MidpointRounding.AwayFromZero) + 1)
                .Select(i => new KaraokeLivePoint(i / 100.0, null, 60)).ToList();
            if (k > 120) shown.Add(KaraokeSteadyTrail.Cut(trail, now - lag.Value)[^1].Time);
        }
        var steps = shown.Skip(1).Zip(shown, (b, a) => b - a).ToList();
        Assert.True(steps.Max() < 0.022, $"{steps.Max()}");
        Assert.True(steps.Min() > 0.011, $"{steps.Min()}");
        Assert.True(lag.Value < 0.22, $"{lag.Value}");
    }

    // Ported from KaraokeSkipTests.swift: testTheWindowGlidesThoughItsStepsComeInBatches
    [Fact]
    public void The_window_glides_though_its_steps_come_in_batches()
    {
        // The window's steps come ten a second; drawn behind now it glides, and a new aim never makes it hop.
        var follow = KaraokeViewFollow.Start;
        var newest = 0.0;
        var shown = new List<double>();
        for (var k = 0; k < 600; k++)
        {
            var now = 1 + k / 60.0;
            var due = Math.Floor((now - 0.03) * 10) / 10;
            if (due > newest + 1e-9)
            {
                // A voice ten semitones up at 3 s, and down at 6.
                var midi = due < 3 ? 60.0 : due < 6 ? 70 : 57;
                follow = follow.Step([new("a", 0, midi, midi)], newest > 0 ? due - newest : 0).Marked(due);
                newest = due;
            }
            shown.Add(follow.CentreAt(now - 0.16));
        }
        var steps = shown.Skip(1).Zip(shown, (b, a) => b - a).ToList();
        // The fastest a glide of 13 semitones goes at tau, a frame.
        Assert.True(steps.Max(Math.Abs) < 13 / KaraokeViewFollow.Tau / 60 * 1.05);
        var turns = 0;
        for (var i = 1; i < steps.Count; i++)
            if (steps[i - 1] * steps[i] < -1e-9) turns++;
        Assert.True(turns <= 1, $"up, then down; never back and forth: {turns}");
        follow = follow.Marked(2);
        Assert.Equal([2.0], follow.Marks.Select(m => m.Time)); // a skip back forgets what came after
    }

    // Ported from KaraokeSkipTests.swift: testTheLagIgnoresSeeksAndKeepsWithinBounds
    [Fact]
    public void The_lag_ignores_seeks_and_keeps_within_bounds()
    {
        var lag = new KaraokeVoiceLag();
        lag.Add(5);
        lag.Add(-1);
        lag.Add(double.NaN);
        Assert.True(lag.IsFresh);
        for (var i = 0; i < 200; i++) lag.Add(0.59);
        Assert.True(lag.Value <= KaraokeVoiceLag.Most);
        for (var i = 0; i < 900; i++) lag.Add(0.001);
        Assert.Equal(KaraokeVoiceLag.Least, lag.Value, 0.001);
    }

    // Ported from KaraokeSkipTests.swift: testAVoiceIsHeldThroughUnclearFrames
    [Fact]
    public void A_voice_is_held_through_unclear_frames()
    {
        // A voice being followed is kept through frames too unclear to start one, never started by them, and let go
        // after a while.
        static KaraokePitchReading Frame(double d, double hz = 220) =>
            new(d < KaraokePitch.Threshold ? hz : null, 1 - d, 0.1, [new KaraokePitchCandidate(hz, d)]);
        var path = new KaraokePitchPath();
        Assert.Null(path.Push(Frame(0.2))); // not started by an unclear frame
        Assert.NotNull(path.Push(Frame(0.05)));
        for (var i = 0; i < KaraokePitchPath.HoldFrames; i++) Assert.NotNull(path.Push(Frame(0.25)));
        Assert.Null(path.Push(Frame(0.25))); // only so long
        path.Reset();
        path.Push(Frame(0.05));
        Assert.Null(path.Push(Frame(0.25, 330))); // not another note
        path.Reset();
        path.Push(Frame(0.05));
        Assert.Null(path.Push(Frame(0.4))); // not noise
    }
}
