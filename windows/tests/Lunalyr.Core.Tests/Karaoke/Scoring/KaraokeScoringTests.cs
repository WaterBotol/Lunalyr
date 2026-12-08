using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Parsing;
using static Lunalyr.Core.Tests.Karaoke.Scoring.KaraokeScoringFixtures;

namespace Lunalyr.Core.Tests.Karaoke.Scoring;

/// <summary>
/// Karaoke scoring, Tier 1: the pitch detector and the performance score, on synthetic signals and synthetic singers only.
/// Nothing here opens a microphone: the session is driven through a fake input.
/// </summary>
public class KaraokeScoringTests
{
    // ---- Pitch ----

    // Ported from KaraokeScoringTests.swift: testSinesWithinOnePercent
    [Fact]
    public void Sines_within_one_percent()
    {
        foreach (var rate in new[] { 44_100.0, 48_000.0 })
        foreach (var hz in new[] { 110.0, 220.0, 440.0 })
        foreach (var signal in new[] { Sine(hz, rate, KaraokePitch.FrameLength), Tone(hz, rate, KaraokePitch.FrameLength) })
        {
            var reading = KaraokePitch.Analyse(signal, rate);
            Assert.NotNull(reading.Hz);
            Assert.Equal(hz, reading.Hz!.Value, hz * 0.01);
            Assert.True(reading.Clarity > 0.85, $"{hz} Hz at {rate}");
        }
    }

    // Ported from KaraokeScoringTests.swift: testSinesThroughNoise
    [Fact]
    public void Sines_through_noise()
    {
        var random = new Seeded(7);
        foreach (var hz in new[] { 110.0, 220.0, 440.0 })
        {
            // About 12 dB signal-to-noise.
            var signal = Tone(hz, 44_100, KaraokePitch.FrameLength, 0.3).Select(s => s + (float)(0.09 * random.Signed())).ToArray();
            var reading = KaraokePitch.Analyse(signal, 44_100);
            Assert.Equal(hz, reading.Hz ?? 0, hz * 0.01);
        }
    }

    // Ported from KaraokeScoringTests.swift: testSilenceAndNoiseAreUnvoiced
    [Fact]
    public void Silence_and_noise_are_unvoiced()
    {
        var silence = new float[KaraokePitch.FrameLength];
        Assert.Null(KaraokePitch.Analyse(silence, 44_100).Hz);
        Assert.Equal(0, KaraokePitch.Analyse(silence, 44_100).Rms);
        var random = new Seeded(11);
        for (var n = 0; n < 20; n++)
        {
            var noise = new float[KaraokePitch.FrameLength];
            for (var i = 0; i < noise.Length; i++) noise[i] = (float)(0.2 * random.Signed());
            Assert.Null(KaraokePitch.Analyse(noise, 44_100).Hz);
        }
        // A tone too quiet to be singing.
        Assert.Null(KaraokePitch.Analyse(Sine(220, 44_100, 2048, 0.001), 44_100).Hz);
    }

    // Ported from KaraokeScoringTests.swift: testVibratoIsDetected
    [Fact]
    public void Vibrato_is_detected()
    {
        // 2 s of a 220 Hz voice with a 5.5 Hz ±50-cent vibrato, tracked every 10 ms: the vibrato is found at its rate.
        const double rate = 44_100.0;
        var count = (int)(2.0 * rate);
        var phase = 0.0;
        var signal = new float[count];
        for (var index = 0; index < count; index++)
        {
            var t = index / rate;
            var hz = 220 * Math.Pow(2, 50 * Math.Sin(2 * Math.PI * 5.5 * t) / 1200);
            phase += 2 * Math.PI * hz / rate;
            signal[index] = (float)(0.3 * (Math.Sin(phase) + 0.4 * Math.Sin(2 * phase)) / 1.4);
        }
        var cents = Track(signal, rate).Where(h => h is not null).Select(h => KaraokePitch.Cents(h!.Value, 220)).ToList();
        Assert.True(cents.Count > 150);
        var found = KaraokeScorer.Vibrato(cents, 100);
        Assert.NotNull(found);
        Assert.Equal(5.5, found!.Value.Rate, 0.4);
        Assert.True(found.Value.Extent > 25);
        // A plain held note has none, and a slow irregular wobble isn't vibrato.
        Assert.Null(KaraokeScorer.Vibrato(new double[120], 100));
        var wobble = Enumerable.Range(0, 120).Select(i => 40 * Math.Sin(i * 0.05 + 0.3) + 25 * Math.Sin(i * 0.13)).ToList();
        Assert.Null(KaraokeScorer.Vibrato(wobble, 100));
    }

