using System.Buffers.Binary;
using Lunalyr.Core.AirPlay.Plist;

namespace Lunalyr.Core.Tests.AirPlay;

public sealed class BinaryPlistTests
{
    // Assembles a bplist00 file by hand from raw object bytes, with the given table widths.
    private static byte[] Assemble(byte[][] objects, int offsetSize = 1, int refSize = 1, ulong top = 0)
    {
        var bytes = new List<byte>("bplist00"u8.ToArray());
        var offsets = new List<int>();
        foreach (var o in objects)
        {
            offsets.Add(bytes.Count);
            bytes.AddRange(o);
        }
        var table = bytes.Count;
        foreach (var offset in offsets)
            for (var shift = (offsetSize - 1) * 8; shift >= 0; shift -= 8) bytes.Add((byte)((long)offset >> shift));
        var trailer = new byte[32];
        trailer[6] = (byte)offsetSize;
        trailer[7] = (byte)refSize;
        BinaryPrimitives.WriteUInt64BigEndian(trailer.AsSpan(8), (ulong)objects.Length);
        BinaryPrimitives.WriteUInt64BigEndian(trailer.AsSpan(16), top);
        BinaryPrimitives.WriteUInt64BigEndian(trailer.AsSpan(24), (ulong)table);
        bytes.AddRange(trailer);
        return [.. bytes];
    }

    private static byte[] Double(double value)
    {
        var bytes = new byte[8];
        BinaryPrimitives.WriteDoubleBigEndian(bytes, value);
        return bytes;
    }

    private static PlistValue RoundTrip(PlistValue value) => BinaryPlistReader.Read(BinaryPlistWriter.Write(value));

    [Fact]
    public void AHandBuiltOneKeyDictionaryReads()
    {
        var bytes = Assemble([[0xD1, 0x01, 0x02], [0x51, (byte)'a'], [0x10, 0x01]]);
        var dictionary = BinaryPlistReader.ReadDictionary(bytes);
        Assert.Equal(1UL, dictionary.GetUInt64("a"));
    }

    [Fact]
    public void TheWriterProducesTheExpectedBytesForASmallDictionary()
    {
        var expected = Assemble([[0xD1, 0x01, 0x02], [0x51, (byte)'a'], [0x10, 0x01]]);
        Assert.Equal(expected, BinaryPlistWriter.Write(new PlistDictionary { { "a", 1 } }));
    }

    [Theory]
    [InlineData(1, 1)]
    [InlineData(2, 2)]
    [InlineData(4, 1)]
    [InlineData(8, 8)]
    [InlineData(1, 4)]
    public void EveryOffsetAndReferenceWidthReads(int offsetSize, int refSize)
    {
        byte[] Refs(params int[] refs)
        {
            var list = new List<byte>();
            foreach (var r in refs)
                for (var shift = (refSize - 1) * 8; shift >= 0; shift -= 8) list.Add((byte)((long)r >> shift));
            return [.. list];
        }

        var bytes = Assemble(
        [
            [0xA2, .. Refs(1, 2)],
            [0x53, (byte)'o', (byte)'n', (byte)'e'],
            [0xD1, .. Refs(3, 4)],
            [0x51, (byte)'k'],
            [0x09],
        ], offsetSize, refSize);
        var array = Assert.IsType<PlistArray>(BinaryPlistReader.Read(bytes));
        Assert.Equal(new PlistString("one"), array[0]);
        Assert.True(Assert.IsType<PlistDictionary>(array[1]).GetBoolean("k"));
    }

    [Fact]
    public void IntegersOfEveryWidthRead()
    {
        var bytes = Assemble(
        [
            [0xA6, 1, 2, 3, 4, 5, 6],
            [0x10, 0xFF],
            [0x11, 0x12, 0x34],
            [0x12, 0xFF, 0xFF, 0xFF, 0xFF],
            [0x13, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF],
            [0x14, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF],
            [0x13, 0x7F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF],
        ]);
        var array = Assert.IsType<PlistArray>(BinaryPlistReader.Read(bytes));
        var values = array.Items.Select(v => ((PlistInteger)v).Value).ToArray();
        Int128[] expected = [255, 0x1234, uint.MaxValue, -1, ulong.MaxValue, long.MaxValue];
        Assert.Equal(expected, values);
    }

