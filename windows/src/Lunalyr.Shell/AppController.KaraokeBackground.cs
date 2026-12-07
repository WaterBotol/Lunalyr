// Karaoke's background in the controller (the Mac's NowPlayingView.karaokeLayer and KaraokeDramaReel.start; ccc0e20,
// 8685563, b165366; NowPlayingView is Verso-attributed, so its behaviour is re-implemented here, not translated). While
// Karaoke is on, the wallpaper's background is Karaoke's own: the song's music video, else the K-drama compilations, else
// the scene (KaraokeBackdrop.Pick); or always the dramas, the scene or the owner's videos; or the wallpaper chosen
// before. The song's video is looked for whatever the wallpaper type (MusicVideoController.SetKaraokeWants), and the
// drama reel runs while Karaoke shows the dramas or may fall back to them.

using System.Diagnostics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.Backdrop;
using Lunalyr.Core.MusicVideo;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Render.Backgrounds;
using Lunalyr.Render.Pacing;
using Lunalyr.Render.Scene;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell;

public sealed partial class AppController
{
    private KaraokeDramaReel? _karaokeReel;
    private bool _karaokeFollowsVideo;
    private volatile string? _karaokeLayer;
    private string? _karaokePublished;
    private ITimer? _karaokeRecheck;
    private KaraokeFolderCheck? _karaokeFolder;

    /// <summary>The drama compilations' reel (YouTube's player host shows its cuts), or null until <see cref="UseKaraokeDramas"/>.</summary>
    public KaraokeDramaReel? KaraokeDramas => _karaokeReel;

    /// <summary>Karaoke's background is the drama compilations now: YouTube's player shows the reel's parts (<see cref="StatusChanged"/> says when this changes).</summary>
    public bool KaraokeShowsDramas => Settings.Karaoke && _karaokePublished is { } layer && layer.StartsWith("karaoke.dramas.", StringComparison.Ordinal);

    /// <summary>
    /// Connects the drama compilations: their reel, checking each video with oEmbed through <paramref name="http"/> (null:
    /// none is checked, so none is shown). Call once, after <see cref="UseMusicVideo"/>; never in tests with a real client.
    /// </summary>
    public void UseKaraokeDramas(IMusicVideoHttp? http)
    {
        if (_karaokeReel is not null) return;
        var started = Stopwatch.StartNew();
        var reel = new KaraokeDramaReel(http, () => started.Elapsed.TotalSeconds, (delay, work) =>
        {
            var timer = _options.TimeProvider.CreateTimer(_ => work(), null, TimeSpan.FromSeconds(Math.Max(0, delay)), Timeout.InfiniteTimeSpan);
            return timer.Dispose;
        });
        reel.Changed += RefreshKaraokeLayers;
        _karaokeReel = reel;
        reel.SongChanged(KaraokeSongKey());
        FollowKaraokeBackground(Settings);
    }

    partial void KaraokeBackgroundSettingsChanged(AppSettings old, AppSettings settings)
    {
        if (old.Karaoke == settings.Karaoke && old.KaraokeBackground == settings.KaraokeBackground && old.KaraokeScene == settings.KaraokeScene
            && old.KaraokeVideoFolder == settings.KaraokeVideoFolder)
            return;
        FollowKaraokeBackground(settings);
        if (!settings.Karaoke)
        {
            string? was;
            lock (_gate)
            {
                was = _karaokePublished;
                _karaokePublished = null;
            }
            _karaokeLayer = null;
            // YouTube's player host lets the dramas go (or the song's video, if the wallpaper type doesn't show it).
            if (was is not null) RaiseStatusChanged();
            return;
        }
        RefreshKaraokeLayers();
    }

    partial void KaraokeBackgroundTrackChanging(bool nothingPlaying)
    {
        // Also the first word after start-up (or after the music video was connected): Karaoke's choices are taken up.
        FollowKaraokeBackground(Settings);
        _karaokeReel?.SongChanged(nothingPlaying ? null : KaraokeSongKey());
        RefreshKaraokeLayers();
    }

    partial void KaraokeBackgroundSongKnown(MediaTrackInfo track, double duration)
    {
        _karaokeReel?.SongChanged(KaraokeSongKey());
        RefreshKaraokeLayers();
    }

    /// <summary>The playing song as the reel tells songs apart (the Mac's title and artist), or null.</summary>
    private string? KaraokeSongKey() => Monitor.Track is { IsEmpty: false } track ? track.Title + "\u0001" + track.Artist : null;

