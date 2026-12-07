// The platform half of the AirPlay receiver: the RTSP listener (port 7000, or any free port), one AirPlayConnection
// per client with its own read loop, and the per-session ports SETUP asks for (the event connection, the buffered TCP
// data connection, the realtime UDP data port and the UDP control port), each with its own loop. Events from the
// session holding the single receiver slot drive that session's stream player and are passed on. Everything a
// session opened closes when its stream is torn down or its connection ends; Stop closes it all and waits for the
// loops. Sockets come from an IAirPlayTransport, so tests run it over in-memory streams.
// The log (category player) tells one attempt's story without a debugger: each connection and port, every request as
// method, path and status with what it did, the first audio packet of a stream and a running count of packets that
// don't open, anchors and flushes. It never holds a key, shk, an SRP value, the shared secret, a proof or audio bytes.

using System.Globalization;
using System.Net;
using Lunalyr.Core.AirPlay;
using Lunalyr.Core.AirPlay.Audio;
using Lunalyr.Core.AirPlay.Channel;
using Lunalyr.Core.AirPlay.Remote;
using Lunalyr.Core.AirPlay.Rtsp;
using Lunalyr.Core.Logging;

namespace Lunalyr.Platform.AirPlay;

/// <summary>Runs AirPlay sender connections. Thread-safe.</summary>
public sealed class AirPlayReceiverServer : IAirPlayReceiverHost, IDisposable
{
    /// <summary>The RTSP port senders expect; any free port is used when it's taken.</summary>
    public const int PreferredPort = 7000;

    private static readonly TimeSpan StopWait = TimeSpan.FromSeconds(3);

    private readonly AirPlayReceiverOptions _options;
    private readonly IAirPlayTransport _transport;
    private readonly Func<IAirPlayAudioOutput> _outputFactory;
    private readonly IAirPlayRandom? _random;
    private readonly CategoryLogger _log;
    private readonly Lock _gate = new();
    private readonly Dictionary<AirPlayReceiverSession, SessionState> _sessions = [];
    private readonly HashSet<Task> _loops = [];
    private readonly CancellationTokenSource _stopping = new();
    private IAirPlayTcpListener? _listener;
    private AirPlayReceiverSession? _owner;
    private bool _started;
    private bool _stopped;

    /// <param name="options">Name, identity, version and initial volume.</param>
    /// <param name="transport">Where sockets come from.</param>
    /// <param name="outputFactory">Makes one audio output per stream.</param>
    /// <param name="logger">Where problems go (category player).</param>
    /// <param name="random">Pairing randomness; the system CSPRNG when null.</param>
    public AirPlayReceiverServer(AirPlayReceiverOptions options, IAirPlayTransport transport, Func<IAirPlayAudioOutput> outputFactory,
        Logger? logger = null, IAirPlayRandom? random = null)
    {
        _options = options ?? throw new ArgumentNullException(nameof(options));
        _transport = transport ?? throw new ArgumentNullException(nameof(transport));
        _outputFactory = outputFactory ?? throw new ArgumentNullException(nameof(outputFactory));
        _random = random;
        _log = (logger ?? Logger.Null).Player;
    }

    /// <summary>The RTSP port, once started.</summary>
    public int Port { get; private set; }

    /// <summary>An event from the session holding the receiver. Raised on that session's reader thread.</summary>
    public event Action<AirPlayReceiverSession, AirPlayReceiverEvent>? EventReceived;

    /// <summary>The receiver slot was taken (true) or given back (false). Raised outside the server's lock.</summary>
    public event Action<bool>? ReceiverInUseChanged;

    public bool IsReceiverInUse
    {
        get
        {
            lock (_gate) return _owner is not null;
        }
    }

    /// <summary>The RTP timestamp leaving the speakers on the active stream, or null.</summary>
    public uint? RtpNowPlaying
    {
        get
        {
            AirPlayStreamPlayer? player;
            lock (_gate) player = _owner is { } owner && _sessions.TryGetValue(owner, out var state) ? state.Stream?.Player : null;
            return player?.RtpNowPlaying;
        }
    }

    public IReadOnlyList<string> LocalAddresses => _transport.LocalAddresses();

