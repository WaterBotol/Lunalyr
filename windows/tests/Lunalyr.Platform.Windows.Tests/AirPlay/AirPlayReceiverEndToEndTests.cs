using System.Text;
using Lunalyr.Core.AirPlay.Audio;
using Lunalyr.Core.AirPlay.Plist;
using Lunalyr.Core.AirPlay.Remote;
using Lunalyr.Core.AirPlay.Rtsp;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Tests.AirPlay;
using Lunalyr.Platform.AirPlay;

namespace Lunalyr.Platform.Windows.Tests.AirPlay;

/// <summary>
/// A whole receiver run as an iPhone would drive it, over in-memory connections: no sockets, no mDNS, no audio device.
/// </summary>
public sealed class AirPlayReceiverEndToEndTests : IDisposable
{
    private const uint FirstRtp = 88_200;

    private readonly TempFolder _folder = new();
    private readonly InMemoryAirPlayTransport _transport = new();
    private readonly FakeServiceAdvertiser _advertiser = new();
    private readonly NullOutputs _outputs = new();
    private readonly TimerTimeProvider _time = new();
    private readonly FakeDacpResolver _dacpResolver = new();
    private readonly FakeDacpHttp _dacpHttp = new();
    private readonly List<AirPlaySenderSnapshot> _changes = [];
    private readonly AirPlayReceiver _receiver;

    public AirPlayReceiverEndToEndTests()
    {
        _receiver = new AirPlayReceiver(_folder.Path, "0.1.0", Logger.Null, "Lunalyr", new AirPlayReceiverParts
        {
            Advertiser = () => _advertiser,
            Transport = () => _transport,
            AudioOutput = _outputs.Create,
            Random = new SeededRandom(21),
            Time = _time,
            HostName = "test-pc.local",
            DacpResolver = () => _dacpResolver,
            DacpHttp = () => _dacpHttp,
        });
        _receiver.Changed += snapshot =>
        {
            lock (_changes) _changes.Add(snapshot);
        };
    }

    public void Dispose()
    {
        _receiver.Dispose();
        _folder.Dispose();
    }

    private static uint Ts(int index) => FirstRtp + (uint)(index * 1024);

    private static PlistDictionary SessionBody(bool remoteOnly = false) => new()
    {
        { "timingProtocol", "PTP" },
        { "name", "Sam's iPhone" },
        { "model", "iPhone17,1" },
        { "deviceID", "AA:BB:CC:DD:EE:FF" },
        { "isRemoteControlOnly", remoteOnly },
    };

    private static PlistDictionary StreamBody(int type, int ct, int spf) => new()
    {
        {
            "streams", new PlistArray
            {
                new PlistDictionary
                {
                    { "type", type }, { "shk", AirPlayPackets.Shk }, { "ct", ct }, { "spf", spf }, { "sr", 44100.0 },
                    { "audioFormat", 0x400000 }, { "controlPort", 60001 },
                },
            }
        },
    };

    private string Flags(string serviceType) =>
        _advertiser.Live.Single(s => s.ServiceType == serviceType).Txt.Single(p => p.Key is "flags" or "sf").Value;

    private async Task<TestAirPlaySender> PairedSenderAsync(string address = "192.168.1.20:50123")
    {
        var sender = new TestAirPlaySender(_transport.Connect(_receiver.Port!.Value, address));
        await sender.PairAsync();
        return sender;
    }

    private async Task<(TestAirPlaySender Sender, PlistDictionary Stream, Stream Events)> StreamingAsync(int type = 103, int ct = 4,
        int spf = 1024)
    {
        var sender = await PairedSenderAsync();
        var session = await sender.SendPlistAsync("SETUP", "rtsp://192.168.1.50/1", SessionBody());
        Assert.Equal(200, session.Status);
        var events = _transport.Connect((int)session.Plist().GetInt64("eventPort")!.Value);
        var setup = await sender.SendPlistAsync("SETUP", "rtsp://192.168.1.50/1", StreamBody(type, ct, spf));
        Assert.Equal(200, setup.Status);
        var stream = (PlistDictionary)setup.Plist().GetArray("streams")![0];
        Assert.Equal(200, (await sender.SendAsync("RECORD", "rtsp://192.168.1.50/1")).Status);
        return (sender, stream, events);
    }