    /// <summary>A reading whose frame could be any of <paramref name="periods"/> (Hz, d′); YIN's own pick is <paramref name="first"/>.</summary>
    private static KaraokePitchReading Reading(double first, params (double Hz, double Aperiodicity)[] periods) =>
        new(first, 0.9, 0.1, [.. periods.Select(p => new KaraokePitchCandidate(p.Hz, p.Aperiodicity))]);

    // Ported from KaraokeScoringTests.swift: testALongOctaveSlipDoesNotMoveTheNote
    [Fact]
    public void A_long_octave_slip_does_not_move_the_note()
    {
        // YIN's pick slips to a half or double for longer than the octave fold waits, while the true period is still
        // there: the note doesn't move. Down: twice the period is a little clearer (a creaky voice). Up: half the
        // period gets under YIN's threshold, so it is picked first, but the whole one is clearer (it always is).
        foreach (var (slip, whole, slipped) in new[] { (110.0, 0.12, 0.08), (440.0, 0.03, 0.13) })
        {
            var smoother = new KaraokePitchSmoother();
            var output = new List<double?>();
            for (var frame = 0; frame < 40; frame++)
            {
                var slipping = frame is >= 15 and < 23;
                output.Add(smoother.Push(slipping ? Reading(slip, (220, whole), (slip, slipped)) : Reading(220, (220, 0.03), (110, 0.05))).Hz);
            }
            foreach (var value in output.Skip(1)) Assert.True(Math.Abs((value ?? 0) - 220) <= 0.5, $"slip to {slip}: {value}");
        }
    }

    // Ported from KaraokeScoringTests.swift: testAClearerWholePeriodIsKept
    [Fact]
    public void A_clearer_whole_period_is_kept()
    {
        // Half the true period, under YIN's threshold but less clear than the whole one, for a whole second: never
        // taken, at a note's start or in it.
        foreach (var lead in new[] { 0, 20 })
        {
            var smoother = new KaraokePitchSmoother();
            for (var i = 0; i < lead; i++) smoother.Push(Reading(220, (220, 0.03)));
            for (var frame = 0; frame < 100; frame++)
            {
                var hz = smoother.Push(Reading(440, (440, 0.10), (220, 0.03))).Hz;
                if (frame > 0) Assert.True(Math.Abs((hz ?? 0) - 220) <= 0.5, $"frame {frame} after {lead}: {hz}");
            }
        }
    }

    // Ported from KaraokeScoringTests.swift: testASungLeapIsFollowed
    [Fact]
    public void A_sung_leap_is_followed()
    {
        // A note sung an octave up (its half is as clear as itself) and one a fifth up are both reached within 0.12 s.
        foreach (var target in new[] { 440.0, 330 })
        {
            var smoother = new KaraokePitchSmoother();
            int? arrived = null;
            for (var frame = 0; frame < 60; frame++)
            {
                var after = frame >= 20;
                var reading = after ? Reading(target, (target, 0.02), (target / 2, 0.02)) : Reading(220, (220, 0.02), (110, 0.02));
                if (after && arrived is null)
                {
                    if (smoother.Push(reading).Hz is { } hz && Math.Abs(hz - target) < 1) arrived = frame - 20;
                }
                else
                {
                    var hz = smoother.Push(reading).Hz;
                    if (arrived is not null) Assert.True(Math.Abs((hz ?? 0) - target) <= 1, $"to {target}: {hz}");
                }
            }
            Assert.True((arrived ?? 99) <= 12, $"to {target}: {arrived}");
        }
    }

