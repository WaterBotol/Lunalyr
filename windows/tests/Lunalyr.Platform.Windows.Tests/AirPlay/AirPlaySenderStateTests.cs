using Lunalyr.Core.AirPlay;
using Lunalyr.Core.AirPlay.Metadata;
using Lunalyr.Core.AirPlay.Remote;
using Lunalyr.Platform.AirPlay;

namespace Lunalyr.Platform.Windows.Tests.AirPlay;

public sealed class AirPlaySenderStateTests
{
    private static readonly AirPlayStreamSetup Buffered = new(AirPlayStreamType.Buffered, 4, 44100, 1024, AirPlayPackets.Shk, 0x400000, null);

    private readonly TimerTimeProvider _time = new();

    private AirPlaySenderState Connected()
    {
        var state = new AirPlaySenderState(_time);
        state.Apply(new AirPlaySenderConnected("Sam's iPhone", "iPhone17,1", "AA:BB:CC:DD:EE:FF", "PTP", false));
        state.Apply(new AirPlayStreamStarted(Buffered));
        return state;
    }

    private static AirPlayMetadataChanged Track(string title, ulong? id = null, uint? ms = 200_000) =>
        new(new DmapTrackInfo(title, "Aimer", "Open α Door", DurationMilliseconds: ms, PersistentId: id), null);

    [Fact]
    public void NobodyConnectedIsTheEmptySnapshot()
    {
        var state = new AirPlaySenderState(_time);
        Assert.Same(AirPlaySenderSnapshot.None, state.Snapshot(null));
        Assert.False(state.ReadTimeline(null).HasTimeline);
    }

    [Fact]
    public void SnapshotFollowsTheSendersMetadataArtworkAndVolume()
    {
        var state = Connected();
        Assert.True(state.Apply(Track("Ref:rain")));
        Assert.True(state.Apply(new AirPlayArtworkChanged(new AirPlayArtwork("image/jpeg", [1, 2, 3]))));
        Assert.True(state.Apply(new AirPlayVolumeChanged(-9.5)));
        Assert.False(state.Apply(new AirPlayVolumeChanged(-9.5)));

        var snapshot = state.Snapshot(null);
        Assert.True(snapshot.IsConnected);
        Assert.Equal("Sam's iPhone", snapshot.SenderName);
        Assert.Equal("iPhone17,1", snapshot.SenderModel);
        Assert.Equal("Ref:rain", snapshot.Title);
        Assert.Equal("Aimer", snapshot.Artist);
        Assert.Equal("Open α Door", snapshot.Album);
        Assert.Equal(TimeSpan.FromSeconds(200), snapshot.Duration);
        Assert.Equal([1, 2, 3], snapshot.Artwork);
        Assert.Equal("image/jpeg", snapshot.ArtworkContentType);
        Assert.Equal(-9.5, snapshot.VolumeDecibels);
        Assert.False(snapshot.IsPlaying);

        state.Apply(new AirPlayArtworkChanged(new AirPlayArtwork("image/none", [])));
        Assert.Null(state.Snapshot(null).Artwork);
    }

    [Fact]
    public void ProgressAndOurOwnPositionGiveTheTimeline()
    {
        var state = Connected();
        state.Apply(new AirPlayProgressChanged(new RtpProgress(10_000, 10_000 + 44100 * 5, 10_000 + 44100 * 180)));
        var paused = state.Snapshot(null);
        Assert.Equal(TimeSpan.FromSeconds(180), paused.Duration);
        Assert.Equal(TimeSpan.FromSeconds(5), paused.Timeline.Elapsed); // the sender's own "current"
        Assert.False(paused.Timeline.IsPlaying);

        state.Apply(new AirPlayRateAnchored(1, 10_000 + 44100 * 5, null, null, null));
        var playing = state.ReadTimeline(10_000 + 44100 * 7);
        Assert.Equal(TimeSpan.FromSeconds(7), playing.Elapsed);
        Assert.True(playing.IsPlaying);
        Assert.True(state.Snapshot(null).IsPlaying);

        state.Apply(new AirPlayFlushRequested(new AirPlayFlush(null, null, 5, 5)));
        Assert.False(state.Snapshot(10_000 + 44100 * 7).IsPlaying);
    }

