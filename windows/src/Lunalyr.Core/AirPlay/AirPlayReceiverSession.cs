// One AirPlay 2 sender's RTSP conversation, transport-agnostic: parsed requests in, responses out, events to the host.
// The order a sender follows: GET /info, POST /pair-setup (M1, M3; transient, PIN 3939), then on the now-encrypted
// connection SETUP (phase 1: timing and event port; phase 2: the audio stream), RECORD, SETRATEANCHORTIME, metadata
// SET_PARAMETERs, FLUSHBUFFERED on seeks and track changes, /feedback every ~2 s, and TEARDOWN. Stream methods need a
// completed pair-setup first (470), and only one session at a time may hold the receiver for audio (453 for the rest).
// Any request may carry the sender's DACP-ID and Active-Remote headers (its remote control); the latest of each is kept
// for the connection and reported once the session holds the receiver.

using System.Globalization;
using System.Text;
using Lunalyr.Core.AirPlay.Advertising;
using Lunalyr.Core.AirPlay.Audio;
using Lunalyr.Core.AirPlay.Metadata;
using Lunalyr.Core.AirPlay.Pairing;
using Lunalyr.Core.AirPlay.Plist;
using Lunalyr.Core.AirPlay.Remote;
using Lunalyr.Core.AirPlay.Rtsp;

namespace Lunalyr.Core.AirPlay;

/// <summary>A response and what the transport must do once it has sent it.</summary>
/// <param name="Response">The response to send.</param>
/// <param name="EncryptAfterThis">Pair-setup finished: every later byte on the connection, both ways, is encrypted
/// with <see cref="AirPlayReceiverSession.SharedSecret"/>. This response itself goes out in plaintext.</param>
/// <param name="CloseAfterThis">Close the connection once this response is sent.</param>
/// <param name="Note">What the request did, for the log (pair-setup's outcome, SETUP's timing and stream); never a key,
/// a proof or any other secret.</param>
public sealed record AirPlayReply(RtspResponse Response, bool EncryptAfterThis = false, bool CloseAfterThis = false, string? Note = null);

/// <summary>The receiver's side of one RTSP connection. Not thread-safe: drive it from one reader.</summary>
public sealed class AirPlayReceiverSession : IDisposable
{
    /// <summary>The OPTIONS Public header.</summary>
    public const string PublicMethods = "ANNOUNCE, SETUP, RECORD, PAUSE, FLUSH, FLUSHBUFFERED, TEARDOWN, OPTIONS, POST, GET, PUT";

    /// <summary>The status of a failed pair-setup step (its body still carries the TLV8 error).</summary>
    public const int PairSetupFailureStatus = RtspStatus.ConnectionAuthorizationRequired;

    /// <summary>audioBufferSize in a buffered stream's SETUP reply.</summary>
    public const int AudioBufferSize = 8 * 1024 * 1024;

    private readonly IAirPlayReceiverHost _host;
    private readonly AirPlayReceiverOptions _options;
    private readonly TransientPairSetup _pairSetup;
    private bool _holdsReceiver;
    private int? _eventPort;
    private AirPlayStreamSetup? _stream;
    private bool _closed;
    private string? _dacpId;
    private string? _activeRemote;
    private DacpRemote? _remoteReported;

    /// <param name="host">The platform side.</param>
    /// <param name="options">Name, identity and version.</param>
    /// <param name="senderAddress">The sender's "ip:port" (reported back in /info).</param>
    /// <param name="random">Randomness for pairing; the system CSPRNG when null.</param>
    public AirPlayReceiverSession(IAirPlayReceiverHost host, AirPlayReceiverOptions options, string senderAddress,
        IAirPlayRandom? random = null)
    {
        _host = host ?? throw new ArgumentNullException(nameof(host));
        _options = options ?? throw new ArgumentNullException(nameof(options));
        SenderAddress = senderAddress ?? throw new ArgumentNullException(nameof(senderAddress));
        _pairSetup = new TransientPairSetup(random ?? SystemAirPlayRandom.Instance);
        Volume = options.InitialVolume;
    }

    public string SenderAddress { get; }

    /// <summary>The 64-byte pair-setup secret once pairing completed; keys the RTSP and events channels.</summary>
    public byte[]? SharedSecret { get; private set; }

