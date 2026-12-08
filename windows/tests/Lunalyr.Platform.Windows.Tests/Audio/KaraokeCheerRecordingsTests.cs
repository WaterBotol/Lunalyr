using Lunalyr.Core.Karaoke.CheerPad;
using Lunalyr.Platform.Audio;

namespace Lunalyr.Platform.Windows.Tests.Audio;

/// <summary>
/// The Cheer pad's recordings (the Mac's f990254), decoded into memory from the app's own files and never played: no
/// output is opened.
/// </summary>
public class KaraokeCheerRecordingsTests
{
    private static readonly string Folder = Path.Combine(AppContext.BaseDirectory, "Fixtures", "Cheer");

    // Ported from KaraokeCheerTests.swift: testEveryTileHasARealRecordingOfTheRightShape
    [Fact]
    public void Every_tile_has_a_real_recording_of_the_right_shape()
    {
        foreach (var sound in KaraokeCheerSounds.All)
        {
            var samples = KaraokeCheerRecordings.Read(KaraokeCheerRecordings.PathOf(sound, Folder));
            // Bundled and readable.
            Assert.NotNull(samples);
            var seconds = samples.Length / KaraokeCheerSynth.SampleRate;
            Assert.True(seconds is >= 2 and <= 6, $"{sound} is a short sound, not {seconds} s");
            var peak = samples.Max(Math.Abs);
            Assert.True(peak < 0.8, $"{sound} has headroom (about −3 dBFS): {peak}");
            Assert.True(peak > 0.4, $"{sound} is levelled up, not quiet: {peak}");
            Assert.True(Math.Abs(samples[^1]) < 0.02, $"{sound} fades out, no click at the end: {samples[^1]}");
        }
    }

    // Windows' own, for the Mac's fallback in KaraokeCheerEnginePlayer.buffer(for:): a recording that is missing or can't
    // be read gives way to the sound made in code; one that can be read is played as it is.
    [Fact]
    public void A_recording_that_cant_be_read_gives_way_to_the_sound_made_in_code()
    {
        using var empty = new TempFolder();
        File.WriteAllBytes(KaraokeCheerRecordings.PathOf(KaraokeCheerSound.Wow, empty.Path), [0x00, 0x01, 0x02, 0x03]);
        Assert.Null(KaraokeCheerRecordings.Read(KaraokeCheerRecordings.PathOf(KaraokeCheerSound.Wow, empty.Path)));
        Assert.Null(KaraokeCheerRecordings.Read(KaraokeCheerRecordings.PathOf(KaraokeCheerSound.Laugh, empty.Path)));
        var fallback = KaraokeCheerRecordings.Source(empty.Path);
        Assert.Equal(KaraokeCheerSynth.Samples(KaraokeCheerSound.Wow), fallback(KaraokeCheerSound.Wow));
        var bundled = KaraokeCheerRecordings.Source(Folder);
        Assert.Equal(KaraokeCheerRecordings.Read(KaraokeCheerRecordings.PathOf(KaraokeCheerSound.Wow, Folder)), bundled(KaraokeCheerSound.Wow));
        // Each named as the Mac names it.
        Assert.Equal("Cheer-Applause", KaraokeCheerSounds.Recording(KaraokeCheerSound.Applause));
        Assert.EndsWith(Path.Combine("Assets", "Cheer", "Cheer-Wow.m4a"), KaraokeCheerRecordings.PathOf(KaraokeCheerSound.Wow));
    }
}