    private static async Task SendPacketsAsync(Stream data, int from, int until)
    {
        for (var i = from; i < until; i++)
            await data.WriteAsync(AirPlayPackets.Framed(AirPlayPackets.Buffered((uint)i, Ts(i), AirPlayPackets.Payload(i))),
                TestContext.Current.CancellationToken);
    }

    private static Task<TestRtspResponse> AnchorAsync(TestAirPlaySender sender, uint rtp, int rate = 1) =>
        sender.SendPlistAsync("SETRATEANCHORTIME", "rtsp://192.168.1.50/1", new PlistDictionary { { "rate", rate }, { "rtpTime", (long)rtp } });

    [Fact]
    public async Task ABufferedSongPlaysThroughToTheOutputAndTeardownClearsTheSender()
    {
        Assert.True(_receiver.Start());
        Assert.Equal(AirPlayReceiverServer.PreferredPort, _receiver.Port);
        await Eventually.True(() => _advertiser.Live.Count == 2, "the Bonjour services");
        Assert.Equal("0x4", Flags("_airplay._tcp"));
        Assert.All(_advertiser.Live, s => Assert.Equal(7000, s.Port));

        var sender = new TestAirPlaySender(_transport.Connect(7000));
        using var _1 = sender;
        var info = await sender.SendAsync("GET", "/info");
        Assert.Equal(200, info.Status);
        Assert.Equal("Lunalyr", info.Plist().GetString("name"));
        Assert.Equal(_receiver.Identity!.DeviceIdText, info.Plist().GetString("deviceID"));
        await sender.PairAsync();

        var session = await sender.SendPlistAsync("SETUP", "rtsp://192.168.1.50/1", SessionBody());
        Assert.Equal(200, session.Status);
        Assert.Equal(["192.168.1.50", "fe80::1"],
            session.Plist().GetDictionary("timingPeerInfo")!.GetArray("Addresses")!.Select(a => ((PlistString)a).Value));
        using var events = _transport.Connect((int)session.Plist().GetInt64("eventPort")!.Value);
        await events.WriteAsync(new byte[] { 1, 2, 3 }, TestContext.Current.CancellationToken); // read and discarded
        Assert.True(_receiver.Current.IsConnected);
        Assert.Equal("Sam's iPhone", _receiver.Current.SenderName);
        await Eventually.True(() => _advertiser.Live.Count == 2 && Flags("_airplay._tcp") == "0x20004", "in-use flags");
        Assert.Equal("0x20004", Flags("_raop._tcp"));

        var setup = await sender.SendPlistAsync("SETUP", "rtsp://192.168.1.50/1", StreamBody(103, 4, 1024));
        var stream = (PlistDictionary)setup.Plist().GetArray("streams")![0];
        Assert.Equal(103, stream.GetInt64("type"));
        Assert.Equal(200, (await sender.SendAsync("RECORD", "rtsp://192.168.1.50/1")).Status);
        using var data = _transport.Connect((int)stream.GetInt64("dataPort")!.Value);
        var output = _outputs.Last;
        Assert.Equal(AirPlayCodec.AacAdts, output.Format!.Codec);

        await SendPacketsAsync(data, 0, 10);
        Assert.Equal(200, (await AnchorAsync(sender, Ts(0))).Status);
        await Eventually.True(() => output.Received.Count == 10, "ten frames");
        Assert.True(output.IsPlaying);
        Assert.True(_receiver.Current.IsPlaying);
        for (var i = 0; i < 10; i++)
        {
            var payload = AirPlayPackets.Payload(i);
            Assert.Equal(Ts(i), output.Received[i].RtpTimestamp);
            Assert.Equal([.. AudioFormats.AdtsHeader(payload.Length), .. payload], output.Received[i].Data);
        }

        // A seek: flush now, everything before packet 20 goes, play resumes at the next anchor.
        var flush = new PlistDictionary { { "flushUntilSeq", 20 }, { "flushUntilTS", (long)Ts(20) } };
        Assert.Equal(200, (await sender.SendPlistAsync("FLUSHBUFFERED", "rtsp://192.168.1.50/1", flush)).Status);
        Assert.False(output.IsPlaying);
        Assert.True(output.Flushes >= 1);
        Assert.False(_receiver.Current.IsPlaying);
        await SendPacketsAsync(data, 10, 25);
        Assert.Equal(200, (await AnchorAsync(sender, Ts(20))).Status);
        await Eventually.True(() => output.Received.Count == 15, "the frames after the flush");
        Assert.Equal([Ts(20), Ts(21), Ts(22), Ts(23), Ts(24)], output.Received.Skip(10).Select(f => f.RtpTimestamp));

        // Metadata, progress, volume and artwork reach the snapshot (and the volume the output).
        var dmap = Dmap.Body(("minm", Dmap.Text("Ref:rain")), ("asar", Dmap.Text("Aimer")), ("asal", Dmap.Text("Open α Door")),
            ("astm", Dmap.UInt32(250_000)));
        Assert.Equal(200, (await sender.SendAsync("SET_PARAMETER", "rtsp://192.168.1.50/1", dmap, RtspContentTypes.Dmap)).Status);
        var text = Encoding.ASCII.GetBytes($"volume: -15.000000\r\nprogress: {Ts(0)}/{Ts(20)}/{Ts(0) + 44100 * 240}\r\n");
        Assert.Equal(200, (await sender.SendAsync("SET_PARAMETER", "rtsp://192.168.1.50/1", text, RtspContentTypes.TextParameters)).Status);
        Assert.Equal(200, (await sender.SendAsync("SET_PARAMETER", "rtsp://192.168.1.50/1", [0xFF, 0xD8, 0xFF], "image/jpeg")).Status);
        var now = _receiver.Current;
        Assert.Equal("Ref:rain", now.Title);
        Assert.Equal("Aimer", now.Artist);
        Assert.Equal("Open α Door", now.Album);
        Assert.Equal(TimeSpan.FromSeconds(240), now.Duration);
        Assert.Equal(-15, now.VolumeDecibels);
        Assert.Equal([0xFF, 0xD8, 0xFF], now.Artwork);
        Assert.Equal(_time.GetUtcNow(), now.SongStartedAt);
        Assert.Equal(-15, output.Volume);

        // Our own clock gives the position: one frame played past the anchor.
        output.Advance(1024);
        var timeline = _receiver.ReadTimeline();
        Assert.True(timeline.IsPlaying);
        Assert.Equal(TimeSpan.FromSeconds(21 * 1024 / 44100.0), timeline.Elapsed);

        // TEARDOWN of the whole session: the connection closes and the sender is forgotten.
        var teardown = await sender.SendAsync("TEARDOWN", "rtsp://192.168.1.50/1");
        Assert.Equal(200, teardown.Status);
        Assert.Equal("close", teardown.Headers["Connection"]);
        Assert.True(await sender.ClosedAsync());
        await Eventually.True(() => !_receiver.Current.IsConnected, "the sender to be forgotten");
        Assert.Same(AirPlaySenderSnapshot.None, _receiver.Current);
        await Eventually.True(() => output.IsDisposed, "the output to close");
        await Eventually.True(() => _transport.StillOpen().SequenceEqual(["tcp 7000"]), "the session's ports to close");
        await Eventually.True(() => _advertiser.Live.Count == 2 && Flags("_airplay._tcp") == "0x4", "free flags");
        lock (_changes) Assert.False(_changes[^1].IsConnected);

        _receiver.Stop();
        Assert.Empty(_transport.StillOpen());
        Assert.Empty(_advertiser.Live);
        Assert.True(_advertiser.IsDisposed);
    }

