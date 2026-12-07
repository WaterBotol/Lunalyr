using Lunalyr.Core.Karaoke.Scoring;
using static Lunalyr.Core.Tests.Karaoke.Scoring.KaraokeScoringFixtures;

namespace Lunalyr.Core.Tests.Karaoke.Scoring;

/// <summary>
/// Karaoke scoring, round 3: what the capture does with a device's buffers, through the same frame cutter and channel split
/// the real capture uses. No microphone is opened: buffers come from <see cref="SampleInput"/>, a fake. Windows' capture
/// delivers interleaved buffers, so the fake interleaves its channels first.
/// </summary>
public class KaraokeCaptureTests
{
    /// <summary>
    /// A fake device input fed synthetic buffers, as the capture would deliver them: split for its pick by
    /// <see cref="KaraokeChannelSplit"/>, cut and analysed by <see cref="KaraokeFrameCutter"/>, then handed on like the
    /// real input's frames.
    /// </summary>
    private sealed class SampleInput : IKaraokeAudioInput
    {
        private Action<KaraokeInputFrame>? _onFrame;
        private readonly KaraokeFrameCutter _cutter = new();
        public KaraokeMicPick? Pick { get; private set; }
        public bool IsRunning => _onFrame is not null;
        public void Authorize(Action<bool> done) => done(true);

        public void Start(KaraokeMicPick pick, Action<KaraokeInputFrame> onFrame)
        {
            Pick = pick;
            _onFrame = onFrame;
            _cutter.Reset();
        }

        public void Stop() => _onFrame = null;

        /// <summary>One buffer of <paramref name="channels"/>, starting at host time <paramref name="host"/>.</summary>
        public void Feed(float[][] channels, double rate, double host)
        {
            if (_onFrame is not { } onFrame || Pick is not { } pick) return;
            if (Split(channels, pick.Channel) is not { } samples) return;
            foreach (var frame in _cutter.Push(samples, rate, host)) onFrame(frame);
        }

        /// <summary>A whole signal, in 1024-sample buffers from host time <paramref name="host"/>.</summary>
        public void Play(float[][] channels, double rate, double host, int buffer = 1024)
        {
            var count = channels.Min(c => c.Length);
            for (var start = 0; start < count; start += buffer)
            {
                var end = Math.Min(count, start + buffer);
                Feed([.. channels.Select(c => c[start..end])], rate, host + start / rate);
            }
        }
    }

    /// <summary><see cref="KaraokeChannelSplit.Samples"/> over separate channels, interleaved first.</summary>
    private static float[]? Split(float[][] channels, int? channel)
    {
        var count = channels.Min(c => c.Length);
        var width = channels.Length;
        var interleaved = new float[count * width];
        for (var i = 0; i < count; i++)
            for (var c = 0; c < width; c++) interleaved[i * width + c] = channels[c][i];
        return KaraokeChannelSplit.Samples(interleaved, width, count, channel);
    }

    // ---- Splitting a device's buffer ----

    // Ported from KaraokeCaptureTests.swift: testEachPickReadsItsOwnChannelAndOnlyTheWholeDeviceIsMixed
    [Fact]
    public void Each_pick_reads_its_own_channel_and_only_the_whole_device_is_mixed()
    {
        float[][] channels = [[1, 1, 1], [0, 2, 4], [-1, -1, -1]];
        Assert.Equal([0f, 2, 4], Split(channels, 1)!);
        Assert.Equal([-1f, -1, -1], Split(channels, 2)!);
        Assert.Equal([0f, 2f / 3, 4f / 3], Split(channels, null)!);
        Assert.Null(Split(channels, 3)); // no Input 4 on this device
        Assert.Null(Split(channels, -1));
        Assert.Equal([0.5f, 0.25f], Split([[0.5f, 0.25f]], null)!); // one channel is not scaled
    }

    // ---- Cutting frames ----

