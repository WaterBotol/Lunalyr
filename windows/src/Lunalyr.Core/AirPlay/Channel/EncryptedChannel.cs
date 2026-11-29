// The encrypted framing AirPlay 2 switches the RTSP connection to once pair-setup has agreed a secret. Each frame is
// [uint16 LE plaintext length 1..1024][ciphertext][16-byte Poly1305 tag], sealed with ChaCha20-Poly1305 using the two
// length bytes as associated data and a nonce of 4 zero bytes then a little-endian 64-bit frame counter. Each
// direction has its own key (HKDF-SHA-512 of the secret) and its own counter, starting at 0 and never reset.

using System.Buffers.Binary;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;

namespace Lunalyr.Core.AirPlay.Channel;

/// <summary>Thrown when a frame fails authentication or has an impossible length; the connection must close.</summary>
public sealed class ChannelException(string message) : CryptographicException(message);

/// <summary>The HKDF names of the channels' keys. Names are from the sender's point of view.</summary>
public static class ChannelKeyNames
{
    public const string ControlSalt = "Control-Salt";

    /// <summary>What the sender writes and we read on the RTSP connection.</summary>
    public const string ControlWrite = "Control-Write-Encryption-Key";

    /// <summary>What the sender reads and we write on the RTSP connection.</summary>
    public const string ControlRead = "Control-Read-Encryption-Key";

    public const string EventsSalt = "Events-Salt";

    // Unverified: the events channel is said to run reversed relative to its names. We only read and discard what
    // arrives on it, so only EventsWrite (what we decrypt) is ever used, and a wrong guess costs nothing.
    public const string EventsWrite = "Events-Write-Encryption-Key";

    public const string EventsRead = "Events-Read-Encryption-Key";
}

/// <summary>A pair of framers, one per direction, keyed from the pair-setup secret.</summary>
public sealed class EncryptedChannel : IDisposable
{
    /// <summary>Longest plaintext one frame carries.</summary>
    public const int MaxFrameLength = 1024;

    public const int LengthSize = 2;
    public const int TagSize = 16;
    public const int KeySize = 32;

    private EncryptedChannel(FrameDecryptor incoming, FrameEncryptor outgoing)
    {
        Incoming = incoming;
        Outgoing = outgoing;
    }

    /// <summary>Decrypts what the peer sends.</summary>
    public FrameDecryptor Incoming { get; }

    /// <summary>Encrypts what we send.</summary>
    public FrameEncryptor Outgoing { get; }

    /// <summary>The receiver's side of the RTSP connection.</summary>
    public static EncryptedChannel ForControlServer(ReadOnlySpan<byte> secret) =>
        Create(secret, ChannelKeyNames.ControlSalt, ChannelKeyNames.ControlWrite, ChannelKeyNames.ControlRead);

    /// <summary>The sender's side of the RTSP connection (for tests and tools).</summary>
    public static EncryptedChannel ForControlClient(ReadOnlySpan<byte> secret) =>
        Create(secret, ChannelKeyNames.ControlSalt, ChannelKeyNames.ControlRead, ChannelKeyNames.ControlWrite);

    /// <summary>The receiver's side of the events connection (see <see cref="ChannelKeyNames.EventsWrite"/>).</summary>
    public static EncryptedChannel ForEventsServer(ReadOnlySpan<byte> secret) =>
        Create(secret, ChannelKeyNames.EventsSalt, ChannelKeyNames.EventsWrite, ChannelKeyNames.EventsRead);

    /// <summary>A channel that decrypts with key <paramref name="readInfo"/> and encrypts with <paramref name="writeInfo"/>.</summary>
    public static EncryptedChannel Create(ReadOnlySpan<byte> secret, string salt, string readInfo, string writeInfo) =>
        new(new FrameDecryptor(DeriveKey(secret, salt, readInfo)), new FrameEncryptor(DeriveKey(secret, salt, writeInfo)));

    /// <summary>HKDF-SHA-512(secret, salt, info) → 32 bytes.</summary>
    public static byte[] DeriveKey(ReadOnlySpan<byte> secret, string salt, string info) =>
        HKDF.DeriveKey(HashAlgorithmName.SHA512, secret.ToArray(), KeySize, Encoding.ASCII.GetBytes(salt), Encoding.ASCII.GetBytes(info));

    internal static void WriteNonce(Span<byte> nonce, ulong counter)
    {
        nonce[..4].Clear();
        BinaryPrimitives.WriteUInt64LittleEndian(nonce[4..], counter);
    }

