using Lunalyr.Core.Karaoke.Scoring;
using static Lunalyr.Core.Tests.Karaoke.Scoring.KaraokeScoringFixtures;

namespace Lunalyr.Core.Tests.Karaoke.Scoring;

/// <summary>
/// Melody: the reference tracked from a synthetic song (a lead tone line over a band), the gate, scoring against a known
/// reference, the fallback to Key fit, the log lines, and the voice separator's pieces. Nothing here plays sound or opens a
/// device, and no real separator runs: stand-ins give the stems.
/// </summary>
public class KaraokeMelodyTests
{
    private const double Rate = 48_000.0;

    // ---- A synthetic song ----

    /// <summary>The lead's notes: (MIDI, start, end) in seconds, with a short breath between notes.</summary>
    private static readonly List<(double Midi, double Start, double End)> LeadNotes = MakeLeadNotes();

    private static List<(double, double, double)> MakeLeadNotes()
    {
        double[] tune = [67, 69, 71, 72, 74, 72, 71, 69, 67, 64, 65, 67, 62, 64, 67, 72];
        var notes = new List<(double, double, double)>();
        var t = 0.5;
        for (var index = 0; index < tune.Length; index++)
        {
            var length = index % 4 == 3 ? 1.2 : 0.55;
            notes.Add((tune[index], t, t + length));
            t += length + 0.08;
        }
        return notes;
    }

    private static double Seconds => LeadNotes[^1].End + 0.5;

    /// <summary>A sung-like tone line: 10 harmonics with a 5.5 Hz ±20-cent vibrato and 20 ms ramps.</summary>
    private static float[] Lead(double rate = Rate)
    {
        var count = (int)(Seconds * rate);
        var output = new float[count];
        foreach (var (midiNote, start, end) in LeadNotes)
        {
            int from = (int)(start * rate), to = Math.Min(count, (int)(end * rate));
            var phase = 0.0;
            for (var i = from; i < to; i++)
            {
                var t = i / rate - start;
                var cents = 20 * Math.Sin(2 * Math.PI * 5.5 * t);
                var hz = 440 * Math.Pow(2, (midiNote - 69 + cents / 100) / 12);
                phase += 2 * Math.PI * hz / rate;
                var value = 0.0;
                for (var h = 1; h <= 10; h++) if (hz * h < rate / 2) value += Math.Sin(h * phase) / h;
                var ramp = Math.Min(1, Math.Min(t / 0.02, (end - start - t) / 0.02));
                output[i] = (float)(value * ramp);
            }
        }
        return output;
    }

    /// <summary>The band: a chord pad under the tune (2 s each).</summary>
    private static float[] Band(double rate = Rate)
    {
        var pad = KaraokeKeyFitTests.Music(KaraokeKeyFitTests.Progression(["G", "C", "D", "G", "Em", "C", "D", "G"]), rate, amplitude: 0.03);
        var count = (int)(Seconds * rate);
        var band = new float[count];
        Array.Copy(pad, band, Math.Min(count, pad.Length));
        return band;
    }

    private static float Rms(float[] samples)
    {
        double sum = 0;
        foreach (var s in samples) sum += (double)s * s;
        return (float)Math.Sqrt(sum / samples.Length);
    }

    /// <summary>The lead scaled to <paramref name="db"/> against the band (null: no lead), the stems, and their mix.</summary>
    private static (float[] Lead, float[] Band, float[] Mix) SongOf(double? db)
    {
        var band = Band();
        var raw = Lead();
        // Compare levels while the lead sounds.
        var sounding = LeadNotes.Sum(n => n.End - n.Start) / Seconds;
        var leadRms = Rms(raw) / (float)Math.Sqrt(sounding);
        var gain = db is { } d ? (float)Math.Pow(10, d / 20) * Rms(band) / leadRms : 0;
        var lead = raw.Select(s => s * gain).ToArray();
        return (lead, band, [.. lead.Zip(band, (a, b) => a + b)]);
    }

    /// <summary>The lead's note at <paramref name="time"/>, away from its edges (null: none, or an edge).</summary>
    private static double? TrueMidi(double time, double edge = 0.06)
    {
        foreach (var note in LeadNotes) if (time >= note.Start + edge && time <= note.End - edge) return note.Midi;
        return null;
    }

    // ---- Separators ----

