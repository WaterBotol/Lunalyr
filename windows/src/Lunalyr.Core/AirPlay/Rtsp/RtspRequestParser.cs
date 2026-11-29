// Incremental RTSP request parsing for one TCP connection: feed bytes as they arrive, take whole requests out.
// Several requests may arrive in one chunk (pipelining) or one request over many; a partial request waits. Header
// blocks and bodies are capped so a hostile sender can't make the receiver buffer without limit.

using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;

namespace Lunalyr.Core.AirPlay.Rtsp;

/// <summary>Thrown when the bytes are not an RTSP request; the connection should close.</summary>
public sealed class RtspProtocolException(string message) : FormatException(message);

/// <summary>Splits a byte stream into <see cref="RtspRequest"/>s.</summary>
public sealed class RtspRequestParser
{
    /// <summary>Longest request line plus headers accepted.</summary>
    public const int MaxHeaderBytes = 64 * 1024;

    /// <summary>Largest body accepted (artwork is the biggest thing senders send).</summary>
    public const int MaxBodyBytes = 16 * 1024 * 1024;

    // sh-sync's method table spells it this way (16-byte limit); accept it as the full name.
    private const string TruncatedAnchorMethod = "SETRATEANCHORTI";

    private readonly List<byte> _buffer = [];
    private int _scanFrom; // where the search for the end of the headers resumes

    /// <summary>Bytes received but not yet part of a returned request.</summary>
    public int BufferedBytes => _buffer.Count;

    /// <summary>Adds received bytes.</summary>
    public void Feed(ReadOnlySpan<byte> bytes) => _buffer.AddRange(bytes);

    /// <summary>Takes the next whole request, if one has arrived.</summary>
    /// <exception cref="RtspProtocolException">The bytes are not a well-formed request.</exception>
    public bool TryRead(out RtspRequest request)
    {
        request = null!;
        SkipBlankLines();
        var headerEnd = FindHeaderEnd(out var separatorLength);
        if (headerEnd < 0)
        {
            if (_buffer.Count > MaxHeaderBytes) throw new RtspProtocolException("The request headers are too long.");
            return false;
        }
        if (headerEnd > MaxHeaderBytes) throw new RtspProtocolException("The request headers are too long.");

        var text = Encoding.UTF8.GetString(CollectionsMarshal.AsSpan(_buffer)[..headerEnd]);
        var lines = text.Split('\n');
        var (method, path, version) = ParseRequestLine(lines[0].TrimEnd('\r'));
        var headers = new RtspHeaders();
        foreach (var raw in lines.Skip(1))
        {
            var line = raw.TrimEnd('\r');
            if (line.Length == 0) continue;
            var colon = line.IndexOf(':', StringComparison.Ordinal);
            if (colon <= 0) throw new RtspProtocolException($"Malformed header line \"{line}\".");
            headers.Add(line[..colon].Trim(), line[(colon + 1)..].Trim());
        }

        var length = ContentLength(headers);
        var bodyStart = headerEnd + separatorLength;
        if (_buffer.Count - bodyStart < length) return false;
        var body = _buffer.GetRange(bodyStart, length).ToArray();
        _buffer.RemoveRange(0, bodyStart + length);
        _scanFrom = 0;
        request = new RtspRequest(method, path, version, headers, body);
        return true;
    }

    /// <summary>
    /// Hands back every byte not yet returned as a request and empties the buffer: what arrived after the last
    /// plaintext request once the connection switches to encryption.
    /// </summary>
    public byte[] TakeRemaining()
    {
        var rest = _buffer.ToArray();
        _buffer.Clear();
        _scanFrom = 0;
        return rest;
    }

    private void SkipBlankLines()
    {
        var skip = 0;
        while (skip < _buffer.Count && _buffer[skip] is (byte)'\r' or (byte)'\n') skip++;
        if (skip == 0) return;
        _buffer.RemoveRange(0, skip);
        _scanFrom = 0;
    }

    // Where the blank line ending the headers starts, accepting CRLF or bare LF line ends.
    private int FindHeaderEnd(out int separatorLength)
    {
        var limit = Math.Min(_buffer.Count, MaxHeaderBytes + 4);
        for (var i = Math.Max(0, _scanFrom - 3); i < limit; i++)
        {
            if (_buffer[i] != (byte)'\n') continue;
            if (i + 1 < _buffer.Count && _buffer[i + 1] == (byte)'\n')
            {
                separatorLength = 2;
                return i;
            }
            if (i + 2 < _buffer.Count && _buffer[i + 1] == (byte)'\r' && _buffer[i + 2] == (byte)'\n')
            {
                separatorLength = 3;
                return i;
            }
        }
        separatorLength = 0;
        _scanFrom = limit;
        return -1;
    }

    private static (string Method, string Path, string Version) ParseRequestLine(string line)
    {
        var parts = line.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length != 3 || !parts[2].Contains('/', StringComparison.Ordinal))
            throw new RtspProtocolException($"Malformed request line \"{line}\".");
        var method = parts[0];
        if (method == TruncatedAnchorMethod) method = RtspMethods.SetRateAnchorTime;
        return (method, parts[1], parts[2]);
    }

    private static int ContentLength(RtspHeaders headers)
    {
        var value = headers["Content-Length"];
        if (value is null) return 0;
        if (value.Length == 0 || !value.All(char.IsAsciiDigit)
            || !long.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out var length))
            throw new RtspProtocolException($"Bad Content-Length \"{value}\".");
        if (length > MaxBodyBytes) throw new RtspProtocolException("The request body is too large.");
        return (int)length;
    }
}
