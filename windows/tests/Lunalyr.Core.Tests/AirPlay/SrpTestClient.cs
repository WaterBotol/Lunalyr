using System.Globalization;
using System.Numerics;
using System.Security.Cryptography;
using System.Text;

namespace Lunalyr.Core.Tests.AirPlay;

/// <summary>
/// The client half of SRP-6a for pair-setup, written separately from the server (hex-string padding, its own hashing
/// and group parse) so a mistake shared by both can't pass the tests.
/// </summary>
internal sealed class SrpTestClient
{
    private const string Username = "Pair-Setup";

    // RFC 5054 Appendix A, 3072-bit group, as printed there (spaces and line breaks removed below).
    private const string GroupHex = """
        FFFFFFFF FFFFFFFF C90FDAA2 2168C234 C4C6628B 80DC1CD1 29024E08 8A67CC74 020BBEA6 3B139B22 514A0879 8E3404DD
        EF9519B3 CD3A431B 302B0A6D F25F1437 4FE1356D 6D51C245 E485B576 625E7EC6 F44C42E9 A637ED6B 0BFF5CB6 F406B7ED
        EE386BFB 5A899FA5 AE9F2411 7C4B1FE6 49286651 ECE45B3D C2007CB8 A163BF05 98DA4836 1C55D39A 69163FA8 FD24CF5F
        83655D23 DCA3AD96 1C62F356 208552BB 9ED52907 7096966D 670C354E 4ABC9804 F1746C08 CA18217C 32905E46 2E36CE3B
        E39E772C 180E8603 9B2783A2 EC07A28F B5C55DF0 6F4C52C9 DE2BCBF6 95581718 3995497C EA956AE5 15D22618 98FA0510
        15728E5A 8AAAC42D AD33170D 04507A33 A85521AB DF1CBA64 ECFB8504 58DBEF0A 8AEA7157 5D060C7D B3970F85 A6E1E4C7
        ABF5AE8C DB0933D7 1E8C94E0 4A25619D CEE3D226 1AD2EE6B F12FFA06 D98A0864 D8760273 3EC86A64 521F2B18 177B200C
        BBE11757 7A615D6C 770988C0 BAD946E2 08E24FA0 74E5AB31 43DB5BFC E0FD108E 4B82D120 A93AD2CA FFFFFFFF FFFFFFFF
        """;

    private static readonly string NHex = string.Concat(GroupHex.Where(Uri.IsHexDigit));
    private static readonly BigInteger N = BigInteger.Parse("0" + NHex, NumberStyles.HexNumber, CultureInfo.InvariantCulture);
    private static readonly BigInteger G = 5;

    private readonly string _password;
    private readonly BigInteger _a;

    public SrpTestClient(string password, BigInteger privateKey)
    {
        _password = password;
        _a = privateKey;
        PublicKeyValue = BigInteger.ModPow(G, _a, N);
    }

    public static string GroupPrimeHex => NHex;

    public BigInteger PublicKeyValue { get; }

    public byte[] PublicKey => Minimal(PublicKeyValue);

    public byte[]? SessionKey { get; private set; }

    public byte[]? ExpectedServerProof { get; private set; }

    /// <summary>M1 for the server's salt and B.</summary>
    public byte[] Prove(byte[] salt, byte[] serverPublicKey)
    {
        var b = FromHex(Convert.ToHexString(serverPublicKey));
        var k = Hash(Padded(N) + Padded(G));
        var x = Hash(Convert.ToHexString(salt) + Convert.ToHexString(SHA512.HashData(Encoding.UTF8.GetBytes(Username + ":" + _password))));
        var u = Hash(Padded(PublicKeyValue) + Padded(b));
        var baseValue = ((b - k * BigInteger.ModPow(G, x, N)) % N + N) % N;
        var s = BigInteger.ModPow(baseValue, _a + u * x, N);
        var key = SHA512.HashData(Minimal(s));

        var hn = SHA512.HashData(Minimal(N));
        var hg = SHA512.HashData(Minimal(G));
        var xor = hn.Zip(hg, (p, q) => (byte)(p ^ q)).ToArray();
        var m1 = SHA512.HashData(Concat(xor, SHA512.HashData(Encoding.UTF8.GetBytes(Username)), salt, Minimal(PublicKeyValue),
            Minimal(b), key));
        SessionKey = key;
        ExpectedServerProof = SHA512.HashData(Concat(Minimal(PublicKeyValue), m1, key));
        return m1;
    }

    private static byte[] Concat(params byte[][] parts) => parts.SelectMany(p => p).ToArray();

    private static BigInteger FromHex(string hex) => BigInteger.Parse("0" + hex, NumberStyles.HexNumber, CultureInfo.InvariantCulture);

    private static string HexOf(BigInteger value)
    {
        var hex = value.ToString("X", CultureInfo.InvariantCulture).TrimStart('0');
        if (hex.Length == 0) hex = "0";
        return hex.Length % 2 == 1 ? "0" + hex : hex;
    }

    private static string Padded(BigInteger value) => HexOf(value).PadLeft(NHex.Length, '0');

    private static byte[] Minimal(BigInteger value) => Convert.FromHexString(HexOf(value));

    private static BigInteger Hash(string hex) => FromHex(Convert.ToHexString(SHA512.HashData(Convert.FromHexString(hex))));
}
