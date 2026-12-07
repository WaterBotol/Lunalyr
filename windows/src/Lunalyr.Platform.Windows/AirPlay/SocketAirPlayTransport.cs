// The real socket layer: dual-mode (IPv6 with IPv4-mapped) sockets where the machine has IPv6, plain IPv4 where it
// doesn't. Only AirPlayReceiver.Start ever creates one; tests use an in-memory transport.
// Every accepted TCP connection (RTSP, events, buffered audio) gets TCP keepalive, so a phone that drops off Wi-Fi
// without a goodbye frees the single receiver slot within about half a minute (no protocol idle timer).

using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;

namespace Lunalyr.Platform.AirPlay;

/// <summary>TCP keepalive for accepted connections: the first probe after <paramref name="Time"/> idle, then every
/// <paramref name="Interval"/>, and the connection is dropped after <paramref name="RetryCount"/> unanswered probes.</summary>
public sealed record AirPlayKeepAlive(TimeSpan Time, TimeSpan Interval, int RetryCount)
{
    /// <summary>10 s idle, then a probe every 5 s, 3 probes: a vanished sender is noticed within about 25 s.</summary>
    public static AirPlayKeepAlive Default { get; } = new(TimeSpan.FromSeconds(10), TimeSpan.FromSeconds(5), 3);

    /// <summary>The longest an idle connection to a vanished peer stays open.</summary>
    public TimeSpan DeadPeerNoticedWithin => Time + Interval * RetryCount;

    /// <summary>The values as the socket options take them: whole seconds, at least 1, and the probe count.</summary>
    public (int TimeSeconds, int IntervalSeconds, int RetryCount) SocketValues =>
        (Math.Max(1, (int)Math.Ceiling(Time.TotalSeconds)), Math.Max(1, (int)Math.Ceiling(Interval.TotalSeconds)), Math.Max(1, RetryCount));
}

/// <summary>Sockets for the AirPlay receiver.</summary>
/// <param name="keepAlive">Keepalive for accepted TCP connections (default <see cref="AirPlayKeepAlive.Default"/>).</param>
public sealed class SocketAirPlayTransport(AirPlayKeepAlive? keepAlive = null) : IAirPlayTransport
{
    /// <summary>What accepted connections get.</summary>
    public AirPlayKeepAlive KeepAlive { get; } = keepAlive ?? AirPlayKeepAlive.Default;

    public IAirPlayTcpListener ListenTcp(int port)
    {
        var socket = NewSocket(SocketType.Stream, ProtocolType.Tcp, out var any);
        try
        {
            socket.Bind(new IPEndPoint(any, port));
            socket.Listen(16);
        }
        catch (SocketException e) when (e.SocketErrorCode is SocketError.AddressAlreadyInUse or SocketError.AccessDenied)
        {
            socket.Dispose();
            throw new AirPlayPortInUseException(port, e);
        }
        catch
        {
            socket.Dispose();
            throw;
        }
        return new TcpListenerPort(socket, KeepAlive);
    }

    public IAirPlayUdpPort BindUdp()
    {
        var socket = NewSocket(SocketType.Dgram, ProtocolType.Udp, out var any);
        try
        {
            socket.Bind(new IPEndPoint(any, 0));
        }
        catch
        {
            socket.Dispose();
            throw;
        }
        return new UdpPort(socket);
    }

