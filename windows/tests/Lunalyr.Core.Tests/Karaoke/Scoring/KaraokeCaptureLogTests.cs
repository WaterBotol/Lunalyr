using Lunalyr.Core.Karaoke.Scoring;

namespace Lunalyr.Core.Tests.Karaoke.Scoring;

/// <summary>
/// Test Build 192: "i dont think scoring is working but its detecting mic inputs". The meters can move from Hear mics
/// alone, and nothing said what scoring's own capture delivered, so each song now logs it per mic. Ported from the Mac's
/// KaraokeCaptureLogTests.swift (795eadf, 083b270, fbce9a6). testASettlingNoticeKeepsTheCaptureOpen is not ported: it
/// tests AVAudioEngine's configuration notice, which WASAPI capture has no counterpart of (it closes only when a call
/// fails).
/// </summary>
public class KaraokeCaptureLogTests
{
    // Ported from KaraokeCaptureLogTests.swift: testTheStatsCountFramesVoicingAndLevel
    [Fact]
    public void The_stats_count_frames_voicing_and_level()
    {
        var stats = new KaraokeCaptureStats();
        stats.Add(new KaraokePitchReading(220, 0.95, 0.1));
        stats.Add(new KaraokePitchReading(null, 0.4, 0.01));
        stats.Add(new KaraokePitchReading(null, 0.6, 0.001));
        stats.Dropped = 5;
        Assert.Equal(3, stats.Frames);
        Assert.Equal(1, stats.Voiced);
        Assert.Equal(0.01, stats.MedianRms ?? -1, 1e-6);
        Assert.Equal(0.1, stats.MaxRms ?? -1, 1e-6);
        Assert.Equal(0.6, stats.MedianUnvoicedClarity ?? -1, 1e-6);
    }

    // Ported from KaraokeCaptureLogTests.swift: testTheStatsCountShortDropoutsAndLateness
    [Fact]
    public void The_stats_count_short_dropouts_and_lateness()
    {
        var stats = new KaraokeCaptureStats();
        void Add(bool voiced, int count)
        {
            for (var i = 0; i < count; i++) stats.Add(new KaraokePitchReading(voiced ? 220 : null, 0.5, 0.1), late: 0.05);
        }
        Add(false, 3);
        Add(true, 5);
        Add(false, 4);
        Add(true, 5);
        Add(false, 30);
        Add(true, 2);
        Add(false, 2);
        Assert.Equal(1, stats.Dropouts); // 4 frames lost inside a note; not the rest, the start or the end
        Assert.Equal(0.05, stats.MedianLateness ?? -1, 1e-6);
    }

    // Ported from KaraokeCaptureLogTests.swift: testTheLogLineSaysWhatTheMicDelivered
    [Fact]
    public void The_log_line_says_what_the_mic_delivered()
    {
        var stats = new KaraokeCaptureStats();
        for (var i = 0; i < 10; i++) stats.Add(new KaraokePitchReading(null, 0.3, 0.01));
        var text = KaraokeLog.CaptureText(1, stats, opens: 2, restarts: 1, failure: null, hearMics: true);
        Assert.Equal("mic 1: 10 frames, 0 voiced, 0 while paused; level median -40 dBFS, loudest -40 dBFS; "
                     + "unvoiced clarity median 0.30; 0 short dropouts; 0 ms late, slowest 0; opened 2, restarts 1, failure none; Hear mics on", text);
        var empty = KaraokeLog.CaptureText(2, new KaraokeCaptureStats(), opens: 0, restarts: 0, failure: "gone", hearMics: false);
        Assert.StartsWith("mic 2: 0 frames, 0 voiced", empty, StringComparison.Ordinal);
        Assert.Contains("level median -", empty, StringComparison.Ordinal);
        Assert.Contains("failure yes", empty, StringComparison.Ordinal);
    }
}
