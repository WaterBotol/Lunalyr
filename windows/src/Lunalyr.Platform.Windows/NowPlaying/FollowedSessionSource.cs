using Lunalyr.Core.NowPlaying;

namespace Lunalyr.Platform.NowPlaying;

/// <summary>
/// The sessions Lunalyr may follow under the player choice (<see cref="PlayerChoice"/>, Settings › Music players ›
/// Player). Automatic offers every session and follows the one <see cref="NowPlayingRanking"/> picks (the Mac's System
/// Now Playing rules, Test Build 179): only sessions that count as a song (<see cref="NowPlayingFilter"/>), playing before
/// paused, the most recently started (or, paused, the most recently active) first, then Apple Music or Spotify, then the
/// one Windows calls current. With one player chosen, only that player's sessions, and of those the one Windows calls
/// current, else the first Windows lists; the others are never handed on, watched or read: only their app id is looked
/// at, to tell them apart.
/// </summary>
/// <remarks>
/// Thread-safe. Events from the inner source are passed on; a new choice raises both events. Under Automatic every
/// session is watched (its playback, timeline and track read, never a command), and a change in any of them that moves
/// the pick raises <see cref="CurrentSessionChanged"/>. The ranking lives here rather than in
/// <see cref="GsmtcMediaSessionSource"/> so that it runs only under Automatic: a chosen player's rivals stay unread.
/// </remarks>
public sealed class FollowedSessionSource : IMediaSessionSource
{
    private readonly IMediaSessionSource _inner;
    private readonly bool _ownsInner;
    private readonly Action<string>? _log;
    private readonly TimeProvider _time;
    private readonly Lock _gate = new();
    private readonly CancellationTokenSource _disposeCts = new();
    private readonly List<SessionWatch> _watches = [];
    private IMediaSession? _pick;
    private bool _disposed;
    private volatile string _choice;

    /// <param name="inner">Windows' sessions (GSMTC, or a fake in tests).</param>
    /// <param name="choice">The player choice; Automatic for null or anything unknown.</param>
    /// <param name="ownsInner">Whether disposing this disposes <paramref name="inner"/>.</param>
    /// <param name="log">Where the choice and the pick are reported.</param>
    /// <param name="time">The clock that times when sessions start (the system's when null).</param>
    public FollowedSessionSource(IMediaSessionSource inner, string? choice = null, bool ownsInner = false, Action<string>? log = null,
        TimeProvider? time = null)
    {
        ArgumentNullException.ThrowIfNull(inner);
        _inner = inner;
        _ownsInner = ownsInner;
        _log = log;
        _time = time ?? TimeProvider.System;
        _choice = PlayerChoice.Normalize(choice);
        _inner.SessionsChanged += OnSessionsChanged;
        _inner.CurrentSessionChanged += OnCurrentSessionChanged;
        if (PlayerChoice.IsAutomatic(_choice)) Rewatch();
    }

    /// <summary>The player followed (normalised; Automatic for anything unknown).</summary>
    public string Choice => _choice;

    public event EventHandler? SessionsChanged;

    public event EventHandler? CurrentSessionChanged;

    /// <summary>The sessions of the player chosen (every session for Automatic), in Windows' order.</summary>
    public IReadOnlyList<IMediaSession> Sessions
    {
        get
        {
            var choice = _choice;
            var all = _inner.Sessions;
            return PlayerChoice.IsAutomatic(choice) ? all : [.. all.Where(session => PlayerChoice.Follows(choice, session.SourceApp))];
        }
    }

    /// <summary>
    /// Automatic: the session the ranking picks, or none when no session counts as a song. A chosen player: Windows'
    /// current session when it is that player's, else that player's first session, else none (the chosen player isn't
    /// sharing anything).
    /// </summary>
    public IMediaSession? CurrentSession
    {
        get
        {
            var choice = _choice;
            if (PlayerChoice.IsAutomatic(choice))
            {
                lock (_gate) return _pick;
            }

            var current = _inner.CurrentSession;
            if (current is not null && PlayerChoice.Follows(choice, current.SourceApp)) return current;
            foreach (var session in _inner.Sessions)
                if (PlayerChoice.Follows(choice, session.SourceApp)) return session;
            return null;
        }
    }