    [Fact]
    public void BigAndNegativeIntegersRoundTripInTheirFormats()
    {
        var bytes = BinaryPlistWriter.Write(new PlistArray { ulong.MaxValue, -5L, (ulong)long.MaxValue + 1 });
        Assert.Contains((byte)0x14, bytes);
        var array = Assert.IsType<PlistArray>(BinaryPlistReader.Read(bytes));
        Assert.Equal(ulong.MaxValue, ((PlistInteger)array[0]).AsUInt64);
        Assert.Equal(-5L, ((PlistInteger)array[1]).AsInt64);
        Assert.Null(((PlistInteger)array[1]).AsUInt64);
        Assert.Equal((ulong)long.MaxValue + 1, ((PlistInteger)array[2]).AsUInt64);
        Assert.Null(((PlistInteger)array[2]).AsInt64);
    }

    [Fact]
    public void AnIntegerOutsideTheSixtyFourBitRangeIsRejected()
    {
        var bytes = Assemble([[0x14, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0]]);
        Assert.Throws<PlistFormatException>(() => BinaryPlistReader.Read(bytes));
        Assert.Throws<ArgumentOutOfRangeException>(() => new PlistInteger((Int128)ulong.MaxValue + 1));
    }

    [Fact]
    public void Utf16StringsReadAndRoundTrip()
    {
        var bytes = Assemble([[0x62, 0x00, 0xE9, 0x00, (byte)'t']]);
        Assert.Equal(new PlistString("ét"), BinaryPlistReader.Read(bytes));
        Assert.Equal(new PlistString("夜に駆ける"), RoundTrip("夜に駆ける"));
        Assert.Equal(0x65, BinaryPlistWriter.Write("夜に駆ける")[8]);
    }

    [Fact]
    public void LongCountsUseAFollowingInteger()
    {
        var text = new string('x', 300);
        var bytes = BinaryPlistWriter.Write(text);
        Assert.Equal([0x5F, 0x11, 0x01, 0x2C], bytes[8..12]);
        Assert.Equal(new PlistString(text), BinaryPlistReader.Read(bytes));
    }

    [Fact]
    public void NestedContainersOfEveryTypeRoundTrip()
    {
        var tree = new PlistDictionary
        {
            { "streams", new PlistArray { new PlistDictionary { { "type", 103 }, { "sr", 44100.0 }, { "shk", new byte[32] } } } },
            { "flag", false },
            { "when", new PlistDate(new DateTimeOffset(2026, 11, 29, 12, 0, 0, TimeSpan.Zero)) },
            { "empty", new PlistArray() },
            { "nothing", new PlistDictionary() },
            { "blob", Enumerable.Range(0, 1000).Select(i => (byte)i).ToArray() },
            { "big", ulong.MaxValue },
            { "neg", -20.5 },
        };
        Assert.Equal(tree, RoundTrip(tree));
    }

    [Fact]
    public void KeysKeepTheirOrder()
    {
        var tree = new PlistDictionary { { "z", 1 }, { "a", 2 }, { "m", 3 } };
        var read = Assert.IsType<PlistDictionary>(RoundTrip(tree));
        Assert.Equal(["z", "a", "m"], read.Entries.Select(e => e.Key));
    }

    [Fact]
    public void ManyObjectsWidenTheReferences()
    {
        var array = new PlistArray(Enumerable.Range(0, 70_000).Select(i => (PlistValue)i));
        var bytes = BinaryPlistWriter.Write(array);
        Assert.Equal(4, bytes[^25]); // refSize: 70,001 objects
        Assert.Equal(array, BinaryPlistReader.Read(bytes));
    }

    [Fact]
    public void ManyKeysStayFast()
    {
        var dictionary = new PlistDictionary();
        for (var i = 0; i < 200_000; i++) dictionary.Add("k" + i, i);
        var read = BinaryPlistReader.ReadDictionary(BinaryPlistWriter.Write(dictionary));
        Assert.Equal(200_000, read.Count);
        Assert.Equal(199_999UL, read.GetUInt64("k199999"));
    }

    [Fact]
    public void DictionaryEditsKeepOrderAndLookups()
    {
        var dictionary = new PlistDictionary { { "a", 1 }, { "b", 2 }, { "c", 3 } };
        dictionary.Add("a", 10);
        Assert.True(dictionary.Remove("b"));
        Assert.False(dictionary.Remove("b"));
        dictionary["d"] = 4;
        dictionary["c"] = null;
        Assert.Equal(["a", "d"], dictionary.Entries.Select(e => e.Key));
        Assert.Equal(10UL, dictionary.GetUInt64("a"));
        Assert.Equal(4UL, dictionary.GetUInt64("d"));
        Assert.Null(dictionary["c"]);
    }

    [Fact]
    public void FloatRealsRead()
    {
        var bytes = Assemble([[0x22, 0x3F, 0xC0, 0x00, 0x00]]);
        Assert.Equal(new PlistReal(1.5), BinaryPlistReader.Read(bytes));
    }

