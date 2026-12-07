using System.Threading.Channels;
using Lunalyr.Platform.AirPlay;

namespace Lunalyr.Platform.Windows.Tests.AirPlay;

/// <summary>
/// An AirPlay transport with no sockets: listeners and UDP ports are channels, connections are in-memory duplex
/// streams. Tests connect to its ports as a sender would and check afterwards that everything was closed.
/// </summary>
internal sealed class InMemoryAirPlayTransport : IAirPlayTransport
{
    private readonly Lock _gate = new();
    private readonly Dictionary<int, FakeListener> _listeners = [];
    private readonly Dictionary<int, FakeUdpPort> _udp = [];
    private readonly List<FakeClient> _clients = [];
    private int _nextPort = 50000;

    /// <summary>Ports that report "in use".</summary>
    public HashSet<int> BusyPorts { get; } = [];

    public IReadOnlyList<string> Addresses { get; set; } = ["192.168.1.50", "fe80::1"];

    public IAirPlayTcpListener ListenTcp(int port)
    {
        lock (_gate)
        {
            if (BusyPorts.Contains(port) || _listeners.TryGetValue(port, out var taken) && !taken.IsClosed)
                throw new AirPlayPortInUseException(port);
            if (port == 0) port = _nextPort++;
            var listener = new FakeListener(port);
            _listeners[port] = listener;
            return listener;
        }
    }

    public IAirPlayUdpPort BindUdp()
    {
        lock (_gate)
        {
            var port = new FakeUdpPort(_nextPort++);
            _udp[port.Port] = port;
            return port;
        }
    }

    public IReadOnlyList<string> LocalAddresses() => Addresses;

    /// <summary>Connects to a listening port; returns the sender's end of the connection.</summary>
    public DuplexStream Connect(int port, string remoteAddress = "192.168.1.20:50123")
    {
        FakeListener listener;
        lock (_gate)
        {
            if (!_listeners.TryGetValue(port, out listener!) || listener.IsClosed) throw new IOException($"Nothing listens on {port}.");
        }
        var (senderEnd, receiverEnd) = DuplexStream.CreatePair();
        var client = new FakeClient(receiverEnd, remoteAddress);
        lock (_gate) _clients.Add(client);
        if (!listener.Offer(client)) throw new IOException($"Port {port} closed.");
        return senderEnd;
    }

    /// <summary>Sends a datagram to a bound UDP port.</summary>
    public void SendDatagram(int port, byte[] datagram)
    {
        FakeUdpPort target;
        lock (_gate)
        {
            if (!_udp.TryGetValue(port, out target!)) throw new IOException($"Nothing is bound to {port}.");
        }
        target.Deliver(datagram);
    }

    /// <summary>Listeners, UDP ports and accepted connections not closed yet.</summary>
    public IReadOnlyList<string> StillOpen()
    {
        lock (_gate)
        {
            return
            [
                .. _listeners.Values.Where(l => !l.IsClosed).Select(l => "tcp " + l.Port),
                .. _udp.Values.Where(u => !u.IsClosed).Select(u => "udp " + u.Port),
                .. _clients.Where(c => !c.IsClosed).Select(c => "client " + c.RemoteAddress),
            ];
        }
    }

    public int TcpListenersOpened
    {
        get
        {
            lock (_gate) return _listeners.Count;
        }
    }

    private sealed class FakeListener(int port) : IAirPlayTcpListener
    {
        private readonly Channel<IAirPlayTcpClient> _pending = Channel.CreateUnbounded<IAirPlayTcpClient>();

        public int Port { get; } = port;

        public bool IsClosed { get; private set; }

        public bool Offer(IAirPlayTcpClient client) => _pending.Writer.TryWrite(client);

        public async ValueTask<IAirPlayTcpClient> AcceptAsync(CancellationToken cancellationToken)
        {
            try
            {
                return await _pending.Reader.ReadAsync(cancellationToken).ConfigureAwait(false);
            }
            catch (ChannelClosedException)
            {
                throw new ObjectDisposedException(nameof(FakeListener));
            }
        }

        public void Dispose()
        {
            IsClosed = true;
            _pending.Writer.TryComplete();
        }
    }

    private sealed class FakeClient(DuplexStream stream, string remoteAddress) : IAirPlayTcpClient
    {
        public Stream Stream { get; } = stream;

