using System.Diagnostics;
using Lunalyr.Core.Karaoke.Scoring;
using static Lunalyr.Core.Tests.Karaoke.Scoring.KaraokeScoringFixtures;

namespace Lunalyr.Core.Tests.Karaoke.Scoring;

/// <summary>
/// Key fit: the harmony analysis on synthetic chords (sums of sines with harmonics), the fit of held notes, Key fit left
/// out, the feed, the model's use of the PC's audio, and the analysis's CPU cost. Nothing here plays sound or opens a
/// capture.
/// </summary>
public class KaraokeKeyFitTests
{
    // ---- Synthetic music ----

    /// <summary>A chord voiced as a bass root (octave 2), the triad from octave 3 and the root again in octave 4.</summary>
    internal static double[] Voicing(KaraokeChord chord)
    {
        var third = chord.Minor ? 3.0 : 4.0;
        double root = chord.Root;
        return [36 + root, 48 + root, 48 + root + third, 48 + root + 7, 60 + root];
    }

    /// <summary><paramref name="chords"/> (each with its length in seconds) at <paramref name="rate"/>, mono, tuned <paramref name="tuning"/> cents from A440, each note with six harmonics at 1/h, with white noise of RMS <paramref name="noise"/>.</summary>
    internal static float[] Music(IEnumerable<(KaraokeChord Chord, double Seconds)> chords, double rate = KaraokeHarmony.AnalysisRate,
                                  double tuning = 0, double amplitude = 0.03, double noise = 0, ulong seed = 1)
    {
        var samples = new List<double>();
        foreach (var (chord, seconds) in chords)
        {
            var count = (int)(seconds * rate);
            var segment = new double[count];
            foreach (var midi in Voicing(chord))
            {
                var hz = 440 * Math.Pow(2, (midi - 69 + tuning / 100) / 12);
                for (var h = 1; h <= 6; h++)
                {
                    if (hz * h >= rate * 0.45) continue;
                    var step = 2 * Math.PI * hz * h / rate;
                    for (var i = 0; i < count; i++) segment[i] += Math.Sin(i * step) * (amplitude / h);
                }
            }
            samples.AddRange(segment);
        }
        if (noise > 0)
        {
            var random = new Seeded(seed);
            for (var i = 0; i < samples.Count; i++) samples[i] += noise * 1.732 * random.Signed();
        }
        return [.. samples.Select(s => (float)s)];
    }

    internal static KaraokeChord Chord(string name) => KaraokeChord.All.First(c => c.Name == name);

    internal static List<(KaraokeChord, double)> Progression(IEnumerable<string> names, double seconds = 2) =>
        [.. names.Select(n => (Chord(n), seconds))];

    internal static KaraokeHarmony.Track TrackOf(IEnumerable<(KaraokeChord, double)> chords, double tuning = 0, double noise = 0) =>
        new(new KaraokeHarmony.Analyser().Frames(Music(chords, tuning: tuning, noise: noise)));

    /// <summary>The share of moments whose chord is the one playing, leaving out <paramref name="margin"/> either side of each change (the window straddles it).</summary>
    private static double Accuracy(KaraokeHarmony.Track track, IEnumerable<(KaraokeChord Chord, double Seconds)> chords, double margin = 0.4)
    {
        var bounds = new List<(double Start, double End, KaraokeChord Chord)>();
        var t = 0.0;
        foreach (var (chord, seconds) in chords)
        {
            bounds.Add((t, t + seconds, chord));
            t += seconds;
        }
        int right = 0, judged = 0;
        foreach (var moment in track.Moments)
        {
            var span = bounds.FirstOrDefault(b => moment.Time >= b.Start + margin && moment.Time <= b.End - margin);
            if (span == default) continue;
            judged++;
            if (moment.Chord == span.Chord) right++;
        }
        return judged > 0 ? (double)right / judged : 0;
    }

    // ---- Chroma, key, chords ----