    /// <summary>True once the pair-setup M4 reply has been handed out; everything after it is encrypted.</summary>
    public bool IsEncrypted => SharedSecret is not null;

    /// <summary>The last volume (dB) a sender set, or the initial volume.</summary>
    public double Volume { get; private set; }

    /// <summary>The audio stream SETUP phase 2 set up, until TEARDOWN.</summary>
    public AirPlayStreamSetup? Stream => _stream;

    /// <summary>True while this session holds the receiver.</summary>
    public bool HoldsReceiver => _holdsReceiver;

    /// <summary>
    /// The sender's remote control from the latest DACP-ID and Active-Remote headers on this connection, or null until
    /// both have come. Never log its Active-Remote.
    /// </summary>
    public DacpRemote? RemoteControl => DacpRemote.FromHeaders(_dacpId, _activeRemote);

    /// <summary>Answers one request.</summary>
    public AirPlayReply Handle(RtspRequest request)
    {
        ArgumentNullException.ThrowIfNull(request);
        if (_closed) return Reply(RtspStatus.InternalServerError);
        _dacpId = request.Headers[DacpRemote.DacpIdHeader] ?? _dacpId;
        _activeRemote = request.Headers[DacpRemote.ActiveRemoteHeader] ?? _activeRemote;
        try
        {
            return Dispatch(request);
        }
        catch (PlistFormatException)
        {
            return Reply(RtspStatus.BadRequest);
        }
        finally
        {
            ReportRemoteControl();
        }
    }

    // After the request: the claim happens inside SETUP, so the remote control is reported once the session holds the
    // receiver, and again whenever the sender sends a different pair.
    private void ReportRemoteControl()
    {
        if (!_holdsReceiver || _closed || RemoteControl is not { } remote || remote.Equals(_remoteReported)) return;
        _remoteReported = remote;
        Deliver(new AirPlayRemoteControlChanged(remote));
    }

    /// <summary>The connection closed: releases the receiver and reports a whole teardown if a stream was up.</summary>
    public void Close()
    {
        if (_closed) return;
        _closed = true;
        EndHold();
    }

    public void Dispose() => Close();

    private AirPlayReply Dispatch(RtspRequest request)
    {
        var path = PathOf(request.Path);
        if (RequiresPairing(request.Method) && !IsEncrypted)
            return Reply(RtspStatus.ConnectionAuthorizationRequired) with { Note = "not paired yet" };
        return request.Method switch
        {
            RtspMethods.Get when path == "/info" => Info(),
            RtspMethods.Options => Options(),
            RtspMethods.Post => Post(path, request),
            RtspMethods.Setup => Setup(request),
            RtspMethods.Record => Record(),
            RtspMethods.SetRateAnchorTime => SetRateAnchorTime(request),
            RtspMethods.FlushBuffered => FlushBuffered(request),
            RtspMethods.Flush or RtspMethods.SetPeers or RtspMethods.SetPeersX => Reply(RtspStatus.Ok),
            RtspMethods.Teardown => Teardown(request),
            RtspMethods.GetParameter => GetParameter(request),
            RtspMethods.SetParameter => SetParameter(request),
            _ => Reply(RtspStatus.NotImplemented),
        };
    }

    // Everything that touches a stream waits for pair-setup; /info, OPTIONS and the POST endpoints don't.
    private static bool RequiresPairing(string method) => method is RtspMethods.Setup or RtspMethods.Record
        or RtspMethods.SetRateAnchorTime or RtspMethods.Flush or RtspMethods.FlushBuffered or RtspMethods.Teardown
        or RtspMethods.GetParameter or RtspMethods.SetParameter or RtspMethods.SetPeers or RtspMethods.SetPeersX;

    private AirPlayReply Info()
    {
        var advertisement = new AirPlayAdvertisement(_options.Name, _options.Identity, _options.AppVersion, _host.IsReceiverInUse);
        return PlistReply(AirPlayInfo.Build(advertisement, SenderAddress, _options.InitialVolume));
    }

    private static AirPlayReply Options()
    {
        var reply = new RtspResponse(RtspStatus.Ok);
        reply.Headers.Add("Public", PublicMethods);
        return new(reply);
    }

