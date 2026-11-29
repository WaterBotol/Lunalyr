using System.Buffers.Binary;
using System.Security.Cryptography;
using Lunalyr.Core.AirPlay.Audio;

namespace Lunalyr.Core.Tests.AirPlay;

public sealed class AudioPacketTests
{
    internal static readonly byte[] Shk = Enumerable.Range(100, 32).Select(i => (byte)i).ToArray();

    /// <summary>Seals a packet the way a sender does: header, ciphertext, tag, 8-byte nonce.</summary>
    internal static byte[] Seal(byte[] header12, byte[] payload, ulong nonceValue, byte[]? key = null)
    {
        var nonceTail = new byte[8];
        BinaryPrimitives.WriteUInt64LittleEndian(nonceTail, nonceValue);
        byte[] nonce = [0, 0, 0, 0, .. nonceTail];
        var cipherText = new byte[payload.Length];
        var tag = new byte[16];
        using var cipher = new ChaCha20Poly1305(key ?? Shk);
        cipher.Encrypt(nonce, payload, cipherText, tag, header12.AsSpan(4, 8));
        return [.. header12, .. cipherText, .. tag, .. nonceTail];
    }

    internal static byte[] BufferedHeader(uint seqWord, uint timestamp, uint ssrc = 0x12345678)
    {
        var header = new byte[12];
        BinaryPrimitives.WriteUInt32BigEndian(header, seqWord);
        BinaryPrimitives.WriteUInt32BigEndian(header.AsSpan(4), timestamp);
        BinaryPrimitives.WriteUInt32BigEndian(header.AsSpan(8), ssrc);
        return header;
    }

    internal static byte[] Framed(byte[] block)
    {
        var bytes = new byte[block.Length + 2];
        BinaryPrimitives.WriteUInt16BigEndian(bytes, (ushort)bytes.Length);
        block.CopyTo(bytes, 2);
        return bytes;
    }

    private static byte[] RealtimeHeader(ushort seq, uint timestamp, bool marker)
    {
        var header = new byte[12];
        header[0] = 0x80;
        header[1] = (byte)(0x60 | (marker ? 0x80 : 0));
        BinaryPrimitives.WriteUInt16BigEndian(header.AsSpan(2), seq);
        BinaryPrimitives.WriteUInt32BigEndian(header.AsSpan(4), timestamp);
        BinaryPrimitives.WriteUInt32BigEndian(header.AsSpan(8), 0xAABBCCDD);
        return header;
    }

    private static readonly byte[] Frame = Enumerable.Range(0, 300).Select(i => (byte)(i ^ 0x5A)).ToArray();

    [Fact]
    public void ABufferedBlockOpens()
    {
        using var cipher = new AudioPacketCipher(Shk);
        var packet = cipher.OpenBuffered(Seal(BufferedHeader(42, 1024 * 42), Frame, 7));
        Assert.NotNull(packet);
        Assert.Equal((42u, 1024u * 42, 0x12345678u, false), (packet.Sequence, packet.Timestamp, packet.Ssrc, packet.Marker));
        Assert.Equal(Frame, packet.Payload);
    }

    [Fact]
    public void TheBufferedSequenceIsMaskedTo23Bits()
    {
        using var cipher = new AudioPacketCipher(Shk);
        var packet = cipher.OpenBuffered(Seal(BufferedHeader(0x80000000 | 0x7F800000 | 0x7FFFFF, 5), Frame, 1))!;
        Assert.Equal(0x7FFFFFu, packet.Sequence);
        Assert.True(packet.Marker);
    }

    [Theory]
    [InlineData(2)]   // seq byte: outside the AAD, so the packet still opens, with the changed seq
    [InlineData(4)]   // timestamp (AAD)
    [InlineData(10)]  // SSRC (AAD)
    [InlineData(12)]  // ciphertext
    [InlineData(-20)] // tag
    [InlineData(-1)]  // nonce
    public void TamperingIsRejected(int index)
    {
        using var cipher = new AudioPacketCipher(Shk);
        var sealedPacket = Seal(BufferedHeader(1, 2), Frame, 3);
        sealedPacket[index < 0 ? sealedPacket.Length + index : index] ^= 0x04;
        var opened = cipher.OpenBuffered(sealedPacket);
        if (index == 2) Assert.Equal(0x401u, opened!.Sequence);
        else Assert.Null(opened);
    }