    // Ported from KaraokeKeyFitTests.swift: testChromaPeaksOnTheChordTones
    [Fact]
    public void Chroma_peaks_on_the_chord_tones()
    {
        var analyser = new KaraokeHarmony.Analyser();
        foreach (var name in new[] { "C", "Am", "F#", "Ebm", "B", "Gm" })
        {
            var chord = Chord(name);
            var chroma = analyser.Frames(Music([(chord, 1.5)])).Select(f => KaraokeHarmony.Chroma(f, 0)).ToList();
            var mean = Enumerable.Range(0, 12).Select(p => chroma.Sum(c => c[p]) / chroma.Count).ToArray();
            var top = Enumerable.Range(0, 12).OrderByDescending(p => mean[p]).Take(3).ToHashSet();
            Assert.True(top.SetEquals(chord.Tones), $"{name}: {string.Join(" ", mean.Select(m => m.ToString("0.00")))}");
        }
    }

    // Ported from KaraokeKeyFitTests.swift: testEveryTriadIsFound
    [Fact]
    public void Every_triad_is_found()
    {
        var chords = KaraokeChord.All.Select(c => (c, 1.5)).ToList();
        Assert.True(Accuracy(TrackOf(chords), chords) >= 0.95);
    }

    // Ported from KaraokeKeyFitTests.swift: testAProgressionsChordsAreFound
    [Fact]
    public void A_progressions_chords_are_found()
    {
        var chords = Progression(["G", "C", "D", "G", "Em", "C", "D", "G"]);
        var twice = chords.Concat(chords).ToList();
        var track = TrackOf(twice);
        Assert.True(Accuracy(track, twice) >= 0.97);
        var confident = track.Moments.Count(m => m.ChordConfidence >= KaraokeScoring.KeyFitMinimumConfidence);
        Assert.True((double)confident / track.Moments.Count > 0.85);
    }

    // Ported from KaraokeKeyFitTests.swift: testChordsThroughNoise
    [Fact]
    public void Chords_through_noise()
    {
        // About 10 dB under the music.
        var chords = Progression(["A", "D", "E", "A", "F#m", "D", "E", "A"]);
        var track = TrackOf(chords, noise: 0.025);
        Assert.True(Accuracy(track, chords) >= 0.9);
        Assert.Equal(new KaraokeKey(9, false), track.Key);
    }

    // Ported from KaraokeKeyFitTests.swift: testEveryKeyIsFound
    [Fact]
    public void Every_key_is_found()
    {
        // I–IV–V–I in each major key, i–iv–V–i in each minor (harmonic V).
        for (var tonic = 0; tonic < 12; tonic++)
        {
            var major = new[] { 0, 5, 7, 0 }.Select(s => (new KaraokeChord((tonic + s) % 12, false), 2.0));
            var minor = new[] { (0, true), (5, true), (7, false), (0, true) }.Select(s => (new KaraokeChord((tonic + s.Item1) % 12, s.Item2), 2.0));
            Assert.Equal(new KaraokeKey(tonic, false), TrackOf(major).Key);
            Assert.Equal(new KaraokeKey(tonic, true), TrackOf(minor).Key);
        }
    }

    // Ported from KaraokeKeyFitTests.swift: testTheKeyFollowsTheSongOverTime
    [Fact]
    public void The_key_follows_the_song_over_time()
    {
        // 40 s in G major, then 40 s in E-flat major: the windowed key moves.
        var g = Progression(["G", "C", "D", "G"], 2.5);
        var eb = Progression(["Eb", "Ab", "Bb", "Eb"], 2.5);
        var track = TrackOf(Enumerable.Repeat(g, 4).SelectMany(x => x).Concat(Enumerable.Repeat(eb, 4).SelectMany(x => x)));
        var early = track.Moments.Where(m => m.Time > 5 && m.Time < 20).ToList();
        var late = track.Moments.Where(m => m.Time > 60 && m.Time < 75).ToList();
        Assert.All(early, m => Assert.Equal(new KaraokeKey(7, false), m.Key));
        Assert.All(late, m => Assert.Equal(new KaraokeKey(3, false), m.Key));
        Assert.True(early.Min(m => m.KeyConfidence) > 0.5);
    }

