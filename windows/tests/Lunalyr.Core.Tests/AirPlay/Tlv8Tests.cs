using Lunalyr.Core.AirPlay.Pairing;

namespace Lunalyr.Core.Tests.AirPlay;

public sealed class Tlv8Tests
{
    private static byte[] Filled(int length) => Enumerable.Range(0, length).Select(i => (byte)(i * 7)).ToArray();

    [Fact]
    public void ShortItemsEncodeAsTypeLengthValue()
    {
        var bytes = Tlv8.Encode((Tlv8Type.State, [1]), (Tlv8Type.Method, [0]), (Tlv8Type.Flags, [0x10]));
        Assert.Equal([6, 1, 1, 0, 1, 0, 19, 1, 0x10], bytes);
    }

    [Fact]
    public void AZeroLengthValueIsTypeAndZero()
    {
        var bytes = Tlv8.Encode((Tlv8Type.Identifier, []));
        Assert.Equal([1, 0], bytes);
        var item = Assert.Single(Tlv8.Decode(bytes));
        Assert.Empty(item.Value);
    }

    [Theory]
    [InlineData(254, new[] { 254 })]
    [InlineData(255, new[] { 255 })]
    [InlineData(256, new[] { 255, 1 })]
    [InlineData(510, new[] { 255, 255 })]
    [InlineData(511, new[] { 255, 255, 1 })]
    [InlineData(384, new[] { 255, 129 })]
    public void LongValuesSplitIntoFullFragments(int length, int[] fragments)
    {
        var value = Filled(length);
        var bytes = Tlv8.Encode((Tlv8Type.PublicKey, value));
        var at = 0;
        foreach (var fragment in fragments)
        {
            Assert.Equal((byte)Tlv8Type.PublicKey, bytes[at]);
            Assert.Equal(fragment, bytes[at + 1]);
            at += 2 + fragment;
        }
        Assert.Equal(bytes.Length, at);
        var item = Assert.Single(Tlv8.Decode(bytes));
        Assert.Equal(value, item.Value);
    }

    [Fact]
    public void FragmentsJoinOnlyAfterAFullOne()
    {
        // 255 + 2 bytes of type 3, then a separate short item of type 3, then type 4.
        var bytes = new List<byte> { 3, 255 };
        bytes.AddRange(Filled(255));
        bytes.AddRange([3, 2, 9, 9, 3, 1, 5, 4, 0]);
        var items = Tlv8.Decode([.. bytes]);
        Assert.Equal(3, items.Count);
        Assert.Equal(257, items[0].Value.Length);
        Assert.Equal([5], items[1].Value);
        Assert.Equal(3, items[1].Type);
        Assert.Equal(4, items[2].Type);
        Assert.Empty(items[2].Value);
    }

    [Fact]
    public void ItemsOfDifferentTypesKeepTheirOrderAcrossSplits()
    {
        var a = Filled(600);
        var bytes = Tlv8.Encode((Tlv8Type.State, [3]), (Tlv8Type.PublicKey, a), (Tlv8Type.Proof, Filled(64)));
        var items = Tlv8.Decode(bytes);
        Assert.Equal([6, 3, 4], items.Select(i => i.Type));
        Assert.Equal(a, Tlv8.Find(items, Tlv8Type.PublicKey));
        Assert.Null(Tlv8.Find(items, Tlv8Type.Error));
    }

    [Theory]
    [InlineData(new byte[] { 6 })]
    [InlineData(new byte[] { 6, 2, 1 })]
    [InlineData(new byte[] { 6, 1, 1, 7 })]
    public void TruncatedItemsThrow(byte[] bytes)
    {
        Assert.Throws<Tlv8FormatException>(() => Tlv8.Decode(bytes));
    }

    [Fact]
    public void NothingDecodesToNoItems() => Assert.Empty(Tlv8.Decode([]));
}
