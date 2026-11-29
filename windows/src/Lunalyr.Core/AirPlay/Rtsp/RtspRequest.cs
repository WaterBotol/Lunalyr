// One parsed RTSP request from an AirPlay sender: "METHOD path RTSP/1.0", headers, and a Content-Length body.

namespace Lunalyr.Core.AirPlay.Rtsp;

/// <summary>A request as the sender sent it.</summary>
public sealed record RtspRequest(string Method, string Path, string Version, RtspHeaders Headers, byte[] Body)
{
    /// <summary>The CSeq header, echoed in the response.</summary>
    public string? CSeq => Headers["CSeq"];

    /// <summary>The Content-Type header, or null.</summary>
    public string? ContentType => Headers["Content-Type"];

    /// <summary>A request with no headers but those given (tests and tools).</summary>
    public static RtspRequest Create(string method, string path, byte[]? body = null, params ReadOnlySpan<(string Name, string Value)> headers)
    {
        var list = new RtspHeaders();
        foreach (var (name, value) in headers) list.Add(name, value);
        return new(method, path, "RTSP/1.0", list, body ?? []);
    }
}