    public IReadOnlyList<string> LocalAddresses()
    {
        var v4 = new List<string>();
        var v6 = new List<string>();
        try
        {
            foreach (var nic in NetworkInterface.GetAllNetworkInterfaces())
            {
                if (nic.OperationalStatus != OperationalStatus.Up || nic.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                foreach (var unicast in nic.GetIPProperties().UnicastAddresses)
                {
                    var address = unicast.Address;
                    if (IPAddress.IsLoopback(address)) continue;
                    if (address.AddressFamily == AddressFamily.InterNetwork) v4.Add(address.ToString());
                    else if (address.AddressFamily == AddressFamily.InterNetworkV6) v6.Add(WithoutScope(address));
                }
            }
        }
        catch (NetworkInformationException)
        {
        }
        return [.. v4.Distinct(), .. v6.Distinct()];
    }

    /// <summary>"ip:port" for <paramref name="endPoint"/>, IPv4-mapped addresses shown as IPv4.</summary>
    internal static string Describe(EndPoint? endPoint)
    {
        if (endPoint is not IPEndPoint ip) return "unknown:0";
        var address = ip.Address.IsIPv4MappedToIPv6 ? ip.Address.MapToIPv4() : ip.Address;
        return address.AddressFamily == AddressFamily.InterNetworkV6
            ? "[" + WithoutScope(address) + "]:" + ip.Port
            : address + ":" + ip.Port;
    }

    private static string WithoutScope(IPAddress address)
    {
        var text = address.ToString();
        var percent = text.IndexOf('%', StringComparison.Ordinal);
        return percent >= 0 ? text[..percent] : text;
    }

    private static Socket NewSocket(SocketType type, ProtocolType protocol, out IPAddress any)
    {
        if (Socket.OSSupportsIPv6)
        {
            any = IPAddress.IPv6Any;
            return new Socket(AddressFamily.InterNetworkV6, type, protocol) { DualMode = true };
        }
        any = IPAddress.Any;
        return new Socket(AddressFamily.InterNetwork, type, protocol);
    }

    /// <summary>Turns keepalive on with <paramref name="keepAlive"/>'s timing where Windows takes it (the retry count needs
    /// Windows 10 1703 or later); a socket that refuses the timing keeps the system's.</summary>
    internal static void ApplyKeepAlive(Socket socket, AirPlayKeepAlive keepAlive)
    {
        var (time, interval, retries) = keepAlive.SocketValues;
        try
        {
            socket.SetSocketOption(SocketOptionLevel.Socket, SocketOptionName.KeepAlive, true);
            socket.SetSocketOption(SocketOptionLevel.Tcp, SocketOptionName.TcpKeepAliveTime, time);
            socket.SetSocketOption(SocketOptionLevel.Tcp, SocketOptionName.TcpKeepAliveInterval, interval);
            socket.SetSocketOption(SocketOptionLevel.Tcp, SocketOptionName.TcpKeepAliveRetryCount, retries);
        }
        catch (Exception e) when (e is SocketException or PlatformNotSupportedException)
        {
            // Keepalive stays as Windows gives it (on with its own timing, if the first option took).
        }
    }

    private sealed class TcpListenerPort(Socket socket, AirPlayKeepAlive keepAlive) : IAirPlayTcpListener
    {
        public int Port { get; } = ((IPEndPoint)socket.LocalEndPoint!).Port;

        public async ValueTask<IAirPlayTcpClient> AcceptAsync(CancellationToken cancellationToken)
        {
            var client = await socket.AcceptAsync(cancellationToken).ConfigureAwait(false);
            client.NoDelay = true;
            ApplyKeepAlive(client, keepAlive);
            return new TcpClientConnection(client);
        }

        public void Dispose() => socket.Dispose();
    }

    private sealed class TcpClientConnection(Socket socket) : IAirPlayTcpClient
    {
        public Stream Stream { get; } = new NetworkStream(socket, ownsSocket: true);

        public string RemoteAddress { get; } = Describe(socket.RemoteEndPoint);

        public IPAddress? RemoteIPAddress { get; } = socket.RemoteEndPoint is IPEndPoint ip
            ? ip.Address.IsIPv4MappedToIPv6 ? ip.Address.MapToIPv4() : ip.Address
            : null;

        public void Dispose() => Stream.Dispose();
    }

    private sealed class UdpPort(Socket socket) : IAirPlayUdpPort
    {
        public int Port { get; } = ((IPEndPoint)socket.LocalEndPoint!).Port;

        public async ValueTask<int> ReceiveAsync(Memory<byte> buffer, CancellationToken cancellationToken)
        {
            while (true)
            {
                try
                {
                    return await socket.ReceiveAsync(buffer, SocketFlags.None, cancellationToken).ConfigureAwait(false);
                }
                catch (SocketException e) when (e.SocketErrorCode is SocketError.ConnectionReset or SocketError.MessageSize)
                {
                    // An ICMP "port unreachable" for an earlier send, or a datagram too big for the buffer: skip it.
                }
            }
        }

        public void Dispose() => socket.Dispose();
    }
}