    /// <summary>Where <paramref name="session"/>'s RTSP connection came from (with its IPv6 scope), or null.</summary>
    public IPAddress? SenderAddressOf(AirPlayReceiverSession session)
    {
        lock (_gate) return _sessions.TryGetValue(session, out var state) ? state.Client.RemoteIPAddress : null;
    }

    /// <summary>Opens the RTSP port and starts accepting senders.</summary>
    /// <exception cref="InvalidOperationException">Already started or stopped.</exception>
    public void Start()
    {
        lock (_gate)
        {
            if (_started || _stopped) throw new InvalidOperationException("The server runs once.");
            _started = true;
        }
        IAirPlayTcpListener listener;
        try
        {
            listener = _transport.ListenTcp(PreferredPort);
        }
        catch (AirPlayPortInUseException)
        {
            _log.Info($"AirPlay: port {PreferredPort} is taken; using any free port");
            listener = _transport.ListenTcp(0);
        }
        lock (_gate)
        {
            _listener = listener;
            Port = listener.Port;
        }
        _log.Info($"AirPlay: receiver listening on port {Port}");
        Track(AcceptConnections(listener, _stopping.Token));
    }

    /// <summary>Closes every port and connection and waits (briefly) for the loops to end. Later calls do nothing.</summary>
    public void Stop()
    {
        SessionState[] sessions;
        Task[] loops;
        lock (_gate)
        {
            if (_stopped) return;
            _stopped = true;
            sessions = [.. _sessions.Values];
        }
        _stopping.Cancel();
        Close(_listener);
        foreach (var state in sessions) Close(state.Client);
        lock (_gate) loops = [.. _loops];
        try
        {
            if (!Task.WaitAll(loops, StopWait)) _log.Warn("AirPlay: some receiver loops did not stop in time");
        }
        catch (AggregateException)
        {
            // Loops log their own failures.
        }
        // Anything a loop's own cleanup didn't reach.
        lock (_gate) sessions = [.. _sessions.Values];
        foreach (var state in sessions) CloseSession(state);
    }

    public void Dispose()
    {
        Stop();
        _stopping.Dispose();
    }

    // ---- IAirPlayReceiverHost ----

    public bool TryClaimReceiver(AirPlayReceiverSession session)
    {
        lock (_gate)
        {
            if (_owner == session) return true;
            if (_owner is not null || _stopped) return false;
            _owner = session;
        }
        RaiseInUse(true);
        return true;
    }

    public void ReleaseReceiver(AirPlayReceiverSession session)
    {
        lock (_gate)
        {
            if (_owner != session) return;
            _owner = null;
        }
        RaiseInUse(false);
    }

    public int OpenEventListener(AirPlayReceiverSession session)
    {
        var state = StateOf(session);
        lock (_gate)
        {
            if (state.EventListener is { } existing) return existing.Port;
        }
        var listener = _transport.ListenTcp(0);
        lock (_gate)
        {
            if (state.Closed)
            {
                Close(listener);
                throw new ObjectDisposedException(nameof(AirPlayReceiverServer));
            }
            state.EventListener = listener;
        }
        _log.Info($"AirPlay: event port {listener.Port} open for {session.SenderAddress}");
        Track(AcceptEvents(state, listener, state.Cancel.Token));
        return listener.Port;
    }

    public int OpenControlPort(AirPlayReceiverSession session, AirPlayStreamSetup stream)
    {
        var resources = StreamFor(session, stream);
        var port = _transport.BindUdp();
        lock (_gate)
        {
            if (resources.Closed)
            {
                Close(port);
                throw new ObjectDisposedException(nameof(AirPlayReceiverServer));
            }
            resources.Ports.Add(port);
        }
        _log.Info($"AirPlay: control port {port.Port} (UDP) open for {session.SenderAddress}");
        Track(ReceiveControl(resources, port, resources.Cancel.Token));
        return port.Port;
    }

