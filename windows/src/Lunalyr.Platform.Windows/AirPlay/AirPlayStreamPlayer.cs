// One audio stream from packets to the output. Buffered senders run far ahead of real time, so packets stay in the
// core's BufferedAudioQueue (where FLUSHBUFFERED can still reach them) and the output only ever holds a short
// lookahead, topped up when it asks. A rate-1 anchor plays from its rtpTime: frames wholly before it are dropped, or
// playback simply resumes when the output already holds that point. An immediate flush empties both and waits for the
// next anchor; a deferred one drops its range from the queue. Realtime packets go through a jitter queue instead and
// play as they come (a rate-0 anchor pauses them). Thread-safe: data readers, the RTSP reader and the output's
// callbacks all come through one lock.

using Lunalyr.Core.AirPlay;
using Lunalyr.Core.AirPlay.Audio;
using Lunalyr.Core.AirPlay.Timeline;
using Lunalyr.Core.Logging;

namespace Lunalyr.Platform.AirPlay;

/// <summary>Feeds one stream's packets to its output.</summary>
internal sealed class AirPlayStreamPlayer : IDisposable
{
    /// <summary>How much audio the output is given ahead of what it plays.</summary>
    public static readonly TimeSpan Lookahead = TimeSpan.FromMilliseconds(500);

    private readonly Lock _gate = new();
    private readonly IAirPlayAudioOutput _output;
    private readonly CategoryLogger _log;
    private readonly BufferedAudioQueue _buffered = new();
    private readonly RealtimeJitterQueue _realtime = new();
    private readonly int _lookaheadFrames;
    private readonly int _samplesPerFrame;
    private bool _playing;
    private uint? _floor;
    private uint? _outputFrom;
    private uint? _pushedUntil;
    private uint? _pausedAt;
    private bool _disposed;

    public AirPlayStreamPlayer(AirPlayStreamSetup stream, IAirPlayAudioOutput output, double volumeDecibels, CategoryLogger log)
    {
        Stream = stream ?? throw new ArgumentNullException(nameof(stream));
        _output = output ?? throw new ArgumentNullException(nameof(output));
        _log = log;
        Format = FormatFor(stream);
        _samplesPerFrame = Format?.FramesPerPacket ?? 1024;
        _lookaheadFrames = Math.Max(2, (int)Math.Ceiling(Lookahead.TotalSeconds * stream.SampleRate / _samplesPerFrame));
        if (Format is null)
        {
            _log.Warn($"AirPlay: compression type {stream.CompressionType} is not supported; the stream stays silent");
        }
        else
        {
            _output.Start(Format);
            _output.SetVolume(volumeDecibels);
        }
        _output.FramesWanted += OnFramesWanted;
        // Realtime audio plays as it arrives; buffered audio waits for its anchor.
        _playing = stream.Type == AirPlayStreamType.Realtime;
        if (_playing && Format is not null) _output.Play();
    }

    public AirPlayStreamSetup Stream { get; }

    /// <summary>The output format, or null when the stream's codec isn't one we decode.</summary>
    public AirPlayAudioFormat? Format { get; }

    /// <summary>The latency the sender's last 0xD7 sync packet stated (realtime only).</summary>
    public uint? SenderLatency { get; private set; }

    public uint? RtpNowPlaying => _output.RtpNowPlaying;

    /// <summary>The AirPlay codec ids we decode: 4 AAC-LC (ADTS-wrapped here) and 2 ALAC.</summary>
    public static AirPlayAudioFormat? FormatFor(AirPlayStreamSetup stream)
    {
        ArgumentNullException.ThrowIfNull(stream);
        return stream.CompressionType switch
        {
            4 => new AirPlayAudioFormat(AirPlayCodec.AacAdts, stream.SampleRate, 2, stream.FramesPerPacket > 0 ? stream.FramesPerPacket : 1024, null),
            2 => new AirPlayAudioFormat(AirPlayCodec.Alac, stream.SampleRate, 2, stream.FramesPerPacket > 0 ? stream.FramesPerPacket : 352,
                AudioFormats.AlacMagicCookie(stream.FramesPerPacket > 0 ? stream.FramesPerPacket : 352, stream.SampleRate)),
            _ => null,
        };
    }

    /// <summary>A decrypted packet from the buffered (TCP) data connection.</summary>
    public void AddBuffered(AudioPacket packet)
    {
        lock (_gate)
        {
            if (_disposed || Format is null) return;
            _buffered.Enqueue(packet);
            Pump();
        }
    }