    // Ported from KaraokeScoringTests.swift: testSmootherFoldsOctaveSlips
    [Fact]
    public void Smoother_folds_octave_slips()
    {
        var smoother = new KaraokePitchSmoother();
        var output = new[] { 220.0, 220, 220, 220, 440, 220, 220 }
            .Select(hz => smoother.Push(new KaraokePitchReading(hz, 0.9, 0.1)).Hz).ToList();
        Assert.Null(output[0]); // one voiced frame alone isn't singing yet
        foreach (var value in output.Skip(1)) Assert.Equal(220, value ?? 0, 0.01);
    }

    // Ported from KaraokeScoringTests.swift: testSmootherFoldsSlipsButTakesALastingOctave
    [Fact]
    public void Smoother_folds_slips_but_takes_a_lasting_octave()
    {
        // One or two frames an octave off are slips and folded; a third in a row is a sung octave, and the smoother moves to it.
        static List<double?> Run(params double[] pitches)
        {
            var smoother = new KaraokePitchSmoother();
            return [.. pitches.Select(hz => smoother.Push(new KaraokePitchReading(hz, 0.9, 0.1)).Hz)];
        }
        foreach (var value in Run(220, 220, 220, 220, 440, 440, 220, 220).Skip(1)) Assert.Equal(220, value ?? 0, 0.01);
        foreach (var value in Run(220, 220, 220, 220, 110, 110, 220).Skip(1)) Assert.Equal(220, value ?? 0, 0.01);
        var leap = Run(220, 220, 220, 220, 440, 440, 440, 440, 440);
        Assert.Equal(220, leap[5] ?? 0, 0.01); // two frames: still folded
        Assert.Equal(440, leap[6] ?? 0, 0.01); // the third: taken, the folded two unfolded
        Assert.Equal(440, leap[8] ?? 0, 0.01);
        var dive = Run(440, 440, 440, 440, 220, 220, 220, 220);
        Assert.Equal(220, dive[6] ?? 0, 0.01); // and down
        Assert.Equal(3, KaraokePitchSmoother.OctaveAccept);
    }

    // ---- Scores ----

    // Ported from KaraokeScoringTests.swift: testWeightsAddToHundred
    [Fact]
    public void Weights_add_to_hundred()
    {
        Assert.Equal(100, KaraokeScoring.PresencePoints + KaraokeScoring.TimingPoints + KaraokeScoring.SteadinessPoints
                          + KaraokeScoring.ExpressionPoints + KaraokeScoring.PitchPoints);
        Assert.Equal("Performance score (no melody data)", KaraokeScore.Label);
    }

    // Ported from KaraokeScoringTests.swift: testOnTimeSteadySingerScoresHigh
    [Fact]
    public void On_time_steady_singer_scores_high()
    {
        var (score, scorer) = Score(Song, new Singer());
        AssertFinite(score);
        Assert.True(score.Total >= 90, score.ToString());
        Assert.True(score.Presence.Share > 28 / 30.0);
        Assert.True(score.Timing.Share > 24 / 25.0);
        Assert.True(score.Steadiness.Share > 23 / 25.0);
        Assert.True(score.Expression.Share > 17 / 20.0);
        Assert.Equal(0, score.Details.Offset, 0.02);
        Assert.Equal(8, score.Details.HeldMeasured);
        // Every held word was a long tone.
        Assert.Equal(8, scorer.Live.Events.Count(e => e.Kind == KaraokeTechnique.LongTone));
        Assert.All(scorer.Live.Events, e => Assert.NotEqual(KaraokeTechnique.Vibrato, e.Kind));
    }

    // Ported from KaraokeScoringTests.swift: testSilentSingerScoresNothing
    [Fact]
    public void Silent_singer_scores_nothing()
    {
        var (score, scorer) = Score(Song, new Singer { Silent = true });
        AssertFinite(score);
        Assert.Equal(0, score.Presence.Points);
        Assert.Equal(0, score.Total);
        Assert.Null(scorer.Live.Reference);
        Assert.Empty(scorer.Live.Events);
        // And with no frames at all.
        var empty = new KaraokeScorer(Song).Score();
        AssertFinite(empty);
        Assert.Equal(0, empty.Total);
    }

