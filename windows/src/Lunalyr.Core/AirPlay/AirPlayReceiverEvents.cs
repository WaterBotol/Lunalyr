// What a receiver session tells the platform as a sender's RTSP conversation goes on: who connected, which stream to
// open, when to play or pause, what to flush, and the volume and track metadata to show.

using Lunalyr.Core.AirPlay.Metadata;
using Lunalyr.Core.AirPlay.Remote;

namespace Lunalyr.Core.AirPlay;

/// <summary>The kinds of stream SETUP can ask for.</summary>
public enum AirPlayStreamType
{
    /// <summary>Realtime: ALAC over UDP, played about 2 s after its timestamp.</summary>
    Realtime = 96,

    /// <summary>Buffered: AAC over TCP, played as it is anchored.</summary>
    Buffered = 103,

    /// <summary>Remote control only: no audio.</summary>
    RemoteControl = 130,
}

/// <summary>An audio stream as SETUP phase 2 described it.</summary>
/// <param name="Type">Realtime or buffered.</param>
/// <param name="CompressionType">ct: 2 ALAC, 4 AAC, 8 AAC-ELD.</param>
/// <param name="SampleRate">sr (44100 when the sender left it out).</param>
/// <param name="FramesPerPacket">spf: samples per packet (1024 for AAC, 352 for ALAC).</param>
/// <param name="SharedKey">shk: the 32-byte key the audio packets are sealed with.</param>
/// <param name="AudioFormat">The audioFormat bit (e.g. 0x400000 AAC-LC/44100/F24/2), 0 when absent.</param>
/// <param name="SenderControlPort">The sender's own control port, when it gave one.</param>
public sealed record AirPlayStreamSetup(
    AirPlayStreamType Type,
    int CompressionType,
    int SampleRate,
    int FramesPerPacket,
    byte[] SharedKey,
    ulong AudioFormat,
    int? SenderControlPort);

/// <summary>A FLUSHBUFFERED request. Sequences are masked to 23 bits.</summary>
/// <param name="FromSequence">Start of a deferred flush; null for an immediate one.</param>
/// <param name="FromTimestamp">RTP timestamp of <paramref name="FromSequence"/>, when given.</param>
/// <param name="UntilSequence">The first packet kept.</param>
/// <param name="UntilTimestamp">RTP timestamp of <paramref name="UntilSequence"/>.</param>
public sealed record AirPlayFlush(uint? FromSequence, uint? FromTimestamp, uint UntilSequence, uint UntilTimestamp)
{
    /// <summary>A flush of a range ahead (playback continues); otherwise flush now and stop until the next anchor.</summary>
    public bool IsDeferred => FromSequence is not null;
}

/// <summary>Something the session reports to its host.</summary>
public abstract record AirPlayReceiverEvent;

/// <summary>SETUP phase 1 named the sender.</summary>
public sealed record AirPlaySenderConnected(string? Name, string? Model, string? DeviceId, string? TimingProtocol, bool IsRemoteControlOnly)
    : AirPlayReceiverEvent;

/// <summary>SETUP phase 2 set up an audio stream; its ports are open.</summary>
public sealed record AirPlayStreamStarted(AirPlayStreamSetup Stream) : AirPlayReceiverEvent;

/// <summary>RECORD: the sender is about to send audio.</summary>
public sealed record AirPlayRecordStarted : AirPlayReceiverEvent;

/// <summary>SETRATEANCHORTIME: rate bit 0 set plays from <paramref name="RtpTime"/> now; clear pauses.</summary>
public sealed record AirPlayRateAnchored(ulong Rate, uint RtpTime, ulong? NetworkTimeSeconds, ulong? NetworkTimeFraction,
    ulong? NetworkTimelineId) : AirPlayReceiverEvent
{
    public bool IsPlaying => (Rate & 1) != 0;
}

/// <summary>FLUSHBUFFERED.</summary>
public sealed record AirPlayFlushRequested(AirPlayFlush Flush) : AirPlayReceiverEvent;

/// <summary>The sender set the volume, in dB (0 full, -30 quietest, -144 mute).</summary>
public sealed record AirPlayVolumeChanged(double Decibels) : AirPlayReceiverEvent;

/// <summary>DMAP track metadata; <paramref name="RtpTime"/> from the RTP-Info header says when it applies.</summary>
public sealed record AirPlayMetadataChanged(DmapTrackInfo Track, uint? RtpTime) : AirPlayReceiverEvent;

/// <summary>Cover art (cleared when empty).</summary>
public sealed record AirPlayArtworkChanged(AirPlayArtwork Artwork) : AirPlayReceiverEvent;

/// <summary>The track's start, current and end RTP timestamps.</summary>
public sealed record AirPlayProgressChanged(RtpProgress Progress) : AirPlayReceiverEvent;

/// <summary>TEARDOWN, or the connection went away. <paramref name="WholeConnection"/> false: only the stream stopped.</summary>
public sealed record AirPlayTornDown(bool WholeConnection) : AirPlayReceiverEvent;

/// <summary>
/// The sender's remote control (its DACP-ID and Active-Remote headers) became known or changed. Its ToString never
/// shows Active-Remote.
/// </summary>
public sealed record AirPlayRemoteControlChanged(DacpRemote Remote) : AirPlayReceiverEvent;
