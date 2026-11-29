using System.Security.Cryptography;
using System.Text;
using Lunalyr.Core.AirPlay.Channel;

namespace Lunalyr.Core.Tests.AirPlay;

public sealed class EncryptedChannelTests
{
    private static readonly byte[] Secret = Enumerable.Range(1, 64).Select(i => (byte)i).ToArray();

    private static byte[] Message(int length) => Enumerable.Range(0, length).Select(i => (byte)(i * 31 + 5)).ToArray();

    [Fact]
    public void AFrameHasTheDocumentedLayout()
    {
        using var server = EncryptedChannel.ForControlServer(Secret);
        var plaintext = "RTSP/1.0 200 OK\r\n\r\n"u8.ToArray();
        var frame = server.Outgoing.Encrypt(plaintext);
        Assert.Equal(2 + plaintext.Length + 16, frame.Length);
        Assert.Equal([(byte)plaintext.Length, 0], frame[..2]);

        // Open it by hand: key = HKDF(secret, "Control-Salt", "Control-Read-Encryption-Key"), nonce 0, AAD = length.
        var key = HKDF.DeriveKey(HashAlgorithmName.SHA512, Secret, 32, Encoding.ASCII.GetBytes("Control-Salt"),
            Encoding.ASCII.GetBytes("Control-Read-Encryption-Key"));
        using var cipher = new ChaCha20Poly1305(key);
        var opened = new byte[plaintext.Length];
        cipher.Decrypt(new byte[12], frame.AsSpan(2, plaintext.Length), frame.AsSpan(2 + plaintext.Length), opened, frame.AsSpan(0, 2));
        Assert.Equal(plaintext, opened);
    }

    [Fact]
    public void TheCounterIsLittleEndianAfterFourZeroBytes()
    {
        using var client = EncryptedChannel.ForControlClient(Secret);
        client.Outgoing.Encrypt([1]);
        client.Outgoing.Encrypt([2]);
        var third = client.Outgoing.Encrypt([3]);
        Assert.Equal(3UL, client.Outgoing.Counter);

        var key = EncryptedChannel.DeriveKey(Secret, "Control-Salt", "Control-Write-Encryption-Key");
        using var cipher = new ChaCha20Poly1305(key);
        byte[] nonce = [0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0];
        var opened = new byte[1];
        cipher.Decrypt(nonce, third.AsSpan(2, 1), third.AsSpan(3), opened, third.AsSpan(0, 2));
        Assert.Equal([3], opened);
    }

    [Fact]
    public void ClientAndServerAreSymmetric()
    {
        using var server = EncryptedChannel.ForControlServer(Secret);
        using var client = EncryptedChannel.ForControlClient(Secret);
        var request = Message(300);
        Assert.Equal(request, server.Incoming.Decrypt(client.Outgoing.Encrypt(request)));
        var response = Message(77);
        Assert.Equal(response, client.Incoming.Decrypt(server.Outgoing.Encrypt(response)));
    }

    [Theory]
    [InlineData(1024, 1)]
    [InlineData(1025, 2)]
    [InlineData(2048, 2)]
    [InlineData(5000, 5)]
    public void LongMessagesSpanFrames(int length, int frames)
    {
        using var server = EncryptedChannel.ForControlServer(Secret);
        using var client = EncryptedChannel.ForControlClient(Secret);
        var message = Message(length);
        var bytes = client.Outgoing.Encrypt(message);
        Assert.Equal(length + frames * 18, bytes.Length);
        Assert.Equal(message, server.Incoming.Decrypt(bytes));
        Assert.Equal((ulong)frames, server.Incoming.Counter);
    }

    [Fact]
    public void ByteByByteFeedingYieldsTheSamePlaintext()
    {
        using var server = EncryptedChannel.ForControlServer(Secret);
        using var client = EncryptedChannel.ForControlClient(Secret);
        var message = Message(2500);
        var output = new List<byte>();
        foreach (var b in client.Outgoing.Encrypt(message))
        {
            output.AddRange(server.Incoming.Decrypt([b]));
            Assert.True(server.Incoming.PendingBytes < 1024 + 18);
        }
        Assert.Equal(message, output);
        Assert.Equal(0, server.Incoming.PendingBytes);
    }