    // Ported from KaraokeScoringTests.swift: testSteadyDelayCostsNothing
    [Fact]
    public void Steady_delay_costs_nothing()
    {
        var onTime = Score(Song, new Singer()).Score;
        var late = Score(Song, new Singer { Offset = 0.15 }).Score;
        Assert.Equal(0.15, late.Details.Offset, 0.02);
        Assert.True(late.Timing.Share > 24 / 25.0);
        Assert.True(late.Presence.Share > 28 / 30.0);
        Assert.True(Math.Abs(late.Total - onTime.Total) <= 1);
    }

    // Ported from KaraokeScoringTests.swift: testJitteryTimingLosesPoints
    [Fact]
    public void Jittery_timing_loses_points()
    {
        var onTime = Score(Song, new Singer()).Score;
        var jittery = Score(Song, new Singer { Jitter = 0.3, Seed = 5 }).Score;
        AssertFinite(jittery);
        Assert.True(jittery.Timing.Share < onTime.Timing.Share - 5 / 25.0, jittery.Details.ToString());
        Assert.True(jittery.Details.OnTimeShare < 0.8);
    }

    // Ported from KaraokeScoringTests.swift: testWobblyLongTonesLoseSteadiness
    [Fact]
    public void Wobbly_long_tones_lose_steadiness()
    {
        var steady = Score(Song, new Singer()).Score;
        var (wobbly, scorer) = Score(Song, new Singer { Wobble = 60, Seed = 3 });
        AssertFinite(wobbly);
        Assert.True(wobbly.Steadiness.Share < steady.Steadiness.Share - 8 / 25.0, wobbly.Details.ToString());
        Assert.True(wobbly.Details.HeldSpread > 20);
        Assert.True(scorer.Live.Events.Count(e => e.Kind == KaraokeTechnique.LongTone) < 8);
    }

    // Ported from KaraokeScoringTests.swift: testCleanVibratoKeepsSteadinessAndIsNoticed
    [Fact]
    public void Clean_vibrato_keeps_steadiness_and_is_noticed()
    {
        var (score, scorer) = Score(Song, new Singer { Vibrato = (5.5, 40) });
        Assert.True(score.Steadiness.Share > 23 / 25.0, score.Details.ToString());
        Assert.True(score.Details.VibratoNotes >= 6);
        var vibrato = scorer.Live.Events.Where(e => e.Kind == KaraokeTechnique.Vibrato).ToList();
        Assert.True(vibrato.Count >= 6);
        foreach (var e in vibrato) Assert.Equal(5.5, e.Rate ?? 0, 0.5);
    }

    // Ported from KaraokeScoringTests.swift: testLegatoSingingStillTimes
    [Fact]
    public void Legato_singing_still_times()
    {
        var (score, _) = Score(Song, new Singer { Legato = true });
        Assert.True(score.Timing.Share > 20 / 25.0, score.Details.ToString());
        Assert.True(score.Presence.Share > 28 / 30.0);
    }

    // Ported from KaraokeScoringTests.swift: testLineTimedSong
    [Fact]
    public void Line_timed_song()
    {
        // Line-timed lyrics: words are estimated, so only line starts are timed (with the wider tolerance) and held runs
        // stand in for long words.
        var lines = Song.Select(line => line.IsInstrumental ? line : LyricLines.MakeLine(line.Text, line.Start, line.End)).ToList();
        Assert.All(lines, line => Assert.False(line.WordTimed));
        var (score, _) = Score(lines, new Singer());
        AssertFinite(score);
        Assert.False(score.Details.WordTimed);
        Assert.Equal(8, score.Details.OnsetsExpected);
        Assert.True(score.Timing.Share > 20 / 25.0, score.Details.ToString());
        Assert.True(score.Presence.Share > 25 / 30.0);
        Assert.True(score.Total > 60);
    }

    // Ported from KaraokeScoringTests.swift: testInstrumentalBreakSingingCostsLittle
    [Fact]
    public void Instrumental_break_singing_costs_little()
    {
        // Humming through the break: a mild cost, not a wipe-out.
        var frames = Perform(Song, new Singer());
        var breakLine = Song.First(line => line.IsInstrumental);
        for (var index = 0; index < frames.Count; index++)
            if (frames[index].Time > breakLine.Start - 0.55 && frames[index].Time < breakLine.End - 0.1)
                frames[index] = frames[index] with { Hz = 180, Rms = 0.1 };
        var scorer = new KaraokeScorer(Song);
        foreach (var frame in frames) scorer.Add(frame);
        var score = scorer.Score();
        Assert.True(score.Details.GapShare > 0.9);
        Assert.True(score.Presence.Share > 0.7);
        Assert.True(score.Presence.Share < 0.8);
    }

