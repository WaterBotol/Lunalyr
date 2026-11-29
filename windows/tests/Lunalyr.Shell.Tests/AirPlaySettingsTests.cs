using System.Text.Json;
using Lunalyr.Core.Logging;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Tests.Fakes;

namespace Lunalyr.Shell.Tests;

/// <summary>Receive AirPlay and the Karaoke swap's keys (airPlayReceiver, karaokePlayerBefore, karaokeGuideHidden).</summary>
public sealed class AirPlaySettingsTests
{
    [Fact]
    public void ReceiveAirPlayIsOffByDefault()
    {
        var settings = new AppSettings();
        Assert.False(settings.AirPlayReceiver);
        Assert.Null(settings.KaraokePlayerBefore);
        Assert.False(settings.KaraokeGuideHidden);
        Assert.True(settings.WithAirPlayReceiver(true).AirPlayReceiver);
        Assert.False(settings.WithAirPlayReceiver(true).WithAirPlayReceiver(false).AirPlayReceiver);
        Assert.Equal(PlayerChoice.AirPlay, (settings with { Player = "airPlay" }).Normalized().Player);
        Assert.Equal(PlayerChoice.Automatic, (settings with { KaraokePlayerBefore = "nonsense" }).Normalized().KaraokePlayerBefore);
        Assert.Null(settings.Normalized().KaraokePlayerBefore);
    }

    [Fact]
    public async Task TheSwitchesRoundTripUnderTheirKeys()
    {
        using var temp = new TempFolder();
        await using (var store = AppSettingsStore.Open(temp.Path, Logger.Null))
        {
            store.Update(s => s with { LyricOffset = 0.5 });
            Assert.True(await store.FlushAsync());
            var fresh = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(temp.Path, "settings.json"), TestContext.Current.CancellationToken)).RootElement;
            Assert.False(fresh.GetProperty("airPlayReceiver").GetBoolean());
            Assert.False(fresh.GetProperty("karaokeGuideHidden").GetBoolean());
            Assert.False(fresh.TryGetProperty("karaokePlayerBefore", out _)); // nothing remembered: no key
            store.Update(s => s.WithAirPlayReceiver(true) with { KaraokePlayerBefore = "spotify", KaraokeGuideHidden = true, Player = PlayerChoice.AirPlay });
            Assert.True(await store.FlushAsync());
        }

        var json = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(temp.Path, "settings.json"), TestContext.Current.CancellationToken)).RootElement;
        Assert.True(json.GetProperty("airPlayReceiver").GetBoolean());
        Assert.Equal("spotify", json.GetProperty("karaokePlayerBefore").GetString());
        Assert.True(json.GetProperty("karaokeGuideHidden").GetBoolean());
        Assert.Equal("airPlay", json.GetProperty("player").GetString());
        await using var reopened = AppSettingsStore.Open(temp.Path, Logger.Null);
        Assert.True(reopened.Current.AirPlayReceiver);
        Assert.Equal("spotify", reopened.Current.KaraokePlayerBefore);
        Assert.True(reopened.Current.KaraokeGuideHidden);
        Assert.Equal(PlayerChoice.AirPlay, reopened.Current.Player);
    }
}
