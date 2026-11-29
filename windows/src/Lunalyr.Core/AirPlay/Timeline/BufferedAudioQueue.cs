// Holds a buffered stream's decrypted packets in sequence order until the player takes them. Sequence numbers are
// 23 bits and wrap, so they are unwrapped against the last one seen (any jump under half the range is "forward").
// FLUSHBUFFERED drops ranges: an immediate flush drops everything before flushUntilSeq, already queued or still in
// flight; a deferred flush drops [flushFromSeq, flushUntilSeq). The until-sequence itself is kept (the spec says
// "before"). Duplicates and packets older than what was already played are dropped too.

using Lunalyr.Core.AirPlay.Audio;

namespace Lunalyr.Core.AirPlay.Timeline;

/// <summary>The ordered packet queue for one buffered stream. Not thread-safe.</summary>
public sealed class BufferedAudioQueue
{
    public const uint SequenceMask = AudioPacketCipher.BufferedSequenceMask;

    private const long HalfRange = (SequenceMask + 1L) / 2;

    private readonly SortedDictionary<long, AudioPacket> _packets = [];
    private readonly List<(long From, long Until)> _deferred = [];
    private long? _reference;
    private long? _dropBefore;

    public int Count => _packets.Count;

    /// <summary>Adds a packet. False when it was dropped (duplicate, flushed, or older than what was played).</summary>
    public bool Enqueue(AudioPacket packet)
    {
        ArgumentNullException.ThrowIfNull(packet);
        var key = Unwrap(packet.Sequence);
        if (key < _dropBefore || _deferred.Any(r => key >= r.From && key < r.Until) || _packets.ContainsKey(key)) return false;
        _packets.Add(key, packet);
        if (_reference is null || key > _reference) _reference = key;
        return true;
    }

    /// <summary>Takes the packet with the lowest sequence number.</summary>
    public bool TryDequeue(out AudioPacket packet)
    {
        if (_packets.Count == 0)
        {
            packet = null!;
            return false;
        }
        var (key, first) = _packets.First();
        _packets.Remove(key);
        _dropBefore = key + 1;
        _deferred.RemoveAll(r => r.Until <= key + 1);
        packet = first;
        return true;
    }

    /// <summary>The lowest queued packet without taking it.</summary>
    public AudioPacket? Peek() => _packets.Count == 0 ? null : _packets.First().Value;

    /// <summary>Drops every packet before <paramref name="untilSequence"/>, queued now or arriving later.</summary>
    public void FlushImmediate(uint untilSequence)
    {
        var until = Unwrap(untilSequence);
        foreach (var key in _packets.Keys.Where(k => k < until).ToList()) _packets.Remove(key);
        _dropBefore = _dropBefore is { } current && current > until ? current : until;
        _deferred.Clear();
        _reference ??= until;
        if (until > _reference) _reference = until;
    }

    /// <summary>Drops packets from <paramref name="fromSequence"/> up to (not including) <paramref name="untilSequence"/>.</summary>
    public void FlushDeferred(uint fromSequence, uint untilSequence)
    {
        var from = Unwrap(fromSequence);
        var until = from + Distance(fromSequence, untilSequence);
        if (until <= from) return;
        foreach (var key in _packets.Keys.Where(k => k >= from && k < until).ToList()) _packets.Remove(key);
        _deferred.Add((from, until));
    }

    /// <summary>Empties the queue and forgets every sequence (a new stream).</summary>
    public void Clear()
    {
        _packets.Clear();
        _deferred.Clear();
        _reference = null;
        _dropBefore = null;
    }

    /// <summary>How far <paramref name="to"/> is after <paramref name="from"/>, negative when before, modulo 2^23.</summary>
    public static long Distance(uint from, uint to)
    {
        var delta = (long)((to - from) & SequenceMask);
        return delta >= HalfRange ? delta - (SequenceMask + 1L) : delta;
    }

    private long Unwrap(uint sequence)
    {
        sequence &= SequenceMask;
        if (_reference is not { } reference) return sequence;
        return reference + Distance((uint)(reference & SequenceMask), sequence);
    }
}