    public void Dispose()
    {
        Incoming.Dispose();
        Outgoing.Dispose();
    }
}

/// <summary>Turns plaintext into frames. Not thread-safe: one writer per direction.</summary>
public sealed class FrameEncryptor(byte[] key) : IDisposable
{
    private readonly ChaCha20Poly1305 _cipher = new(key);

    /// <summary>Frames sealed so far (the next frame's nonce counter).</summary>
    public ulong Counter { get; private set; }

    /// <summary>Encrypts <paramref name="plaintext"/> into as many frames as it needs (none when empty).</summary>
    public byte[] Encrypt(ReadOnlySpan<byte> plaintext)
    {
        var frames = (plaintext.Length + EncryptedChannel.MaxFrameLength - 1) / EncryptedChannel.MaxFrameLength;
        var output = new byte[plaintext.Length + frames * (EncryptedChannel.LengthSize + EncryptedChannel.TagSize)];
        Span<byte> nonce = stackalloc byte[12];
        var at = 0;
        while (!plaintext.IsEmpty)
        {
            var length = Math.Min(plaintext.Length, EncryptedChannel.MaxFrameLength);
            var header = output.AsSpan(at, EncryptedChannel.LengthSize);
            BinaryPrimitives.WriteUInt16LittleEndian(header, (ushort)length);
            EncryptedChannel.WriteNonce(nonce, Counter++);
            var body = output.AsSpan(at + EncryptedChannel.LengthSize, length);
            var tag = output.AsSpan(at + EncryptedChannel.LengthSize + length, EncryptedChannel.TagSize);
            _cipher.Encrypt(nonce, plaintext[..length], body, tag, header);
            at += EncryptedChannel.LengthSize + length + EncryptedChannel.TagSize;
            plaintext = plaintext[length..];
        }
        return output;
    }

    public void Dispose() => _cipher.Dispose();
}

/// <summary>
/// Turns arriving bytes back into plaintext. Feed it chunks of any size; it returns the plaintext of every frame
/// completed so far and keeps a partial frame for the next chunk. Not thread-safe: one reader per direction.
/// </summary>
public sealed class FrameDecryptor(byte[] key) : IDisposable
{
    private readonly ChaCha20Poly1305 _cipher = new(key);
    private readonly List<byte> _pending = [];
    private bool _broken;

    /// <summary>Frames opened so far (the next frame's nonce counter).</summary>
    public ulong Counter { get; private set; }

    /// <summary>Bytes of an incomplete frame waiting for the rest.</summary>
    public int PendingBytes => _pending.Count;

    /// <summary>Takes in <paramref name="chunk"/> and returns the plaintext of the frames it completed.</summary>
    /// <exception cref="ChannelException">A frame failed authentication or has a bad length. The channel stays broken.</exception>
    public byte[] Decrypt(ReadOnlySpan<byte> chunk)
    {
        if (_broken) throw new ChannelException("The channel already failed.");
        _pending.AddRange(chunk);
        var input = CollectionsMarshal.AsSpan(_pending);
        var output = new List<byte>();
        Span<byte> nonce = stackalloc byte[12];
        var consumed = 0;
        while (input.Length - consumed >= EncryptedChannel.LengthSize)
        {
            var header = input.Slice(consumed, EncryptedChannel.LengthSize);
            var length = BinaryPrimitives.ReadUInt16LittleEndian(header);
            if (length is 0 or > EncryptedChannel.MaxFrameLength)
            {
                _broken = true;
                throw new ChannelException($"Frame length {length} is out of range.");
            }
            var frameSize = EncryptedChannel.LengthSize + length + EncryptedChannel.TagSize;
            if (input.Length - consumed < frameSize) break;
            var body = input.Slice(consumed + EncryptedChannel.LengthSize, length);
            var tag = input.Slice(consumed + EncryptedChannel.LengthSize + length, EncryptedChannel.TagSize);
            var plain = new byte[length];
            EncryptedChannel.WriteNonce(nonce, Counter);
            try
            {
                _cipher.Decrypt(nonce, body, tag, plain, header);
            }
            catch (AuthenticationTagMismatchException)
            {
                _broken = true;
                throw new ChannelException("A frame failed authentication.");
            }
            Counter++;
            output.AddRange(plain);
            consumed += frameSize;
        }
        _pending.RemoveRange(0, consumed);
        return [.. output];
    }

    public void Dispose() => _cipher.Dispose();
}
