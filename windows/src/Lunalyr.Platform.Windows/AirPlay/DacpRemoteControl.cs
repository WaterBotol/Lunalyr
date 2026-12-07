// Sending the casting sender its remote-control commands (DACP): play, pause, skip and seek reach the iPhone or iPad.
// The sender's DACP-ID names a Bonjour service (iTunes_Ctrl_<DACP-ID>._dacp._tcp.local) that is resolved to a port only
// when the first command is sent, never before, and kept for that sender; a sender leaving cancels a resolve under way
// and forgets it. Each command is an HTTP GET of /ctrl-int/1/<command> with the Active-Remote header, sent to the
// address the sender's RTSP connection came from (with its IPv6 scope), then to the addresses Bonjour gave. 204 or 200
// means it was taken; anything else, or no answer within 2 s, is false.
// Commands control the owner's phone: only AirPlayMediaSession's Try… methods send them, which only the UI (a click, a
// key) and Karaoke's pause at a song's end call. Nothing here runs on its own. The log names the command, its status
// and the port; never Active-Remote's value and never the sender's host name (it is usually the phone's name).

using System.Globalization;
using System.Net;
using System.Net.Sockets;
using Lunalyr.Core.AirPlay.Remote;
using Lunalyr.Core.Logging;

namespace Lunalyr.Platform.AirPlay;

/// <summary>Where a sender's remote control listens, as Bonjour resolved it.</summary>
/// <param name="Port">The service's TCP port.</param>
/// <param name="Addresses">The host's addresses (IPv6 link-local ones scoped to <paramref name="InterfaceIndex"/>).</param>
/// <param name="InterfaceIndex">The interface it was found on (0 when unknown).</param>
public sealed record DacpService(int Port, IReadOnlyList<IPAddress> Addresses, int InterfaceIndex = 0);

/// <summary>Finds a sender's remote-control service on the local network (Windows' DNS-SD, or a fake in tests).</summary>
public interface IDacpServiceResolver : IDisposable
{
    /// <summary>
    /// Resolves <paramref name="serviceName"/> ("iTunes_Ctrl_&lt;DACP-ID&gt;._dacp._tcp.local") to a port and addresses;
    /// null when it isn't found. Throws <see cref="OperationCanceledException"/> when cancelled.
    /// </summary>
    Task<DacpService?> ResolveAsync(string serviceName, CancellationToken cancellationToken);
}

/// <summary>One DACP request. Its ToString leaves Active-Remote out.</summary>
/// <param name="Url">"http://&lt;address&gt;:&lt;port&gt;/ctrl-int/1/&lt;command&gt;".</param>
/// <param name="EndPoints">Where to connect, in order (the URL's host is only the Host header).</param>
/// <param name="ActiveRemote">The Active-Remote header's value.</param>
public sealed record DacpHttpRequest(Uri Url, IReadOnlyList<IPEndPoint> EndPoints, string ActiveRemote)
{
    public override string ToString() => $"GET {Url.PathAndQuery} on port {Url.Port}";
}

/// <summary>Sends DACP requests (HttpClient, or a fake in tests).</summary>
public interface IDacpHttpClient : IDisposable
{
    /// <summary>
    /// Sends <paramref name="request"/> and returns the HTTP status. Throws when no endpoint could be reached or the
    /// exchange failed, and <see cref="OperationCanceledException"/> when cancelled.
    /// </summary>
    Task<int> SendAsync(DacpHttpRequest request, CancellationToken cancellationToken);
}

/// <summary>The connected sender's remote control. Thread-safe.</summary>
public sealed class DacpRemoteControl : IDisposable
{
    /// <summary>How long a command may take, its connection included.</summary>
    public static readonly TimeSpan CommandTimeout = TimeSpan.FromSeconds(2);

    /// <summary>How long Bonjour may take to find the sender's remote-control service.</summary>
    public static readonly TimeSpan ResolveTimeout = TimeSpan.FromSeconds(3);

    private readonly IDacpServiceResolver _resolver;
    private readonly IDacpHttpClient _http;
    private readonly CategoryLogger _log;
    private readonly TimeProvider _time;
    private readonly Lock _gate = new();
    private Sender? _sender;
    private bool _disposed;

    /// <param name="resolver">Bonjour.</param>
    /// <param name="http">HTTP.</param>
    /// <param name="logger">Where each command goes (category player).</param>
    /// <param name="time">The clock for the timeouts.</param>
    public DacpRemoteControl(IDacpServiceResolver resolver, IDacpHttpClient http, Logger? logger = null, TimeProvider? time = null)
    {
        _resolver = resolver ?? throw new ArgumentNullException(nameof(resolver));
        _http = http ?? throw new ArgumentNullException(nameof(http));
        _log = (logger ?? Logger.Null).Player;
        _time = time ?? TimeProvider.System;
    }