    [Fact]
    public void TheWrongKeyOrAShortPacketGivesNothing()
    {
        using var cipher = new AudioPacketCipher(Shk);
        Assert.Null(cipher.OpenBuffered(Seal(BufferedHeader(1, 2), Frame, 3, new byte[32])));
        Assert.Null(cipher.OpenBuffered(new byte[35]));
        Assert.Null(cipher.OpenRealtime(new byte[10]));
        Assert.Throws<ArgumentException>(() => new AudioPacketCipher(new byte[16]));
    }

    [Fact]
    public void AnEmptyPayloadOpens()
    {
        using var cipher = new AudioPacketCipher(Shk);
        Assert.Empty(cipher.OpenBuffered(Seal(BufferedHeader(1, 2), [], 3))!.Payload);
    }

    [Fact]
    public void ARealtimeDatagramOpens()
    {
        using var cipher = new AudioPacketCipher(Shk);
        var packet = cipher.OpenRealtime(Seal(RealtimeHeader(65535, 352 * 9, true), Frame, 11))!;
        Assert.Equal((65535u, 352u * 9, 0xAABBCCDDu, true), (packet.Sequence, packet.Timestamp, packet.Ssrc, packet.Marker));
        Assert.Equal(Frame, packet.Payload);
    }

    [Fact]
    public void TheDeframerSplitsAStreamOfBlocks()
    {
        var blocks = Enumerable.Range(0, 5).Select(i => Seal(BufferedHeader((uint)i, (uint)i * 1024), Frame[..(50 + i)], (ulong)i)).ToArray();
        byte[] stream = [.. blocks.SelectMany(Framed)];
        var deframer = new BufferedAudioDeframer();
        var got = deframer.Feed(stream);
        Assert.Equal(5, got.Count);
        for (var i = 0; i < 5; i++) Assert.Equal(blocks[i], got[i]);
    }

    [Fact]
    public void TheDeframerTakesByteByByteFeeding()
    {
        var block = Seal(BufferedHeader(9, 9), Frame, 9);
        var deframer = new BufferedAudioDeframer();
        var got = new List<byte[]>();
        foreach (var b in Framed(block)) got.AddRange(deframer.Feed([b]));
        Assert.Equal(block, Assert.Single(got));
        Assert.Equal(0, deframer.PendingBytes);
    }

    [Fact]
    public void ThenDecryptedFramesRoundTrip()
    {
        using var cipher = new AudioPacketCipher(Shk);
        var deframer = new BufferedAudioDeframer();
        var stream = Framed(Seal(BufferedHeader(100, 102400), Frame, 100));
        var first = deframer.Feed(stream.AsSpan(0, 40));
        Assert.Empty(first);
        var block = Assert.Single(deframer.Feed(stream.AsSpan(40)));
        Assert.Equal(Frame, cipher.OpenBuffered(block)!.Payload);
    }

    [Theory]
    [InlineData(0)]
    [InlineData(1)]
    [InlineData(2)]
    [InlineData(37)]
    public void ImpossibleBlockLengthsThrowInsteadOfLooping(int length)
    {
        var deframer = new BufferedAudioDeframer();
        var bytes = new byte[64];
        BinaryPrimitives.WriteUInt16BigEndian(bytes, (ushort)length);
        Assert.Throws<AudioStreamFormatException>(() => deframer.Feed(bytes));
    }

