// Writes PlistValue trees as bplist00, the format AirPlay 2 senders expect in /info, SETUP and /feedback replies.
// Every value becomes its own object (no sharing); reference and offset widths are the smallest that fit.

using System.Buffers.Binary;
using System.Text;

namespace Lunalyr.Core.AirPlay.Plist;

/// <summary>Serialises <see cref="PlistValue"/> trees to bplist00 bytes.</summary>
public static class BinaryPlistWriter
{
    /// <summary>The bytes of <paramref name="root"/> as a binary property list.</summary>
    public static byte[] Write(PlistValue root)
    {
        ArgumentNullException.ThrowIfNull(root);
        var objects = new List<PlistValue>();
        Flatten(root, objects);
        var refSize = WidthFor((ulong)objects.Count - 1);

        using var stream = new MemoryStream();
        stream.Write(BinaryPlistReader.Magic);
        var offsets = new long[objects.Count];
        var nextRef = 1;
        for (var i = 0; i < objects.Count; i++)
        {
            offsets[i] = stream.Position;
            WriteObject(stream, objects[i], refSize, ref nextRef);
        }

        var tableOffset = stream.Position;
        var offsetSize = WidthFor((ulong)tableOffset);
        foreach (var offset in offsets) WriteSized(stream, (ulong)offset, offsetSize);

        Span<byte> trailer = stackalloc byte[BinaryPlistReader.TrailerLength];
        trailer.Clear();
        trailer[6] = (byte)offsetSize;
        trailer[7] = (byte)refSize;
        BinaryPrimitives.WriteUInt64BigEndian(trailer[8..], (ulong)objects.Count);
        BinaryPrimitives.WriteUInt64BigEndian(trailer[16..], 0);
        BinaryPrimitives.WriteUInt64BigEndian(trailer[24..], (ulong)tableOffset);
        stream.Write(trailer);
        return stream.ToArray();
    }

    // Objects in the order their references are handed out: a container, then (breadth-first within it) its
    // children, so each container's children take consecutive indices starting where the writer expects them.
    private static void Flatten(PlistValue root, List<PlistValue> objects)
    {
        objects.Add(root);
        var queue = new Queue<(PlistValue Value, int Depth)>();
        queue.Enqueue((root, 0));
        while (queue.Count > 0)
        {
            var (value, level) = queue.Dequeue();
            if (level > BinaryPlistReader.MaxDepth) throw new ArgumentException("Containers nest too deeply.", nameof(root));
            foreach (var child in Children(value))
            {
                objects.Add(child);
                queue.Enqueue((child, level + 1));
            }
        }
    }

    private static IEnumerable<PlistValue> Children(PlistValue value) => value switch
    {
        PlistArray array => array.Items,
        PlistDictionary dictionary => dictionary.Entries.Select(e => (PlistValue)new PlistString(e.Key))
            .Concat(dictionary.Entries.Select(e => e.Value)),
        _ => [],
    };

    private static void WriteObject(Stream stream, PlistValue value, int refSize, ref int nextRef)
    {
        switch (value)
        {
            case PlistBoolean b:
                stream.WriteByte(b.Value ? (byte)0x09 : (byte)0x08);
                break;
            case PlistInteger i:
                WriteInteger(stream, i.Value);
                break;
            case PlistReal r:
            {
                stream.WriteByte(0x23);
                Span<byte> bytes = stackalloc byte[8];
                BinaryPrimitives.WriteDoubleBigEndian(bytes, r.Value);
                stream.Write(bytes);
                break;
            }
            case PlistDate d:
            {
                stream.WriteByte(0x33);
                Span<byte> bytes = stackalloc byte[8];
                BinaryPrimitives.WriteDoubleBigEndian(bytes, (d.Value - PlistDate.Epoch).TotalSeconds);
                stream.Write(bytes);
                break;
            }
            case PlistData data:
                WriteMarker(stream, 0x4, data.Value.Length);
                stream.Write(data.Value);
                break;
            case PlistString s when IsAscii(s.Value):
                WriteMarker(stream, 0x5, s.Value.Length);
                stream.Write(Encoding.ASCII.GetBytes(s.Value));
                break;
            case PlistString s:
                WriteMarker(stream, 0x6, s.Value.Length);
                stream.Write(Encoding.BigEndianUnicode.GetBytes(s.Value));
                break;
            case PlistArray array:
                WriteMarker(stream, 0xA, array.Count);
                for (var i = 0; i < array.Count; i++) WriteSized(stream, (ulong)nextRef++, refSize);
                break;
            case PlistDictionary dictionary:
                WriteMarker(stream, 0xD, dictionary.Count);
                for (var i = 0; i < 2 * dictionary.Count; i++) WriteSized(stream, (ulong)nextRef++, refSize);
                break;
            default:
                throw new ArgumentException($"Unknown plist value {value.GetType().Name}.", nameof(value));
        }
    }

    private static bool IsAscii(string text)
    {
        foreach (var c in text)
            if (c > 0x7F) return false;
        return true;
    }

    private static void WriteMarker(Stream stream, int kind, int count)
    {
        if (count < 0x0F)
        {
            stream.WriteByte((byte)((kind << 4) | count));
            return;
        }
        stream.WriteByte((byte)((kind << 4) | 0x0F));
        WriteInteger(stream, count);
    }

    // 1, 2 and 4-byte integers are unsigned; 8 bytes is signed (so negatives go there); above long.MaxValue takes
    // the signed 16-byte form.
    private static void WriteInteger(Stream stream, Int128 value)
    {
        Span<byte> bytes = stackalloc byte[16];
        if (value >= 0 && value <= byte.MaxValue)
        {
            stream.WriteByte(0x10);
            stream.WriteByte((byte)value);
        }
        else if (value >= 0 && value <= ushort.MaxValue)
        {
            stream.WriteByte(0x11);
            BinaryPrimitives.WriteUInt16BigEndian(bytes, (ushort)value);
            stream.Write(bytes[..2]);
        }
        else if (value >= 0 && value <= uint.MaxValue)
        {
            stream.WriteByte(0x12);
            BinaryPrimitives.WriteUInt32BigEndian(bytes, (uint)value);
            stream.Write(bytes[..4]);
        }
        else if (value >= long.MinValue && value <= long.MaxValue)
        {
            stream.WriteByte(0x13);
            BinaryPrimitives.WriteInt64BigEndian(bytes, (long)value);
            stream.Write(bytes[..8]);
        }
        else
        {
            stream.WriteByte(0x14);
            BinaryPrimitives.WriteInt128BigEndian(bytes, value);
            stream.Write(bytes);
        }
    }

    private static int WidthFor(ulong max) => max switch
    {
        <= byte.MaxValue => 1,
        <= ushort.MaxValue => 2,
        <= uint.MaxValue => 4,
        _ => 8,
    };

    private static void WriteSized(Stream stream, ulong value, int size)
    {
        for (var shift = (size - 1) * 8; shift >= 0; shift -= 8) stream.WriteByte((byte)(value >> shift));
    }
}
