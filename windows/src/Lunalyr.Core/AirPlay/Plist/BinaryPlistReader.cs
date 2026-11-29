// Reads Apple's binary property list format (bplist00), which AirPlay 2 senders use for every structured RTSP body.
// Layout: "bplist00", the objects, an offset table, and a 32-byte trailer that sizes and locates the table. Input comes
// from the network, so every count, offset and reference is checked before it is used; malformed input throws
// PlistFormatException and never loops, recurses without bound or allocates more than the input could hold.

using System.Buffers.Binary;
using System.Text;

namespace Lunalyr.Core.AirPlay.Plist;

/// <summary>Thrown when bytes are not a well-formed binary property list.</summary>
public sealed class PlistFormatException(string message) : FormatException(message);

/// <summary>Parses bplist00 bytes into <see cref="PlistValue"/> trees.</summary>
public static class BinaryPlistReader
{
    /// <summary>Deepest container nesting accepted; real AirPlay bodies are a handful of levels deep.</summary>
    public const int MaxDepth = 64;

    internal static ReadOnlySpan<byte> Magic => "bplist00"u8;

    internal const int TrailerLength = 32;

    /// <summary>True when <paramref name="bytes"/> starts with the bplist00 magic.</summary>
    public static bool LooksLikeBinaryPlist(ReadOnlySpan<byte> bytes) => bytes.StartsWith(Magic);

    /// <summary>Reads the top object.</summary>
    /// <exception cref="PlistFormatException">The bytes are not a well-formed binary property list.</exception>
    public static PlistValue Read(ReadOnlySpan<byte> bytes) => new Parser(bytes.ToArray()).ReadTop();

    /// <summary>Reads the top object, which must be a dictionary.</summary>
    /// <exception cref="PlistFormatException">Malformed, or the top object is not a dictionary.</exception>
    public static PlistDictionary ReadDictionary(ReadOnlySpan<byte> bytes) =>
        Read(bytes) as PlistDictionary ?? throw new PlistFormatException("The top object is not a dictionary.");

    private sealed class Parser(byte[] data)
    {
        private int _offsetSize;
        private int _refSize;
        private long _objectCount;
        private long _tableOffset;
        private PlistValue?[] _decoded = [];
        private bool[] _inProgress = [];

        public PlistValue ReadTop()
        {
            if (data.Length < Magic.Length + TrailerLength || !data.AsSpan().StartsWith(Magic))
                throw new PlistFormatException("Not a bplist00 file.");
            var trailer = data.AsSpan(data.Length - TrailerLength);
            _offsetSize = trailer[6];
            _refSize = trailer[7];
            var count = BinaryPrimitives.ReadUInt64BigEndian(trailer[8..]);
            var top = BinaryPrimitives.ReadUInt64BigEndian(trailer[16..]);
            var table = BinaryPrimitives.ReadUInt64BigEndian(trailer[24..]);
            if (_offsetSize is < 1 or > 8 || _refSize is < 1 or > 8)
                throw new PlistFormatException("Bad offset or reference size.");
            long objectArea = data.Length - TrailerLength;
            if (count == 0 || count > (ulong)objectArea || top >= count || table < (ulong)Magic.Length || table > (ulong)objectArea)
                throw new PlistFormatException("Bad object count, top object or offset table position.");
            _objectCount = (long)count;
            _tableOffset = (long)table;
            if (_objectCount * _offsetSize > objectArea - _tableOffset)
                throw new PlistFormatException("The offset table runs past the trailer.");
            _decoded = new PlistValue?[_objectCount];
            _inProgress = new bool[_objectCount];
            return ReadObject((long)top, 0);
        }

        private PlistValue ReadObject(long index, int depth)
        {
            if (index < 0 || index >= _objectCount) throw new PlistFormatException("Object reference out of range.");
            if (_decoded[index] is { } done) return done;
            if (_inProgress[index]) throw new PlistFormatException("A container contains itself.");
            if (depth > MaxDepth) throw new PlistFormatException("Containers nest too deeply.");
            _inProgress[index] = true;
            var value = Decode(ObjectOffset(index), depth);
            _inProgress[index] = false;
            _decoded[index] = value;
            return value;
        }

        private long ObjectOffset(long index)
        {
            var offset = ReadSized(_tableOffset + index * _offsetSize, _offsetSize);
            if (offset < (ulong)Magic.Length || offset >= (ulong)_tableOffset)
                throw new PlistFormatException("Object offset out of range.");
            return (long)offset;
        }

