using Lunalyr.Core.Visualisers;
using Lunalyr.Render.Scene;
using Lunalyr.Render.Visualisers;

namespace Lunalyr.Render.Tests.Visualisers;

/// <summary>
/// Each monitor's visualiser draws its own look's scene and album-colour choices (a gap from the 19 Nov 2026 hand-off:
/// a monitor not being edited drew the edited monitor's).
/// </summary>
public sealed class VisualiserPerMonitorTests
{
    [Fact]
    public void AMonitorsOwnSceneAndColoursWin()
    {
        var app = new VisualiserSettings { Style = VisualizerStyle.Silk, Punch = 1.4, WavefieldAlbumColours = true, FosforaAlbumColours = true };
        var own = VisualiserLayer.Own(app, new WallpaperAdjustments
        {
            VisualiserStyle = VisualizerStyle.Wavefield, WavefieldAlbumColours = false, FosforaAlbumColours = false,
        });
        Assert.Equal(VisualizerStyle.Wavefield, own.Style);
        Assert.False(own.AlbumColours(VisualizerStyle.Wavefield));
        Assert.False(own.FosforaAlbumColours);
        Assert.Equal(1.4, own.Punch); // the Music response stays the app's
    }

    [Fact]
    public void WithoutALookOfItsOwnTheAppsSettingsAreUsedAsTheyAre()
    {
        var app = new VisualiserSettings { Style = VisualizerStyle.Aurora };
        Assert.Same(app, VisualiserLayer.Own(app, WallpaperAdjustments.Default));
    }
}
