// The FairPlay setup step an iPhone runs before it will stream (iOS 27.2.1 hangs up without it). We don't do FairPlay:
// like shairport-sync, we answer its two setup messages with fixed replies, which were recorded from a real Apple
// device. The replies are the four "Fairplay magic" arrays and the header from shairport-sync's handle_fp_setup
// (rtsp.c), copied byte for byte:
//
//   Shairport Sync: Copyright (c) James Laird 2013; modifications copyright (c) Mike Brady 2014--2026.
//   Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated
//   documentation files (the "Software"), to deal in the Software without restriction, including without limitation
//   the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and
//   to permit persons to whom the Software is furnished to do so, subject to the following conditions: The above
//   copyright notice and this permission notice shall be included in all copies or substantial portions of the
//   Software. THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT
//   LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT
//   SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION
//   OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
//   DEALINGS IN THE SOFTWARE.
//
// The owner chose to ship these (29 Nov 2026), knowing they come from an Apple device. Message layout: byte 4 is the
// version (3), byte 5 the type (1), byte 6 the sequence (1 or 3) and, in the first message, byte 14 the mode (0-3).
// Sequence 1 gets the reply for its mode; sequence 3 gets the header followed by the last 20 bytes it sent.

namespace Lunalyr.Core.AirPlay.Pairing;

/// <summary>Answers POST /fp-setup with shairport-sync's fixed FairPlay replies.</summary>
public static class FairPlaySetup
{
    /// <summary>The first message's sequence number.</summary>
    public const byte FirstSequence = 1;

    /// <summary>The second message's sequence number.</summary>
    public const byte SecondSequence = 3;

    /// <summary>How many of the second message's last bytes go back after the header.</summary>
    public const int SecondSuffixLength = 20;

    private const int VersionAt = 4;
    private const int TypeAt = 5;
    private const int SequenceAt = 6;
    private const int ModeAt = 14;

    private static readonly byte[][] Replies =
    [
        Convert.FromHexString(
            "46504C59030102000000008202000F9F3F9E0A2521DBDF312AB2BFB29E8D232B6376A8C818701D22AE93D82737FEAF9D"
            + "B4FDF41C2DBA9D1F49CAAABF6591AC1F7BC6F7E0663D21AFE01565953EAB81F418CEED095ADB7C3D0E254909A79831D4"
            + "9C3982973434FACB42C63A1CD911A6FE941A8A6D4A743B46C3A7649E44C78955E49D8155009549C4E2F7A3F6D5BA"),
        Convert.FromHexString(
            "46504C5903010200000000820201CF32A25714B2524F8AA0AD7AF164E37BCF4424E200047EFC0AD67AFCD95DED1C2730"
            + "BB591B962ED63A9C4DED88BA8FC78DE64D91CCFD5C7B56DA88E31F5CCEAFC7431995A01665A54E1939D25B94DB64B9E4"
            + "5D8D063E1E6AF07E9656162B0EFA404275EA5A44D9591C7256B9FBE6513898B80227721988571650942AD946688A"),
        Convert.FromHexString(
            "46504C5903010200000000820202C169A352EEED35B18CDD9C58D64F16C1519A89EB5317BD0D4336CD68F638FF9D016A"
            + "5B52B7FA9216B2B65482C78444118121A2C7FED83DB7119E9182AAD7D18C7063E2A457555910AF9E0EFC76347D164043"
            + "807F581EE4FBE42CA9DEDC1B5EB2A3AA3D2ECD59E7EEE70B3629F22AFD161D877353DDB99ADC8E07006E56F850CE"),
        Convert.FromHexString(
            "46504C59030102000000008202039001E1727E0F57F9F5880DB104A6257A23F5CFFF1ABBE1E93045251AFB97EB9FC001"
            + "1EBE0F3A81DF5B691D76ACB2F7A5C708E3D328F56BB39DBDE5F29C8A17F481487E3AE863C678325422E6F78E166D18AA"
            + "7FD636258BCE28726F661F738893CE44311E4BE6C0535193E5EF72E8686233729C227D820C999445D89246C8C359"),
    ];

    private static readonly byte[] SecondHeader = Convert.FromHexString("46504C590301040000000014");

    /// <summary>The four first-message replies, by mode (for tests).</summary>
    public static IReadOnlyList<ReadOnlyMemory<byte>> FirstReplies { get; } = [.. Replies.Select(r => (ReadOnlyMemory<byte>)r)];

    /// <summary>The second reply's fixed header (for tests).</summary>
    public static ReadOnlyMemory<byte> SecondReplyHeader => SecondHeader;

    /// <summary>
    /// The reply to one /fp-setup body, or null when it isn't a setup message we know (too short, another version or
    /// type, an unknown sequence or mode).
    /// </summary>
    public static byte[]? Reply(ReadOnlySpan<byte> request)
    {
        if (request.Length <= SequenceAt || request[VersionAt] != 3 || request[TypeAt] != 1) return null;
        switch (request[SequenceAt])
        {
            case FirstSequence:
                if (request.Length <= ModeAt || request[ModeAt] > 3) return null;
                return (byte[])Replies[request[ModeAt]].Clone();
            case SecondSequence:
                if (request.Length < SecondSuffixLength) return null;
                return [.. SecondHeader, .. request[^SecondSuffixLength..]];
            default:
                return null;
        }
    }
}