    private AirPlayReply Post(string path, RtspRequest request) => path switch
    {
        "/pair-setup" => PairSetup(request.Body),
        "/pair-verify" or "/pair-add" or "/pair-remove" or "/pair-list" =>
            Reply(RtspStatus.ConnectionAuthorizationRequired) with { Note = "HomeKit pairing isn't supported" },
        "/pair-pin-start" or "/command" or "/audioMode" or "/configure" => Reply(RtspStatus.Ok),
        "/feedback" => Feedback(),
        "/fp-setup" => FairPlay(request.Body),
        _ => Reply(RtspStatus.NotImplemented),
    };

    // iOS won't stream until its FairPlay setup is answered; we answer with shairport-sync's fixed replies.
    private static AirPlayReply FairPlay(byte[] body) => FairPlaySetup.Reply(body) is { } reply
        ? new(new RtspResponse(RtspStatus.Ok, reply, RtspContentTypes.OctetStream),
            Note: body[6] == FairPlaySetup.SecondSequence ? "FairPlay setup step 2 answered" : "FairPlay setup step 1 answered")
        : Reply(RtspStatus.BadRequest) with { Note = "FairPlay setup message not recognised" };

    private AirPlayReply PairSetup(byte[] body)
    {
        var result = _pairSetup.Handle(body);
        switch (result.Outcome)
        {
            case PairSetupOutcome.Completed:
                SharedSecret = result.SharedSecret;
                return new(new RtspResponse(RtspStatus.Ok, result.Response, RtspContentTypes.OctetStream), EncryptAfterThis: true,
                    Note: "pair-setup completed (transient); encrypted from here");
            case PairSetupOutcome.Failed:
                return new(new RtspResponse(PairSetupFailureStatus, result.Response, RtspContentTypes.OctetStream),
                    Note: $"pair-setup {result.Reason ?? "failed"}");
            default:
                return new(new RtspResponse(RtspStatus.Ok, result.Response, RtspContentTypes.OctetStream), Note: "pair-setup M2 sent");
        }
    }

    private AirPlayReply Feedback()
    {
        if (_stream is not { } stream) return Reply(RtspStatus.Ok);
        return PlistReply(new PlistDictionary
        {
            { "streams", new PlistArray { new PlistDictionary { { "type", (int)stream.Type }, { "sr", (double)stream.SampleRate } } } },
        });
    }

    private AirPlayReply Setup(RtspRequest request)
    {
        var body = BinaryPlistReader.ReadDictionary(request.Body);
        return body.GetArray("streams") is { } streams ? SetupStream(streams) : SetupSession(body);
    }

    // Only audio takes the single receiver slot, so a phone's remote-control connection never blocks its own audio.
    private bool Claim()
    {
        if (!_holdsReceiver && !_host.TryClaimReceiver(this)) return false;
        _holdsReceiver = true;
        return true;
    }

    private AirPlayReply SetupSession(PlistDictionary body)
    {
        var timing = body.GetString("timingProtocol");
        var remoteOnly = body.GetBoolean("isRemoteControlOnly") ?? false;
        var note = $"SETUP phase 1: timing {timing ?? "(none given)"}, model {body.GetString("model") ?? "?"}{(remoteOnly ? ", remote control only" : "")}";
        if (!remoteOnly && !Claim()) return Reply(RtspStatus.NotEnoughBandwidth) with { Note = note + "; busy: another sender holds the receiver" };
        Deliver(new AirPlaySenderConnected(body.GetString("name"), body.GetString("model"), body.GetString("deviceID"), timing, remoteOnly));
        _eventPort ??= _host.OpenEventListener(this);
        var reply = new PlistDictionary { { "eventPort", _eventPort.Value } };
        if (!(remoteOnly && timing == "None"))
        {
            var addresses = _host.LocalAddresses;
            reply.Add("timingPort", 0);
            reply.Add("timingPeerInfo", new PlistDictionary
            {
                { "Addresses", new PlistArray(addresses.Select(a => (PlistValue)a)) },
                { "ID", addresses.Count > 0 ? addresses[0] : "" },
            });
        }
        return PlistReply(reply) with { Note = note };
    }

