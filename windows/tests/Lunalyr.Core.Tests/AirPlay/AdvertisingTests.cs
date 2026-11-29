using System.Text;
using Lunalyr.Core.AirPlay.Advertising;
using Lunalyr.Core.AirPlay.Plist;

namespace Lunalyr.Core.Tests.AirPlay;

public sealed class AdvertisingTests
{
    internal static readonly AirPlayIdentity Identity = new(
        [0x1A, 0x2B, 0x3C, 0x4D, 0x5E, 0x6F],
        Guid.Parse("aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee"),
        Guid.Parse("11111111-2222-4333-8444-555555555555"),
        Hex.Bytes("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60"));

    [Theory]
    // RFC 8032 §7.1, TEST 1, TEST 2 and TEST 3.
    [InlineData("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60", "d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")]
    [InlineData("4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb", "3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c")]
    [InlineData("c5aa8df43f9f837bedb7442f31dcb7b166d38535076f094b85ce3a2e0b4458f7", "fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025")]
    public void Ed25519PublicKeysMatchRfc8032(string secret, string publicKey)
    {
        Assert.Equal(publicKey, Hex.Of(Ed25519.PublicKeyFromSeed(Hex.Bytes(secret))));
    }

    [Fact]
    public void ASeedOfTheWrongLengthIsRejected()
    {
        Assert.Throws<ArgumentException>(() => Ed25519.PublicKeyFromSeed(new byte[31]));
    }

    [Fact]
    public void TheFeaturesValueIsTheDocumentedOne()
    {
        Assert.Equal(0x0001C340401FCA00UL, AirPlayFeatures.Value);
        Assert.NotEqual(0UL, AirPlayFeatures.Value & (1UL << 14)); // FairPlay: iOS 27 won't stream without it
        Assert.Equal(0x0001C340401C4A00UL | (1UL << 15) | (1UL << 16) | (1UL << 17), AirPlayFeatures.Value);
        Assert.Equal("0x401FCA00,0x1C340", AirPlayFeatures.TxtValue);
    }

    [Fact]
    public void FexIsUnpaddedBase64OfTheLittleEndianBytes()
    {
        Assert.Equal("AMofQEDDAQA", AirPlayFeatures.Extended);
        var bytes = Convert.FromBase64String(AirPlayFeatures.Extended + "=");
        Assert.Equal(AirPlayFeatures.Value, BitConverter.ToUInt64(bytes));
    }

    [Fact]
    public void StatusFlagsShowTheCableAndASession()
    {
        Assert.Equal(0x4u, AirPlayStatusFlags.For(false));
        Assert.Equal(0x20004u, AirPlayStatusFlags.For(true));
        Assert.Equal("0x20004", AirPlayStatusFlags.Text(0x20004));
    }

    [Fact]
    public void TheIdentityFormatsItsParts()
    {
        Assert.Equal("1A:2B:3C:4D:5E:6F", Identity.DeviceIdText);
        Assert.Equal("1A2B3C4D5E6F", Identity.DeviceIdHex);
        Assert.Equal("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a", Identity.PublicKeyHex);
        Assert.Equal(32, Identity.PublicKey.Length);
        Assert.DoesNotContain("9d61", Identity.ToString(), StringComparison.OrdinalIgnoreCase);
    }

    [Fact]
    public void ANewIdentityComesFromTheRandomSource()
    {
        var first = AirPlayIdentity.Create(new SeededRandom(1));
        Assert.Equal(first, AirPlayIdentity.Create(new SeededRandom(1)));
        var second = AirPlayIdentity.Create(new SeededRandom(2));
        Assert.NotEqual(first, second);
        Assert.Equal(6, first.DeviceId.Length);
        Assert.Equal(32, first.Ed25519Seed.Length);
        Assert.NotEqual(first.Pi, first.Psi);
        Assert.Equal('4', first.Pi.ToString("D")[14]);
        Assert.Equal(first, new AirPlayIdentity(first.DeviceId.ToArray(), first.Pi, first.Psi, first.Ed25519Seed.ToArray()));
    }

    [Fact]
    public void TheIdentityRejectsWrongLengths()
    {
        Assert.Throws<ArgumentException>(() => new AirPlayIdentity(new byte[5], Guid.Empty, Guid.Empty, new byte[32]));
        Assert.Throws<ArgumentException>(() => new AirPlayIdentity(new byte[6], Guid.Empty, Guid.Empty, new byte[16]));
    }

