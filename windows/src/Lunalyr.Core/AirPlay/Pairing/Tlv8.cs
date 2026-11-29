// TLV8, the type-length-value encoding of HomeKit-style pairing messages: [type 1 byte][length 1 byte][value]. A value
// longer than 255 bytes is sent as consecutive items of the same type, each 255 bytes but the last (a value of exactly
// 255·n bytes ends with its n-th full item); readers join them back together.

namespace Lunalyr.Core.AirPlay.Pairing;

/// <summary>The item types used by pair-setup.</summary>
public enum Tlv8Type : byte
{
    Method = 0,
    Identifier = 1,
    Salt = 2,
    PublicKey = 3,
    Proof = 4,
    EncryptedData = 5,
    State = 6,
    Error = 7,
    Signature = 10,
    Flags = 19,
}

/// <summary>The error codes pair-setup sends in a <see cref="Tlv8Type.Error"/> item.</summary>
public enum PairingError : byte
{
    Unknown = 1,
    Authentication = 2,
    Busy = 7,
}

/// <summary>Thrown when bytes are not well-formed TLV8.</summary>
public sealed class Tlv8FormatException(string message) : FormatException(message);

/// <summary>One decoded item (fragments already joined).</summary>
public sealed record Tlv8Item(byte Type, byte[] Value);

/// <summary>Encodes and decodes TLV8.</summary>
public static class Tlv8
{
    /// <summary>The longest fragment one item can carry.</summary>
    public const int MaxFragment = 255;

    /// <summary>Encodes the items in order, splitting long values.</summary>
    public static byte[] Encode(IEnumerable<Tlv8Item> items)
    {
        ArgumentNullException.ThrowIfNull(items);
        var output = new List<byte>();
        foreach (var item in items)
        {
            var value = item.Value;
            if (value.Length == 0)
            {
                output.Add(item.Type);
                output.Add(0);
                continue;
            }
            for (var at = 0; at < value.Length; at += MaxFragment)
            {
                var length = Math.Min(MaxFragment, value.Length - at);
                output.Add(item.Type);
                output.Add((byte)length);
                output.AddRange(value.AsSpan(at, length));
            }
        }
        return [.. output];
    }

    /// <summary>Encodes the items in order, splitting long values.</summary>
    public static byte[] Encode(params ReadOnlySpan<(Tlv8Type Type, byte[] Value)> items)
    {
        var list = new List<Tlv8Item>(items.Length);
        foreach (var (type, value) in items) list.Add(new((byte)type, value));
        return Encode(list);
    }

    /// <summary>Decodes every item, joining a full 255-byte fragment with the same-type item after it.</summary>
    /// <exception cref="Tlv8FormatException">An item runs past the end.</exception>
    public static IReadOnlyList<Tlv8Item> Decode(ReadOnlySpan<byte> bytes)
    {
        var items = new List<Tlv8Item>();
        var pending = new List<byte>();
        var pendingType = -1;
        var continues = false;
        var at = 0;
        while (at < bytes.Length)
        {
            if (bytes.Length - at < 2) throw new Tlv8FormatException("An item header is cut short.");
            var type = bytes[at];
            var length = bytes[at + 1];
            if (bytes.Length - at - 2 < length) throw new Tlv8FormatException("An item value runs past the end.");
            var value = bytes.Slice(at + 2, length);
            at += 2 + length;
            if (!(continues && type == pendingType))
            {
                if (pendingType >= 0) items.Add(new((byte)pendingType, [.. pending]));
                pending.Clear();
                pendingType = type;
            }
            pending.AddRange(value);
            continues = length == MaxFragment;
        }
        if (pendingType >= 0) items.Add(new((byte)pendingType, [.. pending]));
        return items;
    }

    /// <summary>The value of the first item of <paramref name="type"/>, or null.</summary>
    public static byte[]? Find(IReadOnlyList<Tlv8Item> items, Tlv8Type type)
    {
        ArgumentNullException.ThrowIfNull(items);
        foreach (var item in items)
            if (item.Type == (byte)type) return item.Value;
        return null;
    }
}
