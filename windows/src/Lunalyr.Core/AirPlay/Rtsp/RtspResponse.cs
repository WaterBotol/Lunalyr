// RTSP responses and how they go on the wire: "RTSP/1.0 <code> <text>", CSeq echoed when the request had one,
// "Server: AirTunes/366.0", Content-Type when there is a body, and Content-Length always (0 for none).

using System.Globalization;
using System.Text;

namespace Lunalyr.Core.AirPlay.Rtsp;

/// <summary>The RTSP methods AirPlay 2 senders use.</summary>
public static class RtspMethods
{
    public const string Get = "GET";
    public const string Post = "POST";
    public const string Options = "OPTIONS";
    public const string Setup = "SETUP";
    public const string Record = "RECORD";
    public const string SetRateAnchorTime = "SETRATEANCHORTIME";
    public const string SetRate = "SETRATE";
    public const string Flush = "FLUSH";
    public const string FlushBuffered = "FLUSHBUFFERED";
    public const string Teardown = "TEARDOWN";
    public const string GetParameter = "GET_PARAMETER";
    public const string SetParameter = "SET_PARAMETER";
    public const string SetPeers = "SETPEERS";
    public const string SetPeersX = "SETPEERSX";
}

/// <summary>The status codes the receiver answers with.</summary>
public static class RtspStatus
{
    public const int Ok = 200;
    public const int BadRequest = 400;
    public const int Unavailable = 451;
    public const int NotEnoughBandwidth = 453;
    public const int ConnectionAuthorizationRequired = 470;
    public const int InternalServerError = 500;
    public const int NotImplemented = 501;

    public static string TextFor(int code) => code switch
    {
        Ok => "OK",
        BadRequest => "Bad Request",
        Unavailable => "Unavailable",
        NotEnoughBandwidth => "Not Enough Bandwidth",
        ConnectionAuthorizationRequired => "Connection Authorization Required",
        InternalServerError => "Internal Server Error",
        NotImplemented => "Not Implemented",
        _ => "Unknown",
    };
}

/// <summary>Content types on AirPlay RTSP bodies.</summary>
public static class RtspContentTypes
{
    public const string BinaryPlist = "application/x-apple-binary-plist";
    public const string OctetStream = "application/octet-stream";
    public const string TextParameters = "text/parameters";
    public const string Dmap = "application/x-dmap-tagged";
}

/// <summary>A response before it is written.</summary>
public sealed class RtspResponse(int status, byte[]? body = null, string? contentType = null)
{
    /// <summary>What every response says it is.</summary>
    public const string ServerName = "AirTunes/366.0";

    public int Status { get; } = status;

    public byte[] Body { get; } = body ?? [];

    public string? ContentType { get; } = contentType;

    /// <summary>Extra headers (CSeq, Server, Content-Type and Content-Length are added when written).</summary>
    public RtspHeaders Headers { get; } = new();

    /// <summary>The response's bytes, echoing <paramref name="cseq"/> when the request had one.</summary>
    public byte[] ToBytes(string? cseq)
    {
        var head = new StringBuilder();
        head.Append(CultureInfo.InvariantCulture, $"RTSP/1.0 {Status} {RtspStatus.TextFor(Status)}\r\n");
        if (cseq is not null) head.Append(CultureInfo.InvariantCulture, $"CSeq: {cseq}\r\n");
        head.Append(CultureInfo.InvariantCulture, $"Server: {ServerName}\r\n");
        foreach (var (name, value) in Headers) head.Append(CultureInfo.InvariantCulture, $"{name}: {value}\r\n");
        if (Body.Length > 0 && ContentType is not null)
            head.Append(CultureInfo.InvariantCulture, $"Content-Type: {ContentType}\r\n");
        head.Append(CultureInfo.InvariantCulture, $"Content-Length: {Body.Length}\r\n\r\n");
        return [.. Encoding.UTF8.GetBytes(head.ToString()), .. Body];
    }
}
