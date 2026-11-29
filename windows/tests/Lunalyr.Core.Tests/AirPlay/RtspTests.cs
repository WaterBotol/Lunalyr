using System.Text;
using Lunalyr.Core.AirPlay.Rtsp;

namespace Lunalyr.Core.Tests.AirPlay;

public sealed class RtspTests
{
    private static byte[] Ascii(string text) => Encoding.ASCII.GetBytes(text);

    private static List<RtspRequest> ReadAll(RtspRequestParser parser)
    {
        var list = new List<RtspRequest>();
        while (parser.TryRead(out var request)) list.Add(request);
        return list;
    }

    [Fact]
    public void ARequestWithABodyParses()
    {
        var parser = new RtspRequestParser();
        parser.Feed(Ascii("POST /pair-setup RTSP/1.0\r\nCSeq: 3\r\ncontent-type: application/octet-stream\r\nContent-Length: 4\r\n"
            + "X-Apple-HKP: 4\r\n\r\nabcd"));
        var request = Assert.Single(ReadAll(parser));
        Assert.Equal(("POST", "/pair-setup", "RTSP/1.0"), (request.Method, request.Path, request.Version));
        Assert.Equal("3", request.CSeq);
        Assert.Equal("application/octet-stream", request.Headers["CONTENT-TYPE"]);
        Assert.Equal("4", request.Headers["x-apple-hkp"]);
        Assert.Equal(Ascii("abcd"), request.Body);
        Assert.Equal(0, parser.BufferedBytes);
    }

    [Fact]
    public void ARequestWithoutContentLengthHasNoBody()
    {
        var parser = new RtspRequestParser();
        parser.Feed(Ascii("GET /info RTSP/1.0\r\nCSeq: 1\r\n\r\n"));
        var request = Assert.Single(ReadAll(parser));
        Assert.Empty(request.Body);
    }

    [Fact]
    public void PipelinedRequestsAllComeOut()
    {
        var parser = new RtspRequestParser();
        parser.Feed(Ascii("OPTIONS * RTSP/1.0\r\nCSeq: 1\r\n\r\nSET_PARAMETER rtsp://x/1 RTSP/1.0\r\nCSeq: 2\r\nContent-Length: 3\r\n\r\nxyz"
            + "\r\nGET /info RTSP/1.0\r\nCSeq: 3\r\n\r\n"));
        var requests = ReadAll(parser);
        Assert.Equal(["OPTIONS", "SET_PARAMETER", "GET"], requests.Select(r => r.Method));
        Assert.Equal(Ascii("xyz"), requests[1].Body);
    }

    [Fact]
    public void ByteByByteFeedingWaitsThenYieldsOnce()
    {
        var parser = new RtspRequestParser();
        var bytes = Ascii("SETUP rtsp://10.0.0.2/123 RTSP/1.0\r\nCSeq: 5\r\nContent-Length: 10\r\n\r\n0123456789");
        var seen = new List<RtspRequest>();
        foreach (var b in bytes)
        {
            parser.Feed([b]);
            seen.AddRange(ReadAll(parser));
        }
        var request = Assert.Single(seen);
        Assert.Equal(Ascii("0123456789"), request.Body);
    }

    [Fact]
    public void BareLineFeedsAreTolerated()
    {
        var parser = new RtspRequestParser();
        parser.Feed(Ascii("RECORD rtsp://x RTSP/1.0\nCSeq: 9\n\n"));
        Assert.Equal("9", Assert.Single(ReadAll(parser)).CSeq);
    }

    [Fact]
    public void TheTruncatedAnchorMethodIsTheFullName()
    {
        var parser = new RtspRequestParser();
        parser.Feed(Ascii("SETRATEANCHORTI rtsp://x RTSP/1.0\r\nCSeq: 1\r\n\r\nSETRATEANCHORTIME rtsp://x RTSP/1.0\r\nCSeq: 2\r\n\r\n"));
        Assert.All(ReadAll(parser), r => Assert.Equal("SETRATEANCHORTIME", r.Method));
    }

    [Fact]
    public void BytesAfterARequestAreHandedBack()
    {
        var parser = new RtspRequestParser();
        parser.Feed([.. Ascii("POST /pair-setup RTSP/1.0\r\nContent-Length: 1\r\n\r\nZ"), 0x10, 0x00, 0xAA]);
        Assert.Single(ReadAll(parser));
        Assert.Equal([0x10, 0x00, 0xAA], parser.TakeRemaining());
        Assert.Equal(0, parser.BufferedBytes);
    }