    [Fact]
    public async Task StopClosesEveryConnectionPortAndOutputMidStream()
    {
        Assert.True(_receiver.Start());
        var (sender, stream, events) = await StreamingAsync();
        using var _1 = sender;
        using var _2 = events;
        using var data = _transport.Connect((int)stream.GetInt64("dataPort")!.Value);
        await SendPacketsAsync(data, 0, 3);
        await AnchorAsync(sender, Ts(0));
        var output = _outputs.Last;
        await Eventually.True(() => output.Received.Count == 3, "frames");
        Assert.Contains(_transport.StillOpen(), s => s.StartsWith("udp", StringComparison.Ordinal));

        _receiver.Stop();
        Assert.False(_receiver.IsRunning);
        Assert.Empty(_transport.StillOpen());
        Assert.True(output.IsDisposed);
        Assert.Empty(_advertiser.Live);
        Assert.Same(AirPlaySenderSnapshot.None, _receiver.Current);
        Assert.True(await sender.ClosedAsync());
        lock (_changes) Assert.False(_changes[^1].IsConnected);

        _receiver.Stop(); // again: nothing to do
    }

    [Fact]
    public async Task AStreamTeardownClosesOnlyThatStreamsPorts()
    {
        Assert.True(_receiver.Start());
        var (sender, _, events) = await StreamingAsync();
        using var _1 = sender;
        using var _2 = events;
        var output = _outputs.Last;
        var teardown = new PlistDictionary { { "streams", new PlistArray { new PlistDictionary { { "type", 103 } } } } };
        Assert.Equal(200, (await sender.SendPlistAsync("TEARDOWN", "rtsp://192.168.1.50/1", teardown)).Status);
        Assert.True(output.IsDisposed);
        Assert.DoesNotContain(_transport.StillOpen(), s => s.StartsWith("udp", StringComparison.Ordinal));
        Assert.True(_receiver.Current.IsConnected);
        Assert.Equal(3, _transport.TcpListenersOpened); // RTSP, events, data, and nothing new yet

        // The next SETUP opens fresh ports.
        Assert.Equal(200, (await sender.SendPlistAsync("SETUP", "rtsp://192.168.1.50/1", StreamBody(103, 4, 1024))).Status);
        Assert.Equal(4, _transport.TcpListenersOpened);
        Assert.Equal(2, _outputs.Made.Count);
    }

