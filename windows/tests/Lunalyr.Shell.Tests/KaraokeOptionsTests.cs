using Lunalyr.Core.Compositions;
using Lunalyr.Core.Logging;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Tests.Fakes;

namespace Lunalyr.Shell.Tests;

/// <summary>Karaoke mode's own settings (the Mac's KaraokeOptions, Test Builds 180–191).</summary>
public sealed class KaraokeOptionsTests
{
    // Ported from KaraokeScreenTitleTests.swift: testTheSettingsStartAsRecommendedAndAreRemembered
    [Fact]
    public async Task TheSettingsStartAsRecommendedAndAreRemembered()
    {
        var fresh = new AppSettings();
        Assert.Equal(KaraokeLook.Stage, fresh.KaraokeLookChoice);
        Assert.Equal(KaraokeTitleMode.IntroThenCorner, fresh.KaraokeTitleChoice);
        Assert.Equal(KaraokeTitleCorner.TopLeading, fresh.KaraokeCornerChoice);
        Assert.Equal(KaraokeBackground.MusicVideo, fresh.KaraokeBackgroundChoice);
        Assert.Equal(KaraokeScene.City, fresh.KaraokeSceneChoice);
        Assert.Null(fresh.KaraokeScreen);
        Assert.False(fresh.KaraokeScreenDeclined);
        Assert.False(fresh.KaraokeScoring); // scoring opens the microphone, so it waits to be switched on

        using var temp = new TempFolder();
        await using (var store = AppSettingsStore.Open(temp.Path, Logger.Null))
        {
            store.Update(s => s with
            {
                KaraokeLook = "neon", KaraokeTitle = "cornerOnly", KaraokeTitleCorner = "topTrailing", KaraokeBackground = "myVideos",
                KaraokeScene = "aurora", KaraokeVideoFolder = @"D:\Videos\Karaoke", KaraokeScreen = "ABC",
            });
            Assert.True(await store.FlushAsync());
        }
        await using var again = AppSettingsStore.Open(temp.Path, Logger.Null);
        var s = again.Current;
        Assert.Equal(KaraokeLook.Neon, s.KaraokeLookChoice);
        Assert.Equal(KaraokeTitleMode.CornerOnly, s.KaraokeTitleChoice);
        Assert.Equal(KaraokeTitleCorner.TopTrailing, s.KaraokeCornerChoice);
        Assert.Equal(KaraokeBackground.MyVideos, s.KaraokeBackgroundChoice);
        Assert.Equal(KaraokeScene.Aurora, s.KaraokeSceneChoice);
        Assert.Equal("Karaoke", Path.GetFileName(s.KaraokeVideoFolder));
        Assert.Equal("ABC", s.KaraokeScreen);
    }

    // Ported from KaraokeScreenTitleTests.swift: testEveryBackgroundSurvivesItsKey
    [Fact]
    public void EveryBackgroundSurvivesItsKey()
    {
        foreach (var background in new[] { KaraokeBackground.MusicVideo, KaraokeBackground.Scene, KaraokeBackground.MyVideos, KaraokeBackground.Wallpaper })
            Assert.Equal(background, KaraokeChoices.ParseBackground(background.Raw()));
        Assert.Null(KaraokeChoices.ParseBackground("nonsense"));
    }

    // Windows only: unknown values read from disk go back to the Mac's defaults, and numbers stay in range.
    [Fact]
    public void UnknownValuesAreRepaired()
    {
        var s = new AppSettings
        {
            KaraokeLook = "disco", KaraokeTitle = "?", KaraokeBackground = "nonsense", KaraokeScene = "moon", KaraokeReadings = "all",
            KaraokeDuetParts = "trio", KaraokeCheerVolume = double.NaN, KaraokeScreen = " ",
            KaraokeMicrophones = [new("usb-1"), new("usb-1"), new("usb-1", Channel: 1)],
        }.Normalized();
        Assert.Equal("stage", s.KaraokeLook);
        Assert.Equal("introThenCorner", s.KaraokeTitle);
        Assert.Equal("musicVideo", s.KaraokeBackground);
        Assert.Equal("city", s.KaraokeScene);
        Assert.Null(s.KaraokeReadings);
        Assert.Equal("fromLyrics", s.KaraokeDuetParts);
        Assert.Equal(0, s.KaraokeCheerVolume);
        Assert.Null(s.KaraokeScreen);
        Assert.Equal(["usb-1", "usb-1#1"], s.KaraokeMicrophones.Select(p => p.Id));
        Assert.True(s.KaraokeVoiceLit);
        Assert.Equal(KaraokeRgb.Coral, s.KaraokeDuetColourInForce);
    }
}
