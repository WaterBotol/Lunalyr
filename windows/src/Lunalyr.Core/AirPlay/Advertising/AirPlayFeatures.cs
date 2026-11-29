// The capability bits the receiver advertises, and its status flags. Features are the AirPlay 2 audio receiver set
// (bits 9, 11, 14, 18, 19, 20, 30, 38, 40, 41, 46, 47, 48) with 15, 16 and 17 (artwork, progress and text metadata over
// SET_PARAMETER). Bit 14 is FairPlay authentication: iOS 27 won't stream without it, and FairPlaySetup answers it.

using System.Buffers.Binary;
using System.Globalization;

namespace Lunalyr.Core.AirPlay.Advertising;

/// <summary>The 64-bit features value and its TXT and /info forms.</summary>
public static class AirPlayFeatures
{
    /// <summary>The advertised bits, lowest first.</summary>
    public static IReadOnlyList<int> Bits { get; } = [9, 11, 14, 15, 16, 17, 18, 19, 20, 30, 38, 40, 41, 46, 47, 48];

    /// <summary>The features as one number.</summary>
    public static ulong Value { get; } = Bits.Aggregate(0UL, (value, bit) => value | (1UL << bit));

    /// <summary>"0x&lt;low 32 bits&gt;,0x&lt;high 32 bits&gt;" in uppercase hex, as TXT records carry it.</summary>
    public static string TxtValue { get; } = string.Create(CultureInfo.InvariantCulture,
        $"0x{(uint)Value:X},0x{(uint)(Value >> 32):X}");

    /// <summary>"fex": base64 of the value's 8 little-endian bytes, without '=' padding.</summary>
    public static string Extended { get; } = MakeExtended();

    private static string MakeExtended()
    {
        Span<byte> bytes = stackalloc byte[8];
        BinaryPrimitives.WriteUInt64LittleEndian(bytes, Value);
        return Convert.ToBase64String(bytes).TrimEnd('=');
    }
}

/// <summary>The receiver's status flags.</summary>
public static class AirPlayStatusFlags
{
    /// <summary>Audio cable attached: always set.</summary>
    public const uint AudioCableAttached = 0x4;

    /// <summary>Set while a sender holds the receiver.</summary>
    public const uint ReceiverSessionActive = 1 << 17;

    public static uint For(bool inUse) => AudioCableAttached | (inUse ? ReceiverSessionActive : 0);

    /// <summary>"0x4", as TXT records carry it.</summary>
    public static string Text(uint flags) => string.Create(CultureInfo.InvariantCulture, $"0x{flags:X}");
}