    /// <summary>Karaoke, its background or its folder changed: the music video's search, the reel and the layers' state follow.</summary>
    private void FollowKaraokeBackground(AppSettings settings)
    {
        var background = settings.KaraokeBackgroundChoice;
        if (_musicVideo is { } video)
        {
            if (!_karaokeFollowsVideo)
            {
                _karaokeFollowsVideo = true;
                video.Changed += RefreshKaraokeLayers;
            }
            video.SetKaraokeWants(settings.Karaoke && background == KaraokeBackground.MusicVideo);
        }
        _karaokeReel?.SetActive(settings.Karaoke && _youTubePlayer && background is KaraokeBackground.MusicVideo or KaraokeBackground.Dramas);
        SetKaraokeBackdrop(settings.Karaoke && background == KaraokeBackground.MyVideos
            ? new KaraokeBackdropState { VideoFolder = settings.KaraokeVideoFolder }
            : KaraokeBackdropState.None);
    }

    /// <summary>What Karaoke draws may have changed (a video found, a drama part ready, a song changed): the layers follow.</summary>
    private void RefreshKaraokeLayers()
    {
        AppSettings settings;
        lock (_gate)
        {
            if (!_started || _disposed) return;
            settings = _settings;
        }
        if (!settings.Karaoke) return;
        var layer = BackgroundLayerFor(settings);
        lock (_gate)
        {
            if (layer == _karaokePublished) return;
            _karaokePublished = layer;
        }
        _app.Info($"Karaoke: the wallpaper draws {layer}.");
        PublishLayers();
        // YouTube's player host follows: it shows the dramas, or the song's video, or closes.
        RaiseStatusChanged();
    }

    partial void KaraokeBackgroundLayer(AppSettings settings, ref string? layer)
    {
        var background = settings.KaraokeBackgroundChoice;
        var scene = settings.KaraokeSceneChoice;
        string? video = null;
        MusicVideoSource? source = null;
        if (background == KaraokeBackground.MusicVideo && _musicVideo is { } controller)
        {
            MusicVideoBackground(settings, ref video);
            MusicVideoTrack? track;
            lock (_gate) track = _musicVideoTrack;
            source = controller.SourceFor(track);
            if (source is MusicVideoSource.YouTube && !_youTubePlayer) source = null;
        }
        var dramas = _youTubePlayer && _karaokeReel?.Available == true;
        var shown = _karaokeLayer;
        var pick = KaraokeBackdrop.Pick(background, musicVideo: source is not null, awaitingMusicVideo: source is null && video is not null,
            dramas, dramasOnScreen: shown is not null && shown.StartsWith("karaoke.dramas.", StringComparison.Ordinal),
            myVideosUsable: background == KaraokeBackground.MyVideos && KaraokeFolderUsable(settings.KaraokeVideoFolder));
        layer = pick switch
        {
            KaraokeBackdropPick.Wallpaper => null,
            KaraokeBackdropPick.MusicVideo => source is MusicVideoSource.Local ? MusicVideoLayerFactory.LayerId : KaraokePlayerLayerFactory.VideoIdFor(scene),
            // The album colours while the song's video is looked for, as Music video shows them (the Mac's .musicVideoPending).
            KaraokeBackdropPick.MusicVideoPending => MusicVideoLayerFactory.LayerId,
            KaraokeBackdropPick.Dramas => KaraokePlayerLayerFactory.DramasIdFor(scene),
            KaraokeBackdropPick.MyVideos => KaraokeVideosLayerFactory.IdFor(scene),
            _ => KaraokeSceneLayerFactory.IdFor(scene),
        };
        _karaokeLayer = layer;
        // The look-up's own wait runs out without telling Karaoke: look again just after it.
        if (pick == KaraokeBackdropPick.MusicVideoPending) RecheckKaraokeLayers();
    }

    private void RecheckKaraokeLayers()
    {
        var timer = _options.TimeProvider.CreateTimer(_ => RefreshKaraokeLayers(), null,
            TimeSpan.FromSeconds(WallpaperTransition.VideoLookupWait + 0.25), Timeout.InfiniteTimeSpan);
        Interlocked.Exchange(ref _karaokeRecheck, timer)?.Dispose();
    }

    /// <summary>Whether the folder has videos to play, read at most every few seconds (it lists the folder).</summary>
    private bool KaraokeFolderUsable(string? folder)
    {
        if (folder is null) return false;
        var now = _options.TimeProvider.GetTimestamp();
        if (_karaokeFolder is { } known && known.Folder == folder
            && _options.TimeProvider.GetElapsedTime(known.At, now) < TimeSpan.FromSeconds(5))
            return known.Usable;
        var usable = KaraokeVideoFolder.IsUsable(folder);
        _karaokeFolder = new KaraokeFolderCheck(folder, usable, now);
        return usable;
    }

    private sealed record KaraokeFolderCheck(string Folder, bool Usable, long At);
}
