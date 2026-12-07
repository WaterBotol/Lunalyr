// Karaoke's Music video background looks the song's video up whatever the wallpaper type (the Mac's b165366: Karaoke shows
// the song's music video, else the dramas or the scene). Fakes only: nothing reaches YouTube.

using Lunalyr.Core.MusicVideo;
using Lunalyr.Core.Tests.MusicVideo;

namespace Lunalyr.Core.Tests.Karaoke;

public sealed class KaraokeMusicVideoTests
{
    private readonly MusicVideoWorld _world = new();

    [Fact]
    public async Task KaraokeLooksTheVideoUpWhateverTheWallpaperTypeAndLetsItGoWhenOff()
    {
        var controller = _world.Controller(_world.Resolver());
        controller.Update(_world.Track, enabled: false, online: false);
        Assert.IsType<MusicVideoStatus.Off>(controller.Status);

        controller.SetKaraokeWants(true);
        Assert.True(controller.KaraokeWants);
        Assert.True(controller.Enabled);
        Assert.IsNotType<MusicVideoStatus.Off>(controller.Status);
        await controller.SettleAsync();

        // A new song while Karaoke wants it: looked up though the wallpaper type isn't Music video.
        controller.Update(new MusicVideoTrack("Levitating", "Dua Lipa", 203), enabled: false, online: false);
        Assert.IsNotType<MusicVideoStatus.Off>(controller.Status);
        await controller.SettleAsync();

        controller.SetKaraokeWants(false);
        Assert.False(controller.Enabled);
        Assert.IsType<MusicVideoStatus.Off>(controller.Status);
    }

    [Fact]
    public async Task KaraokesWishChangesNothingWhileMusicVideoIsTheWallpaper()
    {
        var controller = _world.Controller(_world.Resolver());
        controller.Update(_world.Track, enabled: true, online: false);
        // The look-up's own news comes first: only the wish's would count.
        await controller.SettleAsync();
        var changes = 0;
        controller.Changed += () => changes++;
        controller.SetKaraokeWants(true);
        controller.SetKaraokeWants(false);
        Assert.True(controller.Enabled);
        Assert.Equal(0, changes);
    }

    [Fact]
    public void BeforeAnySongKaraokesWishIsOnlyKept()
    {
        var controller = _world.Controller(_world.Resolver());
        controller.SetKaraokeWants(true);
        Assert.True(controller.KaraokeWants);
        Assert.IsType<MusicVideoStatus.Off>(controller.Status);
        controller.Update(null, enabled: false, online: false);
        Assert.IsType<MusicVideoStatus.Idle>(controller.Status);
    }
}
