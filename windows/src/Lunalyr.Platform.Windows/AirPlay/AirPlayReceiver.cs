// The AirPlay 2 receiver as the app sees it: Start opens the RTSP port and publishes the Bonjour services (nothing else
// does), Stop withdraws and closes everything, and Current/Changed say what the casting sender is playing. The
// identity is kept in <data folder>\AirPlay\identity.json. Sockets, Bonjour and audio come from factories, real by
// default, so tests run the whole receiver silently and offline. SendRemoteCommandAsync sends the casting sender a
// remote-control command (DACP); only the AirPlay media session's Try… methods call it.

using Lunalyr.Core.AirPlay;
using Lunalyr.Core.AirPlay.Advertising;
using Lunalyr.Core.AirPlay.Remote;
using Lunalyr.Core.AirPlay.Timeline;
using Lunalyr.Core.Logging;

namespace Lunalyr.Platform.AirPlay;

/// <summary>Where the receiver's parts come from. Null members use the real ones.</summary>
public sealed record AirPlayReceiverParts
{
    /// <summary>Bonjour publication (default: Windows' DNS-SD responder).</summary>
    public Func<IServiceAdvertiser>? Advertiser { get; init; }

    /// <summary>Sockets (default: <see cref="SocketAirPlayTransport"/>).</summary>
    public Func<IAirPlayTransport>? Transport { get; init; }

    /// <summary>One audio output per stream (default: <see cref="AudioGraphAirPlayOutput"/>).</summary>
    public Func<IAirPlayAudioOutput>? AudioOutput { get; init; }

    /// <summary>Pairing and identity randomness (default: the system CSPRNG).</summary>
    public IAirPlayRandom? Random { get; init; }

    /// <summary>The clock for <see cref="AirPlaySenderSnapshot.SongStartedAt"/> (default: system time).</summary>
    public TimeProvider? Time { get; init; }

    /// <summary>The mDNS host name (default: <see cref="AirPlayBonjour.LocalHostName"/>).</summary>
    public string? HostName { get; init; }

    /// <summary>Finds a sender's remote-control service (default: Windows' DNS-SD).</summary>
    public Func<IDacpServiceResolver>? DacpResolver { get; init; }

    /// <summary>Sends remote-control commands (default: <see cref="HttpDacpClient"/>).</summary>
    public Func<IDacpHttpClient>? DacpHttp { get; init; }
}

/// <summary>What the casting sender plays, as Now Playing reads it (<see cref="AirPlayReceiver"/>, or a fake in tests).</summary>
public interface IAirPlaySenderFeed
{
    /// <inheritdoc cref="AirPlayReceiver.Current"/>
    AirPlaySenderSnapshot Current { get; }

    /// <inheritdoc cref="AirPlayReceiver.Changed"/>
    event Action<AirPlaySenderSnapshot>? Changed;

    /// <inheritdoc cref="AirPlayReceiver.ReadTimeline"/>
    AirPlayTimelineReading ReadTimeline();

    /// <inheritdoc cref="AirPlayReceiver.SendRemoteCommandAsync"/>
    Task<bool> SendRemoteCommandAsync(DacpCommand command);
}

/// <summary>The receiver as the app switches it (<see cref="AirPlayReceiver"/>, or a fake in tests).</summary>
public interface IAirPlayReceiver : IAirPlaySenderFeed, IDisposable
{
    /// <inheritdoc cref="AirPlayReceiver.IsRunning"/>
    bool IsRunning { get; }

    /// <inheritdoc cref="AirPlayReceiver.LastStartError"/>
    string? LastStartError { get; }

    /// <inheritdoc cref="AirPlayReceiver.Start"/>
    bool Start();

    /// <inheritdoc cref="AirPlayReceiver.Stop"/>
    void Stop();
}

/// <summary>The built-in AirPlay 2 audio receiver. Thread-safe.</summary>
public sealed class AirPlayReceiver : IAirPlayReceiver
{
    public const string DefaultName = "Lunalyr";