    [Fact]
    public async Task ASecondSenderIsBusyWhileTheFirstHoldsTheReceiver()
    {
        Assert.True(_receiver.Start());
        using var first = await PairedSenderAsync();
        Assert.Equal(200, (await first.SendPlistAsync("SETUP", "rtsp://192.168.1.50/1", SessionBody())).Status);

        using var second = await PairedSenderAsync("192.168.1.30:50999");
        Assert.Equal(453, (await second.SendPlistAsync("SETUP", "rtsp://192.168.1.50/1", SessionBody())).Status);
        // Remote control alone doesn't need the slot.
        Assert.Equal(200, (await second.SendPlistAsync("SETUP", "rtsp://192.168.1.50/1", SessionBody(remoteOnly: true))).Status);
        Assert.Equal("Sam's iPhone", _receiver.Current.SenderName);
    }

    [Fact]
    public async Task RealtimeAlacArrivesOverUdpWithResendsFillingGaps()
    {
        Assert.True(_receiver.Start());
        var (sender, stream, events) = await StreamingAsync(96, 2, 352);
        using var _1 = sender;
        using var _2 = events;
        var output = _outputs.Last;
        Assert.Equal(AirPlayCodec.Alac, output.Format!.Codec);
        var dataPort = (int)stream.GetInt64("dataPort")!.Value;
        var controlPort = (int)stream.GetInt64("controlPort")!.Value;

        var sync = new byte[20];
        sync[0] = 0x90;
        sync[1] = RealtimeControlPacket.SyncType;
        _transport.SendDatagram(controlPort, sync);
        for (var i = 0; i < RealtimeJitterQueue.DefaultPrebuffer; i++)
        {
            var datagram = AirPlayPackets.Realtime((ushort)i, (uint)(i * 352), AirPlayPackets.Payload(i));
            if (i == 5) _transport.SendDatagram(controlPort, [0x80, RealtimeControlPacket.ResendType, 0, 1, .. datagram]);
            else _transport.SendDatagram(dataPort, datagram);
        }
        await Eventually.True(() => output.Received.Count == RealtimeJitterQueue.DefaultPrebuffer, "the prebuffered packets");
        Assert.Equal(Enumerable.Range(0, RealtimeJitterQueue.DefaultPrebuffer).Select(i => (uint)(i * 352)),
            output.Received.Select(f => f.RtpTimestamp));
        Assert.Equal(AirPlayPackets.Payload(5), output.Received[5].Data);
    }

    [Fact]
    public void TheRtspPortFallsBackWhen7000IsTaken()
    {
        _transport.BusyPorts.Add(AirPlayReceiverServer.PreferredPort);
        Assert.True(_receiver.Start());
        Assert.NotEqual(AirPlayReceiverServer.PreferredPort, _receiver.Port);
    }

