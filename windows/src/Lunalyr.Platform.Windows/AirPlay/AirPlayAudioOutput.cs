// Where decrypted AirPlay frames go to be decoded and played. The receiver hands an output a short lookahead of
// encoded frames (AAC with its ADTS header, or raw ALAC), each stamped with its RTP timestamp, and asks it which RTP
// timestamp is leaving the speakers now. The real one is AudioGraphAirPlayOutput; NullAirPlayAudioOutput plays
// nothing and keeps a clock tests move by hand.

namespace Lunalyr.Platform.AirPlay;

/// <summary>The codecs an AirPlay stream can carry that the outputs decode.</summary>
public enum AirPlayCodec
{
    /// <summary>AAC-LC, each frame with a 7-byte ADTS header in front (buffered streams, ct 4).</summary>
    AacAdts,

    /// <summary>Apple Lossless (realtime streams, ct 2), set up by <see cref="AirPlayAudioFormat.MagicCookie"/>.</summary>
    Alac,
}

/// <summary>What an output is about to receive.</summary>
/// <param name="Codec">The encoding of every frame.</param>
/// <param name="SampleRate">Samples per second (also RTP ticks per second).</param>
/// <param name="Channels">Channel count.</param>
/// <param name="FramesPerPacket">Samples in each frame (1024 for AAC, 352 for ALAC).</param>
/// <param name="MagicCookie">ALAC's ALACSpecificConfig; null for AAC.</param>
public sealed record AirPlayAudioFormat(AirPlayCodec Codec, int SampleRate, int Channels, int FramesPerPacket, byte[]? MagicCookie);

/// <summary>One encoded frame and the RTP timestamp of its first sample.</summary>
public readonly record struct AirPlayAudioFrame(byte[] Data, uint RtpTimestamp, int Samples);

/// <summary>Decodes and plays one stream's frames. Implementations are thread-safe.</summary>
public interface IAirPlayAudioOutput : IDisposable
{
    /// <summary>Prepares for frames in <paramref name="format"/>. Called once, before anything else; paused until <see cref="Play"/>.</summary>
    void Start(AirPlayAudioFormat format);

    /// <summary>Queues a frame after the ones already queued.</summary>
    void Enqueue(AirPlayAudioFrame frame);

    /// <summary>Frames queued that the decoder hasn't taken yet.</summary>
    int PendingFrames { get; }

    void Play();

    void Pause();

    /// <summary>Drops every queued frame and anything still playing; the next frame starts a fresh timeline.</summary>
    void Flush();

    /// <summary>The sender's volume: 0 dB full, -144 mute (see <c>AudioFormats.GainFromDecibels</c>).</summary>
    void SetVolume(double decibels);

    /// <summary>The RTP timestamp of the sample leaving the speakers now; null while paused or before any has.</summary>
    uint? RtpNowPlaying { get; }

    /// <summary>The decoder took frames and wants more. Never raised while the output holds its own lock, nor from inside
    /// <see cref="Enqueue"/>.</summary>
    event Action? FramesWanted;
}

/// <summary>
/// An output that plays nothing: it records what it was given and "plays" only when <see cref="Advance"/> moves its
/// clock. For tests, and for a receiver that must stay silent.
/// </summary>
public sealed class NullAirPlayAudioOutput : IAirPlayAudioOutput
{
    private readonly Lock _gate = new();
    private readonly List<AirPlayAudioFrame> _received = [];
    private readonly Queue<AirPlayAudioFrame> _pending = new();
    private AirPlayAudioFrame? _current;
    private int _offset;
    private uint? _now;
    private bool _playing;

    public AirPlayAudioFormat? Format { get; private set; }

    /// <summary>Every frame enqueued, in order (flushes don't remove them).</summary>
    public IReadOnlyList<AirPlayAudioFrame> Received
    {
        get
        {
            lock (_gate) return [.. _received];
        }
    }

    public int Flushes { get; private set; }

    public double? Volume { get; private set; }

    public bool IsPlaying
    {
        get
        {
            lock (_gate) return _playing;
        }
    }

    public bool IsDisposed { get; private set; }

    public int PendingFrames
    {
        get
        {
            lock (_gate) return _pending.Count;
        }
    }

    public uint? RtpNowPlaying
    {
        get
        {
            lock (_gate) return _playing ? _now : null;
        }
    }

    public event Action? FramesWanted;

    public void Start(AirPlayAudioFormat format) => Format = format ?? throw new ArgumentNullException(nameof(format));

    public void Enqueue(AirPlayAudioFrame frame)
    {
        lock (_gate)
        {
            ObjectDisposedException.ThrowIf(IsDisposed, this);
            _received.Add(frame);
            _pending.Enqueue(frame);
        }
    }

    public void Play()
    {
        lock (_gate) _playing = true;
    }

    public void Pause()
    {
        lock (_gate) _playing = false;
    }

    public void Flush()
    {
        lock (_gate)
        {
            _pending.Clear();
            _current = null;
            _offset = 0;
            _now = null;
            Flushes++;
        }
    }

    public void SetVolume(double decibels) => Volume = decibels;

    /// <summary>Plays <paramref name="samples"/> samples' worth of queued frames (only while playing), then asks for more.</summary>
    public void Advance(int samples)
    {
        lock (_gate)
        {
            while (_playing && samples > 0)
            {
                if (_current is not { } frame)
                {
                    if (!_pending.TryDequeue(out var next)) break;
                    _current = frame = next;
                    _offset = 0;
                }
                var step = Math.Min(samples, frame.Samples - _offset);
                _offset += step;
                samples -= step;
                _now = unchecked(frame.RtpTimestamp + (uint)_offset);
                if (_offset >= frame.Samples) _current = null;
            }
        }
        FramesWanted?.Invoke();
    }

    public void Dispose()
    {
        lock (_gate)
        {
            IsDisposed = true;
            _playing = false;
            _pending.Clear();
        }
    }
}
