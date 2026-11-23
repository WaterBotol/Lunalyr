using Lunalyr.Core.MusicVideo;

namespace Lunalyr.Core.Tests.MusicVideo;

// Ported from MusicVideoCorrectionTests.swift: the drift correction (these lived in MusicVideoAlignTests.cs until the
// Mac's 7d536c0 removed lining the video up by hand). Every seam is faked: no network, no player, no sound.
public sealed class MusicVideoCorrectionTests
{
    private sealed class RateSurface(double time, MusicVideoCorrectionStyle style = MusicVideoCorrectionStyle.Rate, double? duration = 215)
        : IMusicVideoPlaybackSurface
    {
        public double Time = time;
        public bool Playing = true;
        public readonly List<double> Seeks = [];
        public readonly List<double> Rates = [];
        public double SeekLead => 0.05;
        public MusicVideoCorrectionStyle CorrectionStyle => style;
        public void Sample(Action<MusicVideoDrift.Sample?, double?> done) => done(new MusicVideoDrift.Sample(Time, Playing), duration);
        public void PlayVideo() => Playing = true;
        public void PauseVideo() => Playing = false;

        public void SeekVideo(double seconds)
        {
            Seeks.Add(seconds);
            Time = seconds;
        }

        public void SetVideoRate(double rate) => Rates.Add(rate);
    }

    // Ported from MusicVideoCorrectionTests.swift: testRateNudgeEasesSmallDriftWithHysteresis
    [Fact]
    public void RateNudgeEasesSmallDriftWithHysteresis()
    {
        var nudge = new MusicVideoRateNudge();
        Assert.Equal(1, nudge.Rate(0.08));
        Assert.Equal(0.97, nudge.Rate(0.3), 4);
        Assert.True(nudge.Rate(0.3) < 1);
        Assert.Equal(0.97, nudge.Rate(1.2), 4);
        Assert.Equal(1.03, nudge.Rate(-1.2), 4);
        Assert.True(nudge.Rate(0.08) < 1);
        Assert.Equal(1, nudge.Rate(0.02));
        Assert.Equal(1, nudge.Rate(0.1));
    }

    // Ported from MusicVideoCorrectionTests.swift: testAVPlayerDriftIsEasedAndOnlyJumpsAreSought
    [Fact]
    public void RatePlayerDriftIsEasedAndOnlyJumpsAreSought()
    {
        var corrector = new MusicVideoCorrector(MusicVideoCorrectionStyle.Rate);
        var playing = new MusicVideoDrift.Sample(50.5, true);
        var eased = corrector.Decide(50, playing, true, 10, 0.05);
        Assert.Equal(MusicVideoActionKind.Rate, eased.Kind);
        Assert.InRange(eased.Value, 0.97, 0.9999);
        Assert.Equal(MusicVideoAction.None, corrector.Decide(50, playing, true, 10.25, 0.05));
        Assert.Equal(MusicVideoAction.Rate(1), corrector.Decide(50, new(50.01, true), true, 10.5, 0.05));
        Assert.Equal(MusicVideoAction.Rate(0.97), corrector.Decide(50, new(51.4, true), true, 10.75, 0.05));
        Assert.Equal(MusicVideoAction.Seek(80.05, true), corrector.Decide(80, new(51.4, true), true, 11, 0.05));
        Assert.Equal(1, corrector.CurrentRate);
        Assert.Equal(MusicVideoAction.Pause, corrector.Decide(80, new(80, true), false, 13, 0.05));
    }

    // Ported from MusicVideoCorrectionTests.swift: testSyncLoopSetsTheRateOnAVPlayer
    [Fact]
    public void SyncLoopSetsTheRateOnARatePlayer()
    {
        var surface = new RateSurface(30.6);
        var durations = new List<double>();
        var loop = new MusicVideoSyncLoop(() => 30, () => true, () => 0, () => 100) { Surface = surface, OnDuration = durations.Add };
        loop.Tick();
        Assert.Empty(surface.Seeks);
        Assert.Single(surface.Rates);
        Assert.True(surface.Rates[0] < 1);
        Assert.Equal([215.0], durations);
    }

    // Ported from MusicVideoCorrectionTests.swift: testYouTubeSeeksRarelyWithHysteresis
    [Fact]
    public void YouTubeSeeksRarelyWithHysteresis()
    {
        var corrector = new MusicVideoCorrector(MusicVideoCorrectionStyle.LedSeek);
        static MusicVideoDrift.Sample Playing(double drift) => new(100 + drift, true);
        Assert.Equal(MusicVideoAction.None, corrector.Decide(100, Playing(0.8), true, 10, 0));
        Assert.Equal(MusicVideoAction.None, corrector.Decide(100, Playing(1.2), true, 10.25, 0));
        Assert.Equal(MusicVideoAction.Seek(100.25, true), corrector.Decide(100, Playing(1.2), true, 10.5, 0));
        Assert.Equal(MusicVideoAction.None, corrector.Decide(100, Playing(-0.35), true, 11, 0));
        Assert.Equal(0.6, corrector.Latency.Lead, 4);
        var again = corrector.Decide(100, Playing(-0.35), true, 12, 0);
        Assert.Equal(MusicVideoActionKind.Seek, again.Kind);
        Assert.Equal(100.6, again.Value, 9);
        Assert.Equal(MusicVideoAction.None, corrector.Decide(100, Playing(0.1), true, 14, 0));
        Assert.Equal(MusicVideoAction.None, corrector.Decide(100, Playing(0.5), true, 15, 0));
        Assert.Equal(MusicVideoAction.Seek(100 + corrector.Latency.Lead, true), corrector.Decide(100, Playing(4), true, 16, 0));
    }

    // Ported from MusicVideoCorrectionTests.swift: testSeekLatencyIsAMedianOfLandings
    [Fact]
    public void SeekLatencyIsAMedianOfLandings()
    {
        var latency = new MusicVideoSeekLatency();
        Assert.Equal(MusicVideoSeekLatency.Initial, latency.Lead);
        latency.Record(0.25, -0.25);
        latency.Record(0.5, 0.1);
        latency.Record(0.4, -0.1);
        Assert.Equal(0.5, latency.Lead, 4);
        latency.Record(0.5, -30);
        Assert.Equal(3, latency.Samples.Count);
        for (var i = 0; i < 10; i++) latency.Record(0.3, 0);
        Assert.Equal(MusicVideoSeekLatency.Kept, latency.Samples.Count);
        Assert.Equal(0.3, latency.Lead, 4);
    }
}
