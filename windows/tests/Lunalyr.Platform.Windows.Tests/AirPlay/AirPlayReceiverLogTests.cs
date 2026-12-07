using System.Text;
using Lunalyr.Core.AirPlay.Plist;
using Lunalyr.Core.Tests.AirPlay;
using Lunalyr.Core.AirPlay.Rtsp;
using Lunalyr.Core.Logging;
using Lunalyr.Platform.AirPlay;

namespace Lunalyr.Platform.Windows.Tests.AirPlay;

/// <summary>Keeps every log line, formatted as the log file has them.</summary>
internal sealed class CapturingSink : ILogSink
{
    private readonly Lock _gate = new();
    private readonly List<string> _lines = [];

    public IReadOnlyList<string> Lines
    {
        get
        {
            lock (_gate) return [.. _lines];
        }
    }

    public string Text => string.Join("\n", Lines);

    public void Write(in LogEntry entry)
    {
        var line = LogLineFormat.Format(entry);
        lock (_gate) _lines.Add(line);
    }
}

/// <summary>
/// One attempt can be followed from the log alone (the owner's first real cast is the only live test): every request as
/// method, path and status, pairing, SETUP, ports, the first audio packet, decrypt failures, anchors, flushes, metadata
/// and progress. And the log never holds a secret: no key, shk, SRP value, shared secret or proof, in hex or base64.
/// Over in-memory connections: no sockets, no mDNS, no audio device.
/// </summary>
public sealed class AirPlayReceiverLogTests : IDisposable
{
    private const uint FirstRtp = 88_200;

    private readonly TempFolder _folder = new();
    private readonly InMemoryAirPlayTransport _transport = new();
    private readonly FakeServiceAdvertiser _advertiser = new();
    private readonly NullOutputs _outputs = new();
    private readonly TimerTimeProvider _time = new();
    private readonly CapturingSink _log = new();
    private readonly AirPlayReceiver _receiver;

    public AirPlayReceiverLogTests()
    {
        _receiver = new AirPlayReceiver(_folder.Path, "0.1.0", new Logger(LogLevel.Info, _log), "Lunalyr", new AirPlayReceiverParts
        {
            Advertiser = () => _advertiser,
            Transport = () => _transport,
            AudioOutput = _outputs.Create,
            Random = new SeededRandom(33),
            Time = _time,
            HostName = "test-pc.local",
            DacpResolver = () => new FakeDacpResolver(),
            DacpHttp = () => new FakeDacpHttp(),
        });
    }

    public void Dispose()
    {
        _receiver.Dispose();
        _folder.Dispose();
    }

    private static uint Ts(int index) => FirstRtp + (uint)(index * 1024);

    private static PlistDictionary SessionBody() => new()
    {
        { "timingProtocol", "PTP" }, { "name", "Sam's iPhone" }, { "model", "iPhone17,1" }, { "deviceID", "AA:BB:CC:DD:EE:FF" },
        { "isRemoteControlOnly", false },
    };

    private static PlistDictionary StreamBody() => new()
    {
        {
            "streams", new PlistArray
            {
                new PlistDictionary
                {
                    { "type", 103 }, { "shk", AirPlayPackets.Shk }, { "ct", 4 }, { "spf", 1024 }, { "sr", 44100.0 },
                    { "audioFormat", 0x400000 }, { "controlPort", 60001 },
                },
            }
        },
    };

    private bool Logged(string fragment) => _log.Lines.Any(l => l.Contains(fragment, StringComparison.Ordinal));

    private async Task<(TestAirPlaySender Sender, Stream Data)> StreamingAsync()
    {
        var sender = new TestAirPlaySender(_transport.Connect(_receiver.Port!.Value, "192.168.1.20:50123"));
        await sender.PairAsync();
        var session = await sender.SendPlistAsync("SETUP", "rtsp://192.168.1.50/1", SessionBody());
        _ = _transport.Connect((int)session.Plist().GetInt64("eventPort")!.Value, "192.168.1.20:50200");
        var setup = await sender.SendPlistAsync("SETUP", "rtsp://192.168.1.50/1", StreamBody());
        var stream = (PlistDictionary)setup.Plist().GetArray("streams")![0];
        Assert.Equal(200, (await sender.SendAsync("RECORD", "rtsp://192.168.1.50/1")).Status);
        var data = _transport.Connect((int)stream.GetInt64("dataPort")!.Value, "192.168.1.20:50300");
        return (sender, data);
    }

