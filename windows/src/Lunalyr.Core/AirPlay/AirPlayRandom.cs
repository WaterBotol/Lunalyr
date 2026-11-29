// Where the receiver's random bytes come from (pairing salts and secrets, the identity's device id and key seed).
// Production uses the system's CSPRNG; tests inject a fixed sequence so pairing transcripts are reproducible.

using System.Security.Cryptography;

namespace Lunalyr.Core.AirPlay;

/// <summary>A source of random bytes.</summary>
public interface IAirPlayRandom
{
    /// <summary>Fills <paramref name="destination"/> with random bytes.</summary>
    void Fill(Span<byte> destination);
}

/// <summary>The system's cryptographically secure generator.</summary>
public sealed class SystemAirPlayRandom : IAirPlayRandom
{
    public static SystemAirPlayRandom Instance { get; } = new();

    private SystemAirPlayRandom()
    {
    }

    public void Fill(Span<byte> destination) => RandomNumberGenerator.Fill(destination);
}

internal static class AirPlayRandomExtensions
{
    public static byte[] NextBytes(this IAirPlayRandom random, int count)
    {
        var bytes = new byte[count];
        random.Fill(bytes);
        return bytes;
    }
}