    /// <summary>Follows <paramref name="choice"/> from now on; the monitor moves to that player's session at once.</summary>
    public void SetChoice(string? choice)
    {
        var normalized = PlayerChoice.Normalize(choice);
        if (normalized == _choice) return;
        _choice = normalized;
        // A chosen player's rivals are let go before anything else happens, so none is read again.
        if (PlayerChoice.IsAutomatic(normalized)) Rewatch();
        else Unwatch();
        _log?.Invoke($"Now playing: following {(PlayerChoice.IsAutomatic(normalized) ? "the player playing music (Automatic)" : $"{PlayerChoice.Title(normalized)} only")}.");
        SessionsChanged?.Invoke(this, EventArgs.Empty);
        CurrentSessionChanged?.Invoke(this, EventArgs.Empty);
    }

    private void OnSessionsChanged(object? sender, EventArgs e)
    {
        var moved = PlayerChoice.IsAutomatic(_choice) && Rewatch();
        SessionsChanged?.Invoke(this, e);
        if (moved) CurrentSessionChanged?.Invoke(this, e);
    }

    private void OnCurrentSessionChanged(object? sender, EventArgs e)
    {
        // Under Automatic, Windows' current session only breaks a tie: passed on when it moves the pick.
        if (!PlayerChoice.IsAutomatic(_choice) || Recompute()) CurrentSessionChanged?.Invoke(this, e);
    }

    // ---- Automatic: watching every session ----

    // Brings the watched sessions in line with Windows' list (new ones watched, gone ones let go) and picks again.
    // True when the pick moved.
    private bool Rewatch()
    {
        IReadOnlyList<IMediaSession> sessions;
        try
        {
            sessions = _inner.Sessions;
        }
        catch (Exception ex)
        {
            _log?.Invoke($"Now playing: couldn't list the sessions: {ex.Message}");
            return false;
        }

        var added = new List<SessionWatch>();
        List<SessionWatch> removed;
        lock (_gate)
        {
            if (_disposed || !PlayerChoice.IsAutomatic(_choice)) return false;
            var next = new List<SessionWatch>(sessions.Count);
            foreach (var session in sessions)
            {
                if (session is null || next.Any(w => ReferenceEquals(w.Session, session))) continue;
                var watch = _watches.FirstOrDefault(w => ReferenceEquals(w.Session, session));
                if (watch is null)
                {
                    watch = new SessionWatch(this, session);
                    added.Add(watch);
                }

                next.Add(watch);
            }

            removed = [.. _watches.Where(w => !next.Contains(w))];
            _watches.Clear();
            _watches.AddRange(next);
        }

        foreach (var watch in removed) watch.Detach();
        // Subscribed before the first reads, so no change falls in between. Sessions first seen together are seen at one
        // instant, so none of them started later than the others: a tie, which Apple Music or Spotify, then Windows'
        // current session, wins (at start-up, or on going back to Automatic).
        var seen = _time.GetUtcNow();
        foreach (var watch in added)
        {
            watch.Attach();
            Observe(watch, recompute: false, at: seen);
        }

        // Then their songs (a read may finish at once, and picks again: by then every new session is known).
        foreach (var watch in added) _ = ReadTrackAsync(watch);

        return Recompute();
    }

    private void Unwatch()
    {
        List<SessionWatch> watches;
        lock (_gate)
        {
            watches = [.. _watches];
            _watches.Clear();
            _pick = null;
        }

        foreach (var watch in watches) watch.Detach();
    }

    // Reads a watched session's playback and timeline and notes when it started (now, unless given); picks again unless
    // told not to.
    private void Observe(SessionWatch watch, bool recompute = true, DateTimeOffset? at = null)
    {
        MediaPlaybackInfo playback;
        TimeSpan? length;
        try
        {
            playback = watch.Session.GetPlaybackInfo();
            length = watch.Session.GetTimeline()?.Duration;
        }
        catch (Exception ex)
        {
            _log?.Invoke($"Now playing: couldn't read {watch.Session.SourceAppUserModelId}: {ex.Message}");
            return;
        }

        var now = at ?? _time.GetUtcNow();
        lock (_gate)
        {
            if (!watch.IsWatched || !_watches.Contains(watch)) return;
            // A length reading 0 for a moment at a song change doesn't take the session out: the last one known stands.
            if (length is { } l && l > TimeSpan.Zero) watch.Length = l;
            var key = watch.Track?.TrackKey;
            watch.Activity = watch.Activity is { } activity
                ? activity.Observe(key, playback.IsPlaying, now)
                : NowPlayingActivity.First(key, playback.IsPlaying, now);
        }

        if (recompute && Recompute()) CurrentSessionChanged?.Invoke(this, EventArgs.Empty);
    }

