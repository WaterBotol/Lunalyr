using System.Globalization;
using System.Numerics;
using Lunalyr.Core.AirPlay.Pairing;

namespace Lunalyr.Core.Tests.AirPlay;

public sealed class SrpTests
{
    private static readonly byte[] Salt = Hex.Bytes("BEB25379D1A8581EB5A727673A2441EE");
    private static readonly byte[] ServerSecret = Hex.Bytes("E487CB59D31AC550471E81F00F6928E01DDA08E974A004F49E61F5D105284D20");

    // π·2^bits with Machin's formula, π = 16·atan(1/5) − 4·atan(1/239), in integer fixed point.
    private static BigInteger PiScaled(int bits)
    {
        static BigInteger ArctanInverse(int x, BigInteger one)
        {
            BigInteger sum = 0;
            var power = one / x;
            var x2 = x * x;
            for (var n = 0; !power.IsZero; n++)
            {
                var term = power / (2 * n + 1);
                sum += n % 2 == 0 ? term : -term;
                power /= x2;
            }
            return sum;
        }

        const int guard = 64;
        var one = BigInteger.One << (bits + guard);
        var pi = 16 * ArctanInverse(5, one) - 4 * ArctanInverse(239, one);
        return pi >> guard;
    }

    [Fact]
    public void ThePrimeMatchesItsDefiningFormula()
    {
        var floor = PiScaled(2942);
        var p = BigInteger.Pow(2, 3072) - BigInteger.Pow(2, 3008) - 1 + BigInteger.Pow(2, 64) * (floor + 1690314);
        Assert.Equal(p, SrpGroup.N);
        Assert.Equal(SrpGroup.Length * 8, (int)SrpGroup.N.GetBitLength());
        var mask = (BigInteger.One << 64) - 1;
        Assert.Equal(mask, SrpGroup.N & mask);
        Assert.Equal(mask, SrpGroup.N >> (3072 - 64));
    }

    [Fact]
    public void ThePrimeMatchesRfc5054AsPrinted()
    {
        Assert.Equal(SrpGroup.PrimeHex, SrpTestClient.GroupPrimeHex);
        Assert.Equal(5, (int)SrpGroup.G);
    }

    [Fact]
    public void ServerAndClientAgreeOnTheKeyAndProofs()
    {
        var server = new SrpServer("Pair-Setup", "3939", Salt, ServerSecret);
        var client = new SrpTestClient("3939", BigInteger.Parse("60975527035CF2AD1989806F0407210BC81EDC04E2762A56AFD529DDDA2D4393",
            NumberStyles.HexNumber, CultureInfo.InvariantCulture));
        var m1 = client.Prove(Salt, server.PublicKey);
        var m2 = server.VerifyClient(client.PublicKey, m1);
        Assert.NotNull(m2);
        Assert.Equal(64, m1.Length);
        Assert.Equal(client.ExpectedServerProof, m2);
        Assert.Equal(client.SessionKey, server.SessionKey);
        Assert.Equal(64, server.SessionKey!.Length);
    }

    [Fact]
    public void AWrongPinFailsAuthentication()
    {
        var server = new SrpServer("Pair-Setup", "3939", Salt, ServerSecret);
        var client = new SrpTestClient("1234", 12345678901234567);
        Assert.Null(server.VerifyClient(client.PublicKey, client.Prove(Salt, server.PublicKey)));
        Assert.Null(server.SessionKey);
    }

    [Fact]
    public void AProofOfTheWrongLengthFails()
    {
        var server = new SrpServer("Pair-Setup", "3939", Salt, ServerSecret);
        var client = new SrpTestClient("3939", 987654321);
        var m1 = client.Prove(Salt, server.PublicKey);
        Assert.Null(server.VerifyClient(client.PublicKey, m1[..32]));
    }

    [Fact]
    public void APublicKeyThatIsZeroModNIsRejected()
    {
        var server = new SrpServer("Pair-Setup", "3939", Salt, ServerSecret);
        var proof = new byte[64];
        Assert.Throws<SrpException>(() => server.VerifyClient([0], proof));
        Assert.Throws<SrpException>(() => server.VerifyClient(SrpGroup.N.ToByteArray(isUnsigned: true, isBigEndian: true), proof));
        Assert.Throws<SrpException>(() => server.VerifyClient((SrpGroup.N * 2).ToByteArray(isUnsigned: true, isBigEndian: true), proof));
    }

    [Fact]
    public void APublicKeyNotBelowNIsRejected()
    {
        var server = new SrpServer("Pair-Setup", "3939", Salt, ServerSecret);
        var proof = new byte[64];
        Assert.Throws<SrpException>(() => server.VerifyClient((SrpGroup.N + 1).ToByteArray(isUnsigned: true, isBigEndian: true), proof));
        var oversized = new byte[385];
        oversized[0] = 1;
        oversized[^1] = 7;
        Assert.Throws<SrpException>(() => server.VerifyClient(oversized, proof));
    }

    [Fact]
    public void AClientKeyWithALeadingZeroByteStillAgrees()
    {
        // PAD and MIN differ only when A's top byte is zero: find such an a, then also send A padded on the wire.
        SrpTestClient? client = null;
        for (var a = 2; client is null; a++)
        {
            var candidate = new SrpTestClient("3939", a * 7919L + 1);
            if (candidate.PublicKey.Length < SrpGroup.Length) client = candidate;
        }
        var server = new SrpServer("Pair-Setup", "3939", Salt, ServerSecret);
        var m1 = client.Prove(Salt, server.PublicKey);
        var padded = new byte[SrpGroup.Length];
        client.PublicKey.CopyTo(padded, SrpGroup.Length - client.PublicKey.Length);
        Assert.Equal(client.ExpectedServerProof, server.VerifyClient(padded, m1));
    }
}
