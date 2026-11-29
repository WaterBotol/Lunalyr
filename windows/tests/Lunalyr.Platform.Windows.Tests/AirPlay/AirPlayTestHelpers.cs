using System.Buffers.Binary;
using System.Security.Cryptography;
using System.Text;
using Lunalyr.Core.AirPlay.Channel;
using Lunalyr.Core.AirPlay.Pairing;
using Lunalyr.Core.AirPlay.Plist;
using Lunalyr.Core.AirPlay.Rtsp;
using Lunalyr.Core.Tests.AirPlay;
using Lunalyr.Platform.AirPlay;

namespace Lunalyr.Platform.Windows.Tests.AirPlay;

/// <summary>Records what would have been published over mDNS. Nothing reaches the network.</summary>
internal sealed class FakeServiceAdvertiser : IServiceAdvertiser
{
    private readonly Lock _gate = new();
    private readonly List<DnsServiceDescription> _registered = [];
    private readonly List<DnsServiceDescription> _live = [];

    /// <summary>Every registration, in order.</summary>
    public IReadOnlyList<DnsServiceDescription> Registered
    {
        get
        {
            lock (_gate) return [.. _registered];
        }
    }

    /// <summary>What is published right now.</summary>
    public IReadOnlyList<DnsServiceDescription> Live
    {
        get
        {
            lock (_gate) return [.. _live];
        }
    }

    public bool IsDisposed { get; private set; }

    public IDisposable Register(DnsServiceDescription service)
    {
        lock (_gate)
        {
            _registered.Add(service);
            _live.Add(service);
        }
        return new Registration(this, service);
    }

    public void Dispose() => IsDisposed = true;

    private sealed class Registration(FakeServiceAdvertiser owner, DnsServiceDescription service) : IDisposable
    {
        public void Dispose()
        {
            lock (owner._gate) owner._live.Remove(service);
        }
    }
}

/// <summary>A parsed RTSP response.</summary>
internal sealed record TestRtspResponse(int Status, Dictionary<string, string> Headers, byte[] Body)
{
    public PlistDictionary Plist() => BinaryPlistReader.ReadDictionary(Body);

    /// <summary>A whole response at the start of <paramref name="bytes"/>, and how many bytes it took.</summary>
    public static TestRtspResponse? TryParse(List<byte> bytes, out int length)
    {
        length = 0;
        var text = Encoding.Latin1.GetString([.. bytes]);
        var end = text.IndexOf("\r\n\r\n", StringComparison.Ordinal);
        if (end < 0) return null;
        var lines = text[..end].Split("\r\n");
        var headers = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
        foreach (var line in lines.Skip(1))
        {
            var colon = line.IndexOf(':', StringComparison.Ordinal);
            headers[line[..colon].Trim()] = line[(colon + 1)..].Trim();
        }
        var bodyLength = headers.TryGetValue("Content-Length", out var cl) ? int.Parse(cl, System.Globalization.CultureInfo.InvariantCulture) : 0;
        if (bytes.Count < end + 4 + bodyLength) return null;
        length = end + 4 + bodyLength;
        var status = int.Parse(lines[0].Split(' ')[1], System.Globalization.CultureInfo.InvariantCulture);
        return new TestRtspResponse(status, headers, [.. bytes.GetRange(end + 4, bodyLength)]);
    }
}

/// <summary>Plays an iPhone's part over a connection's bytes: requests out, responses back, encrypted once paired.</summary>
internal sealed class TestAirPlaySender(Stream stream) : IDisposable
{
    public static readonly TimeSpan Timeout = TimeSpan.FromSeconds(10);

    private readonly List<byte> _inbox = [];
    private EncryptedChannel? _channel;
    private int _cseq;

    public Stream Stream { get; } = stream;

    /// <summary>The pairing's values once paired (salt, both SRP public keys, both proofs, the shared secret): the log must hold none.</summary>
    public List<byte[]> Secrets { get; } = [];

