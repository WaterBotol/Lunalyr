// Realtime (type 96) packets come over UDP, so they can arrive late, twice or out of order. This holds a few hundred
// milliseconds of them in 16-bit sequence order (unwrapped against the newest seen) before the first one plays, waits a
// little for a missing packet (a 0xD6 resend may fill it) and then skips it rather than stall.

using Lunalyr.Core.AirPlay.Audio;

namespace Lunalyr.Platform.AirPlay;

/// <summary>The reordering queue for one realtime stream. Not thread-safe.</summary>
internal sealed class RealtimeJitterQueue(int prebufferPackets = RealtimeJitterQueue.DefaultPrebuffer,
    int gapPatience = RealtimeJitterQueue.DefaultGapPatience)
{
    /// <summary>About 250 ms of 352-sample packets at 44.1 kHz.</summary>
    public const int DefaultPrebuffer = 32;

    /// <summary>How many later packets may wait behind a missing one before it is given up on.</summary>
    public const int DefaultGapPatience = 8;

    private const int Range = 1 << 16;

    private readonly SortedDictionary<long, AudioPacket> _packets = [];
    private long? _newest;
    private long? _next;

    public int Count => _packets.Count;

    /// <summary>Adds a packet; false when it is a duplicate or arrived after its turn.</summary>
    public bool Enqueue(AudioPacket packet)
    {
        ArgumentNullException.ThrowIfNull(packet);
        var key = Unwrap(packet.Sequence);
        if (key < _next || !_packets.TryAdd(key, packet)) return false;
        if (_newest is null || key > _newest) _newest = key;
        return true;
    }

    /// <summary>The next packet to play, once enough are buffered; false while waiting.</summary>
    public bool TryDequeue(out AudioPacket packet)
    {
        packet = null!;
        if (_packets.Count == 0) return false;
        if (_next is null)
        {
            if (_packets.Count < prebufferPackets) return false;
            _next = _packets.Keys.First();
        }
        var first = _packets.Keys.First();
        if (first != _next)
        {
            if (_packets.Count < gapPatience) return false;
            _next = first; // give up on the missing ones
        }
        packet = _packets[first];
        _packets.Remove(first);
        _next = first + 1;
        return true;
    }

    /// <summary>Forgets everything; the next packets prebuffer again.</summary>
    public void Clear()
    {
        _packets.Clear();
        _newest = null;
        _next = null;
    }

    private long Unwrap(uint sequence)
    {
        sequence &= Range - 1;
        if (_newest is not { } newest) return sequence;
        var delta = (int)((sequence - (uint)(newest & (Range - 1))) & (Range - 1));
        if (delta >= Range / 2) delta -= Range;
        return newest + delta;
    }
}
