using Lunalyr.Core.Compositions;
using Lunalyr.Core.Logging;
using Lunalyr.Render.Backgrounds;
using Lunalyr.Render.Scene;
using Lunalyr.Shell.MusicVideo;

namespace Lunalyr.Shell.Rendering;

// Karaoke's backgrounds (WallpaperLayers.cs hook; the Mac's U3, ccc0e20, 8685563, b165366): for each scene, the scene drawn
// in code (karaoke.scene.<scene>), "My Videos" with that scene until a video shows (karaoke.videos.<scene>), and YouTube's
// player for the song's music video or the drama compilations on the main display with that scene elsewhere
// (karaoke.video.<scene>, karaoke.dramas.<scene>). AppController.KaraokeBackground.cs picks among them.
public static partial class WallpaperLayers
{
    static partial void AddKaraokeLayers(List<IRenderLayerFactory> into, BackgroundOptions options, Logger? logger)
    {
        var feed = MusicVideoFeed.Shared;
        var dramas = new KaraokeDramaFeed(feed);
        foreach (var scene in KaraokeChoices.Scenes)
        {
            into.Add(new KaraokeSceneLayerFactory(scene, options, logger));
            into.Add(new KaraokeVideosLayerFactory(scene, options, logger));
            into.Add(new KaraokePlayerLayerFactory(false, scene, new YouTubeVideoLayerFactory(feed, options, logger), feed, options, logger));
            into.Add(new KaraokePlayerLayerFactory(true, scene, new YouTubeVideoLayerFactory(dramas, options, logger), dramas, options, logger));
        }
    }
}