    private readonly string _dataFolder;
    private readonly string _appVersion;
    private readonly Logger _logger;
    private readonly AirPlayReceiverParts _parts;
    private readonly TimeProvider _time;
    private readonly Lock _gate = new();
    private readonly AirPlaySenderState _state;
    private AirPlayReceiverServer? _server;
    private AirPlayBonjour? _bonjour;
    private IServiceAdvertiser? _advertiser;
    private DacpRemoteControl? _remote;
    private ITimer? _progressCheck;
    private int _progressCheckSong = -1;
    private bool _disposed;

    /// <summary>How long a song plays with metadata but no progress before the log says so ("sound but no lyrics").</summary>
    public static readonly TimeSpan NoProgressWarning = TimeSpan.FromSeconds(10);

    /// <param name="dataFolder">The app's data folder; the identity lives in its AirPlay subfolder.</param>
    /// <param name="appVersion">Advertised as fv.</param>
    /// <param name="logger">Where problems go (category player).</param>
    /// <param name="displayName">The name senders list.</param>
    /// <param name="parts">Replacements for the real sockets, Bonjour and audio (tests).</param>
    public AirPlayReceiver(string dataFolder, string appVersion, Logger? logger = null, string displayName = DefaultName,
        AirPlayReceiverParts? parts = null)
    {
        _dataFolder = dataFolder ?? throw new ArgumentNullException(nameof(dataFolder));
        _appVersion = appVersion ?? throw new ArgumentNullException(nameof(appVersion));
        if (string.IsNullOrWhiteSpace(displayName)) throw new ArgumentException("The receiver needs a name.", nameof(displayName));
        DisplayName = displayName;
        _logger = logger ?? Logger.Null;
        _parts = parts ?? new AirPlayReceiverParts();
        _time = _parts.Time ?? TimeProvider.System;
        _state = new AirPlaySenderState(_time);
    }

    public string DisplayName { get; }

    /// <summary>True between a successful <see cref="Start"/> and <see cref="Stop"/>.</summary>
    public bool IsRunning
    {
        get
        {
            lock (_gate) return _server is not null;
        }
    }

    /// <summary>The RTSP port while running.</summary>
    public int? Port
    {
        get
        {
            lock (_gate) return _server?.Port;
        }
    }

    /// <summary>Why the last <see cref="Start"/> failed (the exception's message), or null after one that worked.</summary>
    public string? LastStartError { get; private set; }

    /// <summary>The kept identity, once started.</summary>
    public AirPlayIdentity? Identity { get; private set; }

    /// <summary>What the sender is playing now, with the timeline read at this moment.</summary>
    public AirPlaySenderSnapshot Current
    {
        get
        {
            AirPlayReceiverServer? server;
            lock (_gate) server = _server;
            var rtp = server?.RtpNowPlaying;
            lock (_gate) return _state.Snapshot(rtp);
        }
    }

    /// <summary>Raised (outside any lock, on a receiver thread) when the sender, track, artwork, play state or volume changes,
    /// or the sender leaves. The timeline moves without it: read <see cref="ReadTimeline"/> to follow it.</summary>
    public event Action<AirPlaySenderSnapshot>? Changed;

    /// <summary>Where the cast song is now.</summary>
    public AirPlayTimelineReading ReadTimeline()
    {
        AirPlayReceiverServer? server;
        lock (_gate) server = _server;
        var rtp = server?.RtpNowPlaying;
        lock (_gate) return _state.ReadTimeline(rtp);
    }

    /// <summary>
    /// Sends the casting sender <paramref name="command"/> through its remote control (DACP). True when it took it; false
    /// when the receiver isn't running, no sender gave its remote control, or it didn't answer in time. It controls the
    /// owner's phone: call it only in direct response to the user (a click, a key) or Karaoke's pause at a song's end.
    /// </summary>
    public Task<bool> SendRemoteCommandAsync(DacpCommand command)
    {
        DacpRemoteControl? remote;
        lock (_gate) remote = _remote;
        if (remote is null) return Task.FromResult(false);
        return remote.SendAsync(command);
    }