    /// <summary>A decrypted packet from the realtime data port or a control-port resend.</summary>
    public void AddRealtime(AudioPacket packet)
    {
        lock (_gate)
        {
            if (_disposed || Format is null) return;
            _realtime.Enqueue(packet);
            Pump();
        }
    }

    public void OnSync(RealtimeSyncPacket sync)
    {
        lock (_gate) SenderLatency = sync.Latency;
    }

    public void OnAnchor(AirPlayRateAnchored anchor)
    {
        lock (_gate)
        {
            if (_disposed || Format is null) return;
            if (!anchor.IsPlaying)
            {
                _pausedAt = _output.RtpNowPlaying ?? _pausedAt;
                _playing = false;
                _output.Pause();
                return;
            }
            if (Stream.Type == AirPlayStreamType.Buffered && !HoldsPoint(anchor.RtpTime))
            {
                if (_pushedUntil is not null) _output.Flush(); // a seek; the output was empty otherwise
                ForgetOutput();
                _floor = anchor.RtpTime;
            }
            _playing = true;
            Pump();
            _output.Play();
        }
    }

    public void OnFlush(AirPlayFlush flush)
    {
        lock (_gate)
        {
            if (_disposed || Format is null) return;
            if (flush.IsDeferred)
            {
                _buffered.FlushDeferred(flush.FromSequence!.Value, flush.UntilSequence);
                return;
            }
            _buffered.FlushImmediate(flush.UntilSequence);
            _realtime.Clear();
            _playing = false;
            _output.Pause();
            _output.Flush();
            ForgetOutput();
            _floor = flush.UntilTimestamp;
        }
    }

    public void SetVolume(double decibels) => _output.SetVolume(decibels);

    public void Dispose()
    {
        lock (_gate)
        {
            if (_disposed) return;
            _disposed = true;
            _buffered.Clear();
            _realtime.Clear();
        }
        _output.FramesWanted -= OnFramesWanted;
        try
        {
            _output.Dispose();
        }
        catch (Exception e)
        {
            _log.Warn("AirPlay: the audio output failed to close", e);
        }
    }

    private void OnFramesWanted()
    {
        lock (_gate)
        {
            if (!_disposed && Format is not null) Pump();
        }
    }

    // Tops the output up to the lookahead. Caller holds the lock.
    private void Pump()
    {
        while (_playing && _output.PendingFrames < _lookaheadFrames && Next(out var packet))
        {
            if (packet.Payload.Length == 0) continue;
            if (_floor is { } floor)
            {
                if (Before(unchecked(packet.Timestamp + (uint)_samplesPerFrame), floor, inclusive: true)) continue;
                _floor = null;
            }
            var data = Format!.Codec == AirPlayCodec.AacAdts
                ? [.. AudioFormats.AdtsHeader(packet.Payload.Length, Format.SampleRate, Format.Channels), .. packet.Payload]
                : packet.Payload;
            _output.Enqueue(new AirPlayAudioFrame(data, packet.Timestamp, _samplesPerFrame));
            _outputFrom ??= packet.Timestamp;
            _pushedUntil = unchecked(packet.Timestamp + (uint)_samplesPerFrame);
        }
    }

    private bool Next(out AudioPacket packet) =>
        Stream.Type == AirPlayStreamType.Buffered ? _buffered.TryDequeue(out packet) : _realtime.TryDequeue(out packet);

    // True when the output already holds rtpTime: a resume rather than a seek.
    private bool HoldsPoint(uint rtpTime)
    {
        if (_pushedUntil is not { } until) return false;
        var from = _output.RtpNowPlaying ?? _pausedAt ?? _outputFrom;
        if (from is not { } start) return false;
        return !Before(rtpTime, unchecked(start - (uint)_samplesPerFrame), inclusive: false) && Before(rtpTime, until, inclusive: true);
    }

    private void ForgetOutput()
    {
        _outputFrom = null;
        _pushedUntil = null;
        _pausedAt = null;
    }

    // a before b on the wrapping 32-bit RTP clock (or equal, when inclusive).
    private static bool Before(uint a, uint b, bool inclusive)
    {
        var delta = unchecked((int)(a - b));
        return inclusive ? delta <= 0 : delta < 0;
    }
}