    // Ported from KaraokeKeyFitTests.swift: testTheSongsOwnTuningIsFollowed
    [Fact]
    public void The_songs_own_tuning_is_followed()
    {
        // A = 432 Hz: about 32 cents flat.
        var chords = Progression(["D", "G", "A", "D", "Bm", "G", "A", "D"]);
        var track = TrackOf(chords, tuning: -31.8);
        Assert.Equal(-31.8, track.Tuning, 4.0);
        Assert.True(Accuracy(track, chords) >= 0.95);
        Assert.Equal(0, TrackOf(chords).Tuning, 4.0);
    }

    // Ported from KaraokeKeyFitTests.swift: testSilenceAndNoiseHaveNoChord
    [Fact]
    public void Silence_and_noise_have_no_chord()
    {
        var analyser = new KaraokeHarmony.Analyser();
        var silent = new KaraokeHarmony.Track(analyser.Frames(new float[11025 * 3]));
        Assert.All(silent.Moments, m => Assert.True(m.Silent && m.Chord is null));
        var random = new Seeded(7);
        var noise = new float[11025 * 5];
        for (var i = 0; i < noise.Length; i++) noise[i] = (float)(0.05 * random.Signed());
        var hiss = new KaraokeHarmony.Track(analyser.Frames(noise));
        var chordless = hiss.Moments.Count(m => m.Chord is null || m.ChordConfidence < KaraokeScoring.KeyFitMinimumConfidence);
        Assert.True((double)chordless / hiss.Moments.Count > 0.9);
    }

    // ---- The live stream ----

    // Ported from KaraokeKeyFitTests.swift: testTheStreamResamplesAndStampsOnTheHostClock
    [Fact]
    public void The_stream_resamples_and_stamps_on_the_host_clock()
    {
        foreach (var rate in new[] { 48_000.0, 44_100.0 })
        {
            var chords = Progression(["C", "F", "G", "C"]);
            var stereo = Music(chords, rate);
            var stream = new KaraokeHarmony.Stream();
            var frames = new List<KaraokeHarmony.Frame>();
            const int chunk = 512;
            for (var offset = 0; offset < stereo.Length; offset += chunk)
            {
                var count = Math.Min(chunk, stereo.Length - offset);
                var piece = stereo.AsSpan(offset, count);
                frames.AddRange(stream.Push(piece, piece, rate, 100 + offset / rate));
            }
            Assert.NotEmpty(frames);
            Assert.Equal(100 + KaraokeHarmony.WindowLength / 2.0 / KaraokeHarmony.AnalysisRate, frames[0].Time, 0.002);
            var expectedCount = (8 * KaraokeHarmony.AnalysisRate - KaraokeHarmony.WindowLength) / KaraokeHarmony.HopLength + 1;
            Assert.Equal(Math.Floor(expectedCount), frames.Count, 2.0);
            var track = new KaraokeHarmony.Track(frames.Select(f => f with { Time = f.Time - 100 }));
            Assert.True(Accuracy(track, chords) >= 0.95, $"{rate} Hz");
            // A gap in the stamps starts the windows over.
            var restarted = stream.Push(stereo.AsSpan(0, 4_800), [], rate, 500);
            Assert.Empty(restarted); // a new window needs 4096 fresh samples
        }
    }

