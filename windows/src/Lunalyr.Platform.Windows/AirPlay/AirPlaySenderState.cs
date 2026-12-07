// What Now Playing needs to know about the sender casting to us, folded from the receiver's events: who it is, the
// track (DMAP), its artwork, play state, volume, the timeline (from progress and our own output's RTP position) and when
// the current song started playing. A new song is a new stream, a DMAP change of title/artist/album/persistent id, or a
// progress whose start moved while it reads at the song's beginning (a repeat). Metadata is applied when it arrives;
// its RTP-Info time is not waited for. Realtime audio plays as it comes, so RECORD on a realtime stream counts as
// playing until an anchor says otherwise. The sender's remote control (DACP-ID and Active-Remote) is kept until it
// leaves.

using Lunalyr.Core.AirPlay;
using Lunalyr.Core.AirPlay.Metadata;
using Lunalyr.Core.AirPlay.Remote;
using Lunalyr.Core.AirPlay.Timeline;

namespace Lunalyr.Platform.AirPlay;

/// <summary>The sender casting to the receiver right now.</summary>
/// <param name="IsConnected">A sender holds the receiver.</param>
/// <param name="SenderName">Its name ("Sam's iPhone"), when it gave one.</param>
/// <param name="SenderModel">Its model ("iPhone17,1").</param>
/// <param name="Title">The track title.</param>
/// <param name="Artist">The track artist.</param>
/// <param name="Album">The album.</param>
/// <param name="Duration">The track length (progress first, then DMAP).</param>
/// <param name="Artwork">Cover art bytes, or null.</param>
/// <param name="ArtworkContentType">"image/jpeg" or "image/png", with <paramref name="Artwork"/>.</param>
/// <param name="IsPlaying">Anchored at rate 1 and not flushed since.</param>
/// <param name="Timeline">The position when this snapshot was taken.</param>
/// <param name="VolumeDecibels">The sender's volume: 0 full, -144 mute.</param>
/// <param name="SongStartedAt">When the current song first played, or null before it has.</param>
/// <param name="RemoteControl">The sender's remote control (DACP), once it has sent its DACP-ID and Active-Remote; its
/// ToString never shows Active-Remote.</param>
public sealed record AirPlaySenderSnapshot(
    bool IsConnected,
    string? SenderName,
    string? SenderModel,
    string? Title,
    string? Artist,
    string? Album,
    TimeSpan? Duration,
    byte[]? Artwork,
    string? ArtworkContentType,
    bool IsPlaying,
    AirPlayTimelineReading Timeline,
    double VolumeDecibels,
    DateTimeOffset? SongStartedAt,
    DacpRemote? RemoteControl = null)
{
    /// <summary>Lunalyr can send the sender play, pause, skip and seek (it gave its remote control).</summary>
    public bool HasRemoteControl => IsConnected && RemoteControl is not null;

    /// <summary>Nobody connected.</summary>
    public static AirPlaySenderSnapshot None { get; } =
        new(false, null, null, null, null, null, null, null, null, false, default, AirPlayReceiverOptions.DefaultInitialVolume, null);
}

/// <summary>Folds receiver events into a snapshot. Not thread-safe.</summary>
internal sealed class AirPlaySenderState(TimeProvider time)
{
    private static readonly TimeSpan RepeatWindow = TimeSpan.FromSeconds(2);

    // A progress line that came just before the new song's metadata belongs to that song.
    private static readonly TimeSpan ProgressCarry = TimeSpan.FromSeconds(3);

    private readonly AirPlayPlaybackClock _clock = new();
    private bool _connected;
    private string? _senderName;
    private string? _senderModel;
    private DmapTrackInfo? _track;
    private RtpProgress? _progress;
    private AirPlayArtwork? _artwork;
    private double _volume = AirPlayReceiverOptions.DefaultInitialVolume;
    private AirPlayStreamType? _streamType;
    private bool _songPending = true;
    private DateTimeOffset? _songStartedAt;
    private int _song;
    private bool _songHasProgress;
    private bool _noProgressSaid;
    private DateTimeOffset? _lastProgressAt;
    private DacpRemote? _remote;

    public bool IsConnected => _connected;

    /// <summary>Counts songs (each new song, stream or repeat): what the "no progress" check is about.</summary>
    public int Song => _song;

    /// <summary>A progress line (start/current/end) has come for the song playing.</summary>
    public bool SongHasProgress => _songHasProgress;

    /// <summary>The song's DMAP title and artist, when they came.</summary>
    public DmapTrackInfo? Track => _track;

    /// <summary>When the song playing started, or null.</summary>
    public DateTimeOffset? SongStartedAt => _songStartedAt;

    /// <summary>The connected sender's remote control, or null.</summary>
    public DacpRemote? RemoteControl => _connected ? _remote : null;

    /// <summary>
    /// True once per song when it has played <paramref name="after"/> with its metadata but no progress line (the
    /// "sound but no lyrics" case: no position to follow). Later calls for the same song answer false.
    /// </summary>
    public bool NoProgressDue(DateTimeOffset now, TimeSpan after)
    {
        if (!_connected || _track is null || _songHasProgress || _noProgressSaid || _songStartedAt is not { } started) return false;
        if (now - started < after) return false;
        _noProgressSaid = true;
        return true;
    }

