// Packets on a realtime (type 96) stream's UDP control port. Byte 1 says which: 0xD7 is a timing sync (RTP timestamp
// at +4, network time at +8, RTP timestamp at +16 whose difference from the first is the latency, normally 77175, and a
// clock id at +20), 0xD6 carries a resent audio packet after a short header.

using System.Buffers.Binary;

namespace Lunalyr.Core.AirPlay.Audio;

/// <summary>A parsed control-port packet.</summary>
public abstract record RealtimeControlPacket
{
    public const byte SyncType = 0xD7;
    public const byte ResendType = 0xD6;

    /// <summary>
    /// Bytes before the resent RTP datagram in a 0xD6 packet: its own 4-byte RTP-style header, so the inner datagram's
    /// sequence number sits at +6. Unverified against a live sender.
    /// </summary>
    public const int ResendHeaderLength = 4;

    private const int SyncMinimumLength = 20;
    private const int SyncWithClockLength = 28;

    /// <summary>The packet, or null for a type this receiver ignores or one too short to read.</summary>
    public static RealtimeControlPacket? Parse(ReadOnlySpan<byte> datagram)
    {
        if (datagram.Length < 2) return null;
        switch (datagram[1])
        {
            case SyncType when datagram.Length >= SyncMinimumLength:
                return new RealtimeSyncPacket(
                    BinaryPrimitives.ReadUInt32BigEndian(datagram[4..]),
                    BinaryPrimitives.ReadUInt64BigEndian(datagram[8..]),
                    BinaryPrimitives.ReadUInt32BigEndian(datagram[16..]),
                    datagram.Length >= SyncWithClockLength ? BinaryPrimitives.ReadUInt64BigEndian(datagram[20..]) : null);
            case ResendType when datagram.Length >= ResendHeaderLength + AudioPacketCipher.MinimumPacketSize:
                return new RealtimeResendPacket(datagram[ResendHeaderLength..].ToArray());
            default:
                return null;
        }
    }
}

/// <summary>A 0xD7 sync packet.</summary>
public sealed record RealtimeSyncPacket(uint RtpMinusLatency, ulong NetworkTime, uint RtpNow, ulong? ClockId)
    : RealtimeControlPacket
{
    /// <summary>The playback latency in samples (second RTP timestamp minus the first).</summary>
    public uint Latency => unchecked(RtpNow - RtpMinusLatency);
}

/// <summary>A 0xD6 packet: the inner datagram opens with <see cref="AudioPacketCipher.OpenRealtime"/>.</summary>
public sealed record RealtimeResendPacket(byte[] AudioDatagram) : RealtimeControlPacket;