    /// <summary>
    /// Opens the RTSP port (7000, or any free port) and publishes the receiver. True when it is running (or already
    /// was); false when it could not start (logged).
    /// </summary>
    public bool Start()
    {
        lock (_gate)
        {
            ObjectDisposedException.ThrowIf(_disposed, this);
            if (_server is not null) return true;
        }
        AirPlayReceiverServer? server = null;
        IServiceAdvertiser? advertiser = null;
        AirPlayBonjour? bonjour = null;
        try
        {
            var identity = AirPlayIdentityStore.LoadOrCreate(_dataFolder, _parts.Random, _logger);
            var options = new AirPlayReceiverOptions(DisplayName, identity, _appVersion);
            var transport = _parts.Transport?.Invoke() ?? new SocketAirPlayTransport();
            var outputs = _parts.AudioOutput ?? (() => new AudioGraphAirPlayOutput(_logger));
            server = new AirPlayReceiverServer(options, transport, outputs, _logger, _parts.Random);
            server.EventReceived += OnEvent;
            server.ReceiverInUseChanged += OnReceiverInUse;
            // Nothing is resolved or sent until a command is (DacpRemoteControl.SendAsync).
            var remote = new DacpRemoteControl(_parts.DacpResolver?.Invoke() ?? new DnsSdDacpServiceResolver(),
                _parts.DacpHttp?.Invoke() ?? new HttpDacpClient(), _logger, _time);
            lock (_gate)
            {
                if (_disposed || _server is not null) remote.Dispose();
                ObjectDisposedException.ThrowIf(_disposed, this);
                if (_server is not null)
                {
                    server.Dispose();
                    return true;
                }
                _server = server;
                _remote = remote;
                Identity = identity;
            }
            server.Start();
            advertiser = _parts.Advertiser?.Invoke() ?? new DnsSdServiceAdvertiser(_logger);
            bonjour = new AirPlayBonjour(advertiser, DisplayName, identity, _appVersion, _parts.HostName ?? AirPlayBonjour.LocalHostName(),
                server.Port, _logger);
            lock (_gate)
            {
                _advertiser = advertiser;
                _bonjour = bonjour;
            }
            bonjour.Publish(server.IsReceiverInUse);
            _logger.Player.Info($"AirPlay: receiver \"{DisplayName}\" started on port {server.Port}");
            LastStartError = null;
            return true;
        }
        catch (Exception e)
        {
            DacpRemoteControl? remote = null;
            lock (_gate)
            {
                if (_server == server)
                {
                    _server = null;
                    remote = _remote;
                    _remote = null;
                }
                if (_bonjour == bonjour) _bonjour = null;
                if (_advertiser == advertiser) _advertiser = null;
            }
            remote?.Dispose();
            bonjour?.Withdraw();
            advertiser?.Dispose();
            server?.Dispose();
            if (e is ObjectDisposedException) throw;
            _logger.Player.Error("AirPlay: the receiver could not start", e);
            LastStartError = e.Message;
            return false;
        }
    }

    /// <summary>Withdraws the Bonjour services, closes every connection and port and forgets the sender. Idempotent.</summary>
    public void Stop()
    {
        AirPlayReceiverServer? server;
        AirPlayBonjour? bonjour;
        IServiceAdvertiser? advertiser;
        DacpRemoteControl? remote;
        bool wasConnected;
        ITimer? progressCheck;
        lock (_gate)
        {
            server = _server;
            bonjour = _bonjour;
            advertiser = _advertiser;
            remote = _remote;
            _remote = null;
            _server = null;
            _bonjour = null;
            _advertiser = null;
            wasConnected = _state.IsConnected;
            _state.Reset();
            progressCheck = _progressCheck;
            _progressCheck = null;
            _progressCheckSong = -1;
        }
        progressCheck?.Dispose();
        remote?.Dispose(); // cancels a resolve or command under way
        if (server is null) return;
        server.EventReceived -= OnEvent;
        server.ReceiverInUseChanged -= OnReceiverInUse;
        bonjour?.Withdraw();
        try
        {
            advertiser?.Dispose();
        }
        catch (Exception e)
        {
            _logger.Player.Warn("AirPlay: closing Bonjour failed", e);
        }
        server.Dispose();
        _logger.Player.Info("AirPlay: receiver stopped");
        if (wasConnected) Raise(AirPlaySenderSnapshot.None);
    }