    /// <summary>A stand-in for a good isolator: the lead stem, plus the band leaking through <paramref name="leakDb"/> down, <paramref name="lag"/> samples late, in 1024-sample blocks.</summary>
    private sealed class OracleSeparator(float[] lead, float[] band, double leakDb, double rate, int lag = 2_700) : IKaraokeStreamSeparator
    {
        private readonly float[] _voice = [.. lead.Zip(band, (l, b) => l + b * (float)Math.Pow(10, leakDb / 20))];
        private int _made, _pushed;
        public double SampleRate { get; } = rate;
        public double Latency { get; } = lag / rate;

        public float[] Process(float[] input)
        {
            _pushed += input.Length;
            var output = new List<float>();
            while (_pushed - _made >= 1_024)
            {
                for (var k = _made; k < _made + 1_024; k++)
                {
                    var i = k - lag;
                    output.Add(i >= 0 && i < _voice.Length ? _voice[i] : 0);
                }
                _made += 1_024;
            }
            return [.. output];
        }

        public void Reset() => _made = _pushed = 0;
    }

    /// <summary>Passes the mix through unchanged (as if the isolator kept everything).</summary>
    internal sealed class PassThrough(double rate) : IKaraokeStreamSeparator
    {
        public double SampleRate { get; } = rate;
        public double Latency => 0;
        public float[] Process(float[] input) => input;
        public void Reset() { }
    }

    /// <summary>Runs <paramref name="mix"/> through a tracker in 480-sample chunks stamped from host 0.</summary>
    private static List<KaraokeMelody.Frame> Track(float[] mix, Func<double, IKaraokeStreamSeparator?> separator, double rate = Rate)
    {
        var tracker = new KaraokeMelody.Tracker(separator);
        var frames = new List<KaraokeMelody.Frame>();
        for (var offset = 0; offset < mix.Length; offset += 480)
            frames.AddRange(tracker.Push(mix[offset..Math.Min(mix.Length, offset + 480)], rate, offset / rate));
        frames.AddRange(tracker.Flush());
        return frames;
    }

    private readonly record struct Measure(double Coverage, double? Accuracy, double FalseRate);

    /// <summary>
    /// Coverage: confident frames over frames inside a lead note; accuracy: confident frames within 50 cents of the true
    /// note (not folded); false rate: confident frames with no lead note within 60 ms.
    /// </summary>
    private static Measure MeasureOf(List<KaraokeMelody.Frame> frames)
    {
        int inside = 0, covered = 0, right = 0, outside = 0, falseFrames = 0;
        foreach (var frame in frames)
        {
            var truth = TrueMidi(frame.Time);
            var sounding = LeadNotes.Any(n => frame.Time >= n.Start - 0.06 && frame.Time <= n.End + 0.06);
            if (truth is { } t)
            {
                inside++;
                if (frame.Confident && frame.Midi is { } midi)
                {
                    covered++;
                    if (Math.Abs(midi - t) * 100 <= 50) right++;
                }
            }
            else if (!sounding)
            {
                outside++;
                if (frame.Confident) falseFrames++;
            }
        }
        return new Measure(inside > 0 ? (double)covered / inside : 0, covered > 0 ? (double)right / covered : null,
                           outside > 0 ? (double)falseFrames / outside : 0);
    }

    // ---- The reference, through a good isolator ----

    // Ported from KaraokeMelodyTests.swift: testTheReferenceAtEachLeadLevel (the asserted rows; the report-only rows are left out)
    [Fact]
    public void The_reference_at_each_lead_level()
    {
        foreach (var db in new[] { 12.0, 6.0, 0.0 })
        {
            var song = SongOf(db);
            var m = MeasureOf(Track(song.Mix, rate => new OracleSeparator(song.Lead, song.Band, -28, rate)));
            Assert.True(m.Coverage > 0.7, $"{db} dB: {m}");
            Assert.True((m.Accuracy ?? 0) >= 0.97, $"{db} dB: {m}");
            Assert.True(m.FalseRate < 0.05, $"{db} dB: {m}");
        }
        var bandOnly = SongOf(null);
        var frames = Track(bandOnly.Mix, rate => new OracleSeparator(bandOnly.Lead, bandOnly.Band, -28, rate));
        Assert.True((double)frames.Count(f => f.Confident) / frames.Count < 0.05);
    }