    // Ported from KaraokeKeyFitTests.swift: testAnalysisCostIsFarBelowRealTime
    [Fact]
    public void Analysis_cost_is_far_below_real_time()
    {
        // The analysis of a minute of 48 kHz stereo: resampling, windows, FFTs, then the song's key and chords.
        var chords = Progression(["G", "C", "D", "G", "Em", "C", "D", "G"], 2.5);
        var stereo = Music(Enumerable.Repeat(chords, 3).SelectMany(x => x), 48_000);
        Assert.Equal(60, stereo.Length / 48_000.0, 0.01);
        var stream = new KaraokeHarmony.Stream();
        var watch = Stopwatch.StartNew();
        var frames = new List<KaraokeHarmony.Frame>();
        for (var offset = 0; offset < stereo.Length; offset += 800)
        {
            var piece = stereo.AsSpan(offset, Math.Min(800, stereo.Length - offset));
            frames.AddRange(stream.Push(piece, piece, 48_000, offset / 48_000.0));
        }
        var track = new KaraokeHarmony.Track(frames);
        var total = watch.Elapsed.TotalSeconds;
        Assert.True(track.Moments.Count > 500);
        Assert.True(total < 3, $"{total:0.000} s: at most 5 % of real time, even in a Debug build");
    }

    // ---- Fit ----

    /// <summary>C F G C, twice (16 s): the harmony the fit tests sing over.</summary>
    private static readonly Lazy<KaraokeHarmony.Track> CMajorTrack = new(() => TrackOf(Progression(["C", "F", "G", "C", "C", "F", "G", "C"])));
    internal static KaraokeHarmony.Track CMajor => CMajorTrack.Value;

    /// <summary>Three held notes of <paramref name="hz"/> under the C chords (at 0.5, 6.5 and 8.5 s).</summary>
    internal static List<KaraokeScorer.HeldNote> Notes(double hz) =>
        [.. new[] { 0.5, 6.5, 8.5 }.Select(start => Held(start, hz))];

    private static KaraokeScorer.HeldNote Held(double start, double hz)
    {
        var times = new List<double>();
        for (var t = start; t < start + 1; t += 0.01) times.Add(t);
        return new KaraokeScorer.HeldNote(times, [.. times.Select(_ => hz)]);
    }

    internal static double Hz(double midi) => 440 * Math.Pow(2, (midi - 69) / 12);

    private static readonly (double, double) Span16 = (0.0, 16.0);

    // Ported from KaraokeKeyFitTests.swift: testFitForChordScaleAndOutsideNotes
    [Fact]
    public void Fit_for_chord_scale_and_outside_notes()
    {
        Assert.Equal(new KaraokeKey(0, false), CMajor.Key);
        // E4 over C: a chord tone.
        var chord = KaraokeScorer.KeyFit(Notes(Hz(64)), CMajor, Span16);
        Assert.Null(chord.Detail.Unavailable);
        Assert.Equal(1, chord.Share, 0.02);
        Assert.Equal(1, chord.Detail.ChordToneShare, 0.02);
        Assert.Equal(3, chord.Detail.Notes.Count);
        Assert.Equal(4, chord.Detail.Notes[0].PitchClass);
        Assert.Equal(Chord("C"), chord.Detail.Notes[0].Chord);
        // D4 over C, in C major: a scale tone.
        var scale = KaraokeScorer.KeyFit(Notes(Hz(62)), CMajor, Span16);
        Assert.Equal(0.7, scale.Share, 0.02);
        Assert.Equal(1, scale.Detail.ScaleToneShare, 0.02);
        // F#4: neither.
        var outside = KaraokeScorer.KeyFit(Notes(Hz(66)), CMajor, Span16);
        Assert.Equal(0.2, outside.Share, 0.02);
        Assert.Equal(1, outside.Detail.OutsideShare, 0.02);
        // E4 37.5 cents sharp: a chord tone, at 0.75 for its tuning.
        var detuned = KaraokeScorer.KeyFit(Notes(Hz(64.375)), CMajor, Span16);
        Assert.Equal(0.75, detuned.Share, 0.03);
        Assert.Equal(37.5, detuned.Detail.Notes[0].Cents, 2.0);
        Assert.Equal(4, detuned.Detail.Notes[0].PitchClass);
        // 30 cents flat of G4 (folds to G, the C chord's fifth), at 0.9.
        Assert.Equal(0.9, KaraokeScorer.KeyFit(Notes(Hz(66.7)), CMajor, Span16).Share, 0.03);
        // One judged note only: a third of the item.
        Assert.Equal(1.0 / 3, KaraokeScorer.KeyFit(Notes(Hz(64)).Take(1).ToList(), CMajor, Span16).Share, 0.02);
    }