    // Ported from KaraokeScoringTests.swift: testDeterministic
    [Fact]
    public void Deterministic()
    {
        var a = Score(Song, new Singer { Jitter = 0.2, Wobble = 30, Seed = 9 });
        var b = Score(Song, new Singer { Jitter = 0.2, Wobble = 30, Seed = 9 });
        Assert.Equal(a.Score, b.Score);
        Assert.Equal(a.Scorer.Live, b.Scorer.Live);
        Assert.Equal(a.Score, a.Scorer.Score()); // scoring twice gives the same result
    }

    // Ported from KaraokeScoringTests.swift: testLiveTrailIsRelativeToTheSingersMedian
    [Fact]
    public void Live_trail_is_relative_to_the_singers_median()
    {
        var scorer = new KaraokeScorer(Song);
        foreach (var frame in Perform(Song, new Singer()).Where(f => f.Time < 4.0)) scorer.Add(frame);
        var live = scorer.Live;
        Assert.True((live.Trail.Count > 0 ? live.Trail[^1].Time - live.Trail[0].Time : 0) <= KaraokeScoring.TrailSeconds + 0.011);
        Assert.NotNull(live.Reference);
        var voiced = live.Trail.Where(p => p.Cents is not null).Select(p => p.Cents!.Value).ToList();
        Assert.NotEmpty(voiced);
        // The median sits inside what was sung.
        Assert.True(voiced.Min() <= 10);
        Assert.True(voiced.Max() >= -10);
    }

    // ---- End to end, from samples ----

    // Ported from KaraokeScoringTests.swift: testFromSamples
    [Fact]
    public void From_samples()
    {
        // Audio of the first two lines sung as tones, through the detector, the smoother and the scorer.
        var lines = Song.Take(2).ToList();
        var frames = Perform(lines, new Singer());
        const double rate = 44_100.0;
        var hop = (int)(KaraokePitch.HopSeconds * rate);
        var signal = new float[(int)((frames[^1].Time + 0.1) * rate) + KaraokePitch.FrameLength];
        var phase = 0.0;
        for (var index = 0; index < signal.Length; index++)
        {
            var t = index / rate;
            var frame = frames[Math.Min(frames.Count - 1, (int)(t * 100))];
            if (frame.Hz is not { } hz) continue;
            phase += 2 * Math.PI * hz / rate;
            signal[index] = (float)(frame.Rms * 2 * (Math.Sin(phase) + 0.4 * Math.Sin(2 * phase)) / 1.4);
        }
        var scorer = new KaraokeScorer(lines);
        var smoother = new KaraokePitchSmoother();
        for (var start = 0; start + KaraokePitch.FrameLength <= signal.Length; start += hop)
        {
            var reading = smoother.Push(KaraokePitch.Analyse(signal.AsSpan(start, KaraokePitch.FrameLength), rate));
            var centre = (start + KaraokePitch.FrameLength / 2.0) / rate;
            scorer.Add(new KaraokeFrame(centre, reading.Hz, reading.Rms));
        }
        var score = scorer.Score();
        AssertFinite(score);
        Assert.True(score.Presence.Share > 25 / 30.0, score.Details.ToString());
        Assert.True(score.Timing.Share > 20 / 25.0, score.Details.ToString());
        Assert.True(score.Steadiness.Share > 20 / 25.0, score.Details.ToString());
    }

    // ---- The session, through a fake input ----

    // Ported from KaraokeScoringTests.swift: testSessionFeedsTheScorer
    [Fact]
    public void Session_feeds_the_scorer()
    {
        var input = new FakeInput();
        // Host time 100 s is the song's start; nothing before it counts.
        var session = new KaraokeScoringSession(Song, input, host => host >= 100 ? host - 100 : null, _ => { });
        Assert.False(input.IsRunning);
        session.Start(new KaraokeMicPick("test-device", 1));
        Assert.Equal(new KaraokeMicPick("test-device", 1), input.StartedWith);
        input.OnFrame?.Invoke(new KaraokeInputFrame(50, new KaraokePitchReading(200, 1, 0.1)));
        foreach (var frame in Perform(Song, new Singer()))
            input.OnFrame?.Invoke(new KaraokeInputFrame(frame.Time + 100, new KaraokePitchReading(frame.Hz, 1, frame.Rms)));
        session.Drain();
        var score = session.Stop();
        Assert.False(input.IsRunning);
        Assert.True(score.Total >= 85, score.ToString());
    }
}