    // Ported from KaraokeCaptureTests.swift: testFramesEveryTenMillisecondsStampedAtTheirCentre
    [Fact]
    public void Frames_every_ten_milliseconds_stamped_at_their_centre()
    {
        var cutter = new KaraokeFrameCutter();
        const double rate = 44_100.0;
        var tone = Sine(220, rate, 44_100);
        var frames = new List<KaraokeInputFrame>();
        for (var start = 0; start < tone.Length; start += 1024)
        {
            var end = Math.Min(tone.Length, start + 1024);
            frames.AddRange(cutter.Push(tone.AsSpan(start, end - start), rate, 500 + start / rate));
        }
        // (44 100 − 2048) / 441 + 1 frames.
        Assert.Equal((44_100 - 2048) / 441 + 1, frames.Count);
        Assert.Equal(500 + 1024 / rate, frames[0].HostTime, 1e-9);
        Assert.Equal(0.01, frames[1].HostTime - frames[0].HostTime, 1e-9);
        foreach (var frame in frames) Assert.Equal(220, frame.Reading.Hz!.Value, 2.2);
    }

    // Ported from KaraokeCaptureTests.swift: testHighRatesAreDecimated
    [Fact]
    public void High_rates_are_decimated()
    {
        Assert.Equal(1, KaraokeFrameCutter.DecimationFor(44_100));
        Assert.Equal(2, KaraokeFrameCutter.DecimationFor(96_000));
        Assert.Equal(4, KaraokeFrameCutter.DecimationFor(192_000));
        var cutter = new KaraokeFrameCutter();
        var frames = cutter.Push(Sine(440, 96_000, 9_600), 96_000, 0);
        Assert.Equal(48_000, cutter.SampleRate);
        Assert.NotEmpty(frames);
        Assert.Equal(440, frames[0].Reading.Hz!.Value, 4.4);
    }

    // Ported from KaraokeCaptureTests.swift: testAGapInTheStreamStartsTheFramesOver
    [Fact]
    public void A_gap_in_the_stream_starts_the_frames_over()
    {
        var cutter = new KaraokeFrameCutter();
        const double rate = 48_000.0;
        Assert.Empty(cutter.Push(Sine(330, rate, 1500), rate, 10)); // 1500 samples: no frame yet
        // The next buffer arrives 2 s later (the device reopened): the 1500 samples waiting don't join it, so its frames
        // are stamped from it.
        var frames = cutter.Push(Sine(330, rate, 2048), rate, 12);
        Assert.Single(frames);
        Assert.Equal(12 + 1024 / rate, frames[0].HostTime, 1e-9);
    }

    // ---- Two picks on one device, each scored on its own ----

    // Ported from KaraokeCaptureTests.swift: testTwoInputsOfOneDeviceGoToTheirOwnSessions
    [Fact]
    public void Two_inputs_of_one_device_go_to_their_own_sessions()
    {
        const double rate = 48_000.0;
        var count = (int)(rate * 1.0);
        // Input 1 sings A3, Input 2 sings E4; nothing else on the device.
        float[][] device = [Tone(220, rate, count), Tone(329.63, rate, count)];
        var sessions = new List<KaraokeScoringSession>();
        var inputs = new List<SampleInput>();
        for (var channel = 0; channel < 2; channel++)
        {
            var input = new SampleInput();
            var session = new KaraokeScoringSession(Song, input, host => host - 100, _ => { });
            session.Start(new KaraokeMicPick("interface", channel));
            sessions.Add(session);
            inputs.Add(input);
        }
        foreach (var input in inputs) input.Play(device, rate, 100);
        foreach (var (session, expected) in sessions.Zip([57.0, 64.0]))
        {
            session.Drain();
            var notes = session.Live.Trail.Where(p => p.Midi is not null).Select(p => p.Midi!.Value).ToList();
            Assert.True(notes.Count > 40);
            foreach (var note in notes) Assert.Equal(expected, note, 0.5);
        }
    }