    [Theory]
    [InlineData("GET /info\r\n\r\n")]
    [InlineData("GET /info RTSP/1.0 extra\r\n\r\n")]
    [InlineData("GET /info RTSP\r\n\r\n")]
    [InlineData("GET /info RTSP/1.0\r\nNoColon\r\n\r\n")]
    [InlineData("GET /info RTSP/1.0\r\nContent-Length: -1\r\n\r\n")]
    [InlineData("GET /info RTSP/1.0\r\nContent-Length: ten\r\n\r\n")]
    [InlineData("GET /info RTSP/1.0\r\nContent-Length: 99999999999999999999\r\n\r\n")]
    [InlineData("GET /info RTSP/1.0\r\nContent-Length: 999999999\r\n\r\n")]
    public void MalformedRequestsThrow(string text)
    {
        var parser = new RtspRequestParser();
        parser.Feed(Ascii(text));
        Assert.Throws<RtspProtocolException>(() => parser.TryRead(out _));
    }

    [Fact]
    public void EndlessHeadersAreCut()
    {
        var parser = new RtspRequestParser();
        parser.Feed(Ascii("GET /info RTSP/1.0\r\n"));
        var line = Ascii("X-Filler: " + new string('a', 1000) + "\r\n");
        var thrown = false;
        for (var i = 0; i < 100 && !thrown; i++)
        {
            parser.Feed(line);
            try
            {
                parser.TryRead(out _);
            }
            catch (RtspProtocolException)
            {
                thrown = true;
            }
        }
        Assert.True(thrown);
    }

    [Fact]
    public void AResponseHasStatusCSeqServerAndLength()
    {
        var text = Encoding.ASCII.GetString(new RtspResponse(200).ToBytes("7"));
        Assert.Equal("RTSP/1.0 200 OK\r\nCSeq: 7\r\nServer: AirTunes/366.0\r\nContent-Length: 0\r\n\r\n", text);
    }

    [Fact]
    public void AResponseWithABodyNamesItsType()
    {
        var response = new RtspResponse(200, Ascii("hello"), "text/parameters");
        response.Headers.Add("Audio-Latency", "0");
        var text = Encoding.ASCII.GetString(response.ToBytes("1"));
        Assert.Equal("RTSP/1.0 200 OK\r\nCSeq: 1\r\nServer: AirTunes/366.0\r\nAudio-Latency: 0\r\nContent-Type: text/parameters\r\n"
            + "Content-Length: 5\r\n\r\nhello", text);
    }

    [Theory]
    [InlineData(400, "Bad Request")]
    [InlineData(451, "Unavailable")]
    [InlineData(453, "Not Enough Bandwidth")]
    [InlineData(470, "Connection Authorization Required")]
    [InlineData(500, "Internal Server Error")]
    [InlineData(501, "Not Implemented")]
    public void StatusLinesCarryTheirText(int code, string text)
    {
        var bytes = new RtspResponse(code).ToBytes(null);
        Assert.StartsWith($"RTSP/1.0 {code} {text}\r\nServer:", Encoding.ASCII.GetString(bytes), StringComparison.Ordinal);
    }

    [Fact]
    public void AResponseParsesBackWithTheTestReader()
    {
        var bytes = new RtspResponse(200, [1, 2, 3], RtspContentTypes.BinaryPlist).ToBytes("4");
        var response = RtspTestResponse.Parse(bytes);
        Assert.Equal(200, response.Status);
        Assert.Equal("4", response.Headers["cseq"]);
        Assert.Equal([1, 2, 3], response.Body);
    }
}

/// <summary>A minimal response reader for tests (the receiver never reads responses).</summary>
internal sealed record RtspTestResponse(int Status, RtspHeaders Headers, byte[] Body)
{
    public static RtspTestResponse Parse(byte[] bytes)
    {
        var text = Encoding.UTF8.GetString(bytes);
        var end = text.IndexOf("\r\n\r\n", StringComparison.Ordinal);
        var lines = text[..end].Split("\r\n");
        var status = int.Parse(lines[0].Split(' ')[1], System.Globalization.CultureInfo.InvariantCulture);
        var headers = new RtspHeaders();
        foreach (var line in lines.Skip(1))
        {
            var colon = line.IndexOf(':', StringComparison.Ordinal);
            headers.Add(line[..colon], line[(colon + 1)..].Trim());
        }
        var headerBytes = Encoding.UTF8.GetByteCount(text[..(end + 4)]);
        var length = int.Parse(headers["Content-Length"]!, System.Globalization.CultureInfo.InvariantCulture);
        Assert.Equal(headerBytes + length, bytes.Length);
        return new(status, headers, bytes[headerBytes..]);
    }
}