/// <summary>The app's scoring model, driven with a fake input and a fake host clock: when it opens the input, when it closes it, and the end-of-song result.</summary>
public class KaraokeScoringModelTests
{
    /// <summary>Host seconds = song seconds + 1000 while playing.</summary>
    private double _host;
    private bool _enabled = true;
    private readonly List<FakeInput> _inputs = [];
    private readonly TestDispatcher _dispatcher = new();

    private KaraokeScoringModel Model() => new(new KaraokeScoringModel.Options
    {
        Enabled = () => _enabled,
        Picks = () => [new KaraokeMicPick("mixer-aux")],
        MakeInput = _ =>
        {
            var input = new FakeInput();
            _inputs.Add(input);
            return input;
        },
        Dispatcher = _dispatcher,
        HostNow = () => _host,
        WallNow = () => _host,
    });

    private void Play(KaraokeScoringModel model, double time, bool playing = true, string song = "a", IReadOnlyList<LyricLine>? lines = null)
    {
        _host = time + 1000;
        model.Update(song, lines ?? Song, time, playing);
    }

    private static void Sing(FakeInput input)
    {
        foreach (var frame in Perform(Song, new Singer()))
            input.OnFrame?.Invoke(new KaraokeInputFrame(frame.Time + 1000, new KaraokePitchReading(frame.Hz, 1, frame.Rms)));
    }

    // Ported from KaraokeScoringTests.swift: testStaysClosedWhileScoringIsOff
    [Fact]
    public void Stays_closed_while_scoring_is_off()
    {
        _enabled = false;
        var model = Model();
        Play(model, 3);
        Assert.Empty(_inputs);
        Assert.Equal(KaraokeScoringStatus.Off, model.Status);
    }

    // Ported from KaraokeScoringTests.swift: testOpensOnlyWhileATimedSongPlays
    [Fact]
    public void Opens_only_while_a_timed_song_plays()
    {
        var model = Model();
        Play(model, 1, playing: false);
        Assert.Empty(_inputs); // paused: nothing opened
        Play(model, 1);
        var input = Assert.Single(_inputs);
        Assert.Equal(1, input.Asked);
        Assert.Equal(new KaraokeMicPick("mixer-aux"), input.StartedWith);
        Assert.True(input.IsRunning);
        Assert.Equal(KaraokeScoringStatus.Listening, model.Status);
        Play(model, 2, playing: false);
        Assert.False(input.IsRunning); // pausing closes the mic
        Play(model, 2);
        Assert.True(input.IsRunning); // and playing opens it again
        Assert.Single(_inputs); // the same song keeps its scorer
        _enabled = false;
        model.Refresh();
        Assert.False(input.IsRunning);
        Assert.Equal(KaraokeScoringStatus.Off, model.Status);
    }

    // Ported from KaraokeScoringTests.swift: testUntimedOrMissingLyricsNeverOpen
    [Fact]
    public void Untimed_or_missing_lyrics_never_open()
    {
        var model = Model();
        Play(model, 3, lines: []);
        Play(model, 3, lines: [new LyricLine { Start = 0, End = 9, Text = "", IsInstrumental = true }]);
        Assert.Empty(_inputs);
        Assert.Equal(KaraokeScoringStatus.Waiting, model.Status);
    }

    // Ported from KaraokeScoringTests.swift: testDeniedAccessNeverOpens
    [Fact]
    public void Denied_access_never_opens()
    {
        var model = new KaraokeScoringModel(new KaraokeScoringModel.Options
        {
            Enabled = () => true,
            Picks = () => [new KaraokeMicPick("mic")],
            MakeInput = _ => new FakeInput { Granted = false },
            Dispatcher = _dispatcher,
            HostNow = () => 0,
        });
        model.Update("a", Song, 3, true);
        Assert.Equal(KaraokeScoringStatus.Denied, model.Status);
        model.Update("a", Song, 3.1, true);
        Assert.Equal(KaraokeScoringStatus.Denied, model.Status);
    }

