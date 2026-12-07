// Lunalyr's own AirPlay receiver as one more media session: what an iPhone, iPad or Mac casts to this PC, read from the
// receiver's snapshot (title, artist, album, length, artwork, playing or paused) and its live timeline. It is not a GSMTC
// session. Once the sender has given its remote control (DACP-ID and Active-Remote), play, pause, next, previous and
// seek are enabled and each Try… sends that command to the sender through the receiver (the owner's choice of
// 7 Dec 2026: Karaoke's pause after each song and Lunalyr's own controls reach the iPhone). Until then no control is
// enabled and every Try… returns false (the Mac's transport-off system source, TB179: control it on the device). Rate,
// shuffle and repeat are never sent. The PlaybackGuard is asked before anything is sent, as GSMTC sessions do.
//
// The receiver plays through AudioGraph, which shares nothing with Windows' media controls, so Lunalyr's own output
// never shows up as a GSMTC session beside this one (and NowPlayingFilter.IsLunalyr would leave out Lunalyr.exe's).

using Lunalyr.Core.AirPlay.Remote;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Core.Playback;
using Lunalyr.Platform.AirPlay;

namespace Lunalyr.Platform.NowPlaying;

/// <summary>
/// One AirPlay connection as an <see cref="IMediaSession"/> (<see cref="MediaSourceApp.AirPlay"/>). Made by
/// <see cref="AirPlaySessionSource"/> when a sender connects and closed when it leaves; fed with every snapshot the
/// receiver raises.
/// </summary>
/// <remarks>
/// Thread-safe. Events are raised on the thread that applied the snapshot (a receiver thread), outside the lock:
/// <see cref="MediaPropertiesChanged"/> when the song or its artwork changes, <see cref="PlaybackInfoChanged"/> when it
/// starts or pauses, and <see cref="TimelinePropertiesChanged"/> on every change (a seek or a new progress included).
/// When a song starts playing (the receiver's <see cref="AirPlaySenderSnapshot.SongStartedAt"/>) the playback event is
/// what the Automatic ranking stamps as the start. Between events the song clock runs on by itself.
/// </remarks>
public sealed class AirPlayMediaSession : IMediaSession
{
    /// <summary>
    /// The controls a sender's remote control takes. Play and pause are sent as such (not the toggle), so a pause stays
    /// a pause even when Lunalyr's idea of the play state is a moment behind.
    /// </summary>
    public const MediaControls RemoteControls =
        MediaControls.Play | MediaControls.Pause | MediaControls.Next | MediaControls.Previous | MediaControls.Seek;

    private readonly IAirPlaySenderFeed _feed;
    private readonly TimeProvider _time;
    private readonly PlaybackGuard? _guard;
    private readonly Lock _gate = new();
    private AirPlaySenderSnapshot _snapshot = AirPlaySenderSnapshot.None;
    private long _artworkRevision;

    /// <param name="feed">The receiver (or a fake).</param>
    /// <param name="time">The wall clock for the timeline's <see cref="MediaTimeline.LastUpdatedTime"/>.</param>
    /// <param name="guard">Asked before every command (the app passes its process guard); null allows them.</param>
    public AirPlayMediaSession(IAirPlaySenderFeed feed, TimeProvider? time = null, PlaybackGuard? guard = null)
    {
        ArgumentNullException.ThrowIfNull(feed);
        _feed = feed;
        _time = time ?? TimeProvider.System;
        _guard = guard;
    }

    public string SourceAppUserModelId => MediaSourceApp.AirPlayAppId;

    public MediaSourceApp SourceApp => MediaSourceApp.AirPlay;

    /// <summary>The last snapshot taken in.</summary>
    public AirPlaySenderSnapshot Snapshot
    {
        get { lock (_gate) return _snapshot; }
    }

    public event EventHandler? MediaPropertiesChanged;

    public event EventHandler? PlaybackInfoChanged;

    public event EventHandler? TimelinePropertiesChanged;

    /// <summary>
    /// How many times the cover has changed (new bytes, or cleared) during this connection. AirPlay senders often send
    /// the cover after the song's title, and may change it while the song plays.
    /// </summary>
    public long ArtworkRevision
    {
        get { lock (_gate) return _artworkRevision; }
    }

    /// <summary>
    /// The cover changed (new bytes, or cleared) while the song stayed the same: whoever shows it reads it again. Raised
    /// after <see cref="MediaPropertiesChanged"/>, only for a cover-only change (a new song's cover is read with the song).
    /// GSMTC sessions have no such event: their covers are read on a track change, with retries.
    /// </summary>
    public event EventHandler? ArtworkChanged;

