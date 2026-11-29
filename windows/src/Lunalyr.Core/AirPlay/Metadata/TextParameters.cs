// SET_PARAMETER bodies of type text/parameters: "name: value" lines. AirPlay sends "volume: <dB>" (0 full, -30
// quietest, -144 mute) and "progress: <start>/<current>/<end>", three RTP timestamps at the stream's sample rate.

using System.Globalization;

namespace Lunalyr.Core.AirPlay.Metadata;

/// <summary>The track's position as RTP timestamps: where it starts, where it is now and where it ends.</summary>
public readonly record struct RtpProgress(uint Start, uint Current, uint End);

/// <summary>The values a text/parameters body carried. Lines it doesn't know or can't read are ignored.</summary>
public sealed record TextParameters(double? Volume, RtpProgress? Progress)
{
    public static TextParameters Parse(string body)
    {
        ArgumentNullException.ThrowIfNull(body);
        double? volume = null;
        RtpProgress? progress = null;
        foreach (var raw in body.Split('\n'))
        {
            var line = raw.Trim();
            var colon = line.IndexOf(':', StringComparison.Ordinal);
            if (colon <= 0) continue;
            var name = line[..colon].Trim();
            var value = line[(colon + 1)..].Trim();
            if (name.Equals("volume", StringComparison.OrdinalIgnoreCase)
                && double.TryParse(value, NumberStyles.Float, CultureInfo.InvariantCulture, out var db) && double.IsFinite(db))
            {
                volume = db;
            }
            else if (name.Equals("progress", StringComparison.OrdinalIgnoreCase) && TryParseProgress(value) is { } p)
            {
                progress = p;
            }
        }
        return new(volume, progress);
    }

    /// <summary>The names a GET_PARAMETER body asks for, one per line ("volume").</summary>
    public static IReadOnlyList<string> ParseNames(string body)
    {
        ArgumentNullException.ThrowIfNull(body);
        return body.Split('\n').Select(l => l.Trim()).Where(l => l.Length > 0).ToArray();
    }

    /// <summary>"\r\nvolume: -12.500000\r\n", as GET_PARAMETER replies.</summary>
    public static string FormatVolume(double db) =>
        string.Create(CultureInfo.InvariantCulture, $"\r\nvolume: {db:F6}\r\n");

    private static RtpProgress? TryParseProgress(string value)
    {
        var parts = value.Split('/');
        if (parts.Length != 3) return null;
        var numbers = new uint[3];
        for (var i = 0; i < 3; i++)
            if (!uint.TryParse(parts[i].Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out numbers[i])) return null;
        return new RtpProgress(numbers[0], numbers[1], numbers[2]);
    }
}
