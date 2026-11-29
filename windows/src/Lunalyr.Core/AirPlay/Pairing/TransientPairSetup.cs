// Transient pair-setup, server side: the four-message SRP exchange AirPlay 2 senders run against PIN 3939 to agree a
// 64-byte secret for the encrypted RTSP channel. M1 (State 1, Method 0, Flags transient) → M2 (State 2, Salt,
// PublicKey B); M3 (State 3, PublicKey A, Proof M1) → M4 (State 4, Proof M2). Transient pairing stops there: no M5/M6,
// no long-term keys. Anything else gets an Error item and the exchange starts over.

namespace Lunalyr.Core.AirPlay.Pairing;

/// <summary>Where a pair-setup exchange stands after a message.</summary>
public enum PairSetupOutcome
{
    /// <summary>M2 was sent; waiting for M3.</summary>
    InProgress,

    /// <summary>M4 was sent with the server proof; <see cref="PairSetupResult.SharedSecret"/> is set.</summary>
    Completed,

    /// <summary>The reply is an Error item; the exchange has been reset.</summary>
    Failed,
}

/// <summary>The TLV8 reply to one pair-setup message, and where the exchange stands.</summary>
/// <param name="Reason">Why a failed step failed, in words safe to log (never a key, salt or proof).</param>
public sealed record PairSetupResult(byte[] Response, PairSetupOutcome Outcome, byte[]? SharedSecret = null, string? Reason = null);

/// <summary>The pair-setup exchange for one connection.</summary>
public sealed class TransientPairSetup(IAirPlayRandom random)
{
    /// <summary>The fixed PIN of transient pairing.</summary>
    public const string Pin = "3939";

    /// <summary>The SRP user name.</summary>
    public const string Username = "Pair-Setup";

    /// <summary>The Flags value marking a transient pair-setup.</summary>
    public const byte TransientFlag = 0x10;

    public const int SaltLength = 16;
    public const int PrivateKeyLength = 32;

    private readonly IAirPlayRandom _random = random ?? throw new ArgumentNullException(nameof(random));
    private SrpServer? _server;

    /// <summary>True once M4 has been sent with a valid proof.</summary>
    public bool IsCompleted { get; private set; }

    /// <summary>Handles one message body and returns the reply body.</summary>
    public PairSetupResult Handle(ReadOnlySpan<byte> body)
    {
        IReadOnlyList<Tlv8Item> items;
        try
        {
            items = Tlv8.Decode(body);
        }
        catch (Tlv8FormatException)
        {
            return Fail(1, PairingError.Unknown, "failed: the body isn't TLV8");
        }

        var state = Tlv8.Find(items, Tlv8Type.State) is [var s] ? s : (byte)0;
        if (IsCompleted) return Fail((byte)(state + 1), PairingError.Unknown, "failed: already paired on this connection");
        return state switch
        {
            1 => StartExchange(items),
            3 when _server is not null => FinishExchange(items),
            _ => Fail((byte)(state + 1), PairingError.Unknown, $"failed: unexpected state {state}"),
        };
    }

    private PairSetupResult StartExchange(IReadOnlyList<Tlv8Item> items)
    {
        var method = Tlv8.Find(items, Tlv8Type.Method);
        var flags = Tlv8.Find(items, Tlv8Type.Flags);
        var transient = method is [0] && flags is { Length: > 0 } && (ReadLittleEndian(flags) & TransientFlag) != 0;
        // Not a passing refusal: a sender asking for HomeKit (non-transient) pairing will never pair here.
        if (!transient) return Fail(2, PairingError.Unknown, "refused: not a transient pairing (HomeKit pairing isn't supported)");

        var salt = _random.NextBytes(SaltLength);
        byte[] secret;
        do secret = _random.NextBytes(PrivateKeyLength);
        while (secret.All(b => b == 0));
        _server = new SrpServer(Username, Pin, salt, secret);
        var reply = Tlv8.Encode((Tlv8Type.State, [2]), (Tlv8Type.Salt, salt), (Tlv8Type.PublicKey, _server.PublicKey));
        return new(reply, PairSetupOutcome.InProgress);
    }

    private PairSetupResult FinishExchange(IReadOnlyList<Tlv8Item> items)
    {
        var server = _server!;
        _server = null;
        var publicKey = Tlv8.Find(items, Tlv8Type.PublicKey);
        var proof = Tlv8.Find(items, Tlv8Type.Proof);
        if (publicKey is null || proof is null) return Fail(4, PairingError.Authentication, "authentication failed: no public key or proof");

        byte[]? serverProof;
        try
        {
            serverProof = server.VerifyClient(publicKey, proof);
        }
        catch (SrpException)
        {
            serverProof = null;
        }
        if (serverProof is null) return Fail(4, PairingError.Authentication, "authentication failed: the proof doesn't match PIN 3939");

        IsCompleted = true;
        return new(Tlv8.Encode((Tlv8Type.State, [4]), (Tlv8Type.Proof, serverProof)), PairSetupOutcome.Completed,
            server.SessionKey);
    }

    private PairSetupResult Fail(byte state, PairingError error, string reason)
    {
        _server = null;
        return new(Tlv8.Encode((Tlv8Type.State, [state]), (Tlv8Type.Error, [(byte)error])), PairSetupOutcome.Failed, Reason: reason);
    }

    private static uint ReadLittleEndian(byte[] bytes)
    {
        uint value = 0;
        for (var i = Math.Min(bytes.Length, 4) - 1; i >= 0; i--) value = (value << 8) | bytes[i];
        return value;
    }
}
