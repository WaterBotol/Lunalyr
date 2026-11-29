using Lunalyr.Core.AirPlay;

namespace Lunalyr.Core.Tests.AirPlay;

/// <summary>Reproducible "random" bytes for pairing and identity tests.</summary>
internal sealed class SeededRandom(int seed) : IAirPlayRandom
{
    private readonly Random _random = new(seed);

    public int Calls { get; private set; }

    public void Fill(Span<byte> destination)
    {
        Calls++;
        _random.NextBytes(destination);
    }
}

internal static class Hex
{
    public static byte[] Bytes(string hex) => Convert.FromHexString(hex.Replace(" ", "", StringComparison.Ordinal));

    public static string Of(ReadOnlySpan<byte> bytes) => Convert.ToHexStringLower(bytes);
}
