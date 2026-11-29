// The server half of SRP-6a as AirPlay pair-setup runs it: SHA-512, the 3072-bit group, user "Pair-Setup".
// PAD(x) is x big-endian left-padded to 384 bytes; MIN(x) is x's minimal big-endian bytes.
//   k = H(PAD(N) | PAD(g))          x = H(salt | H(I ":" P))       v = g^x
//   B = (k·v + g^b) mod N           u = H(PAD(A) | PAD(B))         S = (A·v^u)^b mod N      K = H(MIN(S))
//   M1 = H((H(MIN(N)) xor H(MIN(g))) | H(I) | salt | MIN(A) | MIN(B) | K)                    M2 = H(MIN(A) | M1 | K)

using System.Numerics;
using System.Security.Cryptography;
using System.Text;

namespace Lunalyr.Core.AirPlay.Pairing;

/// <summary>Thrown when the client's SRP values are unusable (A ≡ 0 mod N, or A not below N).</summary>
public sealed class SrpException(string message) : CryptographicException(message);

/// <summary>One SRP-6a server exchange. Not thread-safe; use one per pairing attempt.</summary>
public sealed class SrpServer
{
    private readonly byte[] _username;
    private readonly byte[] _salt;
    private readonly BigInteger _verifier;
    private readonly BigInteger _b;
    private readonly BigInteger _publicB;

    /// <param name="username">I (pair-setup uses "Pair-Setup").</param>
    /// <param name="password">P (the PIN).</param>
    /// <param name="salt">The salt sent to the client (pair-setup sends 16 random bytes).</param>
    /// <param name="privateKey">b, big-endian (pair-setup uses 32 random bytes).</param>
    public SrpServer(string username, string password, ReadOnlySpan<byte> salt, ReadOnlySpan<byte> privateKey)
    {
        ArgumentNullException.ThrowIfNull(username);
        ArgumentNullException.ThrowIfNull(password);
        _username = Encoding.UTF8.GetBytes(username);
        _salt = salt.ToArray();
        var inner = SHA512.HashData(Encoding.UTF8.GetBytes(username + ":" + password));
        var x = ToInteger(SHA512.HashData([.. _salt, .. inner]));
        _verifier = BigInteger.ModPow(SrpGroup.G, x, SrpGroup.N);
        _b = ToInteger(privateKey) % SrpGroup.N;
        if (_b.IsZero) throw new ArgumentException("The private key must not be zero.", nameof(privateKey));
        var k = ToInteger(SHA512.HashData([.. Pad(SrpGroup.N), .. Pad(SrpGroup.G)]));
        _publicB = (k * _verifier + BigInteger.ModPow(SrpGroup.G, _b, SrpGroup.N)) % SrpGroup.N;
    }

    /// <summary>The salt, as given.</summary>
    public ReadOnlySpan<byte> Salt => _salt;

    /// <summary>B as minimal big-endian bytes, for the M2 PublicKey item.</summary>
    public byte[] PublicKey => Min(_publicB);

    /// <summary>K after a successful <see cref="VerifyClient"/>, else null.</summary>
    public byte[]? SessionKey { get; private set; }

    /// <summary>
    /// Checks the client's proof. Returns M2 (and sets <see cref="SessionKey"/>) when it matches; null when it
    /// doesn't (wrong PIN).
    /// </summary>
    /// <exception cref="SrpException">A ≡ 0 mod N, or A ≥ N.</exception>
    public byte[]? VerifyClient(ReadOnlySpan<byte> clientPublicKey, ReadOnlySpan<byte> clientProof)
    {
        var a = ToInteger(clientPublicKey);
        // A legitimate A is g^a mod N, so it is below N; anything else is refused before it reaches PAD().
        if (a >= SrpGroup.N || a.IsZero) throw new SrpException("The client's public key is 0 mod N or not below N.");
        var u = ToInteger(SHA512.HashData([.. Pad(a), .. Pad(_publicB)]));
        var s = BigInteger.ModPow(a * BigInteger.ModPow(_verifier, u, SrpGroup.N) % SrpGroup.N, _b, SrpGroup.N);
        var key = SHA512.HashData(Min(s));

        var hashN = SHA512.HashData(Min(SrpGroup.N));
        var hashG = SHA512.HashData(Min(SrpGroup.G));
        for (var i = 0; i < hashN.Length; i++) hashN[i] ^= hashG[i];
        var minA = Min(a);
        var expected = SHA512.HashData([.. hashN, .. SHA512.HashData(_username), .. _salt, .. minA, .. Min(_publicB), .. key]);
        if (!CryptographicOperations.FixedTimeEquals(expected, clientProof)) return null;

        SessionKey = key;
        return SHA512.HashData([.. minA, .. expected, .. key]);
    }

    private static BigInteger ToInteger(ReadOnlySpan<byte> bigEndian) => new(bigEndian, isUnsigned: true, isBigEndian: true);

    private static byte[] Min(BigInteger value) => value.ToByteArray(isUnsigned: true, isBigEndian: true);

    private static byte[] Pad(BigInteger value)
    {
        var bytes = Min(value);
        var padded = new byte[SrpGroup.Length];
        bytes.CopyTo(padded.AsSpan(SrpGroup.Length - bytes.Length));
        return padded;
    }
}