    private static Task<TestRtspResponse> MetadataAsync(TestAirPlaySender sender) =>
        sender.SendAsync("SET_PARAMETER", "rtsp://192.168.1.50/1",
            Dmap.Body(("minm", Dmap.Text("Encore")), ("asar", Dmap.Text("YOASOBI")), ("astm", Dmap.UInt32(271_440))), RtspContentTypes.Dmap);

    // DACP on the first live cast: which requests carried the remote-control headers, whether they were usable, and when
    // the remote control became known; never Active-Remote's value.
    [Fact]
    public async Task TheRemoteControlHeadersAreToldWithoutTheirValue()
    {
        Assert.True(_receiver.Start());
        var sender = new TestAirPlaySender(_transport.Connect(7000, "192.168.1.20:50123"));
        using var _1 = sender;
        Assert.Equal(200, (await sender.SendAsync("GET", "/info", null, null, ("Active-Remote", "1986535575"))).Status);
        await sender.PairAsync();
        Assert.False(Logged("remote control is known")); // half a pair
        Assert.Equal(200, (await sender.SendAsync("SETUP", "rtsp://192.168.1.50/1", BinaryPlistWriter.Write(SessionBody()),
            RtspContentTypes.BinaryPlist, ("DACP-ID", "not-hex"), ("Active-Remote", "1986535575"))).Status);
        Assert.True(Logged("AirPlay: 192.168.1.20:50123 GET /info [Active-Remote] → 200"));
        Assert.True(Logged("SETUP rtsp://192.168.1.50/1 [DACP-ID, Active-Remote: unusable] → 200"));
        Assert.False(Logged("remote control is known"));

        Assert.Equal(200, (await sender.SendAsync("POST", "/feedback", null, null, ("DACP-ID", "1A2B3C4D5E6F7081"))).Status);
        Assert.True(Logged("AirPlay: the sender's remote control is known (DACP-ID 1A2B3C4D5E6F7081); Lunalyr's play, pause, skip and seek can reach it"));
        Assert.Single(_log.Lines, l => l.Contains("remote control is known", StringComparison.Ordinal));
        Assert.DoesNotContain("1986535575", _log.Text, StringComparison.Ordinal);
    }

