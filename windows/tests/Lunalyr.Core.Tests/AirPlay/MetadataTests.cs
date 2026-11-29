using System.Buffers.Binary;
using System.Globalization;
using System.Text;
using Lunalyr.Core.AirPlay.Metadata;

namespace Lunalyr.Core.Tests.AirPlay;

public sealed class MetadataTests
{
    internal static byte[] DmapItem(string tag, byte[] value)
    {
        var bytes = new byte[8 + value.Length];
        Encoding.ASCII.GetBytes(tag, bytes);
        BinaryPrimitives.WriteUInt32BigEndian(bytes.AsSpan(4), (uint)value.Length);
        value.CopyTo(bytes, 8);
        return bytes;
    }

    internal static byte[] Dmap(params byte[][] items)
    {
        byte[] inner = [.. items.SelectMany(i => i)];
        return DmapItem("mlit", inner);
    }

    private static byte[] Utf8(string text) => Encoding.UTF8.GetBytes(text);

    private static byte[] UInt32(uint value)
    {
        var bytes = new byte[4];
        BinaryPrimitives.WriteUInt32BigEndian(bytes, value);
        return bytes;
    }

    [Fact]
    public void DmapItemsAreRead()
    {
        var body = Dmap(
            DmapItem("minm", Utf8("夜に駆ける")),
            DmapItem("asar", Utf8("YOASOBI")),
            DmapItem("asal", Utf8("THE BOOK")),
            DmapItem("asaa", Utf8("YOASOBI")),
            DmapItem("asgn", Utf8("J-Pop")),
            DmapItem("astm", UInt32(261_000)),
            DmapItem("mper", [1, 2, 3, 4, 5, 6, 7, 8]),
            DmapItem("caps", [1]));
        var info = DmapTrackInfo.Parse(body);
        Assert.Equal(new DmapTrackInfo("夜に駆ける", "YOASOBI", "THE BOOK", "YOASOBI", "J-Pop", 261_000, 0x0102030405060708), info);
        Assert.Equal(TimeSpan.FromSeconds(261), info.Duration);
    }

    [Fact]
    public void UnknownTagsAreSkipped()
    {
        var body = Dmap(DmapItem("asfm", Utf8("m4a")), DmapItem("minm", Utf8("Title")), DmapItem("zzzz", new byte[300]),
            DmapItem("asar", Utf8("Artist")));
        var info = DmapTrackInfo.Parse(body);
        Assert.Equal(("Title", "Artist"), (info.Title, info.Artist));
    }

    [Fact]
    public void ALengthPastTheEndStopsWithWhatWasRead()
    {
        var good = DmapItem("minm", Utf8("Kept"));
        var bad = DmapItem("asar", Utf8("Lost"));
        BinaryPrimitives.WriteUInt32BigEndian(bad.AsSpan(4), uint.MaxValue);
        var info = DmapTrackInfo.Parse(Dmap(good, bad, DmapItem("asal", Utf8("Never"))));
        Assert.Equal("Kept", info.Title);
        Assert.Null(info.Artist);
        Assert.Null(info.Album);
    }

    [Theory]
    [InlineData(new byte[0])]
    [InlineData(new byte[] { 1, 2, 3 })]
    [InlineData(new byte[] { 0x6D, 0x6C, 0x69, 0x74, 0, 0, 0, 0, 0x6D, 0x69 })]
    public void ShortOrTruncatedBodiesGiveNothing(byte[] body)
    {
        Assert.Equal(new DmapTrackInfo(), DmapTrackInfo.Parse(body));
    }

    [Fact]
    public void AWrongWidthDurationIsIgnored()
    {
        Assert.Null(DmapTrackInfo.Parse(Dmap(DmapItem("astm", [1, 2]))).DurationMilliseconds);
    }

    [Fact]
    public void VolumeAndProgressParse()
    {
        var parameters = TextParameters.Parse("volume: -11.123456\r\nprogress: 1146221540/1147574276/1157544371\r\n");
        Assert.Equal(-11.123456, parameters.Volume);
        Assert.Equal(new RtpProgress(1146221540, 1147574276, 1157544371), parameters.Progress);
    }

    [Fact]
    public void ProgressTakesTheFullUnsignedRange()
    {
        var parameters = TextParameters.Parse("progress: 4294967000/4294967295/1000\r\n");
        Assert.Equal(new RtpProgress(4294967000, uint.MaxValue, 1000), parameters.Progress);
        Assert.Null(parameters.Volume);
    }

    [Theory]
    [InlineData("progress: 1/2\r\n")]
    [InlineData("progress: 1/2/x\r\n")]
    [InlineData("progress: -1/2/3\r\n")]
    [InlineData("progress: 1/2/4294967296\r\n")]
    [InlineData("volume: loud\r\n")]
    [InlineData("volume: NaN\r\n")]
    [InlineData("nonsense\r\n")]
    [InlineData("")]
    public void UnreadableLinesAreIgnored(string body)
    {
        Assert.Equal(new TextParameters(null, null), TextParameters.Parse(body));
    }

    [Fact]
    public void NumbersIgnoreTheCurrentCulture()
    {
        var previous = CultureInfo.CurrentCulture;
        try
        {
            CultureInfo.CurrentCulture = new CultureInfo("de-DE");
            Assert.Equal(-20.5, TextParameters.Parse("volume: -20.5\r\n").Volume);
            Assert.Equal("\r\nvolume: -20.500000\r\n", TextParameters.FormatVolume(-20.5));
        }
        finally
        {
            CultureInfo.CurrentCulture = previous;
        }
    }

    [Fact]
    public void GetParameterNamesAreOnePerLine()
    {
        Assert.Equal(["volume"], TextParameters.ParseNames("volume\r\n"));
    }

    [Fact]
    public void ArtworkKeepsItsTypeAndAnEmptyBodyClearsIt()
    {
        var art = AirPlayArtwork.FromBody("image/jpeg", [0xFF, 0xD8, 0xFF]);
        Assert.Equal("image/jpeg", art!.ContentType);
        Assert.False(art.IsCleared);
        Assert.True(AirPlayArtwork.FromBody("image/none", [])!.IsCleared);
        Assert.Null(AirPlayArtwork.FromBody("text/parameters", [1]));
        Assert.Null(AirPlayArtwork.FromBody(null, [1]));
    }
}