        private PlistValue Decode(long at, int depth)
        {
            var marker = data[at];
            var kind = marker >> 4;
            var info = marker & 0x0F;
            switch (kind)
            {
                case 0x0:
                    return info switch
                    {
                        0x8 => new PlistBoolean(false),
                        0x9 => new PlistBoolean(true),
                        _ => throw new PlistFormatException($"Unsupported simple object 0x{marker:X2}."),
                    };
                case 0x1:
                    return ReadInteger(at, out _);
                case 0x2:
                    return new PlistReal(ReadReal(at + 1, info));
                case 0x3:
                    if (info != 0x3) throw new PlistFormatException($"Unsupported date marker 0x{marker:X2}.");
                    return new PlistDate(ToDate(ReadReal(at + 1, 3)));
                case 0x4:
                {
                    var (start, length) = Body(at, info, 1);
                    return new PlistData(data.AsSpan((int)start, (int)length).ToArray());
                }
                case 0x5:
                {
                    var (start, length) = Body(at, info, 1);
                    var span = data.AsSpan((int)start, (int)length);
                    return new PlistString(Encoding.ASCII.GetString(span));
                }
                case 0x6:
                {
                    var (start, length) = Body(at, info, 2);
                    return new PlistString(Encoding.BigEndianUnicode.GetString(data, (int)start, (int)length));
                }
                case 0xA:
                {
                    var (start, length) = Body(at, info, _refSize);
                    var count = length / _refSize;
                    var array = new PlistArray();
                    for (long i = 0; i < count; i++)
                        array.Add(ReadObject((long)ReadSized(start + i * _refSize, _refSize), depth + 1));
                    return array;
                }
                case 0xD:
                {
                    var (start, length) = Body(at, info, 2L * _refSize);
                    var count = length / (2L * _refSize);
                    var dictionary = new PlistDictionary();
                    for (long i = 0; i < count; i++)
                    {
                        var key = ReadObject((long)ReadSized(start + i * _refSize, _refSize), depth + 1) as PlistString
                                  ?? throw new PlistFormatException("A dictionary key is not a string.");
                        var valueRef = ReadSized(start + (count + i) * _refSize, _refSize);
                        dictionary.Add(key.Value, ReadObject((long)valueRef, depth + 1));
                    }
                    return dictionary;
                }
                default:
                    throw new PlistFormatException($"Unsupported object marker 0x{marker:X2}.");
            }
        }

        private static DateTimeOffset ToDate(double seconds)
        {
            if (!double.IsFinite(seconds)) throw new PlistFormatException("Date out of range.");
            try
            {
                return PlistDate.Epoch.AddSeconds(seconds);
            }
            catch (ArgumentOutOfRangeException)
            {
                throw new PlistFormatException("Date out of range.");
            }
        }

        // The start and byte length of a counted object's body; the count is in the marker's low nibble, or (0xF) in
        // an integer object that follows it.
        private (long Start, long Length) Body(long at, int info, long unitSize)
        {
            long count;
            long start;
            if (info != 0xF)
            {
                count = info;
                start = at + 1;
            }
            else
            {
                if (at + 1 >= _tableOffset || data[at + 1] >> 4 != 0x1)
                    throw new PlistFormatException("A long count is not an integer.");
                var counter = ReadInteger(at + 1, out var counterLength);
                if (counter.Value < 0 || counter.Value > _tableOffset)
                    throw new PlistFormatException("Count out of range.");
                count = (long)counter.Value;
                start = at + 1 + counterLength;
            }
            if (count > (_tableOffset - start) / unitSize)
                throw new PlistFormatException("An object runs past the object area.");
            return (start, count * unitSize);
        }

        private PlistInteger ReadInteger(long at, out int totalLength)
        {
            var power = data[at] & 0x0F;
            if (power > 4) throw new PlistFormatException("Integer wider than 16 bytes.");
            var size = 1 << power;
            totalLength = 1 + size;
            var bytes = Slice(at + 1, size);
            Int128 value = size switch
            {
                1 => bytes[0],
                2 => BinaryPrimitives.ReadUInt16BigEndian(bytes),
                4 => BinaryPrimitives.ReadUInt32BigEndian(bytes),
                8 => BinaryPrimitives.ReadInt64BigEndian(bytes),
                _ => BinaryPrimitives.ReadInt128BigEndian(bytes),
            };
            if (value < long.MinValue || value > ulong.MaxValue)
                throw new PlistFormatException("Integer outside the 64-bit range.");
            return new PlistInteger(value);
        }

        private double ReadReal(long at, int power) => power switch
        {
            2 => BinaryPrimitives.ReadSingleBigEndian(Slice(at, 4)),
            3 => BinaryPrimitives.ReadDoubleBigEndian(Slice(at, 8)),
            _ => throw new PlistFormatException("Unsupported real width."),
        };

        private ulong ReadSized(long at, int size)
        {
            var bytes = Slice(at, size);
            ulong value = 0;
            foreach (var b in bytes) value = (value << 8) | b;
            return value;
        }

        private ReadOnlySpan<byte> Slice(long at, int size)
        {
            if (at < 0 || at + size > data.Length - TrailerLength)
                throw new PlistFormatException("Read past the end of the data.");
            return data.AsSpan((int)at, size);
        }
    }
}