    [Fact]
    public void TheAirPlayTxtRecordHasEveryKey()
    {
        var txt = new AirPlayAdvertisement("Lunalyr", Identity, "0.1.0").AirPlayTxt().ToDictionary();
        Assert.Equal(["acl", "deviceid", "fex", "features", "flags", "gid", "igl", "gcgl", "model", "protovers", "pi", "psi", "pk",
            "srcvers", "fv"], txt.Keys);
        Assert.Equal("1A:2B:3C:4D:5E:6F", txt["deviceid"]);
        Assert.Equal("0x401FCA00,0x1C340", txt["features"]);
        Assert.Equal("0x4", txt["flags"]);
        Assert.Equal("aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee", txt["gid"]);
        Assert.Equal(txt["gid"], txt["pi"]);
        Assert.Equal("11111111-2222-4333-8444-555555555555", txt["psi"]);
        Assert.Equal(Identity.PublicKeyHex, txt["pk"]);
        Assert.Equal(("Lunalyr", "1.1", "366.0", "0.1.0"), (txt["model"], txt["protovers"], txt["srcvers"], txt["fv"]));
    }

    [Fact]
    public void TheRaopTxtRecordHasEveryKey()
    {
        var advertisement = new AirPlayAdvertisement("Lunalyr", Identity, "0.1.0", InUse: true);
        var txt = advertisement.RaopTxt().ToDictionary();
        Assert.Equal(new Dictionary<string, string>
        {
            ["cn"] = "0,1", ["da"] = "true", ["et"] = "0,1", ["ft"] = "0x401FCA00,0x1C340", ["fv"] = "0.1.0", ["sf"] = "0x20004",
            ["md"] = "0,1,2", ["am"] = "Lunalyr", ["pk"] = Identity.PublicKeyHex, ["tp"] = "UDP", ["vn"] = "65537", ["vs"] = "366.0",
        }, txt);
        Assert.Equal("1A2B3C4D5E6F@Lunalyr", advertisement.RaopInstanceName);
    }

    [Fact]
    public void TxtEntriesAreLengthPrefixed()
    {
        var bytes = AirPlayAdvertisement.EncodeTxt([new("acl", "0"), new("model", "Lunalyr")]);
        Assert.Equal([5, .. "acl=0"u8, 13, .. "model=Lunalyr"u8], bytes);
        Assert.Throws<ArgumentException>(() => AirPlayAdvertisement.EncodeTxt([new("x", new string('y', 300))]));
    }

    [Fact]
    public void TheInfoPlistDescribesTheReceiver()
    {
        var advertisement = new AirPlayAdvertisement("Lunalyr", Identity, "0.1.0");
        var info = Assert.IsType<PlistDictionary>(BinaryPlistReader.Read(BinaryPlistWriter.Write(
            AirPlayInfo.Build(advertisement, "192.168.1.20:50123", -20))));
        Assert.Equal(AirPlayFeatures.Value, info.GetUInt64("features"));
        Assert.Equal(AirPlayFeatures.Extended, info.GetString("featuresEx"));
        Assert.Equal(4UL, info.GetUInt64("statusFlags"));
        Assert.Equal("1A:2B:3C:4D:5E:6F", info.GetString("deviceID"));
        Assert.Equal(Identity.PublicKey, info.GetData("pk"));
        Assert.Equal(("Lunalyr", "Lunalyr", "366.0", "1.1"),
            (info.GetString("name"), info.GetString("model"), info.GetString("srcvers"), info.GetString("protocolVersion")));
        Assert.Equal(-20.0, info.GetDouble("initialVolume"));
        Assert.Equal("192.168.1.20:50123", info.GetString("senderAddress"));
        Assert.Equal(0x40000UL, info.GetDictionary("supportedFormats")!.GetUInt64("audioStream"));
        Assert.Equal(0x440000UL, info.GetDictionary("supportedFormats")!.GetUInt64("bufferStream"));
        Assert.False(info.GetDictionary("playbackCapabilities")!.GetBoolean("supportsInterstitials"));
        Assert.False(info.GetBoolean("canRecordScreenStream"));
        Assert.NotNull(info.GetUInt64("vv"));
        Assert.NotNull(info.GetUInt64("volumeControlType"));

        var txt = info.GetData("txtAirPlay")!;
        Assert.Equal(AirPlayAdvertisement.EncodeTxt(advertisement.AirPlayTxt()), txt);
        Assert.Equal("acl=0", Encoding.UTF8.GetString(txt, 1, txt[0]));
    }
}
