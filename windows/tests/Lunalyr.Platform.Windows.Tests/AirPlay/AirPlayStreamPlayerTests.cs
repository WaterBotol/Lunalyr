using Lunalyr.Core.AirPlay;
using Lunalyr.Core.AirPlay.Audio;
using Lunalyr.Core.Logging;
using Lunalyr.Platform.AirPlay;

namespace Lunalyr.Platform.Windows.Tests.AirPlay;

public sealed class AirPlayStreamPlayerTests
{
    private const uint Start = 1000;

    private static AirPlayStreamSetup Setup(AirPlayStreamType type = AirPlayStreamType.Buffered, int ct = 4, int spf = 1024) =>
        new(type, ct, 44100, spf, AirPlayPackets.Shk, 0x400000, 60001);

    private static AudioPacket Packet(int index, int spf = 1024) =>
        new((uint)index, Start + (uint)(index * spf), 0x12345678, false, AirPlayPackets.Payload(index));

    private static (AirPlayStreamPlayer Player, NullAirPlayAudioOutput Output) Create(AirPlayStreamSetup? setup = null)
    {
        var output = new NullAirPlayAudioOutput();
        return (new AirPlayStreamPlayer(setup ?? Setup(), output, -12, Logger.Null.Player), output);
    }

    private static uint[] Timestamps(NullAirPlayAudioOutput output) => [.. output.Received.Select(f => f.RtpTimestamp)];

    private static uint Ts(int index) => Start + (uint)(index * 1024);

    private static AirPlayRateAnchored Anchor(uint rtp, ulong rate = 1) => new(rate, rtp, null, null, null);

    [Fact]
    public void BufferedAudioWaitsForItsAnchorAndPlaysFromItsRtpTime()
    {
        var (player, output) = Create();
        using var _ = player;
        for (var i = 0; i < 5; i++) player.AddBuffered(Packet(i));
        Assert.Empty(output.Received);
        Assert.False(output.IsPlaying);

        player.OnAnchor(Anchor(Ts(2)));
        Assert.True(output.IsPlaying);
        Assert.Equal([Ts(2), Ts(3), Ts(4)], Timestamps(output));
        Assert.Equal(AirPlayCodec.AacAdts, output.Format!.Codec);
        Assert.Equal(-12, output.Volume);
    }

    [Fact]
    public void FramesCarryAnAdtsHeaderBeforeTheRawAac()
    {
        var (player, output) = Create();
        using var _ = player;
        player.OnAnchor(Anchor(Ts(0)));
        player.AddBuffered(Packet(0));

        var frame = Assert.Single(output.Received);
        var payload = AirPlayPackets.Payload(0);
        Assert.Equal([.. AudioFormats.AdtsHeader(payload.Length), .. payload], frame.Data);
        Assert.Equal(1024, frame.Samples);
    }

    [Fact]
    public void TheOutputOnlyHoldsAShortLookahead()
    {
        var (player, output) = Create();
        using var _ = player;
        for (var i = 0; i < 60; i++) player.AddBuffered(Packet(i));
        player.OnAnchor(Anchor(Ts(0)));
        Assert.Equal(22, output.Received.Count); // ceil(0.5 s × 44100 / 1024)

        output.Advance(1024 * 5);
        Assert.Equal(27, output.Received.Count);
        Assert.Equal(Ts(5), output.RtpNowPlaying);
    }

    [Fact]
    public void AnImmediateFlushEmptiesEverythingAndHoldsUntilTheNextAnchor()
    {
        var (player, output) = Create();
        using var _ = player;
        for (var i = 0; i < 30; i++) player.AddBuffered(Packet(i));
        player.OnAnchor(Anchor(Ts(0)));
        Assert.Equal(22, output.Received.Count);

        player.OnFlush(new AirPlayFlush(null, null, 40, Ts(40)));
        Assert.False(output.IsPlaying);
        Assert.Equal(1, output.Flushes);
        Assert.Equal(0, output.PendingFrames);
        for (var i = 30; i < 45; i++) player.AddBuffered(Packet(i)); // 30..39 are before the flush point
        Assert.Equal(22, output.Received.Count);

        player.OnAnchor(Anchor(Ts(40)));
        Assert.Equal([Ts(40), Ts(41), Ts(42), Ts(43), Ts(44)], Timestamps(output)[22..]);
    }

    [Fact]
    public void ADeferredFlushDropsItsRangeAheadAndPlaybackGoesOn()
    {
        var (player, output) = Create();
        using var _ = player;
        player.OnAnchor(Anchor(Ts(0)));
        player.OnFlush(new AirPlayFlush(30, Ts(30), 35, Ts(35)));
        Assert.True(output.IsPlaying);
        for (var i = 0; i < 40; i++)
        {
            player.AddBuffered(Packet(i));
            output.Advance(1024);
        }
        var played = Timestamps(output);
        Assert.DoesNotContain(Ts(30), played);
        Assert.DoesNotContain(Ts(34), played);
        Assert.Contains(Ts(29), played);
        Assert.Contains(Ts(35), played);
        Assert.Equal(0, output.Flushes);
    }

