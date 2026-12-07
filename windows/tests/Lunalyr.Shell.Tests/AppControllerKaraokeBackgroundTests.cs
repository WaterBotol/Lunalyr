// Karaoke's background in the app controller (the Mac's NowPlayingView.karaokeLayer, b165366, 8685563): which layer the
// wallpaper draws while Karaoke is on. A fake player, fake lyrics and a faked oEmbed: nothing reaches the network, no file
// is decoded and nothing plays.

using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Core.MusicVideo;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Core.Playback;
using Lunalyr.Platform.Windows.Tests.NowPlaying;
using Lunalyr.Shell.MusicVideo;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Tests.Fakes;
using Lunalyr.Tests.Shared;

namespace Lunalyr.Shell.Tests;

public sealed class AppControllerKaraokeBackgroundTests : IAsyncDisposable
{
    private const string VideoFile = @"C:\Videos\Song A.mp4";
    private readonly ManualTimeProvider _time = new();
    private readonly FakeMediaSessionSource _source = new();
    private readonly FakeLyricLookup _lyrics = new();
    private readonly FakeRenderer _renderer = new();
    private readonly MemoryMusicVideoStorage _storage = new();
    private readonly MusicVideoFeed _feed = new();
    private readonly List<string> _folders = [];
    private AppController? _controller;

    public async ValueTask DisposeAsync()
    {
        if (_controller is not null) await _controller.DisposeAsync();
        foreach (var folder in _folders)
        {
            try
            {
                Directory.Delete(folder, true);
            }
            catch (IOException)
            {
            }
        }
    }

    private sealed class Playable : IMusicVideoPlayabilityCheck
    {
        public Task<MusicVideoPlayability> CheckAsync(string path, CancellationToken ct) => Task.FromResult(MusicVideoPlayability.Playable);
    }

    /// <summary>oEmbed, faked: every compilation is embeddable.</summary>
    private sealed class Embeddable : IMusicVideoHttp
    {
        public Task<MusicVideoHttpReply> GetAsync(Uri url, IReadOnlyDictionary<string, string> headers, CancellationToken ct)
        {
            Assert.Equal("/oembed", url.AbsolutePath);
            return Task.FromResult(new MusicVideoHttpReply(200, "{}"u8.ToArray()));
        }
    }

    private (AppController App, MusicVideoController Video) Start(AppSettings settings, IMusicVideoHttp? dramas = null)
    {
        _source.Add(Playing("Song A"));
        var app = new AppController(_source, _lyrics, _renderer, settings, new SongOffsets(), ReadingServices.Basic, new PlaybackGuard(),
            Logger.Null, options: new AppControllerOptions
            {
                TimeProvider = _time, ArtworkRetries = [], TimelineWait = TimeSpan.FromMilliseconds(60),
                TimelinePoll = TimeSpan.FromMilliseconds(10), LateTimelinePoll = TimeSpan.FromMilliseconds(20),
            });
        _controller = app;
        var files = new MusicVideoFiles(_storage);
        var resolver = new MusicVideoResolver(files, new Playable(), null, new MusicVideoCache(_storage), new MusicVideoLinks(_storage));
        var video = new MusicVideoController(resolver, new MusicVideoOffsets(_storage), app.ReadSongPosition, app.MusicVideoLyrics, files: files);
        app.MusicVideoPendingWait = TimeSpan.FromSeconds(30);
        app.UseMusicVideo(video, _feed, youTubePlayer: true);
        if (dramas is not null) app.UseKaraokeDramas(dramas);
        app.Start();
        return (app, video);
    }

    private FakeMediaSession Playing(string title)
    {
        var session = new FakeMediaSession("Spotify.exe", _time);
        session.SetTrack(title, "Artist").SetPlayback(PlaybackStatus.Playing).SetTimeline(30, 200);
        return session;
    }

    private static async Task WaitUntil(Func<bool> condition)
    {
        for (var i = 0; i < 500 && !condition(); i++) await Task.Delay(10);
        Assert.True(condition(), "Timed out waiting for the controller.");
    }

    private static MusicVideoSong SongA => new("Song A", "Artist", "Album", 200);