    // Ported from KaraokeKeyFitTests.swift: testTheInTuneFactor
    [Fact]
    public void The_in_tune_factor()
    {
        Assert.Equal(1, KaraokeScorer.InTune(0));
        Assert.Equal(1, KaraokeScorer.InTune(25));
        Assert.Equal(1, KaraokeScorer.InTune(-25));
        Assert.Equal(0.75, KaraokeScorer.InTune(37.5), 1e-9);
        Assert.Equal(0.5, KaraokeScorer.InTune(-50), 1e-9);
        Assert.Equal(0.5, KaraokeScorer.InTune(50), 1e-9);
        Assert.Equal(1, KaraokeScorer.Fit(4, Chord("C"), new KaraokeKey(0, false)));
        Assert.Equal(0.7, KaraokeScorer.Fit(2, Chord("C"), new KaraokeKey(0, false)));
        Assert.Equal(0.2, KaraokeScorer.Fit(6, Chord("C"), new KaraokeKey(0, false)));
        Assert.Equal(0.7, KaraokeScorer.Fit(6, Chord("C"), new KaraokeKey(7, false)));
    }

    // Ported from KaraokeKeyFitTests.swift: testFitFollowsTheChordUnderEachNote
    [Fact]
    public void Fit_follows_the_chord_under_each_note()
    {
        // A held A4: a chord tone of F (2–4 s), a scale tone over C and G.
        var overF = KaraokeScorer.KeyFit([Held(2.5, Hz(69))], CMajor, Span16);
        Assert.Equal(1, overF.Detail.Notes[0].Fit, 0.02);
        var overG = KaraokeScorer.KeyFit([Held(4.5, Hz(69))], CMajor, Span16);
        Assert.Equal(0.7, overG.Detail.Notes[0].Fit, 0.02);
    }

    // Ported from KaraokeKeyFitTests.swift: testKeyFitIsLeftOutWhenTheMusicIsntThere
    [Fact]
    public void Key_fit_is_left_out_when_the_music_isnt_there()
    {
        var notes = Notes(Hz(64));
        Assert.Equal(KaraokePitchUnavailable.NoSystemAudio, KaraokeScorer.KeyFit(notes, null, Span16).Detail.Unavailable);
        var analyser = new KaraokeHarmony.Analyser();
        var silent = new KaraokeHarmony.Track(analyser.Frames(new float[11025 * 16]));
        Assert.Equal(KaraokePitchUnavailable.NoMusicHeard, KaraokeScorer.KeyFit(notes, silent, Span16).Detail.Unavailable);
        var random = new Seeded(3);
        var noise = new float[11025 * 16];
        for (var i = 0; i < noise.Length; i++) noise[i] = (float)(0.05 * random.Signed());
        var hiss = new KaraokeHarmony.Track(analyser.Frames(noise));
        Assert.Equal(KaraokePitchUnavailable.UnclearHarmony, KaraokeScorer.KeyFit(notes, hiss, Span16).Detail.Unavailable);
        // Music for only the first 2 s of a 16 s span: not heard enough.
        var brief = TrackOf(Progression(["C"]));
        Assert.Equal(KaraokePitchUnavailable.NoMusicHeard, KaraokeScorer.KeyFit(notes, brief, Span16).Detail.Unavailable);
        // Held notes, none under the music: nothing to judge them by.
        var late = notes.Select(n => new KaraokeScorer.HeldNote([.. n.Times.Select(t => t + 100)], n.Hz)).ToList();
        Assert.Equal(KaraokePitchUnavailable.UnclearHarmony, KaraokeScorer.KeyFit(late, CMajor, Span16).Detail.Unavailable);
        // Clear music but no held notes: judged, at nothing.
        var none = KaraokeScorer.KeyFit([], CMajor, Span16);
        Assert.Null(none.Detail.Unavailable);
        Assert.Equal(0, none.Share);
    }

