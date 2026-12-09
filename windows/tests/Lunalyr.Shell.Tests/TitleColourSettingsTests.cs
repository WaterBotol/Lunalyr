using Lunalyr.Core.Compositions;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests;

/// <summary>"Use my own title colours" and the title, artist and album colours (the Mac's 43ce914).</summary>
public sealed class TitleColourSettingsTests
{
    [Fact]
    public void TheTitleCardIsWhiteByDefault()
    {
        var settings = new AppSettings();
        Assert.False(settings.OpeningTitleCustomColours);
        Assert.Equal("#FFFFFF", settings.OpeningTitleTitleColour);
        Assert.Equal("#FFFFFF", settings.OpeningTitleArtistColour);
        Assert.Equal("#FFFFFF", settings.OpeningTitleAlbumColour);
        Assert.Equal(OpeningTitleColours.White, settings.Style().OpeningTitleColours);
        // Picked colours wait until the switch is on.
        var picked = settings with { OpeningTitleTitleColour = "#FF0000" };
        Assert.Equal(OpeningTitleColours.White, picked.Style().OpeningTitleColours);
    }

    [Fact]
    public void WithYourOwnColoursEachLineTakesItsOwn()
    {
        var settings = new AppSettings
        {
            OpeningTitleCustomColours = true, OpeningTitleTitleColour = "#FF0000", OpeningTitleArtistColour = "#00FF00",
            OpeningTitleAlbumColour = "#0000FF",
        };
        var colours = settings.Style().OpeningTitleColours;
        Assert.Equal("#FF0000", OpeningTitleColours.Hex(colours.Title));
        Assert.Equal("#00FF00", OpeningTitleColours.Hex(colours.Artist));
        Assert.Equal("#0000FF", OpeningTitleColours.Hex(colours.Album));
    }

    [Fact]
    public void NormalisingTidiesTheColoursAndMakesUnreadableOnesWhite()
    {
        var settings = new AppSettings
        {
            OpeningTitleCustomColours = true, OpeningTitleTitleColour = " #2bd96b ", OpeningTitleArtistColour = "nonsense",
            OpeningTitleAlbumColour = null!,
        }.Normalized();
        Assert.True(settings.OpeningTitleCustomColours);
        Assert.Equal("#2BD96B", settings.OpeningTitleTitleColour);
        Assert.Equal("#FFFFFF", settings.OpeningTitleArtistColour);
        Assert.Equal("#FFFFFF", settings.OpeningTitleAlbumColour);
        // A dark colour is kept as picked.
        Assert.Equal("#000000", (settings with { OpeningTitleTitleColour = "#000000" }).Normalized().OpeningTitleTitleColour);
    }

    [Fact]
    public void TheColoursKeepTheirKeysInTheFile()
    {
        var json = System.Text.Json.JsonSerializer.Serialize(
            new AppSettings { OpeningTitleCustomColours = true, OpeningTitleArtistColour = "#123456" }, AppSettingsJsonContext.Default.AppSettings);
        Assert.Contains("\"openingTitleCustomColours\": true", json, StringComparison.Ordinal);
        Assert.Contains("\"openingTitleTitleColour\": \"#FFFFFF\"", json, StringComparison.Ordinal);
        Assert.Contains("\"openingTitleArtistColour\": \"#123456\"", json, StringComparison.Ordinal);
        Assert.Contains("\"openingTitleAlbumColour\": \"#FFFFFF\"", json, StringComparison.Ordinal);
        var back = System.Text.Json.JsonSerializer.Deserialize(json, AppSettingsJsonContext.Default.AppSettings)!;
        Assert.True(back.OpeningTitleCustomColours);
        Assert.Equal("#123456", back.OpeningTitleArtistColour);
    }

    // The Mac's MonitorLooks: "The title card's colours are kept app-wide, like its place."
    [Fact]
    public void TheColoursAreKeptAppWide()
    {
        string[] keys = ["openingTitleCustomColours", "openingTitleTitleColour", "openingTitleArtistColour", "openingTitleAlbumColour"];
        foreach (var key in keys)
        {
            Assert.DoesNotContain(key, LyricStyleProfiles.Keys);
            Assert.DoesNotContain(key, MonitorLookKeys.All);
        }
    }
}
