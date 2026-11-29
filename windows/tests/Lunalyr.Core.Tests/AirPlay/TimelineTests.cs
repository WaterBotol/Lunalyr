using Lunalyr.Core.AirPlay.Audio;
using Lunalyr.Core.AirPlay.Metadata;
using Lunalyr.Core.AirPlay.Timeline;

namespace Lunalyr.Core.Tests.AirPlay;

public sealed class TimelineTests
{
    private static AudioPacket Packet(uint seq) => new(seq & 0x7FFFFF, seq * 1024, 0, false, [(byte)seq]);

    private static List<uint> Drain(BufferedAudioQueue queue)
    {
        var list = new List<uint>();
        while (queue.TryDequeue(out var packet)) list.Add(packet.Sequence);
        return list;
    }

    [Fact]
    public void ElapsedAndDurationComeFromProgressAndTheSpeakerClock()
    {
        var progress = new RtpProgress(1_000_000, 1_441_000, 1_000_000 + 44100 * 200);
        var reading = AirPlayTimeline.Read(progress, null, 44100, true, 1_000_000 + 44100 * 30);
        Assert.Equal(TimeSpan.FromSeconds(30), reading.Elapsed);
        Assert.Equal(TimeSpan.FromSeconds(200), reading.Duration);
        Assert.True(reading.IsPlaying);
        Assert.True(reading.HasTimeline);
    }

    [Fact]
    public void RtpWraparoundIsHandled()
    {
        var start = uint.MaxValue - 44100 * 10 + 1;
        var progress = new RtpProgress(start, start, unchecked(start + 44100 * 100));
        var reading = AirPlayTimeline.Read(progress, null, 44100, true, unchecked(start + 44100 * 15));
        Assert.Equal(TimeSpan.FromSeconds(15), reading.Elapsed);
        Assert.Equal(TimeSpan.FromSeconds(100), reading.Duration);
    }

    [Fact]
    public void BeforeTheStartIsZeroAndPastTheEndIsTheEnd()
    {
        var progress = new RtpProgress(100_000, 100_000, 100_000 + 48000 * 60);
        Assert.Equal(TimeSpan.Zero, AirPlayTimeline.Read(progress, null, 48000, true, 50_000).Elapsed);
        Assert.Equal(TimeSpan.FromSeconds(60), AirPlayTimeline.Read(progress, null, 48000, true, 100_000 + 48000 * 90).Elapsed);
    }

    [Fact]
    public void WithoutTheSpeakerClockTheSendersCurrentIsUsed()
    {
        var progress = new RtpProgress(0, 44100 * 12, 44100 * 100);
        Assert.Equal(TimeSpan.FromSeconds(12), AirPlayTimeline.Read(progress, null, 44100, false, null).Elapsed);
    }

    [Fact]
    public void WithoutProgressThereIsNoTimelineButAstmGivesTheDuration()
    {
        var reading = AirPlayTimeline.Read(null, 215_000, 44100, true, 12345);
        Assert.False(reading.HasTimeline);
        Assert.Null(reading.Elapsed);
        Assert.Equal(TimeSpan.FromSeconds(215), reading.Duration);
        Assert.Null(AirPlayTimeline.Read(null, null, 44100, true, 12345).Duration);
    }

    [Fact]
    public void TheClockPausesResumesAndStopsOnAFlush()
    {
        var clock = new AirPlayPlaybackClock();
        clock.StartStream(44100);
        clock.SetProgress(new RtpProgress(0, 0, 44100 * 100));
        Assert.False(clock.Read(44100).IsPlaying);

        clock.Anchor(1, 0);
        Assert.True(clock.Read(44100).IsPlaying);
        Assert.Equal(0u, clock.AnchorRtpTime);
        Assert.False(clock.Read(null).IsPlaying);

        clock.Anchor(0, 44100);
        var paused = clock.Read(44100 * 5);
        Assert.False(paused.IsPlaying);
        Assert.Equal(TimeSpan.FromSeconds(5), paused.Elapsed);

        clock.Anchor(1, 44100 * 5);
        Assert.True(clock.Read(44100 * 6).IsPlaying);
        Assert.Equal(44100u * 5, clock.AnchorRtpTime);

        clock.FlushImmediate();
        Assert.False(clock.Read(44100 * 6).IsPlaying);
        clock.Anchor(1, 44100 * 50);
        Assert.True(clock.Read(44100 * 50).IsPlaying);
    }

    [Fact]
    public void ANewStreamForgetsTheOldOne()
    {
        var clock = new AirPlayPlaybackClock();
        clock.StartStream(44100);
        clock.SetProgress(new RtpProgress(0, 0, 44100));
        clock.SetDuration(1000);
        clock.Anchor(1, 0);
        clock.StartStream(48000);
        var reading = clock.Read(1);
        Assert.False(reading.HasTimeline);
        Assert.Null(reading.Duration);
        Assert.False(reading.IsPlaying);
        Assert.Equal(48000, clock.SampleRate);
    }

    [Fact]
    public void TheQueueOrdersBySequence()
    {
        var queue = new BufferedAudioQueue();
        foreach (var seq in new uint[] { 5, 3, 4, 1, 2 }) Assert.True(queue.Enqueue(Packet(seq)));
        Assert.Equal(1u, queue.Peek()!.Sequence);
        Assert.Equal([1u, 2, 3, 4, 5], Drain(queue));
    }

