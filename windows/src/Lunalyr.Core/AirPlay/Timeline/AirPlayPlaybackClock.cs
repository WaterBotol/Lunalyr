// Where the cast song is, for lyrics. With a "progress: start/current/end" the duration is (end − start)/sr and the
// elapsed time is (rtpNowPlaying − start)/sr, where rtpNowPlaying is the RTP timestamp of the sample now leaving our
// speakers. Without progress there is no position (astm can still give a duration). RTP timestamps are uint32 and
// wrap, so every difference is taken modulo 2^32. Playing means rate 1 since the last anchor, no immediate flush
// since, and audio flowing.

using Lunalyr.Core.AirPlay.Metadata;

namespace Lunalyr.Core.AirPlay.Timeline;

/// <summary>The cast song's position.</summary>
/// <param name="Elapsed">Position from the song's start, or null when the sender gave no progress.</param>
/// <param name="Duration">Song length, or null when unknown.</param>
/// <param name="IsPlaying">True while rate 1 and audio is leaving the speakers.</param>
public readonly record struct AirPlayTimelineReading(TimeSpan? Elapsed, TimeSpan? Duration, bool IsPlaying)
{
    public bool HasTimeline => Elapsed is not null;
}

/// <summary>The pure maths of the cast song's position.</summary>
public static class AirPlayTimeline
{
    /// <param name="progress">The last progress the sender gave, or null.</param>
    /// <param name="durationMilliseconds">The DMAP astm duration, used when there is no progress.</param>
    /// <param name="sampleRate">The stream's sample rate (RTP ticks per second).</param>
    /// <param name="isPlaying">Whether playback is running.</param>
    /// <param name="rtpNowPlaying">RTP timestamp of the sample now leaving the speakers; null when none is
    /// (the sender's own "current" from progress is used then).</param>
    public static AirPlayTimelineReading Read(RtpProgress? progress, uint? durationMilliseconds, int sampleRate, bool isPlaying,
        uint? rtpNowPlaying)
    {
        if (sampleRate <= 0) throw new ArgumentOutOfRangeException(nameof(sampleRate));
        if (progress is not { } p)
        {
            var astm = durationMilliseconds is { } ms and > 0 ? TimeSpan.FromMilliseconds(ms) : (TimeSpan?)null;
            return new(null, astm, isPlaying);
        }
        var length = unchecked(p.End - p.Start);
        TimeSpan? duration = length > 0 ? Ticks(length, sampleRate) : null;
        var now = rtpNowPlaying ?? p.Current;
        var offset = unchecked((int)(now - p.Start));
        var elapsed = offset <= 0 ? TimeSpan.Zero : Ticks((uint)offset, sampleRate);
        if (duration is { } d && elapsed > d) elapsed = d;
        return new(elapsed, duration, isPlaying);
    }

    private static TimeSpan Ticks(uint rtpTicks, int sampleRate) => TimeSpan.FromSeconds(rtpTicks / (double)sampleRate);
}

/// <summary>
/// Follows one stream's play state from RTSP events (anchors, flushes, progress, metadata) and answers where the song
/// is. Not thread-safe.
/// </summary>
public sealed class AirPlayPlaybackClock
{
    public const int DefaultSampleRate = 44100;

    private RtpProgress? _progress;
    private uint? _durationMilliseconds;
    private bool _rateRunning;
    private bool _flushedSinceAnchor;

    public int SampleRate { get; private set; } = DefaultSampleRate;

    /// <summary>The RTP timestamp of the last anchor (where rate 1 started playing), or null.</summary>
    public uint? AnchorRtpTime { get; private set; }

    /// <summary>True when rate 1 is anchored and no immediate flush has stopped it.</summary>
    public bool IsRunning => _rateRunning && !_flushedSinceAnchor;

    /// <summary>A new stream at <paramref name="sampleRate"/>; forgets everything about the last one.</summary>
    public void StartStream(int sampleRate)
    {
        if (sampleRate <= 0) throw new ArgumentOutOfRangeException(nameof(sampleRate));
        SampleRate = sampleRate;
        _progress = null;
        _durationMilliseconds = null;
        _rateRunning = false;
        _flushedSinceAnchor = false;
        AnchorRtpTime = null;
    }

    /// <summary>SETRATEANCHORTIME: bit 0 of <paramref name="rate"/> set plays from <paramref name="rtpTime"/>; clear pauses.</summary>
    public void Anchor(ulong rate, uint rtpTime)
    {
        _rateRunning = (rate & 1) != 0;
        _flushedSinceAnchor = false;
        if (_rateRunning) AnchorRtpTime = rtpTime;
    }

    /// <summary>An immediate FLUSHBUFFERED: stopped until the next anchor.</summary>
    public void FlushImmediate() => _flushedSinceAnchor = true;

    public void SetProgress(RtpProgress progress) => _progress = progress;

    /// <summary>The DMAP astm duration.</summary>
    public void SetDuration(uint? milliseconds) => _durationMilliseconds = milliseconds;

    /// <summary>Where the song is, given the RTP timestamp now leaving the speakers (null when no audio is).</summary>
    public AirPlayTimelineReading Read(uint? rtpNowPlaying) =>
        AirPlayTimeline.Read(_progress, _durationMilliseconds, SampleRate, IsRunning && rtpNowPlaying is not null, rtpNowPlaying);
}