    /// <summary>True while a sender's remote control is known.</summary>
    public bool IsAttached
    {
        get { lock (_gate) return _sender is not null; }
    }

    /// <summary>
    /// The sender casting now gave <paramref name="remote"/>; <paramref name="senderAddress"/> is where its RTSP connection
    /// came from. A new DACP-ID forgets the old sender (cancelling its resolve); the same one with a new Active-Remote
    /// keeps the service already found. Resolves nothing by itself.
    /// </summary>
    public void Attach(DacpRemote remote, IPAddress? senderAddress)
    {
        ArgumentNullException.ThrowIfNull(remote);
        Sender? old;
        lock (_gate)
        {
            if (_disposed) return;
            if (_sender is { } current && string.Equals(current.Remote.DacpId, remote.DacpId, StringComparison.OrdinalIgnoreCase))
            {
                current.Remote = remote;
                current.Address = senderAddress ?? current.Address;
                return;
            }
            old = _sender;
            _sender = new Sender(remote, senderAddress);
        }
        old?.Cancel();
    }

    /// <summary>The sender left: a resolve under way is cancelled and its service forgotten.</summary>
    public void Detach()
    {
        Sender? old;
        lock (_gate)
        {
            old = _sender;
            _sender = null;
        }
        old?.Cancel();
    }

    /// <summary>
    /// Sends <paramref name="command"/> to the sender. True when it answered 204 or 200; false when no sender's remote
    /// control is known, its service can't be found, or it didn't take the command in time. Call only in direct response
    /// to the user (or Karaoke's song-end pause).
    /// </summary>
    public async Task<bool> SendAsync(DacpCommand command)
    {
        Sender? sender;
        lock (_gate) sender = _disposed ? null : _sender;
        if (sender is null)
        {
            _log.Info($"AirPlay: DACP {command.Name} not sent: the sender gave no remote control");
            return false;
        }

        DacpService? service;
        try
        {
            service = await ServiceAsync(sender).ConfigureAwait(false);
        }
        catch (OperationCanceledException) when (sender.Token.IsCancellationRequested)
        {
            _log.Info($"AirPlay: DACP {command.Name} not sent: the sender left");
            return false;
        }
        if (service is null)
        {
            _log.Info($"AirPlay: DACP {command.Name} not sent: the sender's remote-control service ({sender.Remote.ServiceName}) wasn't found");
            return false;
        }

        var (remote, address) = sender.Current;
        var request = BuildRequest(command, remote, service, address);
        using var timeout = new CancellationTokenSource(CommandTimeout, _time);
        using var linked = CancellationTokenSource.CreateLinkedTokenSource(timeout.Token, sender.Token);
        try
        {
            var status = await _http.SendAsync(request, linked.Token).ConfigureAwait(false);
            var taken = DacpCommand.IsSuccess(status);
            _log.Info(string.Create(CultureInfo.InvariantCulture,
                $"AirPlay: DACP {command.Name} → {status}{(taken ? "" : " (not taken)")} (port {service.Port})"));
            return taken;
        }
        catch (OperationCanceledException) when (sender.Token.IsCancellationRequested)
        {
            _log.Info($"AirPlay: DACP {command.Name} dropped: the sender left");
            return false;
        }
        catch (OperationCanceledException) when (timeout.IsCancellationRequested)
        {
            _log.Info(string.Create(CultureInfo.InvariantCulture,
                $"AirPlay: DACP {command.Name} got no answer within {CommandTimeout.TotalSeconds:0} s (port {service.Port}); finding the service again next time"));
            sender.Forget(service);
            return false;
        }
        catch (Exception e)
        {
            _log.Info(string.Create(CultureInfo.InvariantCulture,
                $"AirPlay: DACP {command.Name} failed (port {service.Port}): {e.GetType().Name}: {e.Message}; finding the service again next time"));
            sender.Forget(service);
            return false;
        }
    }

