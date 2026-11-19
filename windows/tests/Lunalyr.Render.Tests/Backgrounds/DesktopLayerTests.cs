using Lunalyr.Core.Colour;
using Lunalyr.Core.Logging;
using Lunalyr.Render.Backgrounds;

namespace Lunalyr.Render.Tests.Backgrounds;

/// <summary>
/// "Your wallpaper" with lyrics that are always light (live check, 20 Nov 2026): a desktop that can't be measured is never
/// left undimmed. Before the picture is measured it is taken as light-middling; while a wallpaper app draws live, as
/// bright, since the picture file then isn't what shows.
/// </summary>
public sealed class DesktopLayerTests
{
    [Fact]
    public void ADesktopNotYetMeasuredIsTakenAsLightMiddlingSoTheLimitDimsIt()
    {
        var layer = new DesktopLayer(new BackgroundOptions(), Logger.Null);
        Assert.Equal(DesktopLayer.AssumedLuminance, layer.StageUnbacked);
        Assert.True(LyricBackdrop.LimitDim(layer.StageUnbacked!.Value) > 0.1);
    }

    [Fact]
    public void ALiveWallpaperAppIsTakenAsBright()
    {
        Assert.True(DesktopLayer.LiveWallpaperLuminance > DesktopLayer.AssumedLuminance);
        Assert.InRange(LyricBackdrop.LimitDim(DesktopLayer.LiveWallpaperLuminance), 0.3, 0.4);
        Assert.Contains("wallpaper64", Platform.Wallpaper.DesktopWallpaperFile.LiveWallpaperApps);
    }
}