    public int OpenBufferedDataListener(AirPlayReceiverSession session, AirPlayStreamSetup stream)
    {
        var resources = StreamFor(session, stream);
        var listener = _transport.ListenTcp(0);
        lock (_gate)
        {
            if (resources.Closed)
            {
                Close(listener);
                throw new ObjectDisposedException(nameof(AirPlayReceiverServer));
            }
            resources.Listeners.Add(listener);
        }
        _log.Info($"AirPlay: buffered audio port {listener.Port} (TCP) open for {session.SenderAddress}");
        Track(AcceptBufferedData(resources, listener, resources.Cancel.Token));
        return listener.Port;
    }

    public int OpenRealtimeDataPort(AirPlayReceiverSession session, AirPlayStreamSetup stream)
    {
        var resources = StreamFor(session, stream);
        var port = _transport.BindUdp();
        lock (_gate)
        {
            if (resources.Closed)
            {
                Close(port);
                throw new ObjectDisposedException(nameof(AirPlayReceiverServer));
            }
            resources.Ports.Add(port);
        }
        _log.Info($"AirPlay: realtime audio port {port.Port} (UDP) open for {session.SenderAddress}");
        Track(ReceiveRealtimeData(resources, port, resources.Cancel.Token));
        return port.Port;
    }

    public void OnEvent(AirPlayReceiverSession session, AirPlayReceiverEvent receiverEvent)
    {
        AirPlayStreamPlayer? player;
        lock (_gate)
        {
            if (_owner != session) return;
            player = _sessions.TryGetValue(session, out var state) ? state.Stream?.Player : null;
        }
        switch (receiverEvent)
        {
            case AirPlayRateAnchored anchor:
                _log.Info(string.Create(CultureInfo.InvariantCulture,
                    $"AirPlay: anchor rate {anchor.Rate} ({(anchor.IsPlaying ? "play" : "pause")}) at rtpTime {anchor.RtpTime}{(player is null ? "; no stream to play" : "")}"));
                player?.OnAnchor(anchor);
                break;
            case AirPlayFlushRequested flush:
                var f = flush.Flush;
                _log.Info(f.IsDeferred
                    ? string.Create(CultureInfo.InvariantCulture, $"AirPlay: deferred flush from seq {f.FromSequence} until seq {f.UntilSequence} (rtp {f.UntilTimestamp})")
                    : string.Create(CultureInfo.InvariantCulture, $"AirPlay: flush now until seq {f.UntilSequence} (rtp {f.UntilTimestamp}); paused until the next anchor"));
                player?.OnFlush(f);
                break;
            case AirPlayVolumeChanged volume:
                _log.Debug(string.Create(CultureInfo.InvariantCulture, $"AirPlay: volume {volume.Decibels:0.##} dB"));
                player?.SetVolume(volume.Decibels);
                break;
            case AirPlayTornDown down:
                _log.Info($"AirPlay: teardown of {(down.WholeConnection ? "the whole session" : "the stream")} from {session.SenderAddress}");
                EndStream(session);
                break;
        }
        try
        {
            EventReceived?.Invoke(session, receiverEvent);
        }
        catch (Exception e)
        {
            _log.Warn("AirPlay: an event handler failed", e);
        }
    }

    // ---- Loops ----

    private async Task AcceptConnections(IAirPlayTcpListener listener, CancellationToken cancel)
    {
        while (!cancel.IsCancellationRequested)
        {
            IAirPlayTcpClient client;
            try
            {
                client = await listener.AcceptAsync(cancel).ConfigureAwait(false);
            }
            catch (Exception e) when (Ends(e, cancel))
            {
                return;
            }
            var session = new AirPlayReceiverSession(this, _options, client.RemoteAddress, _random);
            var state = new SessionState(session, client, CancellationTokenSource.CreateLinkedTokenSource(cancel));
            bool stopped;
            lock (_gate)
            {
                stopped = _stopped;
                if (!stopped) _sessions[session] = state;
            }
            if (stopped)
            {
                Close(client);
                state.Cancel.Dispose();
                return;
            }
            _log.Info($"AirPlay: RTSP connection from {client.RemoteAddress} accepted");
            Track(RunConnection(state));
        }
    }