    [Fact]
    public void TheSongStartsAtItsFirstPlay()
    {
        var state = Connected();
        state.Apply(Track("Ref:rain", id: 1));
        _time.Advance(TimeSpan.FromSeconds(3));
        Assert.Null(state.Snapshot(null).SongStartedAt);

        state.Apply(new AirPlayRateAnchored(1, 0, null, null, null));
        var started = _time.GetUtcNow();
        Assert.Equal(started, state.Snapshot(null).SongStartedAt);

        // Pausing and playing again is the same song.
        _time.Advance(TimeSpan.FromSeconds(10));
        state.Apply(new AirPlayRateAnchored(0, 0, null, null, null));
        state.Apply(new AirPlayRateAnchored(1, 0, null, null, null));
        state.Apply(Track("Ref:rain", id: 1));
        Assert.Equal(started, state.Snapshot(null).SongStartedAt);

        // The next track while playing (gapless): it starts now.
        _time.Advance(TimeSpan.FromSeconds(200));
        state.Apply(Track("Brave Shine", id: 2));
        Assert.Equal(_time.GetUtcNow(), state.Snapshot(null).SongStartedAt);
    }

    [Fact]
    public void ARepeatOfTheSameSongStartsItAgain()
    {
        var state = Connected();
        state.Apply(Track("Ref:rain", id: 1));
        state.Apply(new AirPlayProgressChanged(new RtpProgress(0, 0, 44100 * 200)));
        state.Apply(new AirPlayRateAnchored(1, 0, null, null, null));
        var first = state.Snapshot(null).SongStartedAt;

        _time.Advance(TimeSpan.FromSeconds(200));
        state.Apply(new AirPlayProgressChanged(new RtpProgress(44100 * 200, 44100 * 200 + 100, 44100 * 400)));
        Assert.NotEqual(first, state.Snapshot(null).SongStartedAt);
        Assert.Equal(_time.GetUtcNow(), state.Snapshot(null).SongStartedAt);

        // A seek (progress far from the song's start) is not a new song.
        _time.Advance(TimeSpan.FromSeconds(5));
        state.Apply(new AirPlayProgressChanged(new RtpProgress(44100 * 300, 44100 * 360, 44100 * 500)));
        Assert.NotEqual(_time.GetUtcNow(), state.Snapshot(null).SongStartedAt);
    }

    [Fact]
    public void RealtimeAudioCountsAsPlayingFromRecord()
    {
        var state = new AirPlaySenderState(_time);
        state.Apply(new AirPlayStreamStarted(Buffered with { Type = AirPlayStreamType.Realtime, CompressionType = 2, FramesPerPacket = 352 }));
        Assert.False(state.Snapshot(null).IsPlaying);
        state.Apply(new AirPlayRecordStarted());
        Assert.True(state.Snapshot(null).IsPlaying);
        Assert.Equal(_time.GetUtcNow(), state.Snapshot(null).SongStartedAt);
        state.Apply(new AirPlayRateAnchored(0, 0, null, null, null));
        Assert.False(state.Snapshot(null).IsPlaying);

        // A buffered stream's RECORD doesn't play anything by itself.
        var buffered = Connected();
        buffered.Apply(new AirPlayRecordStarted());
        Assert.False(buffered.Snapshot(null).IsPlaying);
    }

    [Fact]
    public void AWholeTeardownForgetsTheSender()
    {
        var state = Connected();
        state.Apply(Track("Ref:rain"));
        state.Apply(new AirPlayTornDown(WholeConnection: false));
        Assert.True(state.Snapshot(null).IsConnected);
        Assert.Equal("Ref:rain", state.Snapshot(null).Title);

        state.Apply(new AirPlayTornDown(WholeConnection: true));
        Assert.Same(AirPlaySenderSnapshot.None, state.Snapshot(null));
    }

    [Fact]
    public void TheSendersRemoteControlIsKeptUntilItLeaves()
    {
        var state = Connected();
        Assert.Null(state.Snapshot(null).RemoteControl);
        Assert.False(state.Snapshot(null).HasRemoteControl);

        var remote = new DacpRemote("1A2B3C4D5E6F7081", "1986535575");
        Assert.True(state.Apply(new AirPlayRemoteControlChanged(remote)));
        Assert.False(state.Apply(new AirPlayRemoteControlChanged(new DacpRemote("1A2B3C4D5E6F7081", "1986535575"))));
        Assert.Same(remote, state.Snapshot(null).RemoteControl);
        Assert.True(state.Snapshot(null).HasRemoteControl);

        // A new stream or song keeps it; the sender leaving forgets it.
        state.Apply(new AirPlayTornDown(WholeConnection: false));
        state.Apply(new AirPlayStreamStarted(Buffered));
        state.Apply(Track("Ref:rain"));
        Assert.True(state.Snapshot(null).HasRemoteControl);
        Assert.True(state.Apply(new AirPlayTornDown(WholeConnection: true)));
        Assert.Null(state.RemoteControl);
        Assert.Same(AirPlaySenderSnapshot.None, state.Snapshot(null));
        state.Apply(new AirPlaySenderConnected("iPad", "iPad16,3", null, "PTP", false));
        Assert.Null(state.Snapshot(null).RemoteControl);
    }
}