    /// <summary>
    /// The request for <paramref name="command"/>: connect first to the sender's own RTSP address on the service's port,
    /// then to Bonjour's addresses (IPv4 first); IPv6 link-local addresses without a scope take the service's interface.
    /// </summary>
    public static DacpHttpRequest BuildRequest(DacpCommand command, DacpRemote remote, DacpService service, IPAddress? senderAddress)
    {
        ArgumentNullException.ThrowIfNull(remote);
        ArgumentNullException.ThrowIfNull(service);
        var endPoints = new List<IPEndPoint>();
        void Add(IPAddress address)
        {
            if (address.IsIPv4MappedToIPv6) address = address.MapToIPv4();
            if (address.AddressFamily == AddressFamily.InterNetworkV6 && address.IsIPv6LinkLocal && address.ScopeId == 0
                && service.InterfaceIndex > 0)
                address = new IPAddress(address.GetAddressBytes(), service.InterfaceIndex);
            var endPoint = new IPEndPoint(address, service.Port);
            if (!endPoints.Contains(endPoint)) endPoints.Add(endPoint);
        }
        if (senderAddress is not null) Add(senderAddress);
        foreach (var address in service.Addresses.OrderBy(a => a.AddressFamily == AddressFamily.InterNetwork ? 0 : 1)) Add(address);
        if (endPoints.Count == 0) throw new ArgumentException("No address to send the command to.", nameof(service));
        var first = endPoints[0].Address;
        // The URL's host is only the Host header (the connection goes to EndPoints): an IPv6 literal without its scope.
        var host = first.AddressFamily == AddressFamily.InterNetworkV6
            ? "[" + new IPAddress(first.GetAddressBytes()) + "]"
            : first.ToString();
        var url = new Uri(string.Create(CultureInfo.InvariantCulture, $"http://{host}:{service.Port}{command.PathAndQuery}"));
        return new DacpHttpRequest(url, endPoints, remote.ActiveRemote);
    }

    // One resolve per sender at a time, shared by every command waiting for it; only a found service is kept.
    private Task<DacpService?> ServiceAsync(Sender sender)
    {
        lock (sender.Gate)
        {
            if (sender.Lookup is { } lookup && !(lookup.IsCompleted && (lookup.Status != TaskStatus.RanToCompletion || lookup.Result is null)))
                return lookup;
            sender.Lookup = ResolveAsync(sender);
            return sender.Lookup;
        }
    }

    private async Task<DacpService?> ResolveAsync(Sender sender)
    {
        await Task.Yield();
        var name = sender.Remote.ServiceName;
        using var timeout = new CancellationTokenSource(ResolveTimeout, _time);
        using var linked = CancellationTokenSource.CreateLinkedTokenSource(timeout.Token, sender.Token);
        try
        {
            var service = await _resolver.ResolveAsync(name, linked.Token).ConfigureAwait(false);
            if (service is null || service.Port is <= 0 or > ushort.MaxValue || (service.Addresses.Count == 0 && sender.Current.Address is null))
            {
                _log.Info($"AirPlay: DNS-SD found no usable {name}");
                return null;
            }
            _log.Info(string.Create(CultureInfo.InvariantCulture,
                $"AirPlay: DNS-SD resolved {name}: port {service.Port}, {service.Addresses.Count} address{(service.Addresses.Count == 1 ? "" : "es")}"));
            return service;
        }
        catch (OperationCanceledException) when (timeout.IsCancellationRequested && !sender.Token.IsCancellationRequested)
        {
            _log.Info(string.Create(CultureInfo.InvariantCulture,
                $"AirPlay: DNS-SD did not find {name} within {ResolveTimeout.TotalSeconds:0} s"));
            return null;
        }
        catch (Exception e) when (e is not OperationCanceledException)
        {
            _log.Info($"AirPlay: DNS-SD could not resolve {name}: {e.Message}");
            return null;
        }
    }

    public void Dispose()
    {
        lock (_gate)
        {
            if (_disposed) return;
            _disposed = true;
        }
        Detach();
        _resolver.Dispose();
        _http.Dispose();
    }

    private sealed class Sender(DacpRemote remote, IPAddress? address)
    {
        private readonly CancellationTokenSource _leaving = new();
        private DacpRemote _remote = remote;
        private IPAddress? _address = address;

        public Lock Gate { get; } = new();

        public CancellationToken Token => _leaving.Token;

        public Task<DacpService?>? Lookup { get; set; }

        public DacpRemote Remote
        {
            get { lock (Gate) return _remote; }
            set { lock (Gate) _remote = value; }
        }

        public IPAddress? Address
        {
            get { lock (Gate) return _address; }
            set { lock (Gate) _address = value; }
        }

        public (DacpRemote Remote, IPAddress? Address) Current
        {
            get { lock (Gate) return (_remote, _address); }
        }

        /// <summary>The service didn't answer: the next command resolves it again (its port may have changed).</summary>
        public void Forget(DacpService service)
        {
            lock (Gate)
            {
                if (Lookup is { IsCompletedSuccessfully: true } lookup && ReferenceEquals(lookup.Result, service)) Lookup = null;
            }
        }

        public void Cancel()
        {
            try
            {
                _leaving.Cancel();
            }
            catch (ObjectDisposedException)
            {
                // Already gone.
            }
        }
    }
}