    /// <summary>Takes in what the receiver says now and raises the events for what changed.</summary>
    public void Apply(AirPlaySenderSnapshot snapshot)
    {
        ArgumentNullException.ThrowIfNull(snapshot);
        AirPlaySenderSnapshot old;
        bool artworkOnly;
        lock (_gate)
        {
            old = _snapshot;
            _snapshot = snapshot;
            var artwork = !SameBytes(old.Artwork, snapshot.Artwork);
            if (artwork) _artworkRevision++;
            artworkOnly = artwork && old.IsConnected && snapshot.IsConnected && old.Title == snapshot.Title
                          && old.Artist == snapshot.Artist && old.Album == snapshot.Album;
        }

        var song = old.IsConnected != snapshot.IsConnected || old.Title != snapshot.Title || old.Artist != snapshot.Artist
                   || old.Album != snapshot.Album || old.Duration != snapshot.Duration || !ReferenceEquals(old.Artwork, snapshot.Artwork);
        // The remote control arriving or going changes the enabled controls, which are re-read on this event.
        var playback = old.IsConnected != snapshot.IsConnected || old.IsPlaying != snapshot.IsPlaying
                       || old.SongStartedAt != snapshot.SongStartedAt || old.HasRemoteControl != snapshot.HasRemoteControl;
        if (song) MediaPropertiesChanged?.Invoke(this, EventArgs.Empty);
        if (artworkOnly) ArtworkChanged?.Invoke(this, EventArgs.Empty);
        if (playback) PlaybackInfoChanged?.Invoke(this, EventArgs.Empty);
        TimelinePropertiesChanged?.Invoke(this, EventArgs.Empty);
    }

    // The receiver hands over a new array for each cover it is sent, even the same picture again: only new bytes count.
    private static bool SameBytes(byte[]? a, byte[]? b) =>
        ReferenceEquals(a, b) || (a is not null && b is not null && a.AsSpan().SequenceEqual(b));

    public Task<MediaTrackInfo?> GetMediaPropertiesAsync(CancellationToken cancellationToken = default)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var s = Snapshot;
        if (!s.IsConnected) return Task.FromResult<MediaTrackInfo?>(null);
        var artist = s.Artist?.Trim() ?? "";
        return Task.FromResult<MediaTrackInfo?>(new MediaTrackInfo(s.Title?.Trim() ?? "", artist, s.Album?.Trim() ?? "", artist,
            HasThumbnail: s.Artwork is { Length: > 0 }, PlaybackType: MediaPlaybackType.Music));
    }

    public Task<Stream?> OpenThumbnailAsync(int maxBytes = 16 * 1024 * 1024, CancellationToken cancellationToken = default)
    {
        cancellationToken.ThrowIfCancellationRequested();
        var s = Snapshot;
        if (!s.IsConnected || s.Artwork is not { Length: > 0 } bytes || bytes.Length > maxBytes) return Task.FromResult<Stream?>(null);
        return Task.FromResult<Stream?>(new MemoryStream(bytes, writable: false));
    }

    /// <summary>
    /// Playing or paused, with <see cref="RemoteControls"/> enabled once the sender has given its remote control (none
    /// before); <see cref="MediaPlaybackInfo.Closed"/> once the sender has gone.
    /// </summary>
    public MediaPlaybackInfo GetPlaybackInfo()
    {
        var s = Snapshot;
        if (!s.IsConnected) return MediaPlaybackInfo.Closed;
        return new MediaPlaybackInfo(s.IsPlaying ? PlaybackStatus.Playing : PlaybackStatus.Paused,
            s.HasRemoteControl ? RemoteControls : MediaControls.None, 1.0, PlaybackType: MediaPlaybackType.Music);
    }

    /// <summary>
    /// Where the song is now (the receiver's live reading, stamped now), or null once the sender has gone or while it
    /// gives no position (no progress yet: a length alone would read as a position of 0).
    /// </summary>
    public MediaTimeline? GetTimeline()
    {
        if (!Snapshot.IsConnected) return null;
        var reading = _feed.ReadTimeline();
        if (reading.Elapsed is not { } elapsed) return null;
        var end = reading.Duration ?? TimeSpan.Zero;
        return new MediaTimeline(TimeSpan.Zero, end, elapsed, _time.GetUtcNow(), TimeSpan.Zero, end);
    }

    // ---- Commands: sent to the sender's remote control, only from the UI or Karaoke's song-end pause ----

    public Task<bool> TryPlayAsync() => SendAsync(DacpCommand.Play);

    public Task<bool> TryPauseAsync() => SendAsync(DacpCommand.Pause);

    public Task<bool> TryTogglePlayPauseAsync() => SendAsync(DacpCommand.PlayPause);

    public Task<bool> TrySkipNextAsync() => SendAsync(DacpCommand.NextItem);

    public Task<bool> TrySkipPreviousAsync() => SendAsync(DacpCommand.PreviousItem);

    public Task<bool> TryChangePlaybackPositionAsync(TimeSpan position) => SendAsync(DacpCommand.SeekTo(position));

    // The guard first, whatever else is true; then only a connected sender that gave its remote control is sent anything.
    private async Task<bool> SendAsync(DacpCommand command)
    {
        if (_guard is not null && !_guard.TryAllow(command.Name, SourceAppUserModelId)) return false;
        if (!Snapshot.HasRemoteControl) return false;
        try
        {
            return await _feed.SendRemoteCommandAsync(command).ConfigureAwait(false);
        }
        catch (Exception e) when (e is not OutOfMemoryException)
        {
            return false;
        }
    }

    // ---- Never sent: AirPlay's remote control has no rate, and shuffle and repeat are the phone's ----

    public Task<bool> TryChangePlaybackRateAsync(double rate) => Task.FromResult(false);

    public Task<bool> TryChangeShuffleActiveAsync(bool active) => Task.FromResult(false);

    public Task<bool> TryChangeRepeatModeAsync(MediaRepeatMode mode) => Task.FromResult(false);
}
