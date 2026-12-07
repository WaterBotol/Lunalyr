// Karaoke scoring: what a microphone delivers, and how its samples become analysed frames. Ported from the Mac's
// KaraokeMicrophone.swift (a201739, 58b3bfc, 929bb9e; Test Builds 180–191, Lunalyr's own lines). A mic opens only when
// its input is started (Scoring on, the mic picked, Karaoke on) and closes when stopped. Nothing is recorded, saved or
// uploaded: each 10 ms the newest 2048 samples are reduced to a pitch and a level, and the samples are dropped.
//
// Each picked device is opened once (Platform/Audio/WasapiCapture.cs), however many of its inputs are picked; its
// buffers are split per picked channel (KaraokeChannelSplit), and only a pick of the whole device gets the mono mix.
// Each pick has its own frame cutter and its own KaraokeScoringSession. Frames are stamped on the host clock
// (KaraokeSongClock.HostNow, the performance counter every device shares), so devices line up on the song.
// Tests never open a device: they drive KaraokeScoringSession with their own IKaraokeAudioInput, through the same
// KaraokeFrameCutter and KaraokeChannelSplit.

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>One analysed frame from an input, stamped on the host clock (seconds) at the frame's centre.</summary>
public readonly record struct KaraokeInputFrame(double HostTime, KaraokePitchReading Reading);

/// <summary>Something that delivers analysed frames: a picked microphone, or a test's fake.</summary>
public interface IKaraokeAudioInput
{
    bool IsRunning { get; }

    /// <summary>
    /// Whether the input may be opened (Windows: microphone access for desktop apps isn't off). <paramref name="done"/>
    /// may run on any thread. Call only when the user has Scoring on.
    /// </summary>
    void Authorize(Action<bool> done);

    /// <summary>
    /// Opens the picked device (or its one input channel) and calls <paramref name="onFrame"/> for every frame, on a
    /// background thread, until <see cref="Stop"/>. Throws <see cref="KaraokeMicrophoneException"/> when the device isn't
    /// connected or has no such input: there is no fallback to another input.
    /// </summary>
    void Start(KaraokeMicPick pick, Action<KaraokeInputFrame> onFrame);

    void Stop();
}

/// <summary>A microphone couldn't be opened; the message is shown to the user.</summary>
public sealed class KaraokeMicrophoneException(string message) : Exception(message);

/// <summary>How an input device is connected.</summary>
public enum KaraokeTransport { BuiltIn, Bluetooth, Usb, Thunderbolt, Pci, FireWire, Other }

/// <summary>An input device as the system lists it (listing opens nothing).</summary>
/// <param name="Uid">The endpoint's id: what a <see cref="KaraokeMicPick"/> stores.</param>
/// <param name="Channels">Its input channels (an interface's inputs).</param>
public sealed record KaraokeInputDevice(string Uid, string Name, int Channels, KaraokeTransport Transport = KaraokeTransport.Other)
{
    public string Id => Uid;

    /// <summary>
    /// An audio interface, whose inputs are picked one by one: 2 or more inputs on USB, Thunderbolt, PCIe or FireWire.
    /// Built-in mics, Bluetooth headsets and virtual devices are picked whole (mixed to mono).
    /// </summary>
    public bool IsInterface =>
        Channels >= 2 && Transport is KaraokeTransport.Usb or KaraokeTransport.Thunderbolt or KaraokeTransport.Pci or KaraokeTransport.FireWire;

    /// <summary>"Scarlett 4i4 · Input 2" for the 0-based <paramref name="channel"/>.</summary>
    public string InputName(int channel) => $"{Name} · Input {channel + 1}";
}

/// <summary>Lists the input devices (reading the list opens nothing).</summary>
public interface IKaraokeInputDevices
{
    IReadOnlyList<KaraokeInputDevice> InputDevices();
}

/// <summary>
/// Turns a stream of mono samples into analysed frames: decimates inputs above 40 kHz by an integer factor (averaging
/// neighbours), cuts <see cref="KaraokePitch.FrameLength"/>-sample frames every <see cref="KaraokePitch.HopSeconds"/>,
/// analyses each and stamps it on the host clock at its centre. A change of rate starts the frames over; falling more
/// than 4 frames behind drops the backlog. Not thread-safe: one per stream.
/// </summary>
public sealed class KaraokeFrameCutter
{
    /// <summary>A buffer this far (s) from where the stream should be starts the frames over.</summary>
    public const double Resync = 0.1;

