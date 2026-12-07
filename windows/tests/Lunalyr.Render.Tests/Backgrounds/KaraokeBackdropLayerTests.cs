// Karaoke's YouTube and "My Videos" layers, drawn offscreen on WARP. No video is decoded and no player exists: the YouTube
// layer's feed is a stand-in, and the videos layer is given no folder.

using Lunalyr.Core.Compositions;
using Lunalyr.Render.Backgrounds;
using Lunalyr.Render.Diagnostics;
using Lunalyr.Render.Scene;

namespace Lunalyr.Render.Tests.Backgrounds;

public sealed class KaraokeBackdropLayerTests
{
    private sealed class Feed(bool visible) : IMusicVideoFeed
    {
        public MusicVideoInputs Read() => new(null, double.NaN, false, 0, 0.35, 0, PlayerVisible: visible,
            YouTubeFraming: Core.MusicVideo.MusicVideoFraming.Whole);

        public void Report(string path, double? duration, double videoTime, bool playing)
        {
        }

        public void Failed(string path, string reason)
        {
        }
    }

    [Theory]
    // dramas, desktop, main display, player visible → draws the player
    [InlineData(false, true, true, false, true)]
    [InlineData(false, true, false, true, false)]
    [InlineData(false, false, false, false, true)]
    [InlineData(true, true, true, true, true)]
    [InlineData(true, true, true, false, false)]
    [InlineData(true, true, false, true, false)]
    [InlineData(true, false, false, true, false)]
    public void ThePlayerPlaysOnTheMainDisplayAndTheSceneShowsElsewhere(bool dramas, bool desktop, bool main, bool visible, bool player) =>
        Assert.Equal(player, KaraokePlayerLayer.DrawsPlayer(dramas, desktop, main, visible));

    [Fact]
    public void TheLayersHaveTheirIds()
    {
        var feed = new Feed(false);
        var youTube = new YouTubeVideoLayerFactory(feed);
        Assert.Equal("karaoke.video.rain", new KaraokePlayerLayerFactory(false, KaraokeScene.Rain, youTube, feed).Id);
        Assert.Equal("karaoke.dramas.city", new KaraokePlayerLayerFactory(true, KaraokeScene.City, youTube, feed).Id);
        Assert.Equal("karaoke.videos.sea", new KaraokeVideosLayerFactory(KaraokeScene.Sea).Id);
    }

    [Fact]
    public void TheDramasFeedIsAlwaysFilledWithoutTheSongsStill()
    {
        var inputs = new KaraokeDramaFeed(new Feed(true)).Read();
        Assert.Equal(Core.MusicVideo.MusicVideoFraming.Fill, inputs.YouTubeFraming);
        Assert.Null(inputs.Still);
        Assert.True(inputs.PlayerVisible);
    }

    [Fact]
    public void OffscreenTheDramasDrawTheScene()
    {
        using var surface = new OffscreenSurface(320, 180);
        var feed = new KaraokeDramaFeed(new Feed(true));
        using var layer = (KaraokePlayerLayer)new KaraokePlayerLayerFactory(true, KaraokeScene.Sea, new YouTubeVideoLayerFactory(feed), feed,
            new BackgroundOptions { Grain = false }).Create();
        surface.Prepare(layer);
        surface.Draw(layer, new SceneSnapshot(), 5);
        Assert.False(layer.DrewPlayer);
        Assert.True(layer.HasFirstFrame);
        Assert.Equal(Pacing.TransitionGate.Video, ((IFirstFrameLayer)layer).Gate);
        Assert.True(Mean(surface.ReadPixels()) > 10, "the sunset shows");
    }

    [Fact]
    public void WithoutAFolderTheVideosLayerShowsItsScene()
    {
        using var surface = new OffscreenSurface(320, 180);
        using var layer = (KaraokeVideosLayer)new KaraokeVideosLayerFactory(KaraokeScene.Sea, new BackgroundOptions { Grain = false }).Create();
        surface.Prepare(layer);
        surface.Draw(layer, new SceneSnapshot(), 5);
        Assert.True(layer.HasFirstFrame, "nothing to wait for");
        Assert.True(Mean(surface.ReadPixels()) > 10, "the sunset shows");
    }

    private static double Mean(byte[] pixels)
    {
        double sum = 0;
        for (var i = 0; i < pixels.Length; i += 4) sum += pixels[i] + pixels[i + 1] + pixels[i + 2];
        return sum / (pixels.Length / 4 * 3);
    }
}