    private string Folder(params string[] names)
    {
        var path = Path.Combine(Path.GetTempPath(), "karaoke-videos-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(path);
        _folders.Add(path);
        foreach (var name in names) File.WriteAllBytes(Path.Combine(path, name), []);
        return path;
    }

    [Fact]
    public async Task TheSceneChosenIsDrawn()
    {
        var (app, _) = Start(new AppSettings { Karaoke = true, KaraokeBackground = "scene", KaraokeScene = "rain" });
        await WaitUntil(() => _renderer.Layers.Background == "karaoke.scene.rain");
        app.ApplySettings(app.Settings with { KaraokeScene = "aurora" });
        await WaitUntil(() => _renderer.Layers.Background == "karaoke.scene.aurora");
    }

    [Fact]
    public async Task MyWallpaperKeepsTheWallpaperAndKaraokeOffGivesItBack()
    {
        var (app, _) = Start(new AppSettings { BackgroundMode = "colourOnly", Karaoke = true, KaraokeBackground = "wallpaper" });
        await app.WhenIdleAsync();
        var wallpaper = _renderer.Layers.Background;
        Assert.DoesNotContain("karaoke.", wallpaper, StringComparison.Ordinal);
        app.ApplySettings(app.Settings with { KaraokeBackground = "scene" });
        await WaitUntil(() => _renderer.Layers.Background == "karaoke.scene.city");
        app.ApplySettings(app.Settings with { Karaoke = false });
        await WaitUntil(() => _renderer.Layers.Background == wallpaper);
    }

    [Fact]
    public async Task KaraokesMusicVideoIsLookedForWhateverTheWallpaperType()
    {
        new MusicVideoFiles(_storage).Set(VideoFile, SongA.Key);
        var (app, video) = Start(new AppSettings { BackgroundMode = "auto", Karaoke = true, KaraokeBackground = "musicVideo" });
        await WaitUntil(() => _renderer.Layers.Background == "musicVideo" && video.Status is MusicVideoStatus.Showing);
        Assert.True(video.KaraokeWants);
        app.ApplySettings(app.Settings with { Karaoke = false });
        await WaitUntil(() => !video.Enabled);
        Assert.IsType<MusicVideoStatus.Off>(video.Status);
        Assert.DoesNotContain("musicVideo", _renderer.Layers.Background, StringComparison.Ordinal);
    }

    [Fact]
    public async Task WithoutAVideoOrDramasTheSceneShows()
    {
        var (_, video) = Start(new AppSettings { BackgroundMode = "auto", Karaoke = true, KaraokeBackground = "musicVideo", KaraokeScene = "sea" });
        await WaitUntil(() => video.Status is MusicVideoStatus.Missing && _renderer.Layers.Background == "karaoke.scene.sea");
    }

    [Fact]
    public async Task WithoutAVideoTheDramasShowWhenTheyHaveAPart()
    {
        var (app, video) = Start(new AppSettings { BackgroundMode = "auto", Karaoke = true, KaraokeBackground = "musicVideo" }, new Embeddable());
        await WaitUntil(() => app.KaraokeDramas?.Available == true);
        await WaitUntil(() => video.Status is MusicVideoStatus.Missing && _renderer.Layers.Background == "karaoke.dramas.city");
        Assert.True(app.KaraokeShowsDramas);
        // Dramas chosen outright: the same.
        app.ApplySettings(app.Settings with { KaraokeBackground = "dramas" });
        Assert.Equal("karaoke.dramas.city", _renderer.Layers.Background);
        // Off: the reel stops, what it learnt is kept, and YouTube's player host is told the dramas went.
        var told = 0;
        app.StatusChanged += (_, _) => Interlocked.Increment(ref told);
        app.ApplySettings(app.Settings with { Karaoke = false });
        Assert.False(app.KaraokeDramas!.IsActive);
        Assert.False(app.KaraokeShowsDramas);
        Assert.True(Volatile.Read(ref told) > 0);
    }

    [Fact]
    public async Task MyVideosPlayFromAFolderWithVideosElseTheSceneShows()
    {
        var folder = Folder("one.mp4", "notes.txt");
        var (app, _) = Start(new AppSettings { Karaoke = true, KaraokeBackground = "myVideos", KaraokeVideoFolder = folder });
        await WaitUntil(() => _renderer.Layers.Background == "karaoke.videos.city");
        Assert.Equal(folder, _renderer.Last!.KaraokeBackdrop.VideoFolder);
        app.ApplySettings(app.Settings with { KaraokeVideoFolder = Folder("notes.txt") });
        await WaitUntil(() => _renderer.Layers.Background == "karaoke.scene.city");
        app.ApplySettings(app.Settings with { KaraokeBackground = "scene" });
        Assert.Null(_renderer.Last!.KaraokeBackdrop.VideoFolder);
    }
}