    private AirPlayReply SetupStream(PlistArray streams)
    {
        if (streams.Count == 0 || streams[0] is not PlistDictionary description) return Reply(RtspStatus.BadRequest);
        var type = description.GetInt64("type");
        if (type == (long)AirPlayStreamType.RemoteControl)
            return PlistReply(new PlistDictionary { { "streams", new PlistArray { new PlistDictionary { { "type", (int)type } } } } });
        if (type is not ((long)AirPlayStreamType.Buffered or (long)AirPlayStreamType.Realtime))
            return Reply(RtspStatus.NotImplemented) with { Note = $"SETUP phase 2: stream type {type?.ToString(CultureInfo.InvariantCulture) ?? "(none)"} isn't supported" };
        if (description.GetData("shk") is not { Length: 32 } key) return Reply(RtspStatus.BadRequest) with { Note = "SETUP phase 2: no 32-byte audio key" };

        var stream = new AirPlayStreamSetup(
            (AirPlayStreamType)type,
            (int)(description.GetInt64("ct") ?? 0),
            (int)Math.Round(description.GetDouble("sr") ?? 44100),
            (int)(description.GetInt64("spf") ?? 0),
            key,
            description.GetUInt64("audioFormat") ?? 0,
            description.GetInt64("controlPort") is { } port and > 0 and <= ushort.MaxValue ? (int)port : null);
        // The stream as the sender asked for it (never shk, the audio key).
        var note = string.Create(CultureInfo.InvariantCulture,
            $"SETUP phase 2: {(stream.Type == AirPlayStreamType.Buffered ? "buffered" : "realtime")} ({(int)stream.Type}), ct {stream.CompressionType}, sr {stream.SampleRate}, spf {stream.FramesPerPacket}, audioFormat 0x{stream.AudioFormat:X}");
        if (stream.SampleRate <= 0) return Reply(RtspStatus.BadRequest) with { Note = note };
        if (!Claim()) return Reply(RtspStatus.NotEnoughBandwidth) with { Note = note + "; busy: another sender holds the receiver" };

        var controlPort = _host.OpenControlPort(this, stream);
        var answer = new PlistDictionary { { "type", (int)stream.Type } };
        if (stream.Type == AirPlayStreamType.Buffered)
        {
            answer.Add("dataPort", _host.OpenBufferedDataListener(this, stream));
            answer.Add("controlPort", controlPort);
            answer.Add("audioBufferSize", AudioBufferSize);
        }
        else
        {
            answer.Add("dataPort", _host.OpenRealtimeDataPort(this, stream));
            answer.Add("controlPort", controlPort);
        }
        _stream = stream;
        Deliver(new AirPlayStreamStarted(stream));
        return PlistReply(new PlistDictionary { { "streams", new PlistArray { answer } } }) with { Note = note };
    }

    private AirPlayReply Record()
    {
        Deliver(new AirPlayRecordStarted());
        var reply = new RtspResponse(RtspStatus.Ok);
        reply.Headers.Add("Audio-Latency", "0");
        return new(reply);
    }

    private AirPlayReply SetRateAnchorTime(RtspRequest request)
    {
        var body = BinaryPlistReader.ReadDictionary(request.Body);
        // A pause (rate 0) comes without an anchor: an iPhone on iOS 27.2.1 sends no rtpTime with it, and refusing it
        // left the music playing. The rate may come as an integer or a real; only playing needs the anchor.
        ulong? rate = body.GetUInt64("rate") ?? (body.GetDouble("rate") is { } real ? (real > 0 ? 1UL : 0UL) : null);
        if (rate is not { } r) return Reply(RtspStatus.BadRequest);
        var rtp = body.GetUInt64("rtpTime");
        var playing = (r & 1) != 0;
        if (playing && rtp is null) return Reply(RtspStatus.BadRequest) with { Note = "a play without an rtpTime" };
        Deliver(new AirPlayRateAnchored(r, (uint)(rtp ?? 0), body.GetUInt64("networkTimeSecs"), body.GetUInt64("networkTimeFrac"),
            body.GetUInt64("networkTimeTimelineID")));
        return Reply(RtspStatus.Ok) with { Note = playing ? null : "pause" };
    }