    private async Task RunConnection(SessionState state)
    {
        await Task.Yield();
        var cancel = state.Cancel.Token;
        var connection = new AirPlayConnection(state.Session) { Answered = (request, reply) => LogRequest(state, request, reply) };
        var stream = state.Client.Stream;
        var buffer = new byte[16 * 1024];
        long bytesAfterPairing = 0;
        try
        {
            while (true)
            {
                var read = await stream.ReadAsync(buffer, cancel).ConfigureAwait(false);
                if (read == 0)
                {
                    // Which side ended it, and whether the sender said anything once the channel was encrypted: the
                    // first question when a phone pairs and then goes away.
                    _log.Info($"AirPlay: {state.Session.SenderAddress} closed its side"
                        + (connection.IsEncrypted ? $" ({bytesAfterPairing} bytes after pairing)" : ""));
                    break;
                }
                if (connection.IsEncrypted) bytesAfterPairing += read;
                var output = connection.Receive(buffer.AsSpan(0, read));
                if (output.Send.Length > 0)
                {
                    await stream.WriteAsync(output.Send, cancel).ConfigureAwait(false);
                    await stream.FlushAsync(cancel).ConfigureAwait(false);
                }
                if (output.Close)
                {
                    _log.Info($"AirPlay: closing the connection from {state.Session.SenderAddress} as the reply asked");
                    break;
                }
            }
        }
        catch (Exception e) when (Ends(e, cancel))
        {
            _log.Info($"AirPlay: the connection from {state.Session.SenderAddress} ended"
                + (cancel.IsCancellationRequested ? " (we were closing it)" : "")
                + $": {e.GetType().Name}: {e.Message}"
                + (connection.IsEncrypted ? $" ({bytesAfterPairing} bytes after pairing)" : ""));
            if (!cancel.IsCancellationRequested && e is ObjectDisposedException or OperationCanceledException)
            {
                _log.Info($"AirPlay: where it ended: {e.StackTrace}");
            }
        }
        catch (Exception e)
        {
            _log.Info($"AirPlay: closing the connection from {state.Session.SenderAddress}: {e.Message}");
        }
        finally
        {
            try
            {
                connection.Dispose(); // releases the slot and reports the teardown
            }
            catch (Exception e)
            {
                _log.Warn("AirPlay: closing a session failed", e);
            }
            CloseSession(state);
            _log.Info($"AirPlay: RTSP connection from {state.Session.SenderAddress} closed");
        }
    }

    // One line per request: "AirPlay: 192.168.1.20:50123 POST /pair-setup → 200 (pair-setup M2 sent)". /feedback comes
    // every ~2 s while a stream is up, so after the first one per connection it goes to the debug log. SET_PARAMETER
    // comes in bursts (an iPhone sent 107 in 15 s as a song started): the first three answered with 200 are logged at
    // Info with their content type, the rest at Debug; metadata, progress and artwork have their own lines.
    private void LogRequest(SessionState state, RtspRequest request, AirPlayReply reply)
    {
        var kind = request.Method == RtspMethods.SetParameter && request.Headers["Content-Type"] is { } type ? $" [{type}]" : "";
        var line = $"AirPlay: {state.Session.SenderAddress} {request.Method} {request.Path}{kind}{RemoteControlHeaders(request)} → {reply.Response.Status}"
                   + (reply.Note is { } note ? $" ({note})" : "");
        var feedback = request.Method == RtspMethods.Post && request.Path.EndsWith("/feedback", StringComparison.Ordinal);
        var quiet = (feedback && Interlocked.Increment(ref state.Feedbacks) > 1)
            || (request.Method == RtspMethods.SetParameter && reply.Response.Status == 200 && Interlocked.Increment(ref state.SetParameters) > 3);
        if (quiet) _log.Debug(line);
        else _log.Info(line);
    }

    // Which of the sender's remote-control headers came with a request (never their values), and whether the pair is
    // unusable: " [DACP-ID, Active-Remote]", " [Active-Remote]", " [DACP-ID, Active-Remote: unusable]".
    private static string RemoteControlHeaders(RtspRequest request)
    {
        var id = request.Headers[DacpRemote.DacpIdHeader];
        var remote = request.Headers[DacpRemote.ActiveRemoteHeader];
        if (id is null && remote is null) return "";
        var names = id is not null && remote is not null ? "DACP-ID, Active-Remote" : id is not null ? "DACP-ID" : "Active-Remote";
        var unusable = id is not null && remote is not null && DacpRemote.FromHeaders(id, remote) is null ? ": unusable" : "";
        return $" [{names}{unusable}]";
    }