    // ---- The score ----

    // Ported from KaraokeKeyFitTests.swift: testWithoutPitchTheOtherFourMakeAHundred
    [Fact]
    public void Without_pitch_the_other_four_make_a_hundred()
    {
        var (score, _) = Score(Song, new Singer());
        Assert.Equal(KaraokePitchUnavailable.NoSystemAudio, score.PitchDetail.Unavailable);
        Assert.Equal(KaraokePitchUnavailable.NoSystemAudio, score.KeyFitDetail.Unavailable);
        Assert.Equal(["Presence", "Timing", "Steadiness", "Expression"], score.Items.Select(i => i.Name));
        Assert.Equal(100, score.Items.Sum(i => i.Item.OutOf), 1e-9);
        Assert.Equal(20.0 * 100 / 70, score.Presence.OutOf, 1e-9);
        Assert.Equal(15.0 * 100 / 70, score.Expression.OutOf, 1e-9);
        Assert.Equal(0, score.Pitch.OutOf);
        Assert.Equal(KaraokeScore.Label, score.ShownLabel);
        Assert.True(score.Total >= 90);
        // Full marks are 100 either way, rounded as the card shows them.
        static KaraokeScoreItem Full(KaraokeScoreItem item) => item with { Points = item.OutOf };
        var zero = KaraokeScore.Zero;
        var full = zero with
        {
            Presence = Full(zero.Presence), Timing = Full(zero.Timing), Steadiness = Full(zero.Steadiness),
            Expression = Full(zero.Expression), Pitch = Full(zero.Pitch),
        };
        Assert.Equal(100, full.Total);
        Assert.Equal(["Presence", "Timing", "Steadiness", "Expression", "Pitch"], full.Items.Select(i => i.Name));
        full = full.LeaveOutPitch(KaraokePitchUnavailable.NoMusicHeard);
        Assert.Equal(100, full.Total);
        Assert.Equal(100, full.Items.Sum(i => (int)Math.Round(i.Item.OutOf, MidpointRounding.AwayFromZero)));
        Assert.Equal("The music wasn’t heard on this PC", full.PitchDetail.Unavailable?.Reason());
        Assert.Equal([29, 29, 21, 21], full.Items.Select(i => (int)Math.Round(i.Item.OutOf, MidpointRounding.AwayFromZero)));
    }

    /// <summary>A G major chord under the whole test song (song seconds).</summary>
    internal static readonly Lazy<KaraokeHarmony.Track> GUnderTheSong = new(() => TrackOf([(Chord("G"), Song[^1].End + 2)]));

    private static KaraokeScore Sing(double transpose)
    {
        var scorer = new KaraokeScorer(Song);
        foreach (var frame in Perform(Song, new Singer())) scorer.Add(frame with { Hz = frame.Hz * Math.Pow(2, transpose / 12) });
        return scorer.Score(GUnderTheSong.Value);
    }

    // Ported from KaraokeKeyFitTests.swift: testASingerInTheKeyFitsAndOneOutOfItDoesnt
    [Fact]
    public void A_singer_in_the_key_fits_and_one_out_of_it_doesnt()
    {
        // The test singer holds G and A (G major's tonic and second).
        var inKey = Sing(0);
        Assert.Null(inKey.PitchDetail.Unavailable);
        Assert.Equal(5, inKey.Items.Count);
        Assert.Equal(8, inKey.KeyFitDetail.Notes.Count);
        Assert.Equal(1, inKey.PitchDetail.KeyFitShare); // no reference melody: all Key fit
        Assert.True(inKey.Pitch.Points > 24, inKey.KeyFitDetail.ToString());
        Assert.Equal(20, inKey.Presence.OutOf);
        Assert.True(inKey.Total >= 85);
        // A semitone sharp (G# and A#): outside G major.
        var outOfKey = Sing(1);
        Assert.True(outOfKey.Pitch.Points < 9, outOfKey.KeyFitDetail.ToString());
        Assert.True(outOfKey.Total < inKey.Total - 10);
        // Everything else is the same singing.
        Assert.Equal(inKey.Presence, outOfKey.Presence);
        Assert.Equal(inKey.Timing, outOfKey.Timing);
    }