    // ---- Octave leaps and glides, from samples, through the real smoother ----

    /// <summary>A phase-continuous sine following <paramref name="hz"/>(t), at a steady level.</summary>
    private static float[] Sweep(double seconds, double rate, Func<double, double> hz, double amplitude = 0.3)
    {
        var phase = 0.0;
        var samples = new float[(int)(seconds * rate)];
        for (var index = 0; index < samples.Length; index++)
        {
            phase += 2 * Math.PI * hz(index / rate) / rate;
            samples[index] = (float)(amplitude * Math.Sin(phase));
        }
        return samples;
    }

    /// <summary>Plays <paramref name="signal"/> through a fake input into the real session (smoother and scorer) and returns the trail: (song time, MIDI) of voiced points.</summary>
    private static List<(double Time, double Midi)> TrailOf(float[] signal, double rate)
    {
        var input = new SampleInput();
        var session = new KaraokeScoringSession(Song, input, host => host - 100, _ => { });
        session.Start(new KaraokeMicPick("fake"));
        input.Play([signal], rate, 100);
        session.Drain();
        Assert.True(signal.Length / rate < KaraokeScoring.TrailSeconds); // the whole signal is in the trail
        return [.. session.Live.Trail.Where(p => p.Midi is not null).Select(p => (p.Time, p.Midi!.Value))];
    }

    /// <summary>
    /// The settle window after a leap (s): the 2048-sample analysis frame straddles the leap for about ±23 ms, then the
    /// smoother takes 3 frames to accept the new octave and its 5-frame median moves over. Points from 30 ms before to
    /// 100 ms after a leap are not checked.
    /// </summary>
    private const double SettleBefore = 0.03, SettleAfter = 0.10;

    // Ported from KaraokeCaptureTests.swift: testALegatoOctaveLeapIsFollowed
    [Fact]
    public void A_legato_octave_leap_is_followed()
    {
        // A legato octave leap up and back down (A3 → A4 → A3, no gap, no dip): the trail follows within ±50 cents of the
        // true note outside the settle window.
        foreach (var rate in new[] { 44_100.0, 48_000.0 })
        {
            double[] leaps = [0.6, 1.2];
            double Truth(double t) => t >= leaps[0] && t < leaps[1] ? 69 : 57;
            var points = TrailOf(Sweep(1.8, rate, t => KaraokePitch.Hz(Truth(t))), rate);
            int checkedCount = 0, high = 0;
            foreach (var (time, midi) in points)
            {
                if (leaps.Any(leap => time > leap - SettleBefore && time < leap + SettleAfter)) continue;
                Assert.True(Math.Abs(midi - Truth(time)) <= 0.5, $"at {time} s, {rate} Hz");
                checkedCount++;
                if (Truth(time) == 69) high++;
            }
            Assert.True(checkedCount > 130, $"{rate} Hz");
            Assert.True(high > 45, $"the held A4 is in the trail, {rate} Hz");
        }
    }

    // Ported from KaraokeCaptureTests.swift: testATwoOctaveGlideIsFollowed
    [Fact]
    public void A_two_octave_glide_is_followed()
    {
        // A glide over two octaves (A2 to A4 in 2.4 s, 10 cents a frame), held at each end: the trail follows within
        // ±50 cents all the way.
        const double rate = 44_100.0;
        static double Truth(double t) => 45 + 24 * Math.Min(1, Math.Max(0, (t - 0.3) / 2.4));
        var points = TrailOf(Sweep(3.0, rate, t => KaraokePitch.Hz(Truth(t))), rate);
        Assert.True(points.Count > 270);
        foreach (var (time, midi) in points) Assert.True(Math.Abs(midi - Truth(time)) <= 0.5, $"at {time} s");
        Assert.Equal(69, points[^1].Midi, 0.1);
        Assert.Equal(45, points[0].Midi, 0.1);
    }
}