    [Fact]
    public async Task AConversationIsToldRequestByRequestWithoutASecret()
    {
        Assert.True(_receiver.Start());
        Assert.True(Logged("AirPlay: receiver listening on port 7000"));

        // Before pairing: /info, the refusals an iPhone may meet, and a stream method too early.
        var early = new TestAirPlaySender(_transport.Connect(7000, "192.168.1.30:40000"));
        using (early)
        {
            Assert.Equal(200, (await early.SendAsync("GET", "/info")).Status);
            Assert.Equal(400, (await early.SendAsync("POST", "/fp-setup", [1, 2, 3], RtspContentTypes.OctetStream)).Status);
            Assert.Equal(470, (await early.SendAsync("POST", "/pair-verify", [1, 2, 3], RtspContentTypes.OctetStream)).Status);
            Assert.Equal(470, (await early.SendAsync("RECORD", "rtsp://192.168.1.50/1")).Status);
            Assert.Equal(501, (await early.SendAsync("SETRATE", "rtsp://192.168.1.50/1")).Status);
            var homeKit = Lunalyr.Core.AirPlay.Pairing.Tlv8.Encode((Lunalyr.Core.AirPlay.Pairing.Tlv8Type.Method, [0]),
                (Lunalyr.Core.AirPlay.Pairing.Tlv8Type.State, [1]));
            Assert.Equal(470, (await early.SendAsync("POST", "/pair-setup", homeKit, RtspContentTypes.OctetStream)).Status);
        }

        var (sender, data) = await StreamingAsync();
        using var _ = sender;
        using var __ = data;
        // A second phone while the first holds the receiver.
        var second = new TestAirPlaySender(_transport.Connect(7000, "192.168.1.40:41000"));
        using (second)
        {
            await second.PairAsync();
            Assert.Equal(453, (await second.SendPlistAsync("SETUP", "rtsp://192.168.1.50/2", SessionBody())).Status);
        }

        // Audio: a packet that won't open, then good ones; an anchor, metadata, progress, a flush, feedback.
        await data.WriteAsync(AirPlayPackets.Framed(AirPlayPackets.Buffered(0, Ts(0), AirPlayPackets.Payload(0), key: new byte[32])),
            TestContext.Current.CancellationToken);
        for (var i = 1; i < 6; i++)
            await data.WriteAsync(AirPlayPackets.Framed(AirPlayPackets.Buffered((uint)i, Ts(i), AirPlayPackets.Payload(i))),
                TestContext.Current.CancellationToken);
        await Eventually.True(() => Logged("first buffered audio packet opened"), "the first packet line");
        Assert.Equal(200, (await sender.SendPlistAsync("SETRATEANCHORTIME", "rtsp://192.168.1.50/1",
            new PlistDictionary { { "rate", 1 }, { "rtpTime", (long)Ts(1) } })).Status);
        Assert.Equal(200, (await MetadataAsync(sender)).Status);
        var progress = Encoding.ASCII.GetBytes($"progress: {Ts(0)}/{Ts(1)}/{Ts(0) + 44100 * 271}\r\n");
        Assert.Equal(200, (await sender.SendAsync("SET_PARAMETER", "rtsp://192.168.1.50/1", progress, RtspContentTypes.TextParameters)).Status);
        Assert.Equal(200, (await sender.SendPlistAsync("FLUSHBUFFERED", "rtsp://192.168.1.50/1",
            new PlistDictionary { { "flushUntilSeq", 9L }, { "flushUntilTS", (long)Ts(9) } })).Status);
        Assert.Equal(200, (await sender.SendAsync("POST", "/feedback")).Status);
        Assert.Equal(200, (await sender.SendAsync("POST", "/feedback")).Status);
        Assert.Equal(200, (await sender.SendAsync("TEARDOWN", "rtsp://192.168.1.50/1")).Status);
        await Eventually.True(() => Logged("RTSP connection from 192.168.1.20:50123 closed"), "the close line");
        _receiver.Stop();

        // Every request, one line each, with its status and what it did.
        string[] expected =
        [
            "RTSP connection from 192.168.1.30:40000 accepted",
            "192.168.1.30:40000 GET /info → 200",
            "192.168.1.30:40000 POST /fp-setup → 400 (FairPlay setup message not recognised)",
            "192.168.1.30:40000 POST /pair-verify → 470 (HomeKit pairing isn't supported)",
            "192.168.1.30:40000 RECORD rtsp://192.168.1.50/1 → 470 (not paired yet)",
            "192.168.1.30:40000 SETRATE rtsp://192.168.1.50/1 → 501",
            "192.168.1.30:40000 POST /pair-setup → 470 (pair-setup refused: not a transient pairing",
            "192.168.1.20:50123 POST /pair-setup → 200 (pair-setup M2 sent)",
            "192.168.1.20:50123 POST /pair-setup → 200 (pair-setup completed (transient)",
            "192.168.1.20:50123 SETUP rtsp://192.168.1.50/1 → 200 (SETUP phase 1: timing PTP, model iPhone17,1)",
            "event port ",
            "event connection from 192.168.1.20:50200",
            "192.168.1.20:50123 SETUP rtsp://192.168.1.50/1 → 200 (SETUP phase 2: buffered (103), ct 4, sr 44100, spf 1024, audioFormat 0x400000)",
            "control port ",
            "buffered audio port ",
            "192.168.1.20:50123 RECORD rtsp://192.168.1.50/1 → 200",
            "buffered audio connection from 192.168.1.20:50300",
            "192.168.1.40:41000 SETUP rtsp://192.168.1.50/2 → 453 (SETUP phase 1: timing PTP, model iPhone17,1; busy: another sender holds the receiver)",
            "1 buffered audio packet failed to decrypt so far",
            $"first buffered audio packet opened (seq 1, rtp {Ts(1)}",
            $"anchor rate 1 (play) at rtpTime {Ts(1)}",
            "SETRATEANCHORTIME rtsp://192.168.1.50/1 → 200",
            "metadata \"Encore\" by YOASOBI, 271.4 s",
            "the first progress line for this song came",
            $"flush now until seq 9 (rtp {Ts(9)})",
            "FLUSHBUFFERED rtsp://192.168.1.50/1 → 200",
            "192.168.1.20:50123 POST /feedback → 200",
            "teardown of the whole session",
            "192.168.1.20:50123 TEARDOWN rtsp://192.168.1.50/1 → 200",
            "RTSP connection from 192.168.1.20:50123 closed",
            "AirPlay: receiver stopped",
        ];
        foreach (var line in expected) Assert.True(Logged(line), $"The log says \"{line}\":\n{_log.Text}");
        Assert.Single(_log.Lines, l => l.Contains("POST /feedback", StringComparison.Ordinal)); // the second goes to the debug log

        // No secret, in any of the forms it might be written.
        List<byte[]> secrets = [AirPlayPackets.Shk, _receiver.Identity!.Ed25519Seed, .. sender.Secrets, .. second.Secrets];
        Assert.NotEmpty(sender.Secrets);
        var text = _log.Text;
        foreach (var secret in secrets)
        {
            foreach (var form in new[] { Convert.ToHexString(secret), Convert.ToHexString(secret).ToLowerInvariant(), Convert.ToBase64String(secret) })
                Assert.DoesNotContain(form, text, StringComparison.Ordinal);
            // Not even a fragment long enough to mean anything (16 bytes' worth of hex).
            var hex = Convert.ToHexString(secret);
            for (var i = 0; i + 32 <= hex.Length; i += 8)
                Assert.DoesNotContain(hex.Substring(i, 32), text, StringComparison.OrdinalIgnoreCase);
        }
        Assert.DoesNotContain("Sam", text, StringComparison.Ordinal); // the phone's own name isn't logged either
    }