    [Fact]
    public void SharedReferencesDecodeOnceSoDiamondsStayLinear()
    {
        // 40 arrays, each pointing twice at the next: 2^40 nodes if expanded, 41 objects as stored.
        var objects = new List<byte[]>();
        for (var i = 0; i < 40; i++) objects.Add([0xA2, (byte)(i + 1), (byte)(i + 1)]);
        objects.Add([0x09]);
        var read = BinaryPlistReader.Read(Assemble([.. objects]));
        Assert.IsType<PlistArray>(read);
    }

    public static TheoryData<string, byte[]> Malformed()
    {
        var good = Assemble([[0xD1, 0x01, 0x02], [0x51, (byte)'a'], [0x10, 0x01]]);
        var badMagic = (byte[])good.Clone();
        badMagic[7] = (byte)'1';
        var data = new TheoryData<string, byte[]>
        {
            { "empty", [] },
            { "magic only", "bplist00"u8.ToArray() },
            { "bad magic", badMagic },
            { "truncated", good[..^5] },
            { "self reference", Assemble([[0xA1, 0x00]]) },
            { "cycle", Assemble([[0xA1, 0x01], [0xA1, 0x00]]) },
            { "ref out of range", Assemble([[0xA1, 0x07]]) },
            { "top out of range", Assemble([[0x09]], top: 3) },
            { "huge count", Assemble([[0x5F, 0x13, 0x7F, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]]) },
            { "negative count", Assemble([[0x5F, 0x13, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]]) },
            { "count not an integer", Assemble([[0x5F, 0x22, 0, 0, 0, 0]]) },
            { "string past end", Assemble([[0x55, (byte)'a']]) },
            { "non-string key", Assemble([[0xD1, 0x01, 0x01], [0x10, 0x01]]) },
            { "null object", Assemble([[0x00]]) },
            { "uid", Assemble([[0x80, 0x01]]) },
            { "integer too wide", Assemble([[0x15, 0, 0]]) },
            { "zero offset size", Assemble([[0x09]], offsetSize: 0) },
            { "nine byte refs", Assemble([[0x09]], refSize: 9) },
            { "date before year 1", Assemble([[0x33, .. Double(-9e10)]]) },
            { "date after year 9999", Assemble([[0x33, .. Double(3e11)]]) },
            { "date not a number", Assemble([[0x33, .. Double(double.NaN)]]) },
        };
        var badOffset = Assemble([[0x09]]);
        badOffset[^33] = 0xF0; // the only offset now points past the table
        data.Add("offset past table", badOffset);
        var badTable = Assemble([[0x09]]);
        badTable[^1] = 0xFF;
        data.Add("table past trailer", badTable);
        return data;
    }

    [Theory]
    [MemberData(nameof(Malformed))]
    public void MalformedInputThrowsAFormatException(string name, byte[] bytes)
    {
        Assert.NotNull(name);
        Assert.Throws<PlistFormatException>(() => BinaryPlistReader.Read(bytes));
    }

    [Fact]
    public void DeepNestingIsRejectedNotOverflowed()
    {
        var objects = new List<byte[]>();
        for (var i = 0; i < 200; i++) objects.Add([0xA1, (byte)(i + 1)]);
        objects.Add([0x09]);
        Assert.Throws<PlistFormatException>(() => BinaryPlistReader.Read(Assemble([.. objects])));
    }

    [Fact]
    public void ATopThatIsNotADictionaryIsRejectedWhenOneIsExpected()
    {
        Assert.Throws<PlistFormatException>(() => BinaryPlistReader.ReadDictionary(BinaryPlistWriter.Write(new PlistArray())));
    }

    [Fact]
    public void RandomGarbageNeverEscapesAsAnotherException()
    {
        var random = new Random(7);
        var good = BinaryPlistWriter.Write(new PlistDictionary
        {
            { "a", new PlistArray { 1, "two", 3.0, new byte[] { 4 } } },
            { "b", new PlistDictionary { { "c", true } } },
            { "d", new PlistDate(new DateTimeOffset(2026, 1, 1, 0, 0, 0, TimeSpan.Zero)) },
            { "e", new PlistReal(1.5) },
            { "f", "ünïcode" },
        });
        for (var round = 0; round < 2000; round++)
        {
            var bytes = (byte[])good.Clone();
            for (var flips = random.Next(1, 4); flips > 0; flips--) bytes[random.Next(8, bytes.Length)] = (byte)random.Next(256);
            try
            {
                BinaryPlistReader.Read(bytes);
            }
            catch (PlistFormatException)
            {
            }
        }
    }
}