    public void Dispose()
    {
        lock (_gate) _disposed = true;
        Stop();
    }

    private void OnEvent(AirPlayReceiverSession session, AirPlayReceiverEvent receiverEvent)
    {
        AirPlayReceiverServer? server;
        lock (_gate) server = _server;
        if (server is null) return;
        var rtp = server.RtpNowPlaying;
        DacpRemoteControl? remote;
        lock (_gate) remote = _server == server ? _remote : null;
        switch (receiverEvent)
        {
            // Only noted: the service is found when the first command is sent.
            case AirPlayRemoteControlChanged changed when remote is not null:
                var known = remote.IsAttached;
                remote.Attach(changed.Remote, server.SenderAddressOf(session));
                if (!known)
                    _logger.Player.Info($"AirPlay: the sender's remote control is known (DACP-ID {changed.Remote.DacpId}); Lunalyr's play, pause, skip and seek can reach it");
                break;
            case AirPlayTornDown { WholeConnection: true }:
                remote?.Detach();
                break;
        }
        AirPlaySenderSnapshot snapshot;
        bool firstProgress;
        string? metadata = null;
        lock (_gate)
        {
            if (_server != server) return;
            var song = _state.Song;
            var hadProgress = _state.SongHasProgress;
            if (!_state.Apply(receiverEvent)) return;
            firstProgress = receiverEvent is AirPlayProgressChanged && (!hadProgress || song != _state.Song);
            if (receiverEvent is AirPlayMetadataChanged { Track: var track })
                metadata = $"AirPlay: metadata \"{track.Title ?? "(no title)"}\" by {track.Artist ?? "(no artist)"}"
                           + (track.DurationMilliseconds is { } ms ? string.Create(System.Globalization.CultureInfo.InvariantCulture, $", {ms / 1000.0:0.#} s") : "");
            WatchProgressLocked();
            snapshot = _state.Snapshot(rtp);
        }
        if (metadata is not null) _logger.Player.Info(metadata);
        if (firstProgress) _logger.Player.Info("AirPlay: the first progress line for this song came (lyrics can follow its position)");
        Raise(snapshot);
    }

    // Arms a one-shot check for a song that plays with metadata but no progress line yet. Caller holds the lock.
    private void WatchProgressLocked()
    {
        if (_state.NoProgressCheckAt(NoProgressWarning) is not { } due || _progressCheckSong == _state.Song) return;
        _progressCheck?.Dispose();
        _progressCheckSong = _state.Song;
        var wait = due - _time.GetUtcNow();
        _progressCheck = _time.CreateTimer(_ => CheckProgress(), null, wait > TimeSpan.Zero ? wait : TimeSpan.Zero, Timeout.InfiniteTimeSpan);
    }

    private void CheckProgress()
    {
        bool due;
        string? title;
        lock (_gate)
        {
            due = _server is not null && _state.NoProgressDue(_time.GetUtcNow(), NoProgressWarning);
            title = _state.Track?.Title;
        }
        if (due)
            _logger.Player.Warn($"AirPlay: \"{title ?? "(no title)"}\" has played {NoProgressWarning.TotalSeconds:0} s with metadata but no progress line: "
                + "the sender gives no position, so the lyrics can't follow it");
    }

    private void OnReceiverInUse(bool inUse)
    {
        AirPlayBonjour? bonjour;
        AirPlayReceiverServer? server;
        lock (_gate)
        {
            bonjour = _bonjour;
            server = _server;
        }
        // The current state, not the argument: claims and releases can race on different readers.
        if (bonjour is not null && server is not null) bonjour.Publish(server.IsReceiverInUse);
    }

    private void Raise(AirPlaySenderSnapshot snapshot)
    {
        try
        {
            Changed?.Invoke(snapshot);
        }
        catch (Exception e)
        {
            _logger.Player.Warn("AirPlay: a Changed handler failed", e);
        }
    }
}
