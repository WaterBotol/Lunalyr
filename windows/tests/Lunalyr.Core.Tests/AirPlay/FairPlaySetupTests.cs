using System.Security.Cryptography;
using Lunalyr.Core.AirPlay.Pairing;

namespace Lunalyr.Core.Tests.AirPlay;

public sealed class FairPlaySetupTests
{
    // SHA-256 of each reply as extracted from shairport-sync's rtsp.c (handle_fp_setup), so a stray edit shows.
    [Theory]
    [InlineData(0, "8e1a11ea61e4c397f30480910786893aaebb5bff59bf2074db9d7e84fda49dbc")]
    [InlineData(1, "e3730ce34481b93312c97ecbebe5b2128ee16a8e4d0140e89904ac9ff7509df3")]
    [InlineData(2, "c6ab6f9488d29f4c7ec395981cdd12f14a5fa5c51ce61ae6ce43c570f7eae989")]
    [InlineData(3, "8c53e03e2a08e23558e48287851d1cf39297039a7a60bf906a582e22c92f826b")]
    public void TheRepliesAreShairportSyncsBytes(int mode, string sha256)
    {
        var reply = FairPlaySetup.FirstReplies[mode].Span;
        Assert.Equal(142, reply.Length);
        Assert.Equal("FPLY"u8.ToArray(), reply[..4].ToArray());
        Assert.Equal(mode, reply[13]);
        Assert.Equal(sha256, Convert.ToHexStringLower(SHA256.HashData(reply)));
        Assert.Equal("a198bf04e3294345db571dde41caf94adc294b6e0d5a08b952c70db91c366bf9",
            Convert.ToHexStringLower(SHA256.HashData(FairPlaySetup.SecondReplyHeader.Span)));
    }

    [Theory]
    [InlineData(0)]
    [InlineData(1)]
    [InlineData(2)]
    [InlineData(3)]
    public void TheFirstMessageGetsTheReplyForItsMode(int mode)
    {
        var reply = FairPlaySetup.Reply(FirstMessage((byte)mode));
        Assert.Equal(FairPlaySetup.FirstReplies[mode].ToArray(), reply);
    }

    [Fact]
    public void TheSecondMessageGetsTheHeaderAndItsLastTwentyBytes()
    {
        var message = new byte[164];
        "FPLY"u8.CopyTo(message);
        message[4] = 3;
        message[5] = 1;
        message[6] = FairPlaySetup.SecondSequence;
        for (var i = 144; i < 164; i++) message[i] = (byte)i;
        var reply = FairPlaySetup.Reply(message);
        Assert.NotNull(reply);
        Assert.Equal(32, reply.Length);
        Assert.Equal(FairPlaySetup.SecondReplyHeader.ToArray(), reply[..12]);
        Assert.Equal(message[144..], reply[12..]);
    }

    [Fact]
    public void AnythingElseGetsNoReply()
    {
        Assert.Null(FairPlaySetup.Reply([]));
        Assert.Null(FairPlaySetup.Reply([1, 2, 3]));
        Assert.Null(FairPlaySetup.Reply(FirstMessage(4)));
        var otherVersion = FirstMessage(0);
        otherVersion[4] = 2;
        Assert.Null(FairPlaySetup.Reply(otherVersion));
        var otherSequence = FirstMessage(0);
        otherSequence[6] = 2;
        Assert.Null(FairPlaySetup.Reply(otherSequence));
        Assert.Null(FairPlaySetup.Reply(FirstMessage(0)[..14]));
    }

    [Fact]
    public void AnsweringReturnsACopy()
    {
        var reply = FairPlaySetup.Reply(FirstMessage(0))!;
        reply[0] = 0;
        Assert.Equal((byte)'F', FairPlaySetup.Reply(FirstMessage(0))![0]);
    }

    // The 16-byte first message a sender opens with: "FPLY", version 3, type 1, sequence 1, ..., mode at byte 14.
    internal static byte[] FirstMessage(byte mode)
    {
        var message = new byte[16];
        "FPLY"u8.CopyTo(message);
        message[4] = 3;
        message[5] = 1;
        message[6] = FairPlaySetup.FirstSequence;
        message[11] = 4;
        message[12] = 2;
        message[14] = mode;
        return message;
    }
}