    // The first packet each stream opens, and packets that don't open: the first, then every 100th, never each.
    private void Opened(StreamResources resources, string kind, AudioPacket packet)
    {
        if (Interlocked.Increment(ref resources.Packets) == 1)
            _log.Info(string.Create(CultureInfo.InvariantCulture,
                $"AirPlay: first {kind} audio packet opened (seq {packet.Sequence}, rtp {packet.Timestamp}, {packet.Payload.Length} bytes)"));
    }

    private void FailedToOpen(StreamResources resources, string kind)
    {
        var failures = Interlocked.Increment(ref resources.DecryptFailures);
        if (failures == 1 || failures % 100 == 0)
            _log.Info(string.Create(CultureInfo.InvariantCulture,
                $"AirPlay: {failures} {kind} audio packet{(failures == 1 ? "" : "s")} failed to decrypt so far (dropped)"));
    }

    // The sender's event connection: kept open and read, never answered. Frames are checked only to log a key mix-up.
    private async Task AcceptEvents(SessionState state, IAirPlayTcpListener listener, CancellationToken cancel)
    {
        while (!cancel.IsCancellationRequested)
        {
            IAirPlayTcpClient client;
            try
            {
                client = await listener.AcceptAsync(cancel).ConfigureAwait(false);
            }
            catch (Exception e) when (Ends(e, cancel))
            {
                return;
            }
            if (!Adopt(state.Clients, client, state)) return;
            _log.Info($"AirPlay: event connection from {client.RemoteAddress}");
            Track(DrainEvents(state, client, cancel));
        }
    }

    private async Task DrainEvents(SessionState state, IAirPlayTcpClient client, CancellationToken cancel)
    {
        var channel = state.Session.SharedSecret is { } secret ? EncryptedChannel.ForEventsServer(secret) : null;
        var buffer = new byte[4096];
        try
        {
            while (true)
            {
                var read = await client.Stream.ReadAsync(buffer, cancel).ConfigureAwait(false);
                if (read == 0) break;
                if (channel is null) continue;
                try
                {
                    channel.Incoming.Decrypt(buffer.AsSpan(0, read));
                }
                catch (ChannelException e)
                {
                    _log.Debug($"AirPlay: event connection frames don't open ({e.Message}); ignoring them");
                    channel.Dispose();
                    channel = null;
                }
            }
        }
        catch (Exception e) when (Ends(e, cancel))
        {
        }
        finally
        {
            channel?.Dispose();
            Close(client);
        }
    }

    private async Task AcceptBufferedData(StreamResources resources, IAirPlayTcpListener listener, CancellationToken cancel)
    {
        while (!cancel.IsCancellationRequested)
        {
            IAirPlayTcpClient client;
            try
            {
                client = await listener.AcceptAsync(cancel).ConfigureAwait(false);
            }
            catch (Exception e) when (Ends(e, cancel))
            {
                return;
            }
            if (!Adopt(resources.Clients, client, resources)) return;
            _log.Info($"AirPlay: buffered audio connection from {client.RemoteAddress}");
            Track(ReadBufferedData(resources, client, cancel));
        }
    }

