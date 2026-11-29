using System.Numerics;
using Lunalyr.Core.AirPlay.Pairing;

namespace Lunalyr.Core.Tests.AirPlay;

public sealed class TransientPairSetupTests
{
    internal static readonly byte[] M1 = Tlv8.Encode((Tlv8Type.Method, [0]), (Tlv8Type.State, [1]), (Tlv8Type.Flags, [0x10]));

    private static (byte State, byte? Error) StateOf(byte[] reply)
    {
        var items = Tlv8.Decode(reply);
        var error = Tlv8.Find(items, Tlv8Type.Error);
        return (Tlv8.Find(items, Tlv8Type.State)![0], error is [var e] ? e : null);
    }

    /// <summary>Runs M1–M4 as a sender would; returns the server's result for M3 and the client.</summary>
    internal static (PairSetupResult Result, SrpTestClient Client) Pair(TransientPairSetup setup, string pin = "3939")
    {
        var m2 = setup.Handle(M1);
        Assert.Equal(PairSetupOutcome.InProgress, m2.Outcome);
        var items = Tlv8.Decode(m2.Response);
        var client = new SrpTestClient(pin, new BigInteger(Hex.Bytes("A1B2C3D4E5F60718293A4B5C6D7E8F90"), isUnsigned: true));
        var proof = client.Prove(Tlv8.Find(items, Tlv8Type.Salt)!, Tlv8.Find(items, Tlv8Type.PublicKey)!);
        var m3 = Tlv8.Encode((Tlv8Type.State, [3]), (Tlv8Type.PublicKey, client.PublicKey), (Tlv8Type.Proof, proof));
        return (setup.Handle(m3), client);
    }

    [Fact]
    public void M2CarriesStateSaltAndPublicKey()
    {
        var reply = new TransientPairSetup(new SeededRandom(1)).Handle(M1);
        var items = Tlv8.Decode(reply.Response);
        Assert.Equal([2], Tlv8.Find(items, Tlv8Type.State));
        Assert.Equal(16, Tlv8.Find(items, Tlv8Type.Salt)!.Length);
        Assert.InRange(Tlv8.Find(items, Tlv8Type.PublicKey)!.Length, 300, 384);
        Assert.Null(Tlv8.Find(items, Tlv8Type.Error));
    }

    [Fact]
    public void AFullExchangeCompletesWithTheSharedSecret()
    {
        var setup = new TransientPairSetup(new SeededRandom(2));
        var (result, client) = Pair(setup);
        Assert.Equal(PairSetupOutcome.Completed, result.Outcome);
        var items = Tlv8.Decode(result.Response);
        Assert.Equal([4], Tlv8.Find(items, Tlv8Type.State));
        Assert.Equal(client.ExpectedServerProof, Tlv8.Find(items, Tlv8Type.Proof));
        Assert.Equal(64, result.SharedSecret!.Length);
        Assert.Equal(client.SessionKey, result.SharedSecret);
        Assert.True(setup.IsCompleted);
    }

    [Fact]
    public void AWrongPinGetsAnAuthenticationError()
    {
        var setup = new TransientPairSetup(new SeededRandom(3));
        var (result, _) = Pair(setup, "0000");
        Assert.Equal(PairSetupOutcome.Failed, result.Outcome);
        Assert.Equal(((byte)4, (byte?)2), StateOf(result.Response));
        Assert.Null(result.SharedSecret);
        Assert.False(setup.IsCompleted);
    }

    [Fact]
    public void AZeroPublicKeyGetsAnAuthenticationError()
    {
        var setup = new TransientPairSetup(new SeededRandom(4));
        setup.Handle(M1);
        var m3 = Tlv8.Encode((Tlv8Type.State, [3]), (Tlv8Type.PublicKey, [0]), (Tlv8Type.Proof, new byte[64]));
        var result = setup.Handle(m3);
        Assert.Equal(((byte)4, (byte?)2), StateOf(result.Response));
    }

    [Fact]
    public void AnOversizedPublicKeyGetsAnAuthenticationError()
    {
        var setup = new TransientPairSetup(new SeededRandom(11));
        setup.Handle(M1);
        var oversized = Enumerable.Repeat((byte)0xFF, 385).ToArray();
        var m3 = Tlv8.Encode((Tlv8Type.State, [3]), (Tlv8Type.PublicKey, oversized), (Tlv8Type.Proof, new byte[64]));
        Assert.Equal(((byte)4, (byte?)2), StateOf(setup.Handle(m3).Response));
    }

    [Fact]
    public void ANonTransientM1GetsAnUnknownError()
    {
        var setup = new TransientPairSetup(new SeededRandom(5));
        var homeKit = Tlv8.Encode((Tlv8Type.Method, [0]), (Tlv8Type.State, [1]));
        Assert.Equal(((byte)2, (byte?)1), StateOf(setup.Handle(homeKit).Response));
        var otherMethod = Tlv8.Encode((Tlv8Type.Method, [1]), (Tlv8Type.State, [1]), (Tlv8Type.Flags, [0x10]));
        Assert.Equal(((byte)2, (byte?)1), StateOf(setup.Handle(otherMethod).Response));
    }

    [Fact]
    public void OutOfOrderMessagesGetAnError()
    {
        var setup = new TransientPairSetup(new SeededRandom(6));
        var m3 = Tlv8.Encode((Tlv8Type.State, [3]), (Tlv8Type.PublicKey, [1, 2]), (Tlv8Type.Proof, new byte[64]));
        var early = setup.Handle(m3);
        Assert.Equal(PairSetupOutcome.Failed, early.Outcome);
        Assert.Equal(((byte)4, (byte?)1), StateOf(early.Response));
        Assert.Equal(((byte)6, (byte?)1), StateOf(setup.Handle(Tlv8.Encode((Tlv8Type.State, [5]))).Response));
        Assert.Equal(PairSetupOutcome.Failed, setup.Handle([6, 9]).Outcome);
        Assert.Equal(PairSetupOutcome.Failed, setup.Handle([]).Outcome);
    }

    [Fact]
    public void AfterCompletionFurtherMessagesAreRefused()
    {
        var setup = new TransientPairSetup(new SeededRandom(7));
        Pair(setup);
        Assert.Equal(PairSetupOutcome.Failed, setup.Handle(M1).Outcome);
    }

    [Fact]
    public void AFailedExchangeCanStartAgain()
    {
        var setup = new TransientPairSetup(new SeededRandom(8));
        Pair(setup, "1111");
        Assert.Equal(PairSetupOutcome.Completed, Pair(setup).Result.Outcome);
    }

    [Fact]
    public void EachExchangeUsesFreshSaltAndSecret()
    {
        var random = new SeededRandom(9);
        var setup = new TransientPairSetup(random);
        var first = Tlv8.Decode(setup.Handle(M1).Response);
        var second = Tlv8.Decode(setup.Handle(M1).Response);
        Assert.NotEqual(Tlv8.Find(first, Tlv8Type.Salt), Tlv8.Find(second, Tlv8Type.Salt));
        Assert.NotEqual(Tlv8.Find(first, Tlv8Type.PublicKey), Tlv8.Find(second, Tlv8Type.PublicKey));
        Assert.Equal(4, random.Calls);

        var other = Tlv8.Decode(new TransientPairSetup(new SeededRandom(10)).Handle(M1).Response);
        Assert.NotEqual(Tlv8.Find(first, Tlv8Type.Salt), Tlv8.Find(other, Tlv8Type.Salt));
    }
}
