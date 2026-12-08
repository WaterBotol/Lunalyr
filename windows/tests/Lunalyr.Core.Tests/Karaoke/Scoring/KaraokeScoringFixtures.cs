using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Tests.Karaoke.Scoring;

/// <summary>
/// Synthetic signals, a song and synthetic singers for the scoring tests (the Mac's KaraokeScoringTests helpers). Nothing
/// here opens a microphone: inputs are fakes that are handed frames.
/// </summary>
internal static class KaraokeScoringFixtures
{
    /// <summary>A seeded generator (SplitMix64), so every run is the same.</summary>
    public sealed class Seeded(ulong state)
    {
        private ulong _state = state;

        public ulong Next()
        {
            unchecked
            {
                _state += 0x9E37_79B9_7F4A_7C15;
                var z = _state;
                z = (z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9;
                z = (z ^ (z >> 27)) * 0x94D0_49BB_1331_11EB;
                return z ^ (z >> 31);
            }
        }

        /// <summary>Uniform in −1…1.</summary>
        public double Signed() => (Next() >> 11) / (double)(1UL << 53) * 2 - 1;
    }

    /// <summary>A voice-like tone: a fundamental and two quieter harmonics.</summary>
    public static float[] Tone(double hz, double sampleRate, int count, double amplitude = 0.3)
    {
        var samples = new float[count];
        for (var index = 0; index < count; index++)
        {
            var phase = 2 * Math.PI * hz * index / sampleRate;
            samples[index] = (float)(amplitude * (Math.Sin(phase) + 0.4 * Math.Sin(2 * phase) + 0.2 * Math.Sin(3 * phase)) / 1.6);
        }
        return samples;
    }

    public static float[] Sine(double hz, double sampleRate, int count, double amplitude = 0.3)
    {
        var samples = new float[count];
        for (var index = 0; index < count; index++) samples[index] = (float)(amplitude * Math.Sin(2 * Math.PI * hz * index / sampleRate));
        return samples;
    }

    /// <summary>Smoothed pitch every 10 ms over <paramref name="signal"/>.</summary>
    public static List<double?> Track(float[] signal, double sampleRate)
    {
        var smoother = new KaraokePitchSmoother();
        var hop = (int)Math.Round(KaraokePitch.HopSeconds * sampleRate, MidpointRounding.AwayFromZero);
        var result = new List<double?>();
        for (var start = 0; start <= signal.Length - KaraokePitch.FrameLength; start += hop)
            result.Add(smoother.Push(KaraokePitch.Analyse(signal.AsSpan(start, KaraokePitch.FrameLength), sampleRate)).Hz);
        return result;
    }

    /// <summary>Eight word-timed lines: three short words then a held one (1.2 s), with a 6 s instrumental break after the fourth.</summary>
    public static readonly IReadOnlyList<LyricLine> Song = MakeSong();

    /// <summary>
    /// When the song's last line has gone: the singing is over, the mics close and the song is scored (with no end pause
    /// to wait for, the card comes in then too). The Mac's KaraokeScoringTests.lastLineGone (7e19975).
    /// </summary>
    public static double LastLineGone =>
        Lunalyr.Core.Compositions.KaraokeSchedule.Build(Song).Lines[^1].Leave + Lunalyr.Core.Compositions.KaraokeSchedule.LeaveSpan;

    private static List<LyricLine> MakeSong()
    {
        var lines = new List<LyricLine>();
        var start = 2.0;
        for (var index = 0; index < 8; index++)
        {
            if (index == 4)
            {
                lines.Add(new LyricLine { Start = start, End = start + 6, Text = "", IsInstrumental = true });
                start += 6;
            }
            var words = new List<LyricWord>();
            var cursor = start;
            string[] texts = ["we", "sing", "the", "night"];
            for (var n = 0; n < texts.Length; n++)
            {
                var length = n == 3 ? 1.2 : 0.4;
                words.Add(new LyricWord(texts[n], cursor, cursor + length));
                cursor += length + 0.1;
            }
            lines.Add(new LyricLine { Start = start, End = cursor + 0.2, Text = "we sing the night", Words = words, WordTimed = true });
            start = cursor + 0.6;
        }
        return lines;
    }

    public sealed record Singer
    {
        public double Offset { get; init; }
        /// <summary>Each onset moved by up to ± this (s).</summary>
        public double Jitter { get; init; }
        public bool Silent { get; init; }
        /// <summary>Words run into each other with no gap.</summary>
        public bool Legato { get; init; }
        /// <summary>Irregular wobble on held words (± cents).</summary>
        public double Wobble { get; init; }
        /// <summary>Vibrato on held words: rate (Hz), extent (± cents).</summary>
        public (double Rate, double Extent)? Vibrato { get; init; }
        public ulong Seed { get; init; } = 1;
    }

    /// <summary>The melody: a different note on each word, over an octave and a third.</summary>
    public static readonly double[] Melody = [0, 4, 7, 12, 9, 5, 2, 14, 11, 7, 4, 0];