    [Fact]
    public void APartialFrameWaitsForTheRest()
    {
        using var server = EncryptedChannel.ForControlServer(Secret);
        using var client = EncryptedChannel.ForControlClient(Secret);
        var first = client.Outgoing.Encrypt(Message(10));
        var second = client.Outgoing.Encrypt(Message(20));
        byte[] all = [.. first, .. second];
        Assert.Equal(Message(10), server.Incoming.Decrypt(all.AsSpan(0, first.Length + 5)));
        Assert.Equal(5, server.Incoming.PendingBytes);
        Assert.Equal(Message(20), server.Incoming.Decrypt(all.AsSpan(first.Length + 5)));
    }

    [Fact]
    public void CountersAdvancePerDirection()
    {
        using var server = EncryptedChannel.ForControlServer(Secret);
        using var client = EncryptedChannel.ForControlClient(Secret);
        for (var i = 0; i < 5; i++) server.Incoming.Decrypt(client.Outgoing.Encrypt(Message(i + 1)));
        client.Incoming.Decrypt(server.Outgoing.Encrypt(Message(3)));
        Assert.Equal(5UL, server.Incoming.Counter);
        Assert.Equal(1UL, server.Outgoing.Counter);
    }

    [Fact]
    public void ReplayingAFrameFailsBecauseTheCounterMoved()
    {
        using var server = EncryptedChannel.ForControlServer(Secret);
        using var client = EncryptedChannel.ForControlClient(Secret);
        var frame = client.Outgoing.Encrypt(Message(8));
        server.Incoming.Decrypt(frame);
        Assert.Throws<ChannelException>(() => server.Incoming.Decrypt(frame));
    }

    [Theory]
    [InlineData(2)]
    [InlineData(11)]
    [InlineData(27)]
    public void TamperingIsDetected(int index)
    {
        using var server = EncryptedChannel.ForControlServer(Secret);
        using var client = EncryptedChannel.ForControlClient(Secret);
        var frame = client.Outgoing.Encrypt(Message(10));
        frame[index] ^= 0x01;
        Assert.Throws<ChannelException>(() => server.Incoming.Decrypt(frame));
        Assert.Throws<ChannelException>(() => server.Incoming.Decrypt([]));
    }

    [Theory]
    [InlineData(new byte[] { 0, 0 })]
    [InlineData(new byte[] { 0x01, 0x04 })]
    public void ImpossibleLengthsAreRejected(byte[] header)
    {
        using var server = EncryptedChannel.ForControlServer(Secret);
        Assert.Throws<ChannelException>(() => server.Incoming.Decrypt(header));
    }

    [Fact]
    public void TheWrongSecretCannotRead()
    {
        using var server = EncryptedChannel.ForControlServer(Secret);
        using var stranger = EncryptedChannel.ForControlClient(new byte[64]);
        Assert.Throws<ChannelException>(() => server.Incoming.Decrypt(stranger.Outgoing.Encrypt(Message(4))));
    }

    [Fact]
    public void EmptyPlaintextMakesNoFrames()
    {
        using var server = EncryptedChannel.ForControlServer(Secret);
        Assert.Empty(server.Outgoing.Encrypt([]));
        Assert.Equal(0UL, server.Outgoing.Counter);
    }

    [Fact]
    public void ControlAndEventsKeysDiffer()
    {
        Assert.NotEqual(EncryptedChannel.DeriveKey(Secret, ChannelKeyNames.ControlSalt, ChannelKeyNames.ControlWrite),
            EncryptedChannel.DeriveKey(Secret, ChannelKeyNames.EventsSalt, ChannelKeyNames.EventsWrite));
        Assert.NotEqual(EncryptedChannel.DeriveKey(Secret, ChannelKeyNames.ControlSalt, ChannelKeyNames.ControlWrite),
            EncryptedChannel.DeriveKey(Secret, ChannelKeyNames.ControlSalt, ChannelKeyNames.ControlRead));
        using var events = EncryptedChannel.ForEventsServer(Secret);
        Assert.Equal(0UL, events.Incoming.Counter);
    }
}
