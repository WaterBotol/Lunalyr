// The buffered-audio (type 103) TCP stream is a run of [uint16 big-endian total length, counting these 2 bytes][block].
// Feed it chunks as they arrive; it hands back each whole block and keeps a partial one for the next chunk.

using System.Buffers.Binary;
using System.Runtime.InteropServices;

namespace Lunalyr.Core.AirPlay.Audio;

/// <summary>Thrown when the buffered-audio stream is not a run of well-formed blocks; the connection should close.</summary>
public sealed class AudioStreamFormatException(string message) : FormatException(message);

/// <summary>Splits the buffered-audio byte stream into blocks.</summary>
public sealed class BufferedAudioDeframer
{
    public const int LengthSize = 2;

    private readonly List<byte> _pending = [];

    /// <summary>Bytes of an incomplete block waiting for the rest.</summary>
    public int PendingBytes => _pending.Count;

    /// <summary>Takes in <paramref name="chunk"/> and returns the blocks it completed (without their length prefix).</summary>
    /// <exception cref="AudioStreamFormatException">A length too short to hold a packet.</exception>
    public IReadOnlyList<byte[]> Feed(ReadOnlySpan<byte> chunk)
    {
        _pending.AddRange(chunk);
        var input = CollectionsMarshal.AsSpan(_pending);
        var blocks = new List<byte[]>();
        var consumed = 0;
        while (input.Length - consumed >= LengthSize)
        {
            int total = BinaryPrimitives.ReadUInt16BigEndian(input[consumed..]);
            if (total < LengthSize + AudioPacketCipher.MinimumPacketSize)
                throw new AudioStreamFormatException($"Block length {total} is too short.");
            if (input.Length - consumed < total) break;
            blocks.Add(input.Slice(consumed + LengthSize, total - LengthSize).ToArray());
            consumed += total;
        }
        _pending.RemoveRange(0, consumed);
        return blocks;
    }
}
