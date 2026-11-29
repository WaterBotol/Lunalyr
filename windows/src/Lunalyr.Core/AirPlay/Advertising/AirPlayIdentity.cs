// Who the receiver is to senders, made once and kept so iPhones recognise it across restarts: a 6-byte device id
// (shown as AA:BB:CC:DD:EE:FF), two UUIDs (pi and psi) and the 32-byte seed of its Ed25519 key (pk). Storing it is the
// platform's job; this is a plain record of storable values.

using System.Globalization;

namespace Lunalyr.Core.AirPlay.Advertising;

/// <summary>The receiver's kept identity.</summary>
public sealed record AirPlayIdentity
{
    public const int DeviceIdLength = 6;

    private byte[]? _publicKey;

    public AirPlayIdentity(byte[] deviceId, Guid pi, Guid psi, byte[] ed25519Seed)
    {
        ArgumentNullException.ThrowIfNull(deviceId);
        ArgumentNullException.ThrowIfNull(ed25519Seed);
        if (deviceId.Length != DeviceIdLength) throw new ArgumentException("A device id is 6 bytes.", nameof(deviceId));
        if (ed25519Seed.Length != Ed25519.SeedLength) throw new ArgumentException("The key seed is 32 bytes.", nameof(ed25519Seed));
        DeviceId = deviceId;
        Pi = pi;
        Psi = psi;
        Ed25519Seed = ed25519Seed;
    }

    /// <summary>The 6-byte device id.</summary>
    public byte[] DeviceId { get; }

    /// <summary>The pairing identity UUID ("pi"; also the group id).</summary>
    public Guid Pi { get; }

    /// <summary>The second kept UUID ("psi").</summary>
    public Guid Psi { get; }

    /// <summary>The 32-byte Ed25519 seed.</summary>
    public byte[] Ed25519Seed { get; }

    /// <summary>"AA:BB:CC:DD:EE:FF".</summary>
    public string DeviceIdText => string.Join(':', DeviceId.Select(b => b.ToString("X2", CultureInfo.InvariantCulture)));

    /// <summary>"AABBCCDDEEFF", as the RAOP instance name starts.</summary>
    public string DeviceIdHex => Convert.ToHexString(DeviceId);

    /// <summary>The 32-byte Ed25519 public key.</summary>
    public byte[] PublicKey => (_publicKey ??= Ed25519.PublicKeyFromSeed(Ed25519Seed)).ToArray();

    /// <summary>The public key in lowercase hex, as TXT records carry it.</summary>
    public string PublicKeyHex => Convert.ToHexStringLower(_publicKey ??= Ed25519.PublicKeyFromSeed(Ed25519Seed));

    /// <summary>A new identity from <paramref name="random"/>.</summary>
    public static AirPlayIdentity Create(IAirPlayRandom random)
    {
        ArgumentNullException.ThrowIfNull(random);
        var deviceId = random.NextBytes(DeviceIdLength);
        return new AirPlayIdentity(deviceId, RandomUuid(random), RandomUuid(random), random.NextBytes(Ed25519.SeedLength));
    }

    public bool Equals(AirPlayIdentity? other) =>
        other is not null && DeviceId.AsSpan().SequenceEqual(other.DeviceId) && Pi == other.Pi && Psi == other.Psi
        && Ed25519Seed.AsSpan().SequenceEqual(other.Ed25519Seed);

    public override int GetHashCode() => HashCode.Combine(Pi, Psi);

    // Keeps the seed out of ToString, so logging an identity never leaks the key.
    public override string ToString() => "AirPlayIdentity { DeviceId = " + DeviceIdText + " }";

    // A version-4 UUID from 16 random bytes.
    private static Guid RandomUuid(IAirPlayRandom random)
    {
        var bytes = random.NextBytes(16);
        bytes[6] = (byte)((bytes[6] & 0x0F) | 0x40);
        bytes[8] = (byte)((bytes[8] & 0x3F) | 0x80);
        return new Guid(bytes, bigEndian: true);
    }
}