    private readonly record struct Note(double On, double Off, double Hz, double Level, bool Held, double Phase);

    /// <summary>Frames every 10 ms from 0 to the song's end + 2 s, as <paramref name="singer"/> sings <paramref name="lines"/> (their words, estimated for line-timed lines).</summary>
    public static List<KaraokeFrame> Perform(IReadOnlyList<LyricLine> lines, Singer singer)
    {
        var song = new KaraokeScoringSong(lines);
        var random = new Seeded(singer.Seed);
        var words = song.Words;
        var notes = new List<Note>();
        for (var index = 0; index < words.Count; index++)
        {
            var word = words[index];
            var on = word.Start + singer.Offset + singer.Jitter * random.Signed();
            var nextStart = index + 1 < words.Count ? words[index + 1].Start + singer.Offset : double.PositiveInfinity;
            var off = singer.Legato && index + 1 < words.Count && words[index + 1].Line == word.Line
                ? nextStart : word.End + singer.Offset - 0.03;
            var hz = 196 * Math.Pow(2, Melody[index % Melody.Length] / 12);
            var level = word.Line % 2 == 0 ? 0.08 : 0.16;
            notes.Add(new Note(on, Math.Max(off, on + 0.08), hz, level, word.End - word.Start >= 1.0, 6 * random.Signed()));
        }
        var end = (song.Lines.Count > 0 ? song.Lines[^1].End : 0) + 2;
        var frames = new List<KaraokeFrame>();
        var t = 0.0;
        var noteIndex = 0;
        while (t <= end)
        {
            while (noteIndex < notes.Count && notes[noteIndex].Off <= t) noteIndex++;
            // The latest note that has begun and not ended (onsets may cross).
            Note? sounding = null;
            for (var i = Math.Max(0, noteIndex - 2); i < Math.Min(notes.Count, noteIndex + 3); i++)
                if (notes[i].On <= t && t < notes[i].Off) sounding = notes[i];
            if (!singer.Silent && sounding is { } note)
            {
                var age = t - note.On;
                var cents = 3 * random.Signed();
                if (note.Held)
                {
                    if (singer.Wobble > 0)
                        cents += singer.Wobble * (0.6 * Math.Sin(2 * Math.PI * 1.3 * age + note.Phase) + 0.4 * Math.Sin(2 * Math.PI * 2.3 * age + 2 * note.Phase));
                    if (singer.Vibrato is { } v && age > 0.2) cents += v.Extent * Math.Sin(2 * Math.PI * v.Rate * age);
                }
                frames.Add(new KaraokeFrame(t, note.Hz * Math.Pow(2, cents / 1200), note.Level * (1 + 0.05 * random.Signed())));
            }
            else
            {
                frames.Add(new KaraokeFrame(t, null, 0.0005));
            }
            t = Math.Round(t * 100 + 1, MidpointRounding.AwayFromZero) / 100;
        }
        return frames;
    }

    public static (KaraokeScore Score, KaraokeScorer Scorer) Score(IReadOnlyList<LyricLine> lines, Singer singer)
    {
        var scorer = new KaraokeScorer(lines);
        foreach (var frame in Perform(lines, singer)) scorer.Add(frame);
        return (scorer.Score(), scorer);
    }

    public static void AssertFinite(KaraokeScore score)
    {
        foreach (var (name, item) in score.Items)
        {
            Assert.True(double.IsFinite(item.Points), name);
            Assert.True(item.Points >= 0, name);
            Assert.True(item.Points <= item.OutOf + 1e-9, name);
        }
    }

    /// <summary>A fake input: frames are handed to <see cref="OnFrame"/> by the test. It never opens a device.</summary>
    public sealed class FakeInput : IKaraokeAudioInput
    {
        public Action<KaraokeInputFrame>? OnFrame;
        public bool IsRunning => OnFrame is not null;
        public KaraokeMicPick? StartedWith;
        public bool Granted = true;
        public int Asked;
        /// <summary>Thrown by <see cref="Start"/> (an unplugged device).</summary>
        public Exception? StartError { get; set; }

        public void Authorize(Action<bool> done)
        {
            Asked++;
            done(Granted);
        }

        public void Start(KaraokeMicPick pick, Action<KaraokeInputFrame> onFrame)
        {
            if (StartError is not null) throw StartError;
            StartedWith = pick;
            OnFrame = onFrame;
        }

        public void Stop() => OnFrame = null;
    }

    /// <summary>The model's thread in tests: what is posted waits until <see cref="Pump"/>, which runs it on the test's thread.</summary>
    public sealed class TestDispatcher : IKaraokeDispatcher
    {
        private readonly System.Collections.Concurrent.ConcurrentQueue<Action> _queue = new();

        public void Post(Action action) => _queue.Enqueue(action);

        public void PostAfter(double seconds, Action action) => _queue.Enqueue(action);

        /// <summary>Runs everything posted so far, and what that posts.</summary>
        public void Pump()
        {
            while (_queue.TryDequeue(out var action)) action();
        }
    }
}