    /// <summary>When <see cref="NoProgressDue"/> could next be true for this song, or null when it can't.</summary>
    public DateTimeOffset? NoProgressCheckAt(TimeSpan after) =>
        _connected && _track is not null && !_songHasProgress && !_noProgressSaid && _songStartedAt is { } started ? started + after : null;

    /// <summary>Applies one event; true when the snapshot changed.</summary>
    public bool Apply(AirPlayReceiverEvent receiverEvent)
    {
        switch (receiverEvent)
        {
            case AirPlaySenderConnected connected:
                _connected = true;
                _senderName = connected.Name ?? _senderName;
                _senderModel = connected.Model ?? _senderModel;
                return true;
            case AirPlayStreamStarted started:
                _connected = true;
                _clock.StartStream(started.Stream.SampleRate);
                _clock.SetDuration(_track?.DurationMilliseconds);
                _progress = null;
                _streamType = started.Stream.Type;
                NewSong();
                return true;
            case AirPlayRecordStarted when _streamType == AirPlayStreamType.Realtime:
                _clock.Anchor(1, 0);
                StartSongIfPlaying();
                return true;
            case AirPlayRateAnchored anchor:
                _clock.Anchor(anchor.Rate, anchor.RtpTime);
                StartSongIfPlaying();
                return true;
            case AirPlayFlushRequested { Flush.IsDeferred: false }:
                _clock.FlushImmediate();
                return true;
            case AirPlayVolumeChanged volume:
                if (volume.Decibels == _volume) return false;
                _volume = volume.Decibels;
                return true;
            case AirPlayMetadataChanged metadata:
                if (_track is not { } previous || !SameSong(previous, metadata.Track)) NewSong();
                _track = metadata.Track;
                _clock.SetDuration(metadata.Track.DurationMilliseconds);
                StartSongIfPlaying();
                return true;
            case AirPlayArtworkChanged artwork:
                _artwork = artwork.Artwork.IsCleared ? null : artwork.Artwork;
                return true;
            case AirPlayProgressChanged progress:
                var p = progress.Progress;
                if (_progress is { } before && before.Start != p.Start && AtSongStart(p)) NewSong();
                _progress = p;
                _songHasProgress = true;
                _lastProgressAt = time.GetUtcNow();
                _clock.SetProgress(p);
                StartSongIfPlaying();
                return true;
            case AirPlayRemoteControlChanged remote:
                if (remote.Remote.Equals(_remote)) return false;
                _remote = remote.Remote;
                return true;
            case AirPlayTornDown { WholeConnection: true }:
                Reset();
                return true;
            case AirPlayTornDown:
                _streamType = null;
                _clock.StartStream(_clock.SampleRate);
                _clock.SetDuration(_track?.DurationMilliseconds);
                _progress = null;
                return true;
            default:
                return false;
        }
    }

    /// <summary>Forgets the sender.</summary>
    public void Reset()
    {
        _connected = false;
        _senderName = null;
        _senderModel = null;
        _track = null;
        _progress = null;
        _artwork = null;
        _volume = AirPlayReceiverOptions.DefaultInitialVolume;
        _clock.StartStream(AirPlayPlaybackClock.DefaultSampleRate);
        _songPending = true;
        _songStartedAt = null;
        _streamType = null;
        _song++;
        _songHasProgress = false;
        _noProgressSaid = false;
        _lastProgressAt = null;
        _remote = null;
    }

    /// <summary>Where the song is, given the RTP timestamp leaving the speakers.</summary>
    public AirPlayTimelineReading ReadTimeline(uint? rtpNowPlaying) =>
        _connected ? _clock.Read(rtpNowPlaying) : default;

    public AirPlaySenderSnapshot Snapshot(uint? rtpNowPlaying)
    {
        if (!_connected) return AirPlaySenderSnapshot.None;
        var timeline = _clock.Read(rtpNowPlaying);
        return new AirPlaySenderSnapshot(true, _senderName, _senderModel, _track?.Title, _track?.Artist, _track?.Album,
            timeline.Duration ?? _track?.Duration, _artwork?.Bytes, _artwork?.ContentType, _clock.IsRunning, timeline, _volume,
            _songStartedAt, _remote);
    }

    private void NewSong()
    {
        _songPending = true;
        _songStartedAt = null;
        _song++;
        _songHasProgress = _lastProgressAt is { } at && time.GetUtcNow() - at < ProgressCarry;
        _noProgressSaid = false;
    }

    private void StartSongIfPlaying()
    {
        if (!_songPending || !_clock.IsRunning) return;
        _songPending = false;
        _songStartedAt = time.GetUtcNow();
    }

    private bool AtSongStart(RtpProgress progress) =>
        unchecked(progress.Current - progress.Start) <= RepeatWindow.TotalSeconds * _clock.SampleRate;

    private static bool SameSong(DmapTrackInfo a, DmapTrackInfo b) =>
        a.PersistentId is { } id && b.PersistentId is { } other
            ? id == other
            : a.Title == b.Title && a.Artist == b.Artist && a.Album == b.Album;
}
