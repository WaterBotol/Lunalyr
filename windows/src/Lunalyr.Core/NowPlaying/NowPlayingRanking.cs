// Which media session Lunalyr follows under Automatic: the Mac's System Now Playing filter (SystemNowPlayingFilter.song)
// and its choice between sources (NowPlayingMonitor.chooseSource), Test Build 179, from the Mac's 29 Nov handoff notes
// (the Mac commit is not yet available). The Mac weighs the system's Now Playing (AirPlay and other apps) against the
// players it reads itself; on Windows every player is a GSMTC session, so the rules are applied to all of them:
// - Not Lunalyr itself, and not an app that plays no music (the Mac's Podcasts, TV, Books, FaceTime and Voice Memos;
//   Windows' own are listed in NonMusicApps).
// - A browser or any other app counts only with a title, an artist and a length. Windows only: the dedicated players
//   (Apple Music, Spotify, Media Player, which the Mac reads itself) are exempt, so a radio stream or an untagged file
//   in them is still followed, with the "stream" or "no position" status Windows already shows.
// - Playing beats paused; among playing the most recently started wins, among paused the most recently active; on a
//   tie a player Lunalyr reads itself (Apple Music, Spotify) wins, then (Windows) the session Windows calls current,
//   then Windows' order. A session starts when it begins playing or changes song.

namespace Lunalyr.Core.NowPlaying;

/// <summary>Which sessions count as a song (the Mac's <c>SystemNowPlayingFilter.song</c>).</summary>
public static class NowPlayingFilter
{
    /// <summary>
    /// Apps whose sessions are never music, matched case-insensitively against the AppUserModelID: Films &amp; TV (the
    /// Mac's TV), Photos (its videos), Sound Recorder (the Mac's Voice Memos) and Clipchamp. Only Films &amp; TV's id is
    /// known from this repo (<see cref="MediaSourceApp"/>); the others are the apps' published package names.
    /// </summary>
    public static IReadOnlyList<string> NonMusicApps { get; } =
    [
        "Microsoft.ZuneVideo",
        "Microsoft.Windows.Photos",
        "Microsoft.WindowsSoundRecorder",
        "Clipchamp.Clipchamp",
    ];

    /// <summary>
    /// Lunalyr's own session, were it ever to share one: an unpackaged app's id is its exe ("Lunalyr.exe", or a path to
    /// it). The demo's session (<c>Lunalyr.Demo</c>) is not Lunalyr's own: it stands for a player.
    /// </summary>
    public static bool IsLunalyr(string? appId)
    {
        if (string.IsNullOrWhiteSpace(appId)) return false;
        var name = appId.Trim();
        var slash = name.LastIndexOfAny(['\\', '/']);
        if (slash >= 0) name = name[(slash + 1)..];
        if (name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) name = name[..^4];
        return name.Equals("Lunalyr", StringComparison.OrdinalIgnoreCase);
    }

    /// <summary>Whether <paramref name="app"/> plays no music (<see cref="NonMusicApps"/>).</summary>
    public static bool IsNonMusicApp(MediaSourceApp app)
    {
        ArgumentNullException.ThrowIfNull(app);
        return NonMusicApps.Any(id => app.AppId.Contains(id, StringComparison.OrdinalIgnoreCase));
    }

    /// <summary>A player Lunalyr reads itself, which wins a tie (the Mac's Music and Spotify).</summary>
    public static bool IsDedicatedPlayer(MediaSourceApp app)
    {
        ArgumentNullException.ThrowIfNull(app);
        return app.Kind is MediaSourceKind.AppleMusic or MediaSourceKind.Spotify;
    }

    /// <summary>
    /// Whether a session of <paramref name="app"/> must show a title, an artist and a length to count: browsers and any
    /// other app. Apple Music, Spotify and Media Player are followed as they are.
    /// </summary>
    public static bool NeedsSongDetails(MediaSourceApp app)
    {
        ArgumentNullException.ThrowIfNull(app);
        return app.Kind is not (MediaSourceKind.AppleMusic or MediaSourceKind.Spotify or MediaSourceKind.MediaPlayer);
    }

