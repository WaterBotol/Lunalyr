using Lunalyr.Core.Playback;
using Lunalyr.Platform.AirPlay;

namespace Lunalyr.Platform.NowPlaying;

/// <summary>
/// Windows' media sessions plus the AirPlay receiver's: an <see cref="AirPlayMediaSession"/> listed after every GSMTC
/// session while a sender is connected (so on a tie a player wins, as the Mac's do over its system source), and gone
/// when it leaves. Each connection is a new session object. Windows' current session stays the inner source's.
/// </summary>
/// <remarks>
/// Thread-safe. The inner source's events are passed on; a sender arriving or leaving raises
/// <see cref="SessionsChanged"/> after the list has changed (and, leaving, after the old session has said it is closed).
/// Nothing here starts the receiver or sends it anything: it only listens. The sessions it makes send the sender commands
/// only when their Try… methods are called.
/// </remarks>
public sealed class AirPlaySessionSource : IMediaSessionSource
{
    private readonly IMediaSessionSource _inner;
    private readonly IAirPlaySenderFeed _feed;
    private readonly TimeProvider _time;
    private readonly PlaybackGuard? _guard;
    private readonly bool _ownsInner;
    private readonly Lock _gate = new();
    private AirPlayMediaSession? _session;
    private bool _disposed;

    /// <param name="inner">Windows' sessions (GSMTC, or a fake in tests).</param>
    /// <param name="feed">The receiver (or a fake).</param>
    /// <param name="time">The wall clock for the AirPlay timeline.</param>
    /// <param name="ownsInner">Whether disposing this disposes <paramref name="inner"/>.</param>
    /// <param name="guard">Asked before every command the AirPlay session sends (the app's process guard).</param>
    public AirPlaySessionSource(IMediaSessionSource inner, IAirPlaySenderFeed feed, TimeProvider? time = null, bool ownsInner = false,
        PlaybackGuard? guard = null)
    {
        ArgumentNullException.ThrowIfNull(inner);
        ArgumentNullException.ThrowIfNull(feed);
        _inner = inner;
        _feed = feed;
        _time = time ?? TimeProvider.System;
        _ownsInner = ownsInner;
        _guard = guard;
        _inner.SessionsChanged += OnInnerSessionsChanged;
        _inner.CurrentSessionChanged += OnInnerCurrentChanged;
        _feed.Changed += OnSenderChanged;
        if (_feed.Current is { IsConnected: true } connected)
        {
            _session = new AirPlayMediaSession(_feed, _time, _guard);
            _session.Apply(connected);
        }
    }

    /// <summary>The AirPlay session while a sender is connected, else null.</summary>
    public AirPlayMediaSession? AirPlaySession
    {
        get { lock (_gate) return _session; }
    }

    public event EventHandler? SessionsChanged;

    public event EventHandler? CurrentSessionChanged;

    /// <summary>Windows' sessions, then the AirPlay one while a sender is connected.</summary>
    public IReadOnlyList<IMediaSession> Sessions
    {
        get
        {
            var inner = _inner.Sessions;
            var airPlay = AirPlaySession;
            return airPlay is null ? inner : [.. inner, airPlay];
        }
    }

    /// <summary>The session Windows calls current (never the AirPlay one: Windows doesn't know it).</summary>
    public IMediaSession? CurrentSession => _inner.CurrentSession;

    private void OnSenderChanged(AirPlaySenderSnapshot snapshot)
    {
        AirPlayMediaSession? current;
        AirPlayMediaSession? left = null;
        var arrived = false;
        // A new sender's session takes in its first snapshot before it is listed (nobody watches it yet), so the first
        // reads find the song.
        var fresh = snapshot.IsConnected && AirPlaySession is null ? new AirPlayMediaSession(_feed, _time, _guard) : null;
        fresh?.Apply(snapshot);
        lock (_gate)
        {
            if (_disposed) return;
            if (snapshot.IsConnected && _session is null && fresh is not null)
            {
                _session = fresh;
                arrived = true;
            }
            else if (!snapshot.IsConnected && _session is not null)
            {
                left = _session;
                _session = null;
            }
            current = _session;
        }

        if (left is not null)
        {
            left.Apply(AirPlaySenderSnapshot.None);
            SessionsChanged?.Invoke(this, EventArgs.Empty);
        }
        else if (arrived)
        {
            SessionsChanged?.Invoke(this, EventArgs.Empty);
        }
        else
        {
            current?.Apply(snapshot);
        }
    }

    private void OnInnerSessionsChanged(object? sender, EventArgs e) => SessionsChanged?.Invoke(this, e);

    private void OnInnerCurrentChanged(object? sender, EventArgs e) => CurrentSessionChanged?.Invoke(this, e);

    public void Dispose()
    {
        lock (_gate)
        {
            if (_disposed) return;
            _disposed = true;
            _session = null;
        }

        _feed.Changed -= OnSenderChanged;
        _inner.SessionsChanged -= OnInnerSessionsChanged;
        _inner.CurrentSessionChanged -= OnInnerCurrentChanged;
        if (_ownsInner) _inner.Dispose();
    }
}