    private async Task ReadTrackAsync(SessionWatch watch)
    {
        long request;
        lock (_gate)
        {
            if (!watch.IsWatched) return;
            request = ++watch.Request;
        }

        MediaTrackInfo? info;
        try
        {
            info = await watch.Session.GetMediaPropertiesAsync(_disposeCts.Token).ConfigureAwait(false);
        }
        catch (OperationCanceledException)
        {
            return;
        }
        catch (Exception ex)
        {
            _log?.Invoke($"Now playing: couldn't read the track from {watch.Session.SourceAppUserModelId}: {ex.Message}");
            return;
        }

        lock (_gate)
        {
            if (!watch.IsWatched || request != watch.Request) return;
            // Players report an empty title for a moment between songs: the last song known stands until the next.
            if (info is null || info.IsEmpty) return;
            watch.Track = info;
        }

        Observe(watch);
    }

    // Picks the session to follow from what is known of each. True when the pick moved.
    private bool Recompute()
    {
        IMediaSession? current;
        try
        {
            current = _inner.CurrentSession;
        }
        catch (Exception)
        {
            current = null;
        }

        IMediaSession? pick;
        lock (_gate)
        {
            if (_disposed || !PlayerChoice.IsAutomatic(_choice)) return false;
            var candidates = new NowPlayingCandidate[_watches.Count];
            for (var i = 0; i < _watches.Count; i++)
            {
                var w = _watches[i];
                var activity = w.Activity ?? NowPlayingActivity.First(w.Track?.TrackKey, false, DateTimeOffset.MinValue);
                candidates[i] = new NowPlayingCandidate(w.Session.SourceApp, NowPlayingFilter.Counts(w.Session.SourceApp, w.Track, w.Length),
                    activity, ReferenceEquals(w.Session, current));
            }

            var index = NowPlayingRanking.Choose(candidates);
            pick = index >= 0 ? _watches[index].Session : null;
            if (ReferenceEquals(pick, _pick)) return false;
            _pick = pick;
        }

        _log?.Invoke(pick is null ? "Now playing: no player is playing a song." : $"Now playing: {pick.SourceAppUserModelId} picked (Automatic).");
        return true;
    }

    public void Dispose()
    {
        lock (_gate)
        {
            if (_disposed) return;
            _disposed = true;
        }

        _inner.SessionsChanged -= OnSessionsChanged;
        _inner.CurrentSessionChanged -= OnCurrentSessionChanged;
        Unwatch();
        _disposeCts.Cancel();
        _disposeCts.Dispose();
        if (_ownsInner) _inner.Dispose();
    }

    /// <summary>What Automatic knows of one session: its last song, its last length, and when it started.</summary>
    private sealed class SessionWatch(FollowedSessionSource owner, IMediaSession session)
    {
        private volatile bool _watched;

        public IMediaSession Session { get; } = session;

        /// <summary>The last song read (never an empty one).</summary>
        public MediaTrackInfo? Track { get; set; }

        /// <summary>The last length over zero read.</summary>
        public TimeSpan? Length { get; set; }

        public NowPlayingActivity? Activity { get; set; }

        /// <summary>The latest track read, so an older one finishing late is dropped.</summary>
        public long Request { get; set; }

        public bool IsWatched => _watched;

        public void Attach()
        {
            Session.MediaPropertiesChanged += OnMediaPropertiesChanged;
            Session.PlaybackInfoChanged += OnPlaybackChanged;
            Session.TimelinePropertiesChanged += OnPlaybackChanged;
            _watched = true;
        }

        public void Detach()
        {
            _watched = false;
            Session.MediaPropertiesChanged -= OnMediaPropertiesChanged;
            Session.PlaybackInfoChanged -= OnPlaybackChanged;
            Session.TimelinePropertiesChanged -= OnPlaybackChanged;
        }

        private void OnMediaPropertiesChanged(object? sender, EventArgs e) => _ = owner.ReadTrackAsync(this);

        private void OnPlaybackChanged(object? sender, EventArgs e) => owner.Observe(this);
    }
}