    // Ported from KaraokeMelodyTests.swift: testTheGateNeedsAStablePitch
    [Fact]
    public void The_gate_needs_a_stable_pitch()
    {
        // A steady tone passes after 80 ms; a pitch that jumps every 50 ms never does.
        var steady = Enumerable.Range(0, (int)(0.5 * Rate)).Select(i => (float)(0.2 * Math.Sin(2 * Math.PI * 330 * i / Rate))).ToArray();
        var frames = Track(steady, rate => new PassThrough(rate));
        Assert.True(frames.Count(f => f.Confident) > 10);
        var jumpy = new float[(int)(1.0 * Rate)];
        var phase = 0.0;
        for (var i = 0; i < jumpy.Length; i++)
        {
            var hz = i / (int)(0.05 * Rate) % 2 == 0 ? 330.0 : 440.0;
            phase += 2 * Math.PI * hz / Rate;
            jumpy[i] = (float)(0.2 * Math.Sin(phase));
        }
        Assert.DoesNotContain(Track(jumpy, rate => new PassThrough(rate)), f => f.Confident); // no 80 ms of stable pitch
        // Confident frames come with a confidence; the rest with none.
        Assert.All(frames.Where(f => f.Confident), f => Assert.True(f.Confidence > 0 && f.Confidence <= 1));
        Assert.All(frames.Where(f => !f.Confident), f => Assert.Equal(0, f.Confidence));
    }

    // Ported from KaraokeMelodyTests.swift: testOctaveFolding
    [Fact]
    public void Octave_folding()
    {
        Assert.Equal(0, KaraokeMelody.FoldedCents(55, 67), 1e-9);
        Assert.Equal(30, KaraokeMelody.FoldedCents(79.3, 67), 1e-6);
        Assert.Equal(-100, KaraokeMelody.FoldedCents(66, 67), 1e-9);
        Assert.Equal(-600, KaraokeMelody.FoldedCents(61, 67), 1e-9);
        Assert.Equal(-500, KaraokeMelody.FoldedCents(74, 67), 1e-9);
        Assert.Equal(1, KaraokeScorer.MelodyCredit(50));
        Assert.Equal(0.5, KaraokeScorer.MelodyCredit(-175), 1e-9);
        Assert.Equal(0, KaraokeScorer.MelodyCredit(300));
        Assert.Equal(0, KaraokeScorer.MelodyCredit(500));
    }

    // ---- Scoring against a known reference ----

    /// <summary>A confident reference on MIDI <paramref name="midi"/> from <paramref name="from"/> to <paramref name="to"/> s.</summary>
    internal static KaraokeMelody.Reference ReferenceOf(double midi, double from = 0, double to = 16)
    {
        var frames = new List<KaraokeMelody.Frame>();
        for (var t = from; t < to; t += 0.01) frames.Add(new KaraokeMelody.Frame(t, midi, 0.8, true, -3));
        return new KaraokeMelody.Reference(frames);
    }

    /// <summary>Three held notes of <paramref name="midi"/> at 0.5, 6.5 and 8.5 s (1 s each).</summary>
    private static List<KaraokeScorer.HeldNote> NotesOf(double midi, double lag = 0) =>
        [.. KaraokeKeyFitTests.Notes(KaraokeKeyFitTests.Hz(midi)).Select(n => new KaraokeScorer.HeldNote([.. n.Times.Select(t => t + lag)], n.Hz))];

    private static readonly (double, double) Span16 = (0.0, 16.0);

    // Ported from KaraokeMelodyTests.swift: testMelodyScoring
    [Fact]
    public void Melody_scoring()
    {
        var g4 = ReferenceOf(67);
        (double Share, KaraokePitchDetail Detail) Pitch(List<KaraokeScorer.HeldNote> notes, double offset = 0)
        {
            var result = KaraokeScorer.Pitch(notes, null, g4, Span16, offset);
            return (result.Share, result.Detail);
        }
        Assert.Equal(1, Pitch(NotesOf(67)).Share, 1e-9); // on the note
        Assert.Equal(1, Pitch(NotesOf(55)).Share, 1e-9); // an octave down is on the note
        Assert.Equal(1, Pitch(NotesOf(79)).Share, 1e-9); // an octave up too
        Assert.Equal(0.8, Pitch(NotesOf(68)).Share, 1e-9); // a semitone off: 100 cents
        Assert.Equal(0, Pitch(NotesOf(70)).Share, 1e-9); // three semitones off
        Assert.Equal(0.75, Pitch(NotesOf(67.375)).Share, 1e-6); // 37.5 cents sharp: on, but out of tune
        var detail = Pitch(NotesOf(67)).Detail;
        Assert.Equal(1, detail.MelodyShare);
        Assert.Equal(0, detail.KeyFitShare);
        Assert.Equal([KaraokePitchSource.Melody, KaraokePitchSource.Melody, KaraokePitchSource.Melody], detail.Notes.Select(n => n.Source));
        Assert.True(detail.MelodyTracked);
        Assert.Equal(1, detail.ReferenceCoverage, 0.01);
        // A steady 0.3 s lag behind the lyrics (and the record) is taken out.
        Assert.Equal(1, Pitch(NotesOf(67, 0.3), 0.3).Share, 1e-9);
        // One note only: a third.
        Assert.Equal(1.0 / 3, Pitch(NotesOf(67).Take(1).ToList()).Share, 1e-9);
    }