    private async Task ReadBufferedData(StreamResources resources, IAirPlayTcpClient client, CancellationToken cancel)
    {
        var deframer = new BufferedAudioDeframer();
        using var cipher = new AudioPacketCipher(resources.Setup.SharedKey);
        var buffer = new byte[64 * 1024];
        try
        {
            while (true)
            {
                var read = await client.Stream.ReadAsync(buffer, cancel).ConfigureAwait(false);
                if (read == 0) break;
                foreach (var block in deframer.Feed(buffer.AsSpan(0, read)))
                {
                    if (cipher.OpenBuffered(block) is { } packet)
                    {
                        Opened(resources, "buffered", packet);
                        resources.Player.AddBuffered(packet);
                    }
                    else
                    {
                        FailedToOpen(resources, "buffered");
                    }
                }
            }
        }
        catch (Exception e) when (Ends(e, cancel))
        {
        }
        catch (AudioStreamFormatException e)
        {
            _log.Info($"AirPlay: closing the buffered audio connection: {e.Message}");
        }
        finally
        {
            _log.Info(string.Create(CultureInfo.InvariantCulture,
                $"AirPlay: buffered audio connection closed after {Volatile.Read(ref resources.Packets)} packets ({Volatile.Read(ref resources.DecryptFailures)} failed to decrypt)"));
            Close(client);
        }
    }

    private async Task ReceiveRealtimeData(StreamResources resources, IAirPlayUdpPort port, CancellationToken cancel)
    {
        using var cipher = new AudioPacketCipher(resources.Setup.SharedKey);
        var buffer = new byte[8 * 1024];
        try
        {
            while (true)
            {
                var length = await port.ReceiveAsync(buffer, cancel).ConfigureAwait(false);
                if (cipher.OpenRealtime(buffer.AsSpan(0, length)) is { } packet)
                {
                    Opened(resources, "realtime", packet);
                    resources.Player.AddRealtime(packet);
                }
                else
                {
                    FailedToOpen(resources, "realtime");
                }
            }
        }
        catch (Exception e) when (Ends(e, cancel))
        {
        }
    }

    private async Task ReceiveControl(StreamResources resources, IAirPlayUdpPort port, CancellationToken cancel)
    {
        using var cipher = new AudioPacketCipher(resources.Setup.SharedKey);
        var buffer = new byte[8 * 1024];
        try
        {
            while (true)
            {
                var length = await port.ReceiveAsync(buffer, cancel).ConfigureAwait(false);
                switch (RealtimeControlPacket.Parse(buffer.AsSpan(0, length)))
                {
                    case RealtimeSyncPacket sync:
                        resources.Player.OnSync(sync);
                        break;
                    case RealtimeResendPacket resend:
                        if (cipher.OpenRealtime(resend.AudioDatagram) is { } packet) resources.Player.AddRealtime(packet);
                        else FailedToOpen(resources, "resent");
                        break;
                }
            }
        }
        catch (Exception e) when (Ends(e, cancel))
        {
        }
    }

    // ---- Resources ----

    private SessionState StateOf(AirPlayReceiverSession session)
    {
        lock (_gate)
        {
            if (_sessions.TryGetValue(session, out var state) && !state.Closed) return state;
        }
        throw new ObjectDisposedException(nameof(AirPlayReceiverServer), "The session's connection is closed.");
    }

    // The resources for this SETUP's stream; a new stream replaces whatever the session had before.
    private StreamResources StreamFor(AirPlayReceiverSession session, AirPlayStreamSetup stream)
    {
        var state = StateOf(session);
        StreamResources? previous;
        StreamResources created;
        lock (_gate)
        {
            if (state.Stream is { } current && ReferenceEquals(current.Setup, stream)) return current;
            previous = state.Stream;
            state.Stream = null;
        }
        if (previous is not null) CloseStream(previous);
        var output = _outputFactory();
        AirPlayStreamPlayer player;
        try
        {
            player = new AirPlayStreamPlayer(stream, output, session.Volume, _log);
        }
        catch
        {
            output.Dispose();
            throw;
        }
        created = new StreamResources(stream, player, CancellationTokenSource.CreateLinkedTokenSource(state.Cancel.Token));
        lock (_gate)
        {
            if (!state.Closed)
            {
                state.Stream = created;
                return created;
            }
        }
        CloseStream(created);
        throw new ObjectDisposedException(nameof(AirPlayReceiverServer), "The session's connection is closed.");
    }

    private void EndStream(AirPlayReceiverSession session)
    {
        StreamResources? stream;
        lock (_gate)
        {
            if (!_sessions.TryGetValue(session, out var state)) return;
            stream = state.Stream;
            state.Stream = null;
        }
        if (stream is not null) CloseStream(stream);
    }