    // ---- The feed ----

    // Ported from KaraokeKeyFitTests.swift: testTheFeedStampsFramesOnTheSongClockAfterTheOutputLatency
    [Fact]
    public void The_feed_stamps_frames_on_the_song_clock_after_the_output_latency()
    {
        // Song second 0 is host second 1000; nothing counts while paused (< 1002).
        var feed = new KaraokeHarmonyFeed(host => host >= 1002 ? host - 1000 : null);
        feed.SetLatency(0.25);
        var music = Music(Progression(["E", "A", "B", "E"]), 48_000);
        for (var offset = 0; offset < music.Length; offset += 480)
            feed.Push(music.AsSpan(offset, Math.Min(480, music.Length - offset)), [], 48_000, 1000 + offset / 48_000.0);
        feed.Drain();
        Assert.Null(feed.Track()); // never connected: Key fit is left out
        feed.MarkConnected();
        var track = feed.Track();
        Assert.NotNull(track);
        var first = track!.Moments[0];
        Assert.True(first.Time >= 2);
        // Frames are 100 ms apart, each heard 0.25 s after the tap had it.
        var expected = 0.25 + KaraokeHarmony.WindowLength / 2.0 / KaraokeHarmony.AnalysisRate;
        var offsetHops = (first.Time - expected) / KaraokeHarmony.HopSeconds;
        Assert.Equal(Math.Round(offsetHops), offsetHops, 0.05);
        var moment = track.Moments.First(m => Math.Abs(m.Time - 3) < 0.06);
        Assert.Equal(Chord("A"), moment.Chord); // song second 3 is the second chord, A
    }
}

/// <summary>A pretend source of the PC's audio: nothing is captured.</summary>
internal sealed class FakeMusicSource : IKaraokeMusicSource
{
    public bool Permitted { get; set; }
    public double OutputLatency { get; set; }
    public int Starts { get; private set; }
    public int Stops { get; private set; }
    private KaraokeMusicSink? _deliver;
    public bool Listening => _deliver is not null;

    public void Start(KaraokeMusicSink deliver)
    {
        Starts++;
        _deliver = deliver;
    }

    public void Stop()
    {
        Stops++;
        _deliver = null;
    }

    /// <summary><paramref name="samples"/> at <paramref name="rate"/>, starting at host <paramref name="host"/>, in 1102-sample chunks.</summary>
    public void Play(float[] samples, double rate, double host)
    {
        if (_deliver is not { } deliver) return;
        for (var offset = 0; offset < samples.Length; offset += 1_102)
            deliver(samples.AsSpan(offset, Math.Min(1_102, samples.Length - offset)), [], rate, host + offset / rate);
    }
}

/// <summary>The model's use of the PC's audio.</summary>
public class KaraokeKeyFitModelTests
{
    private double _host;
    private readonly List<FakeInput> _inputs = [];
    private readonly FakeMusicSource _music = new();
    private readonly TestDispatcher _dispatcher = new();

    private KaraokeScoringModel Model(Func<bool>? micsAudible = null) => new(new KaraokeScoringModel.Options
    {
        Enabled = () => true,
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
        Music = _music,
        MicsAudible = micsAudible ?? (() => false),
    });

    private void Play(KaraokeScoringModel model, double time, bool playing = true)
    {
        _host = time + 1000;
        model.Update("a", Song, time, playing);
    }