    // The "sound but no lyrics" case: a song plays with metadata but no progress line, and the log says so once.
    [Fact]
    public async Task ASongWithoutProgressIsSaidOnceAfterTenSeconds()
    {
        Assert.True(_receiver.Start());
        var (sender, data) = await StreamingAsync();
        using var _ = sender;
        using var __ = data;
        Assert.Equal(200, (await MetadataAsync(sender)).Status);
        Assert.Equal(200, (await sender.SendPlistAsync("SETRATEANCHORTIME", "rtsp://192.168.1.50/1",
            new PlistDictionary { { "rate", 1 }, { "rtpTime", (long)Ts(0) } })).Status);
        _time.Advance(TimeSpan.FromSeconds(9));
        Assert.False(Logged("no progress line"));
        _time.Advance(TimeSpan.FromSeconds(2));
        Assert.Single(_log.Lines, l => l.Contains("\"Encore\" has played 10 s with metadata but no progress line", StringComparison.Ordinal));
        Assert.Contains(_log.Lines, l => l.Contains("\tWARN\t", StringComparison.Ordinal) && l.Contains("no progress line", StringComparison.Ordinal));
        _time.Advance(TimeSpan.FromSeconds(30));
        Assert.Single(_log.Lines, l => l.Contains("no progress line", StringComparison.Ordinal));
    }

    [Fact]
    public async Task ASongWithProgressIsNotWarnedAbout()
    {
        Assert.True(_receiver.Start());
        var (sender, data) = await StreamingAsync();
        using var _ = sender;
        using var __ = data;
        Assert.Equal(200, (await MetadataAsync(sender)).Status);
        var progress = Encoding.ASCII.GetBytes($"progress: {Ts(0)}/{Ts(0)}/{Ts(0) + 44100 * 271}\r\n");
        Assert.Equal(200, (await sender.SendAsync("SET_PARAMETER", "rtsp://192.168.1.50/1", progress, RtspContentTypes.TextParameters)).Status);
        Assert.Equal(200, (await sender.SendPlistAsync("SETRATEANCHORTIME", "rtsp://192.168.1.50/1",
            new PlistDictionary { { "rate", 1 }, { "rtpTime", (long)Ts(0) } })).Status);
        _time.Advance(TimeSpan.FromSeconds(20));
        Assert.True(Logged("the first progress line for this song came"));
        Assert.False(Logged("no progress line"));
    }
}
