// Opening AirPlay 2 audio packets. Buffered (type 103) blocks and realtime (type 96) RTP datagrams share a layout:
// bytes 0..3 carry the sequence number, 4..7 the big-endian RTP timestamp, 8..11 the SSRC, then the ChaCha20-Poly1305
// ciphertext, its 16-byte tag, and an 8-byte nonce at the very end. The key is the stream's shk, the nonce is 4 zero
// bytes then those 8, and the associated data is bytes 4..11.

using System.Buffers.Binary;
using System.Security.Cryptography;

namespace Lunalyr.Core.AirPlay.Audio;

/// <summary>One decrypted audio packet.</summary>
/// <param name="Sequence">Buffered: 23 bits (masked with <see cref="AudioPacketCipher.BufferedSequenceMask"/>); realtime: 16 bits.</param>
/// <param name="Timestamp">RTP timestamp of the first sample.</param>
/// <param name="Ssrc">The SSRC word (the sender puts a codec id there).</param>
/// <param name="Marker">Buffered: the top bit of byte 0; realtime: the RTP marker bit.</param>
/// <param name="Payload">One encoded frame: AAC-LC (1024 samples) for buffered ct 4, ALAC (352) for realtime.</param>
public sealed record AudioPacket(uint Sequence, uint Timestamp, uint Ssrc, bool Marker, byte[] Payload);

/// <summary>Decrypts audio packets with one stream's key. Not thread-safe; use one per stream.</summary>
public sealed class AudioPacketCipher : IDisposable
{
    /// <summary>The bits of a buffered packet's first word that are its sequence number.</summary>
    public const uint BufferedSequenceMask = 0x7FFFFF;

    public const int HeaderSize = 12;
    public const int TagSize = 16;
    public const int NonceSize = 8;

    /// <summary>The shortest packet: header, tag and nonce around an empty payload.</summary>
    public const int MinimumPacketSize = HeaderSize + TagSize + NonceSize;

    private readonly ChaCha20Poly1305 _cipher;

    /// <param name="sharedKey">The 32-byte <c>shk</c> from SETUP.</param>
    public AudioPacketCipher(ReadOnlySpan<byte> sharedKey)
    {
        if (sharedKey.Length != 32) throw new ArgumentException("shk is 32 bytes.", nameof(sharedKey));
        _cipher = new ChaCha20Poly1305(sharedKey);
    }

    /// <summary>A buffered (type 103) block, without its 2-byte length prefix; null when short or tampered.</summary>
    public AudioPacket? OpenBuffered(ReadOnlySpan<byte> block)
    {
        if (block.Length < MinimumPacketSize) return null;
        var first = BinaryPrimitives.ReadUInt32BigEndian(block);
        var payload = Open(block);
        return payload is null
            ? null
            : new AudioPacket(first & BufferedSequenceMask, Timestamp(block), Ssrc(block), (first & 0x80000000) != 0, payload);
    }

    /// <summary>A realtime (type 96) RTP datagram; null when short or tampered.</summary>
    public AudioPacket? OpenRealtime(ReadOnlySpan<byte> datagram)
    {
        if (datagram.Length < MinimumPacketSize) return null;
        var payload = Open(datagram);
        return payload is null
            ? null
            : new AudioPacket(BinaryPrimitives.ReadUInt16BigEndian(datagram[2..]), Timestamp(datagram), Ssrc(datagram),
                (datagram[1] & 0x80) != 0, payload);
    }

    private byte[]? Open(ReadOnlySpan<byte> packet)
    {
        var cipherLength = packet.Length - MinimumPacketSize;
        Span<byte> nonce = stackalloc byte[12];
        nonce[..4].Clear();
        packet[^NonceSize..].CopyTo(nonce[4..]);
        var plain = new byte[cipherLength];
        try
        {
            _cipher.Decrypt(nonce, packet.Slice(HeaderSize, cipherLength), packet.Slice(HeaderSize + cipherLength, TagSize), plain,
                packet[4..HeaderSize]);
        }
        catch (AuthenticationTagMismatchException)
        {
            return null;
        }
        return plain;
    }

    private static uint Timestamp(ReadOnlySpan<byte> packet) => BinaryPrimitives.ReadUInt32BigEndian(packet[4..]);

    private static uint Ssrc(ReadOnlySpan<byte> packet) => BinaryPrimitives.ReadUInt32BigEndian(packet[8..]);

    public void Dispose() => _cipher.Dispose();
}
