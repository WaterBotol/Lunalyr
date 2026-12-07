// The socket layer the AirPlay receiver runs on, small enough to fake: TCP listeners that hand out one stream per
// accepted client, UDP ports that receive datagrams, and this machine's addresses. The real one is
// SocketAirPlayTransport; tests drive a whole receiver over in-memory streams without opening a socket.

using System.Net;

namespace Lunalyr.Platform.AirPlay;

/// <summary>Opens the receiver's sockets. Every port is closed by disposing what returned it.</summary>
public interface IAirPlayTransport
{
    /// <summary>
    /// Listens for TCP clients on <paramref name="port"/> (0 = any free port), on IPv4 and IPv6 where both exist.
    /// </summary>
    /// <exception cref="AirPlayPortInUseException">That port is taken.</exception>
    IAirPlayTcpListener ListenTcp(int port);

    /// <summary>Binds a UDP port (any free one), on IPv4 and IPv6 where both exist.</summary>
    IAirPlayUdpPort BindUdp();

    /// <summary>The addresses of the up, non-loopback interfaces, IPv4 first.</summary>
    IReadOnlyList<string> LocalAddresses();
}

/// <summary>A listening TCP port.</summary>
public interface IAirPlayTcpListener : IDisposable
{
    int Port { get; }

    /// <summary>The next client. Throws <see cref="OperationCanceledException"/> or <see cref="ObjectDisposedException"/>
    /// once the listener is closed.</summary>
    ValueTask<IAirPlayTcpClient> AcceptAsync(CancellationToken cancellationToken);
}

/// <summary>One accepted TCP client. Disposing closes the connection.</summary>
public interface IAirPlayTcpClient : IDisposable
{
    /// <summary>The connection's bytes, both ways.</summary>
    Stream Stream { get; }

    /// <summary>The peer as "ip:port" (IPv4-mapped addresses shown as IPv4).</summary>
    string RemoteAddress { get; }

    /// <summary>
    /// The peer's address with its IPv6 scope (IPv4-mapped addresses as IPv4), or null when unknown: where the sender's
    /// remote-control commands go.
    /// </summary>
    IPAddress? RemoteIPAddress => null;
}

/// <summary>A bound UDP port.</summary>
public interface IAirPlayUdpPort : IDisposable
{
    int Port { get; }

    /// <summary>Receives one datagram into <paramref name="buffer"/> and returns its length.</summary>
    ValueTask<int> ReceiveAsync(Memory<byte> buffer, CancellationToken cancellationToken);
}

/// <summary>The port asked for is already in use.</summary>
public sealed class AirPlayPortInUseException(int port, Exception? inner = null)
    : IOException($"Port {port} is already in use.", inner)
{
    public int Port { get; } = port;
}