    [Fact]
    public void ASyncPacketReads()
    {
        var packet = new byte[28];
        packet[0] = 0x90;
        packet[1] = 0xD7;
        BinaryPrimitives.WriteUInt32BigEndian(packet.AsSpan(4), 1000);
        BinaryPrimitives.WriteUInt64BigEndian(packet.AsSpan(8), 0x0102030405060708);
        BinaryPrimitives.WriteUInt32BigEndian(packet.AsSpan(16), 1000 + 77175);
        BinaryPrimitives.WriteUInt64BigEndian(packet.AsSpan(20), 0xCAFE);
        var sync = Assert.IsType<RealtimeSyncPacket>(RealtimeControlPacket.Parse(packet));
        Assert.Equal((1000u, 0x0102030405060708UL, 78175u, (ulong?)0xCAFE), (sync.RtpMinusLatency, sync.NetworkTime, sync.RtpNow, sync.ClockId));
        Assert.Equal(77175u, sync.Latency);
        Assert.Null(Assert.IsType<RealtimeSyncPacket>(RealtimeControlPacket.Parse(packet.AsSpan(0, 20))).ClockId);
    }

    [Fact]
    public void ALatencyAcrossTheRtpWrapIsStillPositive()
    {
        var packet = new byte[20];
        packet[1] = 0xD7;
        BinaryPrimitives.WriteUInt32BigEndian(packet.AsSpan(4), uint.MaxValue - 100);
        BinaryPrimitives.WriteUInt32BigEndian(packet.AsSpan(16), 77074);
        Assert.Equal(77175u, ((RealtimeSyncPacket)RealtimeControlPacket.Parse(packet)!).Latency);
    }

    [Fact]
    public void AResendPacketCarriesAnAudioDatagram()
    {
        var inner = Seal(RealtimeHeader(500, 352 * 500, false), Frame, 500);
        byte[] packet = [0x80, 0xD6, 0x01, 0xF4, .. inner];
        var resend = Assert.IsType<RealtimeResendPacket>(RealtimeControlPacket.Parse(packet));
        Assert.Equal(500, BinaryPrimitives.ReadUInt16BigEndian(packet.AsSpan(6)));
        using var cipher = new AudioPacketCipher(Shk);
        Assert.Equal(500u, cipher.OpenRealtime(resend.AudioDatagram)!.Sequence);
    }

    [Theory]
    [InlineData(new byte[] { 0x80 })]
    [InlineData(new byte[] { 0x80, 0xD7, 0, 0 })]
    [InlineData(new byte[] { 0x80, 0xD6, 0, 0, 1 })]
    [InlineData(new byte[] { 0x80, 0x54, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 })]
    public void ShortOrUnknownControlPacketsAreIgnored(byte[] packet)
    {
        Assert.Null(RealtimeControlPacket.Parse(packet));
    }

    [Fact]
    public void TheAdtsHeaderEncodesLengthRateAndChannels()
    {
        Assert.Equal([0xFF, 0xF9, 0x50, 0x80, 0x2E, 0x5F, 0xFC], AudioFormats.AdtsHeader(363));
        Assert.Equal(0x4C, AudioFormats.AdtsHeader(10, 48000)[2]);
    }

    [Fact]
    public void TheAlacCookieHasTheRealtimeParameters()
    {
        var cookie = AudioFormats.AlacMagicCookie();
        Assert.Equal(24, cookie.Length);
        Assert.Equal(352u, BinaryPrimitives.ReadUInt32BigEndian(cookie));
        Assert.Equal([0, 16, 40, 10, 14, 2], cookie[4..10]);
        Assert.Equal(255, BinaryPrimitives.ReadUInt16BigEndian(cookie.AsSpan(10)));
        Assert.Equal(44100u, BinaryPrimitives.ReadUInt32BigEndian(cookie.AsSpan(20)));
    }

    [Theory]
    [InlineData(0, 1)]
    [InlineData(5, 1)]
    [InlineData(-144, 0)]
    [InlineData(-200, 0)]
    [InlineData(-20, 0.1)]
    [InlineData(-6.0206, 0.5)]
    public void VolumeMapsToGain(double db, double gain)
    {
        Assert.Equal(gain, AudioFormats.GainFromDecibels(db), 4);
    }
}