    // Ported from KaraokeMelodyTests.swift: testFallbackToKeyFitAndWhereNeitherIsHeard
    [Fact]
    public void Fallback_to_key_fit_and_where_neither_is_heard()
    {
        // The reference covers only the first note (0–2 s); the C major harmony covers all three: notes two and three fall
        // back to Key fit.
        var early = ReferenceOf(64, 0, 2);
        var notes = NotesOf(64); // E4: on the reference, and a tone of C
        var mixed = KaraokeScorer.Pitch(notes, KaraokeKeyFitTests.CMajor, early, Span16, 0);
        Assert.Null(mixed.Detail.Unavailable);
        Assert.Equal([KaraokePitchSource.Melody, KaraokePitchSource.KeyFit, KaraokePitchSource.KeyFit], mixed.Detail.Notes.Select(n => n.Source));
        Assert.Equal(1.0 / 3, mixed.Detail.MelodyShare, 0.05);
        Assert.Equal(2.0 / 3, mixed.Detail.KeyFitShare, 0.05);
        Assert.Equal(1, mixed.Share, 0.02);
        // Without the harmony, the two later notes are dropped.
        var melodyOnly = KaraokeScorer.Pitch(notes, null, early, Span16, 0);
        Assert.Single(melodyOnly.Detail.Notes);
        Assert.Equal(1.0 / 3, melodyOnly.Share, 1e-9);
        // Neither source: Pitch is left out, saying why.
        Assert.Equal(KaraokePitchUnavailable.NoSystemAudio, KaraokeScorer.Pitch(notes, null, null, Span16, 0).Detail.Unavailable);
        // A reference that never met a held note, and no harmony.
        var elsewhere = KaraokeScorer.Pitch(notes, null, ReferenceOf(64, 12, 16), Span16, 0);
        Assert.Equal(KaraokePitchUnavailable.NothingToJudge, elsewhere.Detail.Unavailable);
        // A reference, but no held notes: judged, at nothing.
        var silent = KaraokeScorer.Pitch([], null, early, Span16, 0);
        Assert.Null(silent.Detail.Unavailable);
        Assert.Equal(0, silent.Share);
    }

    // Ported from KaraokeMelodyTests.swift: testTheSingerAgainstTheSongsMelody
    [Fact]
    public void The_singer_against_the_songs_melody()
    {
        // The test singer's held notes are G4 and A4; the reference holds G4 across the whole song: the G notes score 1,
        // the A notes 0.4.
        var scorer = new KaraokeScorer(Song);
        foreach (var frame in Perform(Song, new Singer())) scorer.Add(frame);
        var score = scorer.Score(null, ReferenceOf(67, 0, 50));
        Assert.Null(score.PitchDetail.Unavailable);
        Assert.Equal(1, score.PitchDetail.MelodyShare);
        Assert.Equal(30, score.Pitch.OutOf);
        Assert.Equal(30 * (5 * 1 + 3 * 0.4) / 8, score.Pitch.Points, 0.6);
        Assert.Equal(KaraokeScore.MelodyLabel, score.ShownLabel);
        Assert.Equal([20, 20, 15, 15, 30], score.Items.Select(i => (int)Math.Round(i.Item.OutOf, MidpointRounding.AwayFromZero)));
    }

    // ---- The log ----

