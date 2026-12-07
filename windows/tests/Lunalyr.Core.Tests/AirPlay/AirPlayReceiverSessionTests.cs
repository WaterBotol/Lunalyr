using System.Text;
using Lunalyr.Core.AirPlay;
using Lunalyr.Core.AirPlay.Channel;
using Lunalyr.Core.AirPlay.Metadata;
using Lunalyr.Core.AirPlay.Pairing;
using Lunalyr.Core.AirPlay.Plist;
using Lunalyr.Core.AirPlay.Rtsp;

namespace Lunalyr.Core.Tests.AirPlay;

public sealed class AirPlayReceiverSessionTests
{
    private static readonly AirPlayReceiverOptions Options = new("Lunalyr", AdvertisingTests.Identity, "0.1.0");
    private static readonly byte[] Shk = AudioPacketTests.Shk;

    private static (FakeSender Sender, FakeAirPlayHost Host) Connect(FakeReceiverSlot? slot = null, int seed = 1)
    {
        var host = new FakeAirPlayHost(slot);
        var session = new AirPlayReceiverSession(host, Options, "192.168.1.20:50123", new SeededRandom(seed));
        return (new FakeSender(new AirPlayConnection(session)), host);
    }

    private static PlistDictionary Plist(RtspTestResponse response)
    {
        Assert.Equal(RtspContentTypes.BinaryPlist, response.Headers["Content-Type"]);
        return BinaryPlistReader.ReadDictionary(response.Body);
    }

    private static PlistDictionary SetupSessionBody(string timing = "PTP", bool remoteOnly = false) => new()
    {
        { "timingProtocol", timing },
        { "name", "Sam's iPhone" },
        { "model", "iPhone17,1" },
        { "deviceID", "AA:BB:CC:DD:EE:FF" },
        { "groupUUID", "6A1D2D4C-0000-4000-8000-000000000000" },
        { "isRemoteControlOnly", remoteOnly },
    };

    private static PlistDictionary SetupStreamBody(int type, int ct = 4, int spf = 1024) => new()
    {
        {
            "streams", new PlistArray
            {
                new PlistDictionary
                {
                    { "type", type }, { "shk", Shk }, { "ct", ct }, { "spf", spf }, { "sr", 44100 },
                    { "audioFormat", 0x400000 }, { "controlPort", 60001 },
                },
            }
        },
    };

    private static (FakeSender Sender, FakeAirPlayHost Host) Streaming(int type = 103)
    {
        var (sender, host) = Connect();
        sender.Pair();
        Assert.Equal(200, sender.SendPlist("SETUP", "rtsp://192.168.1.50/1234", SetupSessionBody()).Status);
        Assert.Equal(200, sender.SendPlist("SETUP", "rtsp://192.168.1.50/1234", SetupStreamBody(type)).Status);
        return (sender, host);
    }