    // Ported from KaraokeScoringTests.swift: testANewSongStartsOver
    [Fact]
    public void A_new_song_starts_over()
    {
        var model = Model();
        Play(model, 3);
        var first = Assert.Single(_inputs);
        Play(model, 0.5, song: "b");
        Assert.False(first.IsRunning);
        Assert.Equal(2, _inputs.Count);
        Assert.True(_inputs[1].IsRunning);
        Assert.Null(model.Result);
        Assert.Equal(KaraokeLiveState.Empty, model.Live.First);
    }

    // Ported from KaraokeScoringTests.swift: testTheCardComesAfterTheLastLine
    [Fact]
    public void The_card_comes_after_the_last_line()
    {
        var model = Model();
        Play(model, 0.5);
        var input = Assert.Single(_inputs);
        // No player to pause the song at its end: the card comes as the last line goes, and only then is its time set.
        var card = LastLineGone;
        Assert.Null(model.CardStart); // not set before the singing is over
        Sing(input);
        Play(model, card - 0.5);
        Assert.Null(model.Result);
        Play(model, card + 0.1);
        Assert.Equal(card, model.CardStart!.Value, 1e-9);
        Assert.NotNull(model.Result);
        Assert.True(model.Result!.Total >= 85);
        Assert.False(input.IsRunning); // the mic closes once the singing is over
        Play(model, card + 1);
        Assert.False(input.IsRunning);
    }

    // Ported from KaraokeScoringTests.swift: testNoCardWhenNothingWasSung
    [Fact]
    public void No_card_when_nothing_was_sung()
    {
        var model = Model();
        Play(model, 0.5);
        Play(model, LastLineGone + 0.1);
        Assert.Null(model.Result); // no result, so no card is drawn
    }

    // Ported from KaraokeScoringTests.swift: testARomanisationArrivingKeepsTheScore
    [Fact]
    public void A_romanisation_arriving_keeps_the_score()
    {
        var model = Model();
        Play(model, 3);
        var romanised = Song.ToList();
        romanised[0] = romanised[0] with { Romanization = "wi shingu za naito" };
        romanised[1] = romanised[1] with { Translation = "nous chantons la nuit" };
        Play(model, 3.5, lines: romanised);
        Assert.True(Assert.Single(_inputs).IsRunning);
        // New timing is a new song.
        var moved = Song.ToList();
        moved[0] = moved[0] with { Start = moved[0].Start + 0.5 };
        Play(model, 4, lines: moved);
        Assert.Equal(2, _inputs.Count);
    }

    // Ported from KaraokeScoringTests.swift: testPlayingAgainScoresAgain
    [Fact]
    public void Playing_again_scores_again()
    {
        var model = Model();
        Play(model, 0.5);
        Sing(Assert.Single(_inputs));
        Play(model, LastLineGone + 0.1);
        Assert.NotNull(model.Result);
        Play(model, 0.2);
        Assert.Null(model.Result); // back at the start: a fresh score
        Assert.Equal(2, _inputs.Count);
        Assert.True(_inputs[1].IsRunning);
    }

    // Ported from KaraokeScoringTests.swift: testAnInputThatStopsIsReopenedThenGivenUp
    [Fact]
    public void An_input_that_stops_is_reopened_then_given_up()
    {
        var model = Model();
        Play(model, 3);
        var input = Assert.Single(_inputs);
        for (var attempt = 1; attempt <= KaraokeScoringModel.MaximumRestarts; attempt++)
        {
            input.Stop(); // the device went away
            Play(model, 3 + attempt * 0.1);
            Assert.True(input.IsRunning, $"reopened, attempt {attempt}");
            Assert.Equal(KaraokeScoringStatus.Listening, model.Status);
        }
        input.Stop();
        Play(model, 4);
        Assert.False(input.IsRunning);
        Assert.Equal(KaraokeScoringStatusKind.Failed, model.Status.Kind);
    }
}