    [Fact]
    public void TheQueueOrdersAcrossTheWrap()
    {
        var queue = new BufferedAudioQueue();
        foreach (var seq in new uint[] { 0x7FFFFE, 1, 0x7FFFFF, 0, 2 }) queue.Enqueue(Packet(seq));
        Assert.Equal([0x7FFFFEu, 0x7FFFFF, 0, 1, 2], Drain(queue));
    }

    [Fact]
    public void DuplicatesAndLatePacketsAreDropped()
    {
        var queue = new BufferedAudioQueue();
        Assert.True(queue.Enqueue(Packet(10)));
        Assert.False(queue.Enqueue(Packet(10)));
        Assert.True(queue.Enqueue(Packet(11)));
        queue.TryDequeue(out _);
        Assert.False(queue.Enqueue(Packet(10)));
        Assert.False(queue.Enqueue(Packet(9)));
        Assert.True(queue.Enqueue(Packet(12)));
        Assert.Equal([11u, 12], Drain(queue));
    }

    [Fact]
    public void AnImmediateFlushDropsEverythingBeforeTheUntilSequence()
    {
        var queue = new BufferedAudioQueue();
        for (uint seq = 100; seq < 110; seq++) queue.Enqueue(Packet(seq));
        queue.FlushImmediate(105);
        Assert.False(queue.Enqueue(Packet(103)));
        Assert.True(queue.Enqueue(Packet(120)));
        Assert.Equal([105u, 106, 107, 108, 109, 120], Drain(queue));
    }

    [Fact]
    public void AnImmediateFlushAheadOfEverythingDropsPacketsStillInFlight()
    {
        var queue = new BufferedAudioQueue();
        for (uint seq = 1; seq <= 3; seq++) queue.Enqueue(Packet(seq));
        queue.FlushImmediate(500);
        Assert.Equal(0, queue.Count);
        Assert.False(queue.Enqueue(Packet(4)));
        Assert.False(queue.Enqueue(Packet(499)));
        Assert.True(queue.Enqueue(Packet(500)));
    }

    [Fact]
    public void AnImmediateFlushAcrossTheWrap()
    {
        var queue = new BufferedAudioQueue();
        foreach (var seq in new uint[] { 0x7FFFFD, 0x7FFFFE, 0x7FFFFF, 0, 1, 2 }) queue.Enqueue(Packet(seq));
        queue.FlushImmediate(1);
        Assert.Equal([1u, 2], Drain(queue));
        Assert.False(queue.Enqueue(Packet(0x7FFFFF)));
    }

    [Fact]
    public void AnImmediateFlushOnAnEmptyQueueStillFilters()
    {
        var queue = new BufferedAudioQueue();
        queue.FlushImmediate(0x7FFFF0);
        Assert.False(queue.Enqueue(Packet(0x7FFFE0)));
        Assert.True(queue.Enqueue(Packet(0x7FFFF0)));
        Assert.True(queue.Enqueue(Packet(3)));
        Assert.Equal([0x7FFFF0u, 3], Drain(queue));
    }

    [Fact]
    public void ADeferredFlushDropsOnlyItsRange()
    {
        var queue = new BufferedAudioQueue();
        for (uint seq = 1; seq <= 5; seq++) queue.Enqueue(Packet(seq));
        queue.FlushDeferred(4, 8);
        Assert.False(queue.Enqueue(Packet(6)));
        Assert.True(queue.Enqueue(Packet(8)));
        Assert.True(queue.Enqueue(Packet(9)));
        Assert.Equal([1u, 2, 3, 8, 9], Drain(queue));
    }

    [Fact]
    public void ADeferredFlushAcrossTheWrap()
    {
        var queue = new BufferedAudioQueue();
        queue.Enqueue(Packet(0x7FFFFA));
        queue.FlushDeferred(0x7FFFFE, 2);
        Assert.False(queue.Enqueue(Packet(0x7FFFFF)));
        Assert.False(queue.Enqueue(Packet(1)));
        Assert.True(queue.Enqueue(Packet(0x7FFFFD)));
        Assert.True(queue.Enqueue(Packet(2)));
        Assert.Equal([0x7FFFFAu, 0x7FFFFD, 2], Drain(queue));
    }

    [Fact]
    public void AnEmptyOrBackwardDeferredRangeDoesNothing()
    {
        var queue = new BufferedAudioQueue();
        queue.Enqueue(Packet(5));
        queue.FlushDeferred(5, 5);
        queue.FlushDeferred(9, 3);
        Assert.Equal([5u], Drain(queue));
    }

    [Fact]
    public void ClearForgetsTheSequences()
    {
        var queue = new BufferedAudioQueue();
        queue.Enqueue(Packet(1000));
        queue.FlushImmediate(2000);
        queue.Clear();
        Assert.True(queue.Enqueue(Packet(7)));
        Assert.Equal(1, queue.Count);
    }

    [Theory]
    [InlineData(0u, 1u, 1L)]
    [InlineData(1u, 0u, -1L)]
    [InlineData(0x7FFFFFu, 0u, 1L)]
    [InlineData(0u, 0x7FFFFFu, -1L)]
    [InlineData(10u, 10u, 0L)]
    public void SequenceDistanceIsModular(uint from, uint to, long distance)
    {
        Assert.Equal(distance, BufferedAudioQueue.Distance(from, to));
    }
}
