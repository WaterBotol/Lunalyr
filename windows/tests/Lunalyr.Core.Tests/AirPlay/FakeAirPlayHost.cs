using System.Text;
using Lunalyr.Core.AirPlay;
using Lunalyr.Core.AirPlay.Channel;
using Lunalyr.Core.AirPlay.Pairing;
using Lunalyr.Core.AirPlay.Plist;
using Lunalyr.Core.AirPlay.Rtsp;

namespace Lunalyr.Core.Tests.AirPlay;

/// <summary>The receiver's single active-sender slot, shared by fake hosts.</summary>
internal sealed class FakeReceiverSlot
{
    public AirPlayReceiverSession? Owner { get; set; }

    public int Releases { get; set; }
}

/// <summary>A host that hands out made-up ports and records what the session asked for. No sockets.</summary>
internal sealed class FakeAirPlayHost(FakeReceiverSlot? slot = null) : IAirPlayReceiverHost
{
    public FakeReceiverSlot Slot { get; } = slot ?? new FakeReceiverSlot();

    public List<AirPlayReceiverEvent> Events { get; } = [];

    public List<string> Opened { get; } = [];

    public IReadOnlyList<string> LocalAddresses { get; set; } = ["192.168.1.50", "fe80::1"];

    public bool IsReceiverInUse => Slot.Owner is not null;

    public bool TryClaimReceiver(AirPlayReceiverSession session)
    {
        if (Slot.Owner is not null && Slot.Owner != session) return false;
        Slot.Owner = session;
        return true;
    }

    public void ReleaseReceiver(AirPlayReceiverSession session)
    {
        Assert.Same(Slot.Owner, session);
        Slot.Owner = null;
        Slot.Releases++;
    }

    public int OpenEventListener(AirPlayReceiverSession session) => Open("event", 51000);

    public int OpenBufferedDataListener(AirPlayReceiverSession session, AirPlayStreamSetup stream) => Open("buffered", 52000);

    public int OpenRealtimeDataPort(AirPlayReceiverSession session, AirPlayStreamSetup stream) => Open("realtime", 53000);

    public int OpenControlPort(AirPlayReceiverSession session, AirPlayStreamSetup stream) => Open("control", 54000);

    public void OnEvent(AirPlayReceiverSession session, AirPlayReceiverEvent receiverEvent) => Events.Add(receiverEvent);

    public T Last<T>() where T : AirPlayReceiverEvent => Events.OfType<T>().Last();

    private int Open(string what, int port)
    {
        Opened.Add(what);
        return port;
    }
}

/// <summary>Plays the sender's part over an <see cref="AirPlayConnection"/>: bytes only, as a socket would carry them.</summary>
internal sealed class FakeSender(AirPlayConnection connection) : IDisposable
{
    private int _cseq;
    private EncryptedChannel? _channel;

    public AirPlayConnection Connection { get; } = connection;

    public bool LastClose { get; private set; }

    public static byte[] RequestBytes(string method, string path, byte[]? body, string? contentType, int? cseq,
        params (string Name, string Value)[] headers)
    {
        var head = new StringBuilder($"{method} {path} RTSP/1.0\r\n");
        if (cseq is { } c) head.Append("CSeq: ").Append(c).Append("\r\n");
        foreach (var (name, value) in headers) head.Append(name).Append(": ").Append(value).Append("\r\n");
        if (contentType is not null) head.Append("Content-Type: ").Append(contentType).Append("\r\n");
        if (body is { Length: > 0 }) head.Append("Content-Length: ").Append(body.Length).Append("\r\n");
        head.Append("\r\n");
        return [.. Encoding.ASCII.GetBytes(head.ToString()), .. body ?? []];
    }

    /// <summary>Sends one request and parses the one response.</summary>
    public RtspTestResponse Send(string method, string path, byte[]? body = null, string? contentType = null,
        params (string Name, string Value)[] headers)
    {
        var bytes = RequestBytes(method, path, body, contentType, ++_cseq, headers);
        return Single(SendRaw(bytes));
    }

    public RtspTestResponse SendPlist(string method, string path, PlistValue body) =>
        Send(method, path, BinaryPlistWriter.Write(body), RtspContentTypes.BinaryPlist);

    /// <summary>Sends bytes (encrypting them once paired) and returns the decrypted reply bytes.</summary>
    public byte[] SendRaw(byte[] plaintext)
    {
        var wire = _channel is null ? plaintext : _channel.Outgoing.Encrypt(plaintext);
        var output = Connection.Receive(wire);
        LastClose = output.Close;
        return _channel is null ? output.Send : _channel.Incoming.Decrypt(output.Send);
    }

    /// <summary>Runs transient pair-setup; afterwards everything is encrypted.</summary>
    public void Pair(string pin = "3939")
    {
        var m2 = Send("POST", "/pair-setup", TransientPairSetupTests.M1, RtspContentTypes.OctetStream);
        Assert.Equal(200, m2.Status);
        var items = Tlv8.Decode(m2.Body);
        var client = new SrpTestClient(pin, 0x1234567890ABCDEF);
        var proof = client.Prove(Tlv8.Find(items, Tlv8Type.Salt)!, Tlv8.Find(items, Tlv8Type.PublicKey)!);
        var m3 = Tlv8.Encode((Tlv8Type.State, [3]), (Tlv8Type.PublicKey, client.PublicKey), (Tlv8Type.Proof, proof));
        var m4 = Send("POST", "/pair-setup", m3, RtspContentTypes.OctetStream);
        Assert.Equal(200, m4.Status);
        Assert.Equal(client.ExpectedServerProof, Tlv8.Find(Tlv8.Decode(m4.Body), Tlv8Type.Proof));
        StartEncryption(client.SessionKey!);
    }

    public SrpTestClient PairPrefix(out byte[] m3)
    {
        var m2 = Send("POST", "/pair-setup", TransientPairSetupTests.M1, RtspContentTypes.OctetStream);
        var items = Tlv8.Decode(m2.Body);
        var client = new SrpTestClient("3939", 0x1234567890ABCDEF);
        var proof = client.Prove(Tlv8.Find(items, Tlv8Type.Salt)!, Tlv8.Find(items, Tlv8Type.PublicKey)!);
        m3 = Tlv8.Encode((Tlv8Type.State, [3]), (Tlv8Type.PublicKey, client.PublicKey), (Tlv8Type.Proof, proof));
        return client;
    }

    public void StartEncryption(byte[] secret) => _channel = EncryptedChannel.ForControlClient(secret);

    public EncryptedChannel? Channel => _channel;

    public int NextCSeq() => ++_cseq;

    public static RtspTestResponse Single(byte[] bytes) => RtspTestResponse.Parse(bytes);

    public void Dispose()
    {
        _channel?.Dispose();
        Connection.Dispose();
    }
}