    [Fact]
    public void InfoAnswersInPlaintextBeforePairing()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        var response = sender.Send("GET", "/info");
        Assert.Equal(200, response.Status);
        Assert.Equal("1", response.Headers["CSeq"]);
        Assert.Equal("AirTunes/366.0", response.Headers["Server"]);
        var info = Plist(response);
        Assert.Equal("Lunalyr", info.GetString("name"));
        Assert.Equal(4UL, info.GetUInt64("statusFlags"));
        Assert.Equal("192.168.1.20:50123", info.GetString("senderAddress"));
        Assert.False(sender.Connection.IsEncrypted);
    }

    [Fact]
    public void InfoWithAQualifierBodyStillAnswers()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        var qualifier = BinaryPlistWriter.Write(new PlistDictionary { { "qualifier", new PlistArray { "txtAirPlay" } } });
        Assert.Equal(200, sender.Send("GET", "/info", qualifier, RtspContentTypes.BinaryPlist).Status);
    }

    [Fact]
    public void OptionsListsThePublicMethods()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        var response = sender.Send("OPTIONS", "*");
        Assert.Equal(200, response.Status);
        Assert.Equal("ANNOUNCE, SETUP, RECORD, PAUSE, FLUSH, FLUSHBUFFERED, TEARDOWN, OPTIONS, POST, GET, PUT", response.Headers["Public"]);
    }

    [Fact]
    public void PairSetupSwitchesToEncryptionRightAfterM4()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        sender.Pair();
        Assert.True(sender.Connection.IsEncrypted);
        Assert.Equal(64, sender.Connection.Session.SharedSecret!.Length);

        // From here on the bytes on the wire are frames, not text.
        var wire = sender.Channel!.Outgoing.Encrypt(FakeSender.RequestBytes("GET", "/info", null, null, 9));
        var output = sender.Connection.Receive(wire);
        Assert.False(output.Send.AsSpan().StartsWith("RTSP"u8));
        var response = RtspTestResponse.Parse(sender.Channel.Incoming.Decrypt(output.Send));
        Assert.Equal(200, response.Status);
        Assert.Equal("9", response.Headers["CSeq"]);
    }

    [Fact]
    public void M3AndAnEncryptedRequestInOneReadAreBothHandled()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        var client = sender.PairPrefix(out var m3);
        using var channel = EncryptedChannel.ForControlClient(client.SessionKey!);
        byte[] chunk =
        [
            .. FakeSender.RequestBytes("POST", "/pair-setup", m3, RtspContentTypes.OctetStream, 3),
            .. channel.Outgoing.Encrypt(FakeSender.RequestBytes("OPTIONS", "*", null, null, 4)),
        ];
        var output = sender.Connection.Receive(chunk).Send;

        var m4Length = output.AsSpan().IndexOf("\r\n\r\n"u8) + 4;
        var m4Head = RtspTestResponse.Parse(output[..(m4Length + 69)]); // M4 body: State (3) + Proof (66)
        Assert.Equal(200, m4Head.Status);
        var options = RtspTestResponse.Parse(channel.Incoming.Decrypt(output.AsSpan(m4Length + 69)));
        Assert.Equal("4", options.Headers["CSeq"]);
        Assert.NotNull(options.Headers["Public"]);
    }

    [Fact]
    public void AWrongPinGets470AndStaysPlaintext()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        sender.Send("POST", "/pair-setup", TransientPairSetupTests.M1, RtspContentTypes.OctetStream);
        var client = new SrpTestClient("0000", 77);
        var response = sender.Send("POST", "/pair-setup", Tlv8.Encode(
            (Tlv8Type.State, [3]),
            (Tlv8Type.PublicKey, client.PublicKey),
            (Tlv8Type.Proof, new byte[64])), RtspContentTypes.OctetStream);
        Assert.Equal(470, response.Status);
        Assert.NotEmpty(response.Body);
        Assert.False(sender.Connection.IsEncrypted);
        Assert.Equal(200, sender.Send("GET", "/info").Status);
    }

    [Fact]
    public void StreamMethodsNeedPairingFirst()
    {
        var (sender, host) = Connect();
        using var _1 = sender;
        Assert.Equal(470, sender.SendPlist("SETUP", "rtsp://x/1", SetupSessionBody()).Status);
        Assert.Equal(470, sender.Send("SET_PARAMETER", "rtsp://x/1", "volume: -3\r\n"u8.ToArray(), "text/parameters").Status);
        Assert.Null(host.Slot.Owner);
        Assert.Empty(host.Events);
    }

    [Fact]
    public void SetupPhaseOneReportsTheSenderAndTheEventPort()
    {
        var (sender, host) = Connect();
        using var _1 = sender;
        sender.Pair();
        var reply = Plist(sender.SendPlist("SETUP", "rtsp://192.168.1.50/1234", SetupSessionBody()));
        Assert.Equal(51000UL, reply.GetUInt64("eventPort"));
        Assert.Equal(0UL, reply.GetUInt64("timingPort"));
        var peer = reply.GetDictionary("timingPeerInfo")!;
        Assert.Equal(new PlistArray { "192.168.1.50", "fe80::1" }, peer.GetArray("Addresses"));
        Assert.Equal("192.168.1.50", peer.GetString("ID"));
        Assert.Equal(new AirPlaySenderConnected("Sam's iPhone", "iPhone17,1", "AA:BB:CC:DD:EE:FF", "PTP", false),
            host.Last<AirPlaySenderConnected>());
        Assert.Same(sender.Connection.Session, host.Slot.Owner);
        Assert.True(host.IsReceiverInUse);
    }

    [Fact]
    public void SetupForRemoteControlOnlyWithoutTimingAnswersJustTheEventPort()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        sender.Pair();
        var reply = Plist(sender.SendPlist("SETUP", "rtsp://x/1", SetupSessionBody("None", remoteOnly: true)));
        Assert.Equal(["eventPort"], reply.Entries.Select(e => e.Key));
    }

    [Fact]
    public void SetupPhaseTwoBufferedOpensTcpDataAndUdpControl()
    {
        var (sender, host) = Streaming(103);
        using var _1 = sender;
        var started = host.Last<AirPlayStreamStarted>().Stream;
        Assert.Equal((AirPlayStreamType.Buffered, 4, 44100, 1024, 0x400000UL, (int?)60001),
            (started.Type, started.CompressionType, started.SampleRate, started.FramesPerPacket, started.AudioFormat, started.SenderControlPort));
        Assert.Equal(Shk, started.SharedKey);
        Assert.Equal(["event", "control", "buffered"], host.Opened);
    }

    [Fact]
    public void SetupPhaseTwoAnswersThePorts()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        sender.Pair();
        sender.SendPlist("SETUP", "rtsp://x/1", SetupSessionBody());
        var buffered = Plist(sender.SendPlist("SETUP", "rtsp://x/1", SetupStreamBody(103)));
        var stream = (PlistDictionary)buffered.GetArray("streams")![0];
        Assert.Equal((103UL, 52000UL, 54000UL, 8388608UL),
            (stream.GetUInt64("type"), stream.GetUInt64("dataPort"), stream.GetUInt64("controlPort"), stream.GetUInt64("audioBufferSize")));

        var realtime = Plist(sender.SendPlist("SETUP", "rtsp://x/1", SetupStreamBody(96, ct: 2, spf: 352)));
        var rt = (PlistDictionary)realtime.GetArray("streams")![0];
        Assert.Equal((96UL, 53000UL, 54000UL), (rt.GetUInt64("type"), rt.GetUInt64("dataPort"), rt.GetUInt64("controlPort")));
        Assert.False(rt.ContainsKey("audioBufferSize"));
    }

    [Fact]
    public void SetupPhaseTwoRealtimeReportsItsStream()
    {
        var (sender, host) = Streaming(96);
        using var _1 = sender;
        Assert.Equal(AirPlayStreamType.Realtime, host.Last<AirPlayStreamStarted>().Stream.Type);
        Assert.Contains("realtime", host.Opened);
        Assert.DoesNotContain("buffered", host.Opened);
    }

    [Fact]
    public void SetupWithAMissingKeyOrBadPlistIsABadRequest()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        sender.Pair();
        var noKey = SetupStreamBody(103);
        ((PlistDictionary)noKey.GetArray("streams")![0]).Remove("shk");
        Assert.Equal(400, sender.SendPlist("SETUP", "rtsp://x/1", noKey).Status);
        Assert.Equal(400, sender.Send("SETUP", "rtsp://x/1", [1, 2, 3], RtspContentTypes.BinaryPlist).Status);
        Assert.Equal(400, sender.Send("SETUP", "rtsp://x/1").Status);
    }

    [Fact]
    public void ASecondSenderIsBusy()
    {
        var slot = new FakeReceiverSlot();
        var (first, _) = Connect(slot, 1);
        using var _1 = first;
        first.Pair();
        Assert.Equal(200, first.SendPlist("SETUP", "rtsp://x/1", SetupSessionBody()).Status);

        var (second, secondHost) = Connect(slot, 2);
        using var _2 = second;
        second.Pair();
        Assert.Equal(0x20004UL, Plist(second.Send("GET", "/info")).GetUInt64("statusFlags"));
        Assert.Equal(453, second.SendPlist("SETUP", "rtsp://x/1", SetupSessionBody()).Status);
        Assert.Equal(453, second.SendPlist("SETUP", "rtsp://x/1", SetupStreamBody(103)).Status);
        Assert.Empty(secondHost.Opened);
        Assert.Equal(200, second.Send("SET_PARAMETER", "rtsp://x/1", "volume: -3\r\n"u8.ToArray(), "text/parameters").Status);
        Assert.Empty(secondHost.Events);
    }

    [Fact]
    public void ARemoteControlConnectionDoesNotTakeTheReceiver()
    {
        var slot = new FakeReceiverSlot();
        var (remote, _) = Connect(slot, 1);
        using var _1 = remote;
        remote.Pair();
        Assert.Equal(200, remote.SendPlist("SETUP", "rtsp://x/1", SetupSessionBody("None", remoteOnly: true)).Status);
        var control = new PlistDictionary { { "streams", new PlistArray { new PlistDictionary { { "type", 130 } } } } };
        Assert.Equal(200, remote.SendPlist("SETUP", "rtsp://x/1", control).Status);
        Assert.Null(slot.Owner);

        var (audio, _) = Connect(slot, 2);
        using var _2 = audio;
        audio.Pair();
        Assert.Equal(200, audio.SendPlist("SETUP", "rtsp://x/1", SetupSessionBody()).Status);
        Assert.Equal(200, audio.SendPlist("SETUP", "rtsp://x/1", SetupStreamBody(103)).Status);
    }

    [Fact]
    public void ARefusedStreamSetupDoesNotTakeTheReceiver()
    {
        var (sender, host) = Connect();
        using var _1 = sender;
        sender.Pair();
        var noKey = SetupStreamBody(103);
        ((PlistDictionary)noKey.GetArray("streams")![0]).Remove("shk");
        Assert.Equal(400, sender.SendPlist("SETUP", "rtsp://x/1", noKey).Status);
        Assert.Equal(501, sender.SendPlist("SETUP", "rtsp://x/1", SetupStreamBody(77)).Status);
        Assert.Null(host.Slot.Owner);
        Assert.Empty(host.Opened);
    }

    [Fact]
    public void AnOversizedPairingKeyGets470()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        sender.Send("POST", "/pair-setup", TransientPairSetupTests.M1, RtspContentTypes.OctetStream);
        var m3 = Tlv8.Encode((Tlv8Type.State, [3]), (Tlv8Type.PublicKey, Enumerable.Repeat((byte)0xFF, 385).ToArray()),
            (Tlv8Type.Proof, new byte[64]));
        var response = sender.Send("POST", "/pair-setup", m3, RtspContentTypes.OctetStream);
        Assert.Equal(470, response.Status);
        var items = Tlv8.Decode(response.Body);
        Assert.Equal([4], Tlv8.Find(items, Tlv8Type.State));
        Assert.Equal([2], Tlv8.Find(items, Tlv8Type.Error));
    }

    [Fact]
    public void DroppingTheConnectionFreesTheReceiver()
    {
        var slot = new FakeReceiverSlot();
        var (first, firstHost) = Connect(slot, 1);
        first.Pair();
        first.SendPlist("SETUP", "rtsp://x/1", SetupSessionBody());
        first.Dispose();
        first.Dispose();
        Assert.Null(slot.Owner);
        Assert.Equal(1, slot.Releases);
        Assert.True(firstHost.Last<AirPlayTornDown>().WholeConnection);

        var (second, _) = Connect(slot, 2);
        using var _2 = second;
        second.Pair();
        Assert.Equal(200, second.SendPlist("SETUP", "rtsp://x/1", SetupSessionBody()).Status);
    }

    [Fact]
    public void RecordAnswersWithZeroLatency()
    {
        var (sender, host) = Streaming();
        using var _1 = sender;
        var response = sender.Send("RECORD", "rtsp://x/1");
        Assert.Equal(200, response.Status);
        Assert.Equal("0", response.Headers["Audio-Latency"]);
        Assert.Single(host.Events.OfType<AirPlayRecordStarted>());
    }

    [Theory]
    [InlineData("SETRATEANCHORTIME")]
    [InlineData("SETRATEANCHORTI")]
    public void SetRateAnchorTimeReportsRateAndRtpTime(string method)
    {
        var (sender, host) = Streaming();
        using var _1 = sender;
        var body = new PlistDictionary
        {
            { "rate", 1 }, { "rtpTime", 3_000_000_000UL }, { "networkTimeSecs", 1000UL }, { "networkTimeFrac", 5UL },
            { "networkTimeTimelineID", ulong.MaxValue },
        };
        var response = sender.Send(method, "rtsp://x/1", BinaryPlistWriter.Write(body), RtspContentTypes.BinaryPlist);
        Assert.Equal(200, response.Status);
        Assert.Empty(response.Body);
        var anchor = host.Last<AirPlayRateAnchored>();
        Assert.Equal(new AirPlayRateAnchored(1, 3_000_000_000, 1000, 5, ulong.MaxValue), anchor);
        Assert.True(anchor.IsPlaying);

        sender.SendPlist("SETRATEANCHORTIME", "rtsp://x/1", new PlistDictionary { { "rate", 0 }, { "rtpTime", 5 } });
        Assert.False(host.Last<AirPlayRateAnchored>().IsPlaying);
        Assert.Equal(400, sender.SendPlist("SETRATEANCHORTIME", "rtsp://x/1", new PlistDictionary { { "rate", 1 } }).Status);
    }

    // An iPhone on iOS 27.2.1 pauses with a SETRATEANCHORTIME that has no rtpTime; answering 400 left the music playing.
    [Fact]
    public void APauseNeedsNoAnchor()
    {
        var (sender, host) = Streaming();
        using var _1 = sender;
        Assert.Equal(200, sender.SendPlist("SETRATEANCHORTIME", "rtsp://x/1", new PlistDictionary { { "rate", 1 }, { "rtpTime", 7 } }).Status);
        Assert.True(host.Last<AirPlayRateAnchored>().IsPlaying);

        Assert.Equal(200, sender.SendPlist("SETRATEANCHORTIME", "rtsp://x/1", new PlistDictionary { { "rate", 0 } }).Status);
        Assert.False(host.Last<AirPlayRateAnchored>().IsPlaying);

        Assert.Equal(200, sender.SendPlist("SETRATEANCHORTIME", "rtsp://x/1", new PlistDictionary { { "rate", 1.0 }, { "rtpTime", 9 } }).Status);
        Assert.True(host.Last<AirPlayRateAnchored>().IsPlaying);
        Assert.Equal(200, sender.SendPlist("SETRATEANCHORTIME", "rtsp://x/1", new PlistDictionary { { "rate", 0.0 } }).Status);
        Assert.False(host.Last<AirPlayRateAnchored>().IsPlaying);
        Assert.Equal(400, sender.SendPlist("SETRATEANCHORTIME", "rtsp://x/1", new PlistDictionary { { "rtpTime", 9 } }).Status);
    }

    [Fact]
    public void SetParameterDeliversMetadataProgressVolumeAndArtwork()
    {
        var (sender, host) = Streaming();
        using var _1 = sender;
        var dmap = MetadataTests.Dmap(MetadataTests.DmapItem("minm", "Idol"u8.ToArray()), MetadataTests.DmapItem("asar", "YOASOBI"u8.ToArray()),
            MetadataTests.DmapItem("asal", "Idol"u8.ToArray()), MetadataTests.DmapItem("astm", [0, 3, 0x2C, 0x80]));
        Assert.Equal(200, sender.Send("SET_PARAMETER", "rtsp://x/1", dmap, "application/x-dmap-tagged", ("RTP-Info", "rtptime=123456")).Status);
        var metadata = host.Last<AirPlayMetadataChanged>();
        Assert.Equal(("Idol", "YOASOBI", "Idol", 208_000u), (metadata.Track.Title, metadata.Track.Artist, metadata.Track.Album,
            metadata.Track.DurationMilliseconds));
        Assert.Equal(123456u, metadata.RtpTime);

        Assert.Equal(200, sender.Send("SET_PARAMETER", "rtsp://x/1", "progress: 100/200/300\r\n"u8.ToArray(), "text/parameters").Status);
        Assert.Equal(new RtpProgress(100, 200, 300), host.Last<AirPlayProgressChanged>().Progress);

        Assert.Equal(200, sender.Send("SET_PARAMETER", "rtsp://x/1", "volume: -11.5\r\n"u8.ToArray(), "text/parameters").Status);
        Assert.Equal(-11.5, host.Last<AirPlayVolumeChanged>().Decibels);

        Assert.Equal(200, sender.Send("SET_PARAMETER", "rtsp://x/1", [0xFF, 0xD8, 0xFF, 0xE0], "image/jpeg").Status);
        var art = host.Last<AirPlayArtworkChanged>().Artwork;
        Assert.Equal(("image/jpeg", 4), (art.ContentType, art.Bytes.Length));

        Assert.Equal(200, sender.Send("SET_PARAMETER", "rtsp://x/1", null, "image/none").Status);
        Assert.True(host.Last<AirPlayArtworkChanged>().Artwork.IsCleared);

        Assert.Equal(200, sender.Send("SET_PARAMETER", "rtsp://x/1", [1, 2], "application/x-something").Status);
    }

    [Fact]
    public void GetParameterVolumeAnswersTheLastVolume()
    {
        var (sender, _) = Streaming();
        using var _1 = sender;
        var initial = sender.Send("GET_PARAMETER", "rtsp://x/1", "volume\r\n"u8.ToArray(), "text/parameters");
        Assert.Equal("\r\nvolume: -20.000000\r\n", Encoding.ASCII.GetString(initial.Body));
        Assert.Equal("text/parameters", initial.Headers["Content-Type"]);
        sender.Send("SET_PARAMETER", "rtsp://x/1", "volume: -7.25\r\n"u8.ToArray(), "text/parameters");
        var after = sender.Send("GET_PARAMETER", "rtsp://x/1", "volume\r\n"u8.ToArray(), "text/parameters");
        Assert.Equal("\r\nvolume: -7.250000\r\n", Encoding.ASCII.GetString(after.Body));
        Assert.Empty(sender.Send("GET_PARAMETER", "rtsp://x/1", "other\r\n"u8.ToArray(), "text/parameters").Body);
    }

    [Fact]
    public void FlushBufferedReportsImmediateAndDeferredFlushes()
    {
        var (sender, host) = Streaming();
        using var _1 = sender;
        var immediate = new PlistDictionary { { "flushUntilSeq", 0x1800005 }, { "flushUntilTS", 3_000_000_000UL } };
        Assert.Equal(200, sender.SendPlist("FLUSHBUFFERED", "rtsp://x/1", immediate).Status);
        var now = host.Last<AirPlayFlushRequested>().Flush;
        Assert.Equal(new AirPlayFlush(null, null, 0x000005, 3_000_000_000), now);
        Assert.False(now.IsDeferred);

        var deferred = new PlistDictionary
        {
            { "flushFromSeq", 100 }, { "flushFromTS", 102400 }, { "flushUntilSeq", 200 }, { "flushUntilTS", 204800 },
        };
        Assert.Equal(200, sender.SendPlist("FLUSHBUFFERED", "rtsp://x/1", deferred).Status);
        var later = host.Last<AirPlayFlushRequested>().Flush;
        Assert.Equal(new AirPlayFlush(100, 102400, 200, 204800), later);
        Assert.True(later.IsDeferred);

        Assert.Equal(400, sender.SendPlist("FLUSHBUFFERED", "rtsp://x/1", new PlistDictionary { { "flushUntilSeq", 1 } }).Status);
    }

    [Fact]
    public void FeedbackIsAKeepAliveThatDescribesTheStream()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        sender.Pair();
        var idle = sender.Send("POST", "/feedback");
        Assert.Equal(200, idle.Status);
        Assert.Empty(idle.Body);

        sender.SendPlist("SETUP", "rtsp://x/1", SetupSessionBody());
        sender.SendPlist("SETUP", "rtsp://x/1", SetupStreamBody(103));
        var streaming = Plist(sender.Send("POST", "/feedback"));
        var stream = (PlistDictionary)streaming.GetArray("streams")![0];
        Assert.Equal((103UL, 44100.0), (stream.GetUInt64("type"), stream.GetDouble("sr")));
    }

    [Fact]
    public void TeardownOfTheStreamKeepsTheConnection()
    {
        var (sender, host) = Streaming();
        using var _1 = sender;
        var body = new PlistDictionary { { "streams", new PlistArray { new PlistDictionary { { "type", 103 } } } } };
        var response = sender.SendPlist("TEARDOWN", "rtsp://x/1", body);
        Assert.Equal(200, response.Status);
        Assert.Null(response.Headers["Connection"]);
        Assert.False(sender.LastClose);
        Assert.False(host.Last<AirPlayTornDown>().WholeConnection);
        Assert.Null(sender.Connection.Session.Stream);
        Assert.True(sender.Connection.Session.HoldsReceiver);
        Assert.Empty(sender.Send("POST", "/feedback").Body);
    }

    [Fact]
    public void TeardownOfEverythingClosesAndReleases()
    {
        var (sender, host) = Streaming();
        using var _1 = sender;
        var response = sender.Send("TEARDOWN", "rtsp://x/1");
        Assert.Equal(200, response.Status);
        Assert.Equal("close", response.Headers["Connection"]);
        Assert.True(sender.LastClose);
        Assert.True(host.Last<AirPlayTornDown>().WholeConnection);
        Assert.Null(host.Slot.Owner);
        Assert.Equal(1, host.Slot.Releases);
        Assert.True(sender.Connection.Receive([1, 2, 3]).Close);
    }

    [Theory]
    [InlineData("ANNOUNCE", "rtsp://x/1", 501)]
    [InlineData("SETRATE", "rtsp://x/1", 501)]
    [InlineData("BREW", "rtsp://x/1", 501)]
    [InlineData("POST", "/fp-setup", 400)] // not a FairPlay setup message
    [InlineData("POST", "/pair-verify", 470)]
    [InlineData("POST", "/pair-add", 470)]
    [InlineData("POST", "/pair-remove", 470)]
    [InlineData("POST", "/pair-list", 470)]
    [InlineData("POST", "/pair-pin-start", 200)]
    [InlineData("POST", "/command", 200)]
    [InlineData("POST", "/audioMode", 200)]
    [InlineData("POST", "/configure", 200)]
    [InlineData("FLUSH", "rtsp://x/1", 200)]
    [InlineData("SETPEERS", "rtsp://x/1", 200)]
    [InlineData("SETPEERSX", "rtsp://x/1", 200)]
    [InlineData("GET", "/nothing", 501)]
    public void OtherMethodsGetTheirCodes(string method, string path, int status)
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        sender.Pair();
        Assert.Equal(status, sender.Send(method, path, [1], "application/octet-stream").Status);
    }

    // iOS 27 sends POST /fp-setup (encrypted) right after pair-setup and hangs up unless it is answered.
    [Fact]
    public void FairPlaySetupIsAnsweredAfterPairing()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        sender.Pair();
        var first = sender.Send("POST", "/fp-setup", FairPlaySetupTests.FirstMessage(2), "application/octet-stream");
        Assert.Equal(200, first.Status);
        Assert.Equal("application/octet-stream", first.Headers["Content-Type"]);
        Assert.Equal(FairPlaySetup.FirstReplies[2].ToArray(), first.Body);

        var message = new byte[164];
        message[4] = 3;
        message[5] = 1;
        message[6] = FairPlaySetup.SecondSequence;
        message[^1] = 0xEE;
        var second = sender.Send("POST", "/fp-setup", message, "application/octet-stream");
        Assert.Equal(200, second.Status);
        Assert.Equal(32, second.Body.Length);
        Assert.Equal(0xEE, second.Body[^1]);
    }

    [Fact]
    public void CSeqIsEchoedOnlyWhenSent()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        var response = FakeSender.Single(sender.SendRaw(FakeSender.RequestBytes("GET", "/info", null, null, null)));
        Assert.Null(response.Headers["CSeq"]);
        Assert.NotNull(response.Headers["Content-Length"]);
    }

    [Fact]
    public void ATamperedFrameThrowsSoTheConnectionCloses()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        sender.Pair();
        var wire = sender.Channel!.Outgoing.Encrypt(FakeSender.RequestBytes("OPTIONS", "*", null, null, 5));
        wire[^1] ^= 1;
        Assert.Throws<ChannelException>(() => sender.Connection.Receive(wire));
    }

    [Fact]
    public void ByteByByteEncryptedRequestsStillAnswer()
    {
        var (sender, _) = Connect();
        using var _1 = sender;
        sender.Pair();
        var wire = sender.Channel!.Outgoing.Encrypt(FakeSender.RequestBytes("OPTIONS", "*", null, null, 6));
        var output = new List<byte>();
        foreach (var b in wire) output.AddRange(sender.Connection.Receive([b]).Send);
        Assert.Equal(200, RtspTestResponse.Parse(sender.Channel.Incoming.Decrypt([.. output])).Status);
    }

    [Fact]
    public void AFullConversation()
    {
        var (sender, host) = Connect();
        using var _1 = sender;
        Assert.Equal(200, sender.Send("GET", "/info").Status);
        sender.Pair();
        Assert.Equal(200, sender.SendPlist("SETUP", "rtsp://192.168.1.50/9", SetupSessionBody()).Status);
        Assert.Equal(200, sender.SendPlist("SETUP", "rtsp://192.168.1.50/9", SetupStreamBody(103)).Status);
        Assert.Equal(200, sender.Send("RECORD", "rtsp://192.168.1.50/9").Status);
        Assert.Equal(200, sender.SendPlist("SETRATEANCHORTIME", "rtsp://192.168.1.50/9",
            new PlistDictionary { { "rate", 1 }, { "rtpTime", 1000 } }).Status);
        Assert.Equal(200, sender.Send("SET_PARAMETER", "rtsp://192.168.1.50/9", "volume: -5\r\n"u8.ToArray(), "text/parameters").Status);
        Assert.Equal(200, sender.Send("POST", "/feedback").Status);
        Assert.Equal(200, sender.SendPlist("FLUSHBUFFERED", "rtsp://192.168.1.50/9",
            new PlistDictionary { { "flushUntilSeq", 50 }, { "flushUntilTS", 51200 } }).Status);
        Assert.Equal(200, sender.Send("TEARDOWN", "rtsp://192.168.1.50/9").Status);

        Assert.Equal(
        [
            typeof(AirPlaySenderConnected), typeof(AirPlayStreamStarted), typeof(AirPlayRecordStarted), typeof(AirPlayRateAnchored),
            typeof(AirPlayVolumeChanged), typeof(AirPlayFlushRequested), typeof(AirPlayTornDown),
        ], host.Events.Select(e => e.GetType()));
    }

    // ---- The sender's remote control (DACP) ----

    private const string DacpId = "1A2B3C4D5E6F7081";
    private const string ActiveRemote = "1986535575";

    private static (string Name, string Value)[] DacpHeaders(string id = DacpId, string remote = ActiveRemote) =>
        [("DACP-ID", id), ("Active-Remote", remote)];

    private static RtspTestResponse SetupWithHeaders(FakeSender sender, PlistDictionary body, params (string Name, string Value)[] headers) =>
        sender.Send("SETUP", "rtsp://192.168.1.50/9", BinaryPlistWriter.Write(body), RtspContentTypes.BinaryPlist, headers);

    [Fact]
    public void TheRemoteControlHeadersAreReportedOnceTheSenderHoldsTheReceiver()
    {
        var (sender, host) = Connect();
        using var _1 = sender;
        // Sent before pairing: kept, but nothing is reported while the session holds nothing.
        Assert.Equal(200, sender.Send("GET", "/info", null, null, DacpHeaders()).Status);
        Assert.Equal(DacpId, sender.Connection.Session.RemoteControl?.DacpId);
        Assert.Equal(ActiveRemote, sender.Connection.Session.RemoteControl?.ActiveRemote);
        Assert.Empty(host.Events);

        sender.Pair();
        Assert.Equal(200, sender.SendPlist("SETUP", "rtsp://192.168.1.50/9", SetupSessionBody()).Status);
        var reported = host.Last<AirPlayRemoteControlChanged>().Remote;
        Assert.Equal(DacpId, reported.DacpId);
        Assert.Equal(ActiveRemote, reported.ActiveRemote);
        Assert.Equal("iTunes_Ctrl_1A2B3C4D5E6F7081._dacp._tcp.local", reported.ServiceName);
        // After the sender's own event, once.
        Assert.Equal([typeof(AirPlaySenderConnected), typeof(AirPlayRemoteControlChanged)], host.Events.Select(e => e.GetType()));

        // The same pair again changes nothing; a new Active-Remote is reported (the latest wins).
        SetupWithHeaders(sender, SetupStreamBody(103), DacpHeaders());
        Assert.Single(host.Events.OfType<AirPlayRemoteControlChanged>());
        Assert.Equal(200, sender.Send("POST", "/feedback", null, null, ("Active-Remote", "42")).Status);
        Assert.Equal(2, host.Events.OfType<AirPlayRemoteControlChanged>().Count());
        Assert.Equal("42", host.Last<AirPlayRemoteControlChanged>().Remote.ActiveRemote);
        Assert.Equal(DacpId, host.Last<AirPlayRemoteControlChanged>().Remote.DacpId);
    }

    [Fact]
    public void TheRemoteControlComesWithTheSetupThatClaimsTheReceiver()
    {
        var (sender, host) = Connect();
        using var _1 = sender;
        sender.Pair();
        Assert.Equal(200, SetupWithHeaders(sender, SetupSessionBody(), DacpHeaders()).Status);
        Assert.Equal(DacpId, host.Last<AirPlayRemoteControlChanged>().Remote.DacpId);

        // A whole teardown lets the receiver go and closes the connection: nothing more is reported.
        Assert.Equal(200, sender.Send("TEARDOWN", "rtsp://192.168.1.50/9", null, null, DacpHeaders(remote: "99")).Status);
        Assert.Single(host.Events.OfType<AirPlayRemoteControlChanged>());
    }

    [Fact]
    public void ARefusedOrRemoteOnlySenderReportsNoRemoteControl()
    {
        var slot = new FakeReceiverSlot();
        var (first, _) = Connect(slot, 1);
        using var _1 = first;
        first.Pair();
        Assert.Equal(200, first.SendPlist("SETUP", "rtsp://x/1", SetupSessionBody()).Status);

        var (second, secondHost) = Connect(slot, 2);
        using var _2 = second;
        second.Pair();
        Assert.Equal(453, SetupWithHeaders(second, SetupSessionBody(), DacpHeaders("FFFF000011112222")).Status);
        Assert.Empty(secondHost.Events);

        var (remote, remoteHost) = Connect(slot, 3);
        using var _3 = remote;
        remote.Pair();
        Assert.Equal(200, SetupWithHeaders(remote, SetupSessionBody("None", remoteOnly: true), DacpHeaders("FFFF000011112223")).Status);
        Assert.Empty(remoteHost.Events.OfType<AirPlayRemoteControlChanged>());
    }

    [Fact]
    public void HalfAPairOrAMalformedOneIsNoRemoteControl()
    {
        var (sender, host) = Connect();
        using var _1 = sender;
        sender.Pair();
        Assert.Equal(200, SetupWithHeaders(sender, SetupSessionBody(), ("DACP-ID", DacpId)).Status);
        Assert.Null(sender.Connection.Session.RemoteControl);
        Assert.Empty(host.Events.OfType<AirPlayRemoteControlChanged>());

        Assert.Equal(200, sender.Send("POST", "/feedback", null, null, ("Active-Remote", "not a number")).Status);
        Assert.Null(sender.Connection.Session.RemoteControl);
        Assert.Equal(200, sender.Send("POST", "/feedback", null, null, ("DACP-ID", "nothex!"), ("Active-Remote", "7")).Status);
        Assert.Null(sender.Connection.Session.RemoteControl);
        Assert.Empty(host.Events.OfType<AirPlayRemoteControlChanged>());

        // The id comes later, on another request: the latest of each makes the pair.
        Assert.Equal(200, sender.Send("POST", "/feedback", null, null, ("DACP-ID", DacpId)).Status);
        Assert.Equal("7", host.Last<AirPlayRemoteControlChanged>().Remote.ActiveRemote);
    }
}
