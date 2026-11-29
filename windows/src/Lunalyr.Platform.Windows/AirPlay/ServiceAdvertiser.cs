// Bonjour (mDNS/DNS-SD) publication, behind a small interface: the real one is Windows' own responder in dnsapi.dll
// (DnsSdServiceAdvertiser); tests record what would have been published. AirPlayBonjour turns the core's
// advertisement into the two services senders browse for and re-publishes them when the TXT changes.

using Lunalyr.Core.AirPlay.Advertising;
using Lunalyr.Core.Logging;

namespace Lunalyr.Platform.AirPlay;

/// <summary>One DNS-SD service instance to publish.</summary>
/// <param name="InstanceName">The instance's own label ("Lunalyr"), unescaped.</param>
/// <param name="ServiceType">"_airplay._tcp".</param>
/// <param name="HostName">The host the SRV record points at ("mypc.local").</param>
/// <param name="Port">The service's TCP port.</param>
/// <param name="Txt">The TXT record's key/value pairs, in order.</param>
public sealed record DnsServiceDescription(string InstanceName, string ServiceType, string HostName, int Port,
    IReadOnlyList<KeyValuePair<string, string>> Txt)
{
    /// <summary>"Lunalyr._airplay._tcp.local", with dots and backslashes in the instance label escaped.</summary>
    public string FullName =>
        InstanceName.Replace("\\", "\\\\", StringComparison.Ordinal).Replace(".", "\\.", StringComparison.Ordinal)
        + "." + ServiceType + ".local";

    public bool SameAs(DnsServiceDescription other) =>
        InstanceName == other.InstanceName && ServiceType == other.ServiceType && HostName == other.HostName
        && Port == other.Port && Txt.SequenceEqual(other.Txt);
}

/// <summary>Publishes DNS-SD services.</summary>
public interface IServiceAdvertiser : IDisposable
{
    /// <summary>Starts publishing <paramref name="service"/>. Disposing the result withdraws it; that call may wait
    /// briefly for the withdrawal so a quick re-publish of the same name works.</summary>
    IDisposable Register(DnsServiceDescription service);
}

/// <summary>
/// The receiver's two Bonjour services: <c>&lt;name&gt;._airplay._tcp</c> and
/// <c>&lt;DEVICEID&gt;@&lt;name&gt;._raop._tcp</c>, both on the RTSP port. Calls into the advertiser run in order on a
/// background chain, so a slot change never holds up an RTSP reply; <see cref="Withdraw"/> waits for the chain.
/// Thread-safe.
/// </summary>
public sealed class AirPlayBonjour : IDisposable
{
    private static readonly TimeSpan WithdrawWait = TimeSpan.FromSeconds(5);

    private readonly IServiceAdvertiser _advertiser;
    private readonly string _name;
    private readonly AirPlayIdentity _identity;
    private readonly string _appVersion;
    private readonly string _hostName;
    private readonly int _port;
    private readonly CategoryLogger _log;
    private readonly Lock _gate = new();
    private readonly List<(DnsServiceDescription Service, IDisposable Registration)> _published = [];
    private Task _chain = Task.CompletedTask;
    private bool _withdrawn;

    public AirPlayBonjour(IServiceAdvertiser advertiser, string name, AirPlayIdentity identity, string appVersion, string hostName,
        int port, Logger? logger = null)
    {
        _advertiser = advertiser ?? throw new ArgumentNullException(nameof(advertiser));
        _name = name ?? throw new ArgumentNullException(nameof(name));
        _identity = identity ?? throw new ArgumentNullException(nameof(identity));
        _appVersion = appVersion ?? throw new ArgumentNullException(nameof(appVersion));
        _hostName = hostName ?? throw new ArgumentNullException(nameof(hostName));
        _port = port;
        _log = (logger ?? Logger.Null).Player;
    }

    /// <summary>This PC's mDNS host name ("mypc.local"): its DNS host name, which Windows' responder answers for.</summary>
    public static string LocalHostName()
    {
        var name = System.Net.Dns.GetHostName(); // the local name only; no lookup goes out
        var dot = name.IndexOf('.', StringComparison.Ordinal);
        return (dot > 0 ? name[..dot] : name).ToLowerInvariant() + ".local";
    }

    /// <summary>The two services for the given slot state.</summary>
    public IReadOnlyList<DnsServiceDescription> Services(bool inUse)
    {
        var advertisement = new AirPlayAdvertisement(_name, _identity, _appVersion, inUse);
        return
        [
            new(_name, AirPlayAdvertisement.AirPlayService, _hostName, _port, advertisement.AirPlayTxt()),
            new(advertisement.RaopInstanceName, AirPlayAdvertisement.RaopService, _hostName, _port, advertisement.RaopTxt()),
        ];
    }

    /// <summary>Publishes (or re-publishes, when the TXT changed) the services for <paramref name="inUse"/>.</summary>
    public void Publish(bool inUse)
    {
        var services = Services(inUse);
        Enqueue(() =>
        {
            for (var i = 0; i < services.Count; i++)
            {
                var service = services[i];
                var existing = _published.FindIndex(p => p.Service.ServiceType == service.ServiceType);
                if (existing >= 0)
                {
                    if (_published[existing].Service.SameAs(service)) continue;
                    Release(_published[existing]);
                    _published.RemoveAt(existing);
                }
                try
                {
                    _published.Add((service, _advertiser.Register(service)));
                }
                catch (Exception e)
                {
                    _log.Warn($"AirPlay: could not advertise {service.ServiceType}", e);
                }
            }
        });
    }

    /// <summary>Withdraws everything and waits (briefly) until it is gone. Later calls do nothing.</summary>
    public void Withdraw()
    {
        Task chain;
        lock (_gate)
        {
            if (_withdrawn) return;
            _withdrawn = true;
            chain = _chain = _chain.ContinueWith(_ =>
            {
                foreach (var published in _published) Release(published);
                _published.Clear();
            }, CancellationToken.None, TaskContinuationOptions.None, TaskScheduler.Default);
        }
        if (!chain.Wait(WithdrawWait)) _log.Warn("AirPlay: withdrawing the Bonjour services is taking long");
    }

    /// <summary>Completes when every call so far has reached the advertiser (for tests).</summary>
    internal Task Idle
    {
        get
        {
            lock (_gate) return _chain;
        }
    }

    public void Dispose() => Withdraw();

    private void Enqueue(Action work)
    {
        lock (_gate)
        {
            if (_withdrawn) return;
            _chain = _chain.ContinueWith(_ => work(), CancellationToken.None, TaskContinuationOptions.None, TaskScheduler.Default);
        }
    }

    private void Release((DnsServiceDescription Service, IDisposable Registration) published)
    {
        try
        {
            published.Registration.Dispose();
        }
        catch (Exception e)
        {
            _log.Warn($"AirPlay: could not withdraw {published.Service.ServiceType}", e);
        }
    }
}