    public async Task<TestRtspResponse> SendAsync(string method, string path, byte[]? body = null, string? contentType = null,
        params (string Name, string Value)[] headers)
    {
        var head = new StringBuilder($"{method} {path} RTSP/1.0\r\nCSeq: {++_cseq}\r\n");
        foreach (var (name, value) in headers) head.Append(name).Append(": ").Append(value).Append("\r\n");
        if (contentType is not null) head.Append("Content-Type: ").Append(contentType).Append("\r\n");
        if (body is { Length: > 0 }) head.Append("Content-Length: ").Append(body.Length).Append("\r\n");
        head.Append("\r\n");
        byte[] request = [.. Encoding.ASCII.GetBytes(head.ToString()), .. body ?? []];
        await Stream.WriteAsync(_channel is null ? request : _channel.Outgoing.Encrypt(request));
        return await ReadResponseAsync();
    }

    public Task<TestRtspResponse> SendPlistAsync(string method, string path, PlistValue body) =>
        SendAsync(method, path, BinaryPlistWriter.Write(body), RtspContentTypes.BinaryPlist);

    /// <summary>Transient pair-setup with PIN 3939; everything after it is encrypted.</summary>
    public async Task PairAsync()
    {
        var m1 = Tlv8.Encode((Tlv8Type.Method, [0]), (Tlv8Type.State, [1]), (Tlv8Type.Flags, [0x10]));
        var m2 = await SendAsync("POST", "/pair-setup", m1, RtspContentTypes.OctetStream);
        Assert.Equal(200, m2.Status);
        var items = Tlv8.Decode(m2.Body);
        var client = new SrpTestClient("3939", 0x1234567890ABCDEF);
        var proof = client.Prove(Tlv8.Find(items, Tlv8Type.Salt)!, Tlv8.Find(items, Tlv8Type.PublicKey)!);
        var m3 = Tlv8.Encode((Tlv8Type.State, [3]), (Tlv8Type.PublicKey, client.PublicKey), (Tlv8Type.Proof, proof));
        var m4 = await SendAsync("POST", "/pair-setup", m3, RtspContentTypes.OctetStream);
        Assert.Equal(200, m4.Status);
        Assert.Equal(client.ExpectedServerProof, Tlv8.Find(Tlv8.Decode(m4.Body), Tlv8Type.Proof));
        Secrets.AddRange([Tlv8.Find(items, Tlv8Type.Salt)!, Tlv8.Find(items, Tlv8Type.PublicKey)!, client.PublicKey, proof,
            client.ExpectedServerProof!, client.SessionKey!]);
        _channel = EncryptedChannel.ForControlClient(client.SessionKey!);
    }

    /// <summary>True once the receiver has closed the connection.</summary>
    public async Task<bool> ClosedAsync()
    {
        var buffer = new byte[256];
        using var timeout = new CancellationTokenSource(Timeout);
        return await Stream.ReadAsync(buffer, timeout.Token) == 0;
    }

    private async Task<TestRtspResponse> ReadResponseAsync()
    {
        var buffer = new byte[16 * 1024];
        using var timeout = new CancellationTokenSource(Timeout);
        while (true)
        {
            if (TestRtspResponse.TryParse(_inbox, out var length) is { } response)
            {
                _inbox.RemoveRange(0, length);
                return response;
            }
            var read = await Stream.ReadAsync(buffer, timeout.Token);
            if (read == 0) throw new IOException("The receiver closed the connection.");
            _inbox.AddRange(_channel is null ? buffer.AsSpan(0, read) : _channel.Incoming.Decrypt(buffer.AsSpan(0, read)));
        }
    }

    public void Dispose()
    {
        _channel?.Dispose();
        Stream.Dispose();
    }
}

internal static class AirPlayPackets
{
    public static readonly byte[] Shk = [.. Enumerable.Range(100, 32).Select(i => (byte)i)];