    private static void Sing(FakeInput input)
    {
        foreach (var frame in Perform(Song, new Singer()))
            input.OnFrame?.Invoke(new KaraokeInputFrame(frame.Time + 1000, new KaraokePitchReading(frame.Hz, 1, frame.Rms)));
    }

    // Ported from KaraokeKeyFitTests.swift: testWithoutPermissionTheMusicIsNeverAskedForAndKeyFitIsLeftOut
    [Fact]
    public void Without_permission_the_music_is_never_asked_for_and_key_fit_is_left_out()
    {
        _music.Permitted = false;
        var model = Model();
        Play(model, 0.5);
        Assert.Equal(0, _music.Starts);
        Sing(Assert.Single(_inputs));
        model.Drain();
        Play(model, model.CardStart!.Value + 0.1);
        var score = model.Result?.Mics[0].Score;
        Assert.NotNull(score);
        Assert.Equal(KaraokePitchUnavailable.NoSystemAudio, score!.PitchDetail.Unavailable);
        Assert.Equal(4, score.Items.Count);
        Assert.True(model.Result!.Total >= 85);
        Assert.Equal(0, _music.Starts);
    }

    // Ported from KaraokeKeyFitTests.swift: testTheMusicIsHeardOnlyWhileTheSongPlaysAndJudgesTheSinging
    [Fact]
    public void The_music_is_heard_only_while_the_song_plays_and_judges_the_singing()
    {
        _music.Permitted = true;
        var model = Model();
        Play(model, 0.5, playing: false);
        Assert.Equal(0, _music.Starts); // paused: not listened to
        Play(model, 0.5);
        Assert.Equal(1, _music.Starts);
        Assert.True(_music.Listening);
        Play(model, 0.6, playing: false);
        Assert.False(_music.Listening); // pausing stops listening
        Play(model, 0.6);
        Assert.Equal(2, _music.Starts);
        // The song's music: G major under the whole song, on the host clock.
        var seconds = Song[^1].End + 2;
        _music.Play(KaraokeKeyFitTests.Music([(KaraokeKeyFitTests.Chord("G"), seconds)]), KaraokeHarmony.AnalysisRate, 1000);
        Sing(Assert.Single(_inputs));
        model.Drain();
        Play(model, model.CardStart!.Value + 0.1);
        Assert.False(_music.Listening); // the singing is over: no more listening
        var score = model.Result?.Mics[0].Score;
        Assert.NotNull(score);
        Assert.Null(score!.PitchDetail.Unavailable);
        Assert.Equal(5, score.Items.Count);
        Assert.True(score.Pitch.Points > 24, score.KeyFitDetail.ToString());
        Assert.Contains(7, score.KeyFitDetail.Key!.Value.Scale);
        model.Stop();
        Assert.False(_music.Listening);
    }

    // Ported from KaraokeKeyFitTests.swift: testWhileHearMicsPlaysTheSingersTheMusicIsNotListenedTo
    [Fact]
    public void While_hear_mics_plays_the_singers_the_music_is_not_listened_to()
    {
        _music.Permitted = true;
        var hearing = true;
        var model = Model(() => hearing);
        Play(model, 0.5);
        Assert.Equal(0, _music.Starts); // the PC's audio would carry the singer's own voice
        Assert.Contains("Hear mics", model.ReferenceNote());
        hearing = false;
        Play(model, 0.6);
        Assert.Equal(1, _music.Starts); // Hear mics off: the song is listened to again
        hearing = true;
        Play(model, 0.7);
        Assert.False(_music.Listening); // Hear mics on again: listening stops
    }

    // Ported from KaraokeKeyFitTests.swift: testANewSongListensAfresh
    [Fact]
    public void A_new_song_listens_afresh()
    {
        _music.Permitted = true;
        var model = Model();
        Play(model, 0.5);
        Assert.Equal(1, _music.Starts);
        _host = 1000.5;
        model.Update("b", Song, 0.5, true);
        Assert.Equal(1, _music.Stops);
        Assert.Equal(2, _music.Starts);
    }
}