    private bool Adopt(List<IAirPlayTcpClient> clients, IAirPlayTcpClient client, IClosable owner)
    {
        lock (_gate)
        {
            if (!owner.Closed)
            {
                clients.Add(client);
                return true;
            }
        }
        Close(client);
        return false;
    }

    private void CloseSession(SessionState state)
    {
        StreamResources? stream;
        IAirPlayTcpListener? events;
        IAirPlayTcpClient[] clients;
        lock (_gate)
        {
            if (state.Closed) return;
            state.Closed = true;
            stream = state.Stream;
            state.Stream = null;
            events = state.EventListener;
            clients = [.. state.Clients];
            _sessions.Remove(state.Session);
        }
        state.Cancel.Cancel();
        if (stream is not null) CloseStream(stream);
        Close(events);
        foreach (var client in clients) Close(client);
        Close(state.Client);
        state.Cancel.Dispose();
        ReleaseReceiver(state.Session);
    }

    private void CloseStream(StreamResources resources)
    {
        IDisposable[] closing;
        lock (_gate)
        {
            if (resources.Closed) return;
            resources.Closed = true;
            closing = [.. resources.Listeners, .. resources.Ports, .. resources.Clients];
        }
        resources.Cancel.Cancel();
        foreach (var item in closing) Close(item);
        resources.Player.Dispose();
        resources.Cancel.Dispose();
    }

    private void Track(Task loop)
    {
        lock (_gate) _loops.Add(loop);
        loop.ContinueWith(t =>
        {
            if (t.Exception is { } e) _log.Warn("AirPlay: a receiver loop failed", e.GetBaseException());
            lock (_gate) _loops.Remove(t);
        }, CancellationToken.None, TaskContinuationOptions.ExecuteSynchronously, TaskScheduler.Default);
    }

    private void RaiseInUse(bool inUse)
    {
        try
        {
            ReceiverInUseChanged?.Invoke(inUse);
        }
        catch (Exception e)
        {
            _log.Warn("AirPlay: a slot handler failed", e);
        }
    }

    private void Close(IDisposable? item)
    {
        if (item is null) return;
        try
        {
            item.Dispose();
        }
        catch (Exception e)
        {
            _log.Debug($"AirPlay: closing a port failed: {e.Message}");
        }
    }

    // Exceptions that just mean "this loop is over": cancellation, a closed socket or stream.
    private static bool Ends(Exception e, CancellationToken cancel) =>
        e is OperationCanceledException or ObjectDisposedException or IOException or System.Net.Sockets.SocketException
        || cancel.IsCancellationRequested;

    private interface IClosable
    {
        bool Closed { get; }
    }

    private sealed class SessionState(AirPlayReceiverSession session, IAirPlayTcpClient client, CancellationTokenSource cancel) : IClosable
    {
        public AirPlayReceiverSession Session { get; } = session;
        public IAirPlayTcpClient Client { get; } = client;
        public CancellationTokenSource Cancel { get; } = cancel;
        public IAirPlayTcpListener? EventListener { get; set; }
        public List<IAirPlayTcpClient> Clients { get; } = [];
        public StreamResources? Stream { get; set; }
        public bool Closed { get; set; }

        /// <summary>/feedback requests so far (only the first is logged at Info).</summary>
        public int Feedbacks;

        /// <summary>SET_PARAMETER requests answered 200 so far (only the first three are logged at Info).</summary>
        public int SetParameters;
    }

    private sealed class StreamResources(AirPlayStreamSetup setup, AirPlayStreamPlayer player, CancellationTokenSource cancel) : IClosable
    {
        public AirPlayStreamSetup Setup { get; } = setup;
        public AirPlayStreamPlayer Player { get; } = player;
        public CancellationTokenSource Cancel { get; } = cancel;
        public List<IAirPlayTcpListener> Listeners { get; } = [];
        public List<IAirPlayUdpPort> Ports { get; } = [];
        public List<IAirPlayTcpClient> Clients { get; } = [];
        public bool Closed { get; set; }

        /// <summary>Audio packets opened, and packets that failed to decrypt, on this stream.</summary>
        public int Packets;

        public int DecryptFailures;
    }
}