    private AirPlayReply FlushBuffered(RtspRequest request)
    {
        var body = BinaryPlistReader.ReadDictionary(request.Body);
        if (body.GetUInt64("flushUntilSeq") is not { } untilSeq || body.GetUInt64("flushUntilTS") is not { } untilTs)
            return Reply(RtspStatus.BadRequest);
        var fromSeq = body.GetUInt64("flushFromSeq");
        var fromTs = body.GetUInt64("flushFromTS");
        const uint mask = AudioPacketCipher.BufferedSequenceMask;
        Deliver(new AirPlayFlushRequested(new AirPlayFlush(
            fromSeq is { } f ? (uint)f & mask : null,
            fromTs is { } t ? (uint)t : null,
            (uint)untilSeq & mask,
            (uint)untilTs)));
        return Reply(RtspStatus.Ok);
    }

    private AirPlayReply Teardown(RtspRequest request)
    {
        var body = request.Body.Length > 0 ? BinaryPlistReader.ReadDictionary(request.Body) : new PlistDictionary();
        if (body.ContainsKey("streams"))
        {
            Deliver(new AirPlayTornDown(WholeConnection: false));
            _stream = null;
            return Reply(RtspStatus.Ok);
        }
        EndHold();
        var reply = new RtspResponse(RtspStatus.Ok);
        reply.Headers.Add("Connection", "close");
        return new(reply, CloseAfterThis: true);
    }

    private AirPlayReply GetParameter(RtspRequest request)
    {
        var names = TextParameters.ParseNames(Encoding.UTF8.GetString(request.Body));
        if (!names.Contains("volume", StringComparer.OrdinalIgnoreCase)) return Reply(RtspStatus.Ok);
        var body = Encoding.ASCII.GetBytes(TextParameters.FormatVolume(Volume));
        return new(new RtspResponse(RtspStatus.Ok, body, RtspContentTypes.TextParameters));
    }

    private AirPlayReply SetParameter(RtspRequest request)
    {
        var type = request.ContentType;
        if (type is not null && type.StartsWith(RtspContentTypes.TextParameters, StringComparison.OrdinalIgnoreCase))
        {
            var parameters = TextParameters.Parse(Encoding.UTF8.GetString(request.Body));
            if (parameters.Volume is { } volume)
            {
                Volume = volume;
                Deliver(new AirPlayVolumeChanged(volume));
            }
            if (parameters.Progress is { } progress) Deliver(new AirPlayProgressChanged(progress));
        }
        else if (type is not null && type.StartsWith(RtspContentTypes.Dmap, StringComparison.OrdinalIgnoreCase))
        {
            Deliver(new AirPlayMetadataChanged(DmapTrackInfo.Parse(request.Body), RtpInfoTime(request.Headers["RTP-Info"])));
        }
        else if (AirPlayArtwork.FromBody(type, request.Body) is { } artwork)
        {
            Deliver(new AirPlayArtworkChanged(artwork));
        }
        return Reply(RtspStatus.Ok);
    }

    // Only the session holding the receiver may drive playback; a refused sender's requests change nothing.
    private void Deliver(AirPlayReceiverEvent receiverEvent)
    {
        if (_holdsReceiver) _host.OnEvent(this, receiverEvent);
    }

    private void EndHold()
    {
        if (!_holdsReceiver) return;
        _host.OnEvent(this, new AirPlayTornDown(WholeConnection: true));
        _stream = null;
        _holdsReceiver = false;
        _remoteReported = null;
        _host.ReleaseReceiver(this);
    }

    private static uint? RtpInfoTime(string? header)
    {
        if (header is null) return null;
        foreach (var part in header.Split(';'))
        {
            var item = part.Trim();
            if (item.StartsWith("rtptime=", StringComparison.OrdinalIgnoreCase)
                && uint.TryParse(item["rtptime=".Length..], NumberStyles.None, CultureInfo.InvariantCulture, out var rtp))
                return rtp;
        }
        return null;
    }

    // "rtsp://10.0.0.5/1234" and "/info" both reduce to their path.
    private static string PathOf(string target)
    {
        if (Uri.TryCreate(target, UriKind.Absolute, out var uri) && uri.Scheme is "rtsp" or "http") return uri.AbsolutePath;
        var query = target.IndexOf('?', StringComparison.Ordinal);
        return query >= 0 ? target[..query] : target;
    }

    private static AirPlayReply Reply(int status) => new(new RtspResponse(status));

    private static AirPlayReply PlistReply(PlistValue body) =>
        new(new RtspResponse(RtspStatus.Ok, BinaryPlistWriter.Write(body), RtspContentTypes.BinaryPlist));
}