    [Fact]
    public async Task StartAndStopAreIdempotentAndTheReceiverRestartsWithItsIdentity()
    {
        Assert.False(_receiver.IsRunning);
        Assert.Empty(_transport.StillOpen()); // nothing opened before Start
        Assert.True(_receiver.Start());
        Assert.True(_receiver.Start());
        var identity = _receiver.Identity;
        Assert.Equal(identity, AirPlayIdentityStore.LoadOrCreate(_folder.Path));
        _receiver.Stop();
        _receiver.Stop();
        Assert.Empty(_transport.StillOpen());

        Assert.True(_receiver.Start());
        Assert.Equal(7000, _receiver.Port);
        Assert.Equal(identity, _receiver.Identity);
        await Eventually.True(() => _advertiser.Live.Count == 2, "the services again");
    }

    // DACP: the sender's remote control is noted from its headers, found only when a command is sent, sent to the address
    // its RTSP connection came from, and forgotten when it leaves. Fakes only: no mDNS, no HTTP.
    [Fact]
    public async Task TheSendersRemoteControlIsUsedOnlyWhenACommandIsSent()
    {
        Assert.True(_receiver.Start());
        Assert.False(await _receiver.SendRemoteCommandAsync(DacpCommand.Pause)); // nobody connected

        var sender = await PairedSenderAsync("192.168.1.20:50123");
        using var _1 = sender;
        var session = await sender.SendAsync("SETUP", "rtsp://192.168.1.50/1", BinaryPlistWriter.Write(SessionBody()), RtspContentTypes.BinaryPlist,
            ("DACP-ID", "1A2B3C4D5E6F7081"), ("Active-Remote", "1986535575"));
        Assert.Equal(200, session.Status);
        var snapshot = _receiver.Current;
        Assert.True(snapshot.HasRemoteControl);
        Assert.Equal("1A2B3C4D5E6F7081", snapshot.RemoteControl!.DacpId);
        Assert.DoesNotContain("1986535575", snapshot.ToString(), StringComparison.Ordinal);
        lock (_changes) Assert.True(_changes[^1].HasRemoteControl);
        // Known, but nothing looked up or sent: that waits for a command.
        Assert.Empty(_dacpResolver.Asked);
        Assert.Empty(_dacpHttp.Sent);

        Assert.True(await _receiver.SendRemoteCommandAsync(DacpCommand.Pause));
        Assert.Equal(["iTunes_Ctrl_1A2B3C4D5E6F7081._dacp._tcp.local"], _dacpResolver.Asked);
        var request = Assert.Single(_dacpHttp.Sent);
        Assert.Equal("http://192.168.1.20:3689/ctrl-int/1/pause", request.Url.ToString());
        Assert.Equal("1986535575", request.ActiveRemote);
        Assert.Equal(new System.Net.IPEndPoint(System.Net.IPAddress.Parse("192.168.1.20"), 3689), request.EndPoints[0]);

        // The sender leaves: its remote control is forgotten and nothing more is sent.
        Assert.Equal(200, (await sender.SendAsync("TEARDOWN", "rtsp://192.168.1.50/1")).Status);
        await Eventually.True(() => !_receiver.Current.IsConnected, "the sender gone");
        Assert.False(_receiver.Current.HasRemoteControl);
        Assert.False(await _receiver.SendRemoteCommandAsync(DacpCommand.Play));
        Assert.Single(_dacpHttp.Sent);

        _receiver.Stop();
        Assert.True(_dacpResolver.IsDisposed);
        Assert.True(_dacpHttp.IsDisposed);
        Assert.False(await _receiver.SendRemoteCommandAsync(DacpCommand.Play));
    }
}

/// <summary>Null outputs made for each stream, kept for the test to inspect.</summary>
internal sealed class NullOutputs
{
    private readonly Lock _gate = new();
    private readonly List<NullAirPlayAudioOutput> _made = [];

    public IAirPlayAudioOutput Create()
    {
        var output = new NullAirPlayAudioOutput();
        lock (_gate) _made.Add(output);
        return output;
    }

    public IReadOnlyList<NullAirPlayAudioOutput> Made
    {
        get
        {
            lock (_gate) return [.. _made];
        }
    }

    public NullAirPlayAudioOutput Last => Made[^1];
}
