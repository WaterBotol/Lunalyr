// The one Ed25519 operation the receiver needs: the public key for a kept 32-byte seed (RFC 8032 §5.1.5), which senders
// see as "pk" in TXT records and /info. SHA-512 of the seed, clamp the low half into a scalar, multiply the base point
// of edwards25519 by it, and encode the point. Done with BigInteger in extended coordinates; it runs once per identity,
// so speed and constant time don't matter here (no signing happens with it).

using System.Numerics;
using System.Security.Cryptography;

namespace Lunalyr.Core.AirPlay.Advertising;

/// <summary>Ed25519 public keys from seeds.</summary>
public static class Ed25519
{
    public const int SeedLength = 32;
    public const int PublicKeyLength = 32;

    private static readonly BigInteger P = BigInteger.Pow(2, 255) - 19;
    private static readonly BigInteger D = Mod(-121665 * Inverse(121666));
    private static readonly BigInteger SqrtMinusOne = BigInteger.ModPow(2, (P - 1) / 4, P);
    private static readonly Point BasePoint = MakeBasePoint();

    /// <summary>The 32-byte public key for <paramref name="seed"/>.</summary>
    public static byte[] PublicKeyFromSeed(ReadOnlySpan<byte> seed)
    {
        if (seed.Length != SeedLength) throw new ArgumentException("An Ed25519 seed is 32 bytes.", nameof(seed));
        var hash = SHA512.HashData(seed);
        var scalarBytes = hash.AsSpan(0, 32);
        scalarBytes[0] &= 248;
        scalarBytes[31] &= 127;
        scalarBytes[31] |= 64;
        var scalar = new BigInteger(scalarBytes, isUnsigned: true, isBigEndian: false);
        return Encode(Multiply(BasePoint, scalar));
    }

    private readonly record struct Point(BigInteger X, BigInteger Y, BigInteger Z, BigInteger T);

    private static BigInteger Mod(BigInteger value)
    {
        var r = value % P;
        return r.Sign < 0 ? r + P : r;
    }

    private static BigInteger Inverse(BigInteger value) => BigInteger.ModPow(Mod(value), P - 2, P);

    // RFC 8032 §5.1.3: x from y, choosing the root whose low bit is xSign.
    private static BigInteger RecoverX(BigInteger y, int xSign)
    {
        var y2 = Mod(y * y);
        var x2 = Mod((y2 - 1) * Inverse(D * y2 + 1));
        if (x2.IsZero) return 0;
        var x = BigInteger.ModPow(x2, (P + 3) / 8, P);
        if (Mod(x * x - x2) != 0) x = Mod(x * SqrtMinusOne);
        if (Mod(x * x - x2) != 0) throw new InvalidOperationException("Not a square.");
        return (int)(x & 1) == xSign ? x : P - x;
    }

    private static Point MakeBasePoint()
    {
        var y = Mod(4 * Inverse(5));
        var x = RecoverX(y, 0);
        return new Point(x, y, 1, Mod(x * y));
    }

    private static Point Add(Point p, Point q)
    {
        var a = Mod((p.Y - p.X) * (q.Y - q.X));
        var b = Mod((p.Y + p.X) * (q.Y + q.X));
        var c = Mod(2 * p.T * q.T * D);
        var d = Mod(2 * p.Z * q.Z);
        var e = b - a;
        var f = d - c;
        var g = d + c;
        var h = b + a;
        return new Point(Mod(e * f), Mod(g * h), Mod(f * g), Mod(e * h));
    }

    private static Point Multiply(Point point, BigInteger scalar)
    {
        var result = new Point(0, 1, 1, 0);
        var addend = point;
        while (!scalar.IsZero)
        {
            if (!scalar.IsEven) result = Add(result, addend);
            addend = Add(addend, addend);
            scalar >>= 1;
        }
        return result;
    }

    private static byte[] Encode(Point point)
    {
        var zInverse = Inverse(point.Z);
        var x = Mod(point.X * zInverse);
        var y = Mod(point.Y * zInverse);
        var bytes = new byte[PublicKeyLength];
        y.TryWriteBytes(bytes, out _, isUnsigned: true, isBigEndian: false);
        bytes[31] |= (byte)((int)(x & 1) << 7);
        return bytes;
    }
}