    // Ported from KaraokeMelodyTests.swift: testTheLogLines
    [Fact]
    public void The_log_lines()
    {
        var line = new KaraokeLog.Line(2, 0.634, 0.71, -4.25, "melody + key fit");
        Assert.Equal("line 3: reference 63 %, confidence 0.71, voice margin -4.2 dB, pitch by melody + key fit", KaraokeLog.LineText(line));
        var score = KaraokeScore.Zero with
        {
            Pitch = KaraokeScore.Zero.Pitch with { Points = 24 },
            PitchDetail = KaraokeScore.Zero.PitchDetail with { MelodyShare = 0.75, KeyFitShare = 0.25, ReferenceCoverage = 0.5 },
        };
        Assert.Equal("song \"Song\": 80/100, pitch 24/30: melody 75 %, key fit 25 %; reference over 50 % of the singing; voice isolation ran",
                     KaraokeLog.SummaryText("Song", 80, score, "voice isolation ran"));
        score = score.LeaveOutPitch(KaraokePitchUnavailable.NoSystemAudio);
        Assert.Contains("pitch left out (System audio wasn’t available)", KaraokeLog.SummaryText("Song", 80, score, "-"));
        // Per line, from a reference and a judged score.
        var scorer = new KaraokeScorer(Song);
        foreach (var frame in Perform(Song, new Singer())) scorer.Add(frame);
        var reference = ReferenceOf(67, 0, 20);
        var judged = scorer.Score(null, reference);
        var lines = KaraokeLog.Lines(scorer.Song, reference, judged);
        Assert.Equal(8, lines.Count);
        Assert.Equal("melody", lines[0].ScoredBy);
        Assert.Equal(1, lines[0].ConfidentShare, 0.01);
        Assert.Equal("none", lines[^1].ScoredBy); // the reference ends at 20 s
    }

    // ---- The voice separator, in pieces (Windows' own: the separator is a batch model) ----

    /// <summary>A stand-in for the separator: records what it was given and returns it, scaled.</summary>
    private sealed class RecordingSeparator(Func<int, bool>? fails = null) : IVoiceSeparator
    {
        public readonly List<(int Length, int Rate)> Calls = [];

        public float[] Separate(ReadOnlySpan<float> mix, int sampleRate)
        {
            Calls.Add((mix.Length, sampleRate));
            if (fails?.Invoke(Calls.Count) == true) throw new InvalidOperationException("the model failed");
            var voice = mix.ToArray();
            for (var i = 0; i < voice.Length; i++) voice[i] *= 0.5f;
            return voice;
        }
    }

    [Fact]
    public void The_separator_is_handed_whole_pieces_and_keeps_the_streams_length()
    {
        const double rate = 8_000;
        var piece = (int)(KaraokeMelody.SeparatorPieceSeconds * rate);
        var model = new RecordingSeparator(call => call == 2);
        var stream = new KaraokePieceSeparator(model, rate);
        Assert.Equal(0, stream.Latency);
        var input = Enumerable.Range(0, piece * 3).Select(i => (float)(i % 7) / 7).ToArray();
        // Less than a piece: nothing yet.
        Assert.Empty(stream.Process(input[..(piece / 2)]));
        Assert.Empty(model.Calls);
        // A piece more: the first piece, separated, aligned with its input.
        var first = stream.Process(input[(piece / 2)..(piece + piece / 2)]);
        Assert.Equal(piece, first.Length);
        Assert.Equal(input[123] * 0.5f, first[123]);
        // The next piece fails: silence of the same length, so later pieces keep their timing.
        var second = stream.Process(input[(piece + piece / 2)..(2 * piece + piece / 2)]);
        Assert.Equal(piece, second.Length);
        Assert.All(second, s => Assert.Equal(0, s));
        Assert.Equal([(piece, 8_000), (piece, 8_000)], model.Calls);
        // The last half piece waits; a restart drops it.
        stream.Reset();
        Assert.Empty(stream.Process(input[..(piece / 2)]));
        Assert.Equal(2, model.Calls.Count);
    }

    [Fact]
    public void A_reference_separated_in_pieces_is_placed_on_the_input_clock()
    {
        // A steady E4 for 14 s at 16 kHz: the pieces come back a piece late, and their frames are stamped as the input's.
        const double rate = 16_000;
        var tone = Enumerable.Range(0, (int)(14 * rate)).Select(i => (float)(0.2 * Math.Sin(2 * Math.PI * 329.63 * i / rate))).ToArray();
        var frames = Track(tone, r => new KaraokePieceSeparator(new RecordingSeparator(), r), rate);
        var confident = frames.Where(f => f.Confident).ToList();
        Assert.True(confident.Count > 1000);
        Assert.All(confident, f => Assert.Equal(64, f.Midi!.Value, 0.1));
        // Two whole pieces (12 s) were separated; the unfinished third waits.
        Assert.True(confident[0].Time < 0.2);
        Assert.InRange(confident[^1].Time, 11.8, 12.0);
    }
}