    /// <summary>
    /// Whether a session counts as a song Lunalyr may follow under Automatic: not Lunalyr itself, not a non-music app,
    /// and (for a browser or other app) with a title, an artist and a length over zero.
    /// </summary>
    /// <param name="app">The session's app.</param>
    /// <param name="track">What it plays, or null while unknown.</param>
    /// <param name="length">The song's length, or null while unknown.</param>
    public static bool Counts(MediaSourceApp app, MediaTrackInfo? track, TimeSpan? length)
    {
        ArgumentNullException.ThrowIfNull(app);
        if (IsLunalyr(app.AppId) || IsNonMusicApp(app)) return false;
        if (!NeedsSongDetails(app)) return true;
        return track is not null && !string.IsNullOrWhiteSpace(track.Title) && !string.IsNullOrWhiteSpace(track.Artist)
               && length is { } l && l > TimeSpan.Zero;
    }
}

/// <summary>
/// When a session last started and was last active (the Mac's "most recently started" / "most recently active"). A
/// session starts when it begins playing or changes song; it is active while it plays and at the moment it stops.
/// </summary>
/// <param name="TrackKey">The song it plays (<see cref="MediaTrackInfo.TrackKey"/>); empty while unknown.</param>
/// <param name="IsPlaying">Whether it played when last seen.</param>
/// <param name="StartedAt">When it last began playing or changed song.</param>
/// <param name="ActiveAt">When it was last seen playing (or started).</param>
public readonly record struct NowPlayingActivity(string TrackKey, bool IsPlaying, DateTimeOffset StartedAt, DateTimeOffset ActiveAt)
{
    /// <summary>A session seen for the first time: it starts and is active now.</summary>
    public static NowPlayingActivity First(string? trackKey, bool isPlaying, DateTimeOffset now) => new(trackKey ?? "", isPlaying, now, now);

    /// <summary>
    /// The activity after seeing the session again at <paramref name="now"/>. An empty <paramref name="trackKey"/> (players
    /// report one for a moment between songs) keeps the song known before, so it never counts as a change.
    /// </summary>
    public NowPlayingActivity Observe(string? trackKey, bool isPlaying, DateTimeOffset now)
    {
        var key = string.IsNullOrEmpty(trackKey) ? TrackKey : trackKey;
        var changedSong = key.Length > 0 && TrackKey.Length > 0 && key != TrackKey;
        var began = isPlaying && !IsPlaying;
        var started = changedSong || began ? now : StartedAt;
        var active = isPlaying || IsPlaying || changedSong ? now : ActiveAt;
        return new NowPlayingActivity(key, isPlaying, started, active > started ? active : started);
    }
}

/// <summary>One session as the ranking sees it.</summary>
/// <param name="App">Its app.</param>
/// <param name="Counts">Whether it counts as a song (<see cref="NowPlayingFilter.Counts"/>).</param>
/// <param name="Activity">When it started and was last active, and whether it plays.</param>
/// <param name="IsSystemCurrent">Windows calls it current (its own media flyout shows it).</param>
public readonly record struct NowPlayingCandidate(MediaSourceApp App, bool Counts, NowPlayingActivity Activity, bool IsSystemCurrent);

/// <summary>The choice between sessions under Automatic (the Mac's <c>NowPlayingMonitor.chooseSource</c>).</summary>
public static class NowPlayingRanking
{
    /// <summary>
    /// The index of the session to follow among <paramref name="candidates"/> (in Windows' order), or -1 when none
    /// counts. Playing beats paused; among playing the most recently started wins, among paused the most recently
    /// active; on a tie Apple Music or Spotify, then the session Windows calls current, then the first listed.
    /// </summary>
    public static int Choose(IReadOnlyList<NowPlayingCandidate> candidates)
    {
        ArgumentNullException.ThrowIfNull(candidates);
        var best = -1;
        for (var i = 0; i < candidates.Count; i++)
        {
            if (!candidates[i].Counts) continue;
            if (best < 0 || Beats(candidates[i], candidates[best])) best = i;
        }

        return best;
    }

    /// <summary>Whether <paramref name="a"/> ranks above <paramref name="b"/> (a later one in Windows' order wins only outright).</summary>
    public static bool Beats(NowPlayingCandidate a, NowPlayingCandidate b)
    {
        if (a.Activity.IsPlaying != b.Activity.IsPlaying) return a.Activity.IsPlaying;
        var (ta, tb) = a.Activity.IsPlaying ? (a.Activity.StartedAt, b.Activity.StartedAt) : (a.Activity.ActiveAt, b.Activity.ActiveAt);
        if (ta != tb) return ta > tb;
        var (da, db) = (NowPlayingFilter.IsDedicatedPlayer(a.App), NowPlayingFilter.IsDedicatedPlayer(b.App));
        if (da != db) return da;
        return a.IsSystemCurrent && !b.IsSystemCurrent;
    }
}