    /// <summary>A sealed buffered block (without its length prefix).</summary>
    public static byte[] Buffered(uint sequence, uint timestamp, byte[] payload, byte[]? key = null)
    {
        var header = new byte[12];
        BinaryPrimitives.WriteUInt32BigEndian(header, sequence);
        BinaryPrimitives.WriteUInt32BigEndian(header.AsSpan(4), timestamp);
        BinaryPrimitives.WriteUInt32BigEndian(header.AsSpan(8), 0x12345678);
        return Seal(header, payload, sequence + 1000UL, key);
    }

    /// <summary>A sealed realtime RTP datagram.</summary>
    public static byte[] Realtime(ushort sequence, uint timestamp, byte[] payload)
    {
        var header = new byte[12];
        header[0] = 0x80;
        header[1] = 0x60;
        BinaryPrimitives.WriteUInt16BigEndian(header.AsSpan(2), sequence);
        BinaryPrimitives.WriteUInt32BigEndian(header.AsSpan(4), timestamp);
        BinaryPrimitives.WriteUInt32BigEndian(header.AsSpan(8), 0x12345678);
        return Seal(header, payload, sequence + 5000UL, null);
    }

    /// <summary>The buffered stream's wire form: [uint16 BE length including itself][block].</summary>
    public static byte[] Framed(byte[] block)
    {
        var framed = new byte[block.Length + 2];
        BinaryPrimitives.WriteUInt16BigEndian(framed, (ushort)framed.Length);
        block.CopyTo(framed, 2);
        return framed;
    }

    /// <summary>A recognisable fake AAC frame for packet <paramref name="index"/>.</summary>
    public static byte[] Payload(int index) => [.. Enumerable.Range(0, 40 + index % 7).Select(i => (byte)(index * 3 + i))];

    private static byte[] Seal(byte[] header, byte[] payload, ulong nonceValue, byte[]? key)
    {
        using var cipher = new ChaCha20Poly1305(key ?? Shk);
        var nonce8 = new byte[8];
        BinaryPrimitives.WriteUInt64LittleEndian(nonce8, nonceValue);
        var nonce = new byte[12];
        nonce8.CopyTo(nonce, 4);
        var ciphertext = new byte[payload.Length];
        var tag = new byte[16];
        cipher.Encrypt(nonce, payload, ciphertext, tag, header.AsSpan(4, 8));
        return [.. header, .. ciphertext, .. tag, .. nonce8];
    }
}

internal static class Eventually
{
    /// <summary>Waits for <paramref name="condition"/>, failing after a generous timeout.</summary>
    public static async Task True(Func<bool> condition, string what)
    {
        var deadline = DateTime.UtcNow + TestAirPlaySender.Timeout;
        while (!condition())
        {
            if (DateTime.UtcNow > deadline) Assert.Fail("Timed out waiting for " + what);
            await Task.Delay(5);
        }
    }
}

internal static class Dmap
{
    /// <summary>A DMAP metadata body: an outer mlit container, then items.</summary>
    public static byte[] Body(params (string Tag, byte[] Value)[] items)
    {
        var inner = new List<byte>();
        foreach (var (tag, value) in items)
        {
            inner.AddRange(Encoding.ASCII.GetBytes(tag));
            var length = new byte[4];
            BinaryPrimitives.WriteUInt32BigEndian(length, (uint)value.Length);
            inner.AddRange(length);
            inner.AddRange(value);
        }
        var outer = new byte[8];
        Encoding.ASCII.GetBytes("mlit").CopyTo(outer, 0);
        BinaryPrimitives.WriteUInt32BigEndian(outer.AsSpan(4), (uint)inner.Count);
        return [.. outer, .. inner];
    }

    public static byte[] Text(string value) => Encoding.UTF8.GetBytes(value);

    public static byte[] UInt32(uint value)
    {
        var bytes = new byte[4];
        BinaryPrimitives.WriteUInt32BigEndian(bytes, value);
        return bytes;
    }
}