/// <summary>The model: the live reference and the log's note.</summary>
public class KaraokeMelodyModelTests
{
    private double _host;
    private readonly List<FakeInput> _inputs = [];
    private readonly FakeMusicSource _music = new();
    private readonly TestDispatcher _dispatcher = new();

    // Ported from KaraokeMelodyTests.swift: testTheReferenceGoesOutLiveAndScoresTheSong
    [Fact]
    public void The_reference_goes_out_live_and_scores_the_song()
    {
        _music.Permitted = true;
        var model = new KaraokeScoringModel(new KaraokeScoringModel.Options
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
            MakeSeparator = rate => new KaraokeMelodyTests.PassThrough(rate),
        });
        _host = 1000.5;
        model.Update("a", Song, 0.5, true);
        Assert.True(_music.Listening);
        // The record's vocal: G4 held through the song (song s = host s − 1000).
        var seconds = Song[^1].End + 2;
        const double rate = 48_000.0;
        var tone = Enumerable.Range(0, (int)(seconds * rate)).Select(i => (float)(0.2 * Math.Sin(2 * Math.PI * 392 * i / rate))).ToArray();
        var half = tone.Length / 2;
        _music.Play(tone[..half], rate, 1000);
        var input = Assert.Single(_inputs);
        // Half the song, then a look at the live board.
        var frames = Perform(Song, new Singer());
        var sung = frames.Where(f => f.Time < half / rate - 0.5).ToList();
        foreach (var frame in sung)
            input.OnFrame?.Invoke(new KaraokeInputFrame(frame.Time + 1000, new KaraokePitchReading(frame.Hz, 1, frame.Rms)));
        model.Drain();
        _dispatcher.Pump();
        var live = model.Live.Reference;
        Assert.NotEmpty(live); // the recent reference is on the live board
        Assert.Equal(67, live[^1].Midi, 0.1);
        Assert.True(live[^1].Time - live[0].Time <= KaraokeScoring.TrailSeconds + 0.01);
        _music.Play(tone[half..], rate, 1000 + half / rate);
        foreach (var frame in frames.Skip(sung.Count))
            input.OnFrame?.Invoke(new KaraokeInputFrame(frame.Time + 1000, new KaraokePitchReading(frame.Hz, 1, frame.Rms)));
        model.Drain();
        var card = model.CardStart!.Value;
        _host = card + 1000.1;
        model.Update("a", Song, card + 0.1, true);
        var score = model.Result?.Mics[0].Score;
        Assert.NotNull(score);
        Assert.Null(score!.PitchDetail.Unavailable);
        Assert.Equal(1, score.PitchDetail.MelodyShare); // a pure tone has no chords: melody only
        Assert.Equal(30 * (5 * 1 + 3 * 0.4) / 8, score.Pitch.Points, 1.0);
        Assert.StartsWith("voice separation ran", model.ReferenceNote());
    }

    // Ported from KaraokeMelodyTests.swift: testTheLogSaysWhyThereWasNoReference
    [Fact]
    public void The_log_says_why_there_was_no_reference()
    {
        _music.Permitted = false;
        var model = new KaraokeScoringModel(new KaraokeScoringModel.Options
        {
            Enabled = () => true,
            Picks = () => [new KaraokeMicPick("mixer-aux")],
            MakeInput = _ => new FakeInput(),
            Dispatcher = _dispatcher,
            HostNow = () => 1000.5,
            Music = _music,
            MakeSeparator = rate => new KaraokeMelodyTests.PassThrough(rate),
        });
        model.Update("a", Song, 0.5, true);
        Assert.Contains("not yet known to work", model.ReferenceNote());
        var none = new KaraokeScoringModel(new KaraokeScoringModel.Options
        {
            Enabled = () => true,
            Picks = () => [new KaraokeMicPick("mixer-aux")],
            MakeInput = _ => new FakeInput(),
            Dispatcher = _dispatcher,
            HostNow = () => 0,
        });
        Assert.Equal("no system-audio source", none.ReferenceNote());
    }
}
