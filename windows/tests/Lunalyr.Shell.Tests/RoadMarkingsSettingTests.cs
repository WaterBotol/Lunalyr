using Lunalyr.Core.Compositions;
using Lunalyr.Shell.Rendering;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests;

/// <summary>The hidden roadMarkings setting (the Mac's custom.roadMarkings) as the wallpaper's Road reads it. Windows only.</summary>
public class RoadMarkingsSettingTests
{
    [Fact]
    public void RoadMarkingsAreNoneByDefaultAndFollowTheSetting()
    {
        var settings = new AppSettings();
        Assert.Equal("none", settings.RoadMarkings);
        var markings = WallpaperLayers.RoadMarkingsFrom(() => settings.RoadMarkings);
        Assert.Equal(RoadMarkings.None, markings());
        settings = settings with { RoadMarkings = "stars" };
        Assert.Equal(RoadMarkings.Stars, markings());
        settings = settings with { RoadMarkings = "Lanes" };
        Assert.Equal(RoadMarkings.Lanes, markings());
        settings = settings with { RoadMarkings = "rainbow" };
        Assert.Equal(RoadMarkings.None, markings());
        Assert.Equal(["roadMarkings"], AppSettings.ChangedKeys(new AppSettings(), new AppSettings { RoadMarkings = "lanes" }));
    }
}