    private readonly List<float> _pending = [];
    private double _pendingStart;

    public double SampleRate { get; private set; }
    public int Decimation { get; private set; } = 1;

    /// <summary>The decimation for an input <paramref name="rate"/>: max(1, floor(rate / 40 kHz)).</summary>
    public static int DecimationFor(double rate) => Math.Max(1, (int)(rate / 40_000));

    public void Reset()
    {
        _pending.Clear();
        SampleRate = 0;
        Decimation = 1;
    }

    /// <summary>The frames completed by <paramref name="samples"/>, which start at host time <paramref name="host"/> (s) at <paramref name="rate"/>.</summary>
    public IReadOnlyList<KaraokeInputFrame> Push(ReadOnlySpan<float> samples, double rate, double host)
    {
        if (!(rate > 0) || samples.IsEmpty) return [];
        // The first buffer, or the device's rate changed: start the frames over.
        var factor = DecimationFor(rate);
        if (rate / factor != SampleRate || factor != Decimation)
        {
            SampleRate = rate / factor;
            Decimation = factor;
            _pending.Clear();
        }
        // A gap in the stream (the device reopened, buffers dropped): the samples waiting no longer join up with these.
        if (_pending.Count > 0 && Math.Abs(host - (_pendingStart + _pending.Count / SampleRate)) > Resync) _pending.Clear();
        if (_pending.Count == 0) _pendingStart = host;
        if (Decimation > 1)
        {
            for (var start = 0; start + Decimation <= samples.Length; start += Decimation)
            {
                float sum = 0;
                for (var offset = 0; offset < Decimation; offset++) sum += samples[start + offset];
                _pending.Add(sum / Decimation);
            }
        }
        else
        {
            foreach (var sample in samples) _pending.Add(sample);
        }
        const int length = KaraokePitch.FrameLength;
        var hop = Math.Max(1, (int)Math.Round(KaraokePitch.HopSeconds * SampleRate, MidpointRounding.AwayFromZero));
        List<KaraokeInputFrame>? frames = null;
        var span = System.Runtime.InteropServices.CollectionsMarshal.AsSpan(_pending);
        var consumed = 0;
        while (span.Length - consumed >= length)
        {
            var reading = KaraokePitch.Analyse(span.Slice(consumed, length), SampleRate);
            (frames ??= []).Add(new KaraokeInputFrame(_pendingStart + (double)length / 2 / SampleRate, reading));
            consumed += hop;
            _pendingStart += hop / SampleRate;
        }
        if (consumed > 0) _pending.RemoveRange(0, Math.Min(consumed, _pending.Count));
        // Fell far behind (the thread stalled): keep only the newest frame's worth.
        if (_pending.Count > length * 4)
        {
            var drop = _pending.Count - length;
            _pending.RemoveRange(0, drop);
            _pendingStart += drop / SampleRate;
        }
        return frames ?? (IReadOnlyList<KaraokeInputFrame>)[];
    }
}

/// <summary>Which samples a pick reads from a device's buffer.</summary>
public static class KaraokeChannelSplit
{
    /// <summary>
    /// From <paramref name="width"/> interleaved channels of <paramref name="count"/> frames: the 0-based
    /// <paramref name="channel"/>'s own samples, or (null) every channel mixed to mono. Null when the device has no such channel.
    /// </summary>
    public static float[]? Samples(ReadOnlySpan<float> interleaved, int width, int count, int? channel)
    {
        if (width <= 0 || count <= 0 || interleaved.Length < width * count) return null;
        var result = new float[count];
        if (channel is { } c)
        {
            if (c < 0 || c >= width) return null;
            for (var i = 0; i < count; i++) result[i] = interleaved[i * width + c];
            return result;
        }
        for (var i = 0; i < count; i++)
        {
            float sum = 0;
            for (var ch = 0; ch < width; ch++) sum += interleaved[i * width + ch];
            result[i] = sum;
        }
        if (width > 1)
        {
            var scale = 1f / width;
            for (var i = 0; i < count; i++) result[i] *= scale;
        }
        return result;
    }
}