        public string RemoteAddress { get; } = remoteAddress;

        public System.Net.IPAddress? RemoteIPAddress { get; } =
            System.Net.IPEndPoint.TryParse(remoteAddress, out var endPoint) ? endPoint.Address : null;

        public bool IsClosed { get; private set; }

        public void Dispose()
        {
            IsClosed = true;
            Stream.Dispose();
        }
    }

    private sealed class FakeUdpPort(int port) : IAirPlayUdpPort
    {
        private readonly Channel<byte[]> _datagrams = Channel.CreateUnbounded<byte[]>();

        public int Port { get; } = port;

        public bool IsClosed { get; private set; }

        public void Deliver(byte[] datagram) => _datagrams.Writer.TryWrite(datagram);

        public async ValueTask<int> ReceiveAsync(Memory<byte> buffer, CancellationToken cancellationToken)
        {
            byte[] datagram;
            try
            {
                datagram = await _datagrams.Reader.ReadAsync(cancellationToken).ConfigureAwait(false);
            }
            catch (ChannelClosedException)
            {
                throw new ObjectDisposedException(nameof(FakeUdpPort));
            }
            datagram.CopyTo(buffer);
            return datagram.Length;
        }

        public void Dispose()
        {
            IsClosed = true;
            _datagrams.Writer.TryComplete();
        }
    }
}

/// <summary>One end of an in-memory connection. Closing either end ends both directions.</summary>
internal sealed class DuplexStream : Stream
{
    private readonly Channel<byte[]> _incoming;
    private readonly Channel<byte[]> _outgoing;
    private byte[]? _chunk;
    private int _offset;

    private DuplexStream(Channel<byte[]> incoming, Channel<byte[]> outgoing)
    {
        _incoming = incoming;
        _outgoing = outgoing;
    }

    public static (DuplexStream A, DuplexStream B) CreatePair()
    {
        var ab = Channel.CreateUnbounded<byte[]>();
        var ba = Channel.CreateUnbounded<byte[]>();
        return (new DuplexStream(ba, ab), new DuplexStream(ab, ba));
    }

    public override bool CanRead => true;
    public override bool CanSeek => false;
    public override bool CanWrite => true;
    public override long Length => throw new NotSupportedException();

    public override long Position
    {
        get => throw new NotSupportedException();
        set => throw new NotSupportedException();
    }

    public override async ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken cancellationToken = default)
    {
        if (_chunk is null)
        {
            if (!await _incoming.Reader.WaitToReadAsync(cancellationToken).ConfigureAwait(false)) return 0;
            if (!_incoming.Reader.TryRead(out _chunk)) return 0;
            _offset = 0;
        }
        var count = Math.Min(buffer.Length, _chunk.Length - _offset);
        _chunk.AsMemory(_offset, count).CopyTo(buffer);
        _offset += count;
        if (_offset >= _chunk.Length) _chunk = null;
        return count;
    }

    public override Task<int> ReadAsync(byte[] buffer, int offset, int count, CancellationToken cancellationToken) =>
        ReadAsync(buffer.AsMemory(offset, count), cancellationToken).AsTask();

    public override int Read(byte[] buffer, int offset, int count) => ReadAsync(buffer, offset, count).GetAwaiter().GetResult();

    public override ValueTask WriteAsync(ReadOnlyMemory<byte> buffer, CancellationToken cancellationToken = default)
    {
        if (!_outgoing.Writer.TryWrite(buffer.ToArray())) throw new IOException("The connection is closed.");
        return ValueTask.CompletedTask;
    }

    public override Task WriteAsync(byte[] buffer, int offset, int count, CancellationToken cancellationToken) =>
        WriteAsync(buffer.AsMemory(offset, count), cancellationToken).AsTask();

    public override void Write(byte[] buffer, int offset, int count) => WriteAsync(buffer, offset, count).GetAwaiter().GetResult();

    public override void Flush()
    {
    }

    public override Task FlushAsync(CancellationToken cancellationToken) => Task.CompletedTask;

    public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();

    public override void SetLength(long value) => throw new NotSupportedException();

    protected override void Dispose(bool disposing)
    {
        _incoming.Writer.TryComplete();
        _outgoing.Writer.TryComplete();
        base.Dispose(disposing);
    }
}