    [Fact]
    public void PauseThenResumeAtThePausedPointKeepsTheOutput()
    {
        var (player, output) = Create();
        using var _ = player;
        for (var i = 0; i < 40; i++) player.AddBuffered(Packet(i));
        player.OnAnchor(Anchor(Ts(0)));
        output.Advance(1024 * 3);
        player.OnAnchor(Anchor(Ts(3), rate: 0));
        Assert.False(output.IsPlaying);

        player.OnAnchor(Anchor(Ts(3)));
        Assert.True(output.IsPlaying);
        Assert.Equal(0, output.Flushes);

        // A rate-1 anchor somewhere the output doesn't hold is a seek: start over from there.
        player.OnAnchor(Anchor(Ts(38)));
        Assert.Equal(1, output.Flushes);
        Assert.Equal(Ts(38), output.Received[^2].RtpTimestamp);
    }

    [Fact]
    public void CodecsWeDontDecodeStaySilent()
    {
        var (player, output) = Create(Setup(ct: 8));
        using var _ = player;
        player.OnAnchor(Anchor(Ts(0)));
        player.AddBuffered(Packet(0));
        Assert.Null(player.Format);
        Assert.Null(output.Format);
        Assert.Empty(output.Received);
    }

    [Fact]
    public void RealtimeAlacPlaysOnceThePrebufferIsFull()
    {
        var (player, output) = Create(Setup(AirPlayStreamType.Realtime, ct: 2, spf: 352));
        using var _ = player;
        Assert.Equal(AirPlayCodec.Alac, output.Format!.Codec);
        Assert.Equal(AudioFormats.AlacMagicCookie(), output.Format.MagicCookie);
        Assert.True(output.IsPlaying);

        for (var i = 0; i < RealtimeJitterQueue.DefaultPrebuffer - 1; i++) player.AddRealtime(Packet(i, 352));
        Assert.Empty(output.Received);
        player.AddRealtime(Packet(RealtimeJitterQueue.DefaultPrebuffer - 1, 352));
        Assert.NotEmpty(output.Received);
        Assert.Equal(AirPlayPackets.Payload(0), output.Received[0].Data); // ALAC goes in as it came
        Assert.Equal(Start, output.Received[0].RtpTimestamp);
    }

    [Fact]
    public void DisposeClosesTheOutput()
    {
        var (player, output) = Create();
        player.Dispose();
        Assert.True(output.IsDisposed);
        player.AddBuffered(Packet(0)); // ignored
    }
}

public sealed class AirPlayRealtimeJitterQueueTests
{
    private static AudioPacket Packet(int sequence) => new((uint)(sequence & 0xFFFF), (uint)sequence * 352, 0, false, [1]);

    private static List<int> Drain(RealtimeJitterQueue queue)
    {
        var order = new List<int>();
        while (queue.TryDequeue(out var packet)) order.Add((int)packet.Sequence);
        return order;
    }

    [Fact]
    public void ReordersAndHoldsUntilPrebuffered()
    {
        var queue = new RealtimeJitterQueue(prebufferPackets: 4, gapPatience: 3);
        queue.Enqueue(Packet(2));
        queue.Enqueue(Packet(1));
        queue.Enqueue(Packet(3));
        Assert.Empty(Drain(queue));
        queue.Enqueue(Packet(4));
        Assert.Equal([1, 2, 3, 4], Drain(queue));
        Assert.False(queue.Enqueue(Packet(3))); // too late
    }

    [Fact]
    public void WaitsBrieflyForAMissingPacketThenSkipsIt()
    {
        var queue = new RealtimeJitterQueue(prebufferPackets: 1, gapPatience: 3);
        queue.Enqueue(Packet(10));
        Assert.Equal([10], Drain(queue));
        queue.Enqueue(Packet(12));
        queue.Enqueue(Packet(13));
        Assert.Empty(Drain(queue)); // 11 may still come
        queue.Enqueue(Packet(11));
        Assert.Equal([11, 12, 13], Drain(queue));
        queue.Enqueue(Packet(15));
        queue.Enqueue(Packet(16));
        queue.Enqueue(Packet(17));
        Assert.Equal([15, 16, 17], Drain(queue)); // 14 given up on
    }

    [Fact]
    public void SequenceNumbersWrap()
    {
        var queue = new RealtimeJitterQueue(prebufferPackets: 3, gapPatience: 3);
        queue.Enqueue(Packet(65535));
        queue.Enqueue(Packet(65536));
        queue.Enqueue(Packet(65534));
        Assert.Equal([65534, 65535, 0], Drain(queue));
    }
}
