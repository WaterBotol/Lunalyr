// The bytes-in, bytes-out pump the platform puts between a TCP socket and a receiver session, so the switch to
// encryption happens at exactly the right byte: the pair-setup M4 reply goes out in plaintext, and everything after
// it, including request bytes that arrived in the same read as M3, goes through the encrypted channel.

using Lunalyr.Core.AirPlay.Channel;
using Lunalyr.Core.AirPlay.Rtsp;

namespace Lunalyr.Core.AirPlay;

/// <summary>What to send back after a read, and whether to close the connection after sending it.</summary>
public sealed record AirPlayConnectionOutput(byte[] Send, bool Close);

/// <summary>
/// Drives one <see cref="AirPlayReceiverSession"/> from raw connection bytes. Not thread-safe: call
/// <see cref="Receive"/> from the connection's one reader. Dispose when the connection closes.
/// </summary>
public sealed class AirPlayConnection : IDisposable
{
    private readonly RtspRequestParser _parser = new();
    private EncryptedChannel? _channel;
    private bool _closing;

    public AirPlayConnection(AirPlayReceiverSession session) =>
        Session = session ?? throw new ArgumentNullException(nameof(session));

    public AirPlayReceiverSession Session { get; }

    /// <summary>Called after each request is answered, with the reply about to be sent (for the log).</summary>
    public Action<RtspRequest, AirPlayReply>? Answered { get; init; }

    /// <summary>True once the connection carries encrypted frames.</summary>
    public bool IsEncrypted => _channel is not null;

    /// <summary>Takes bytes read from the connection; returns the bytes to write back.</summary>
    /// <exception cref="RtspProtocolException">Not RTSP. Close the connection.</exception>
    /// <exception cref="ChannelException">An encrypted frame failed. Close the connection.</exception>
    public AirPlayConnectionOutput Receive(ReadOnlySpan<byte> bytes)
    {
        if (_closing) return new([], true);
        var output = new List<byte>();
        if (_channel is not null) _parser.Feed(_channel.Incoming.Decrypt(bytes));
        else _parser.Feed(bytes);

        while (!_closing && _parser.TryRead(out var request))
        {
            var reply = Session.Handle(request);
            Answered?.Invoke(request, reply);
            var wire = reply.Response.ToBytes(request.CSeq);
            output.AddRange(_channel is null ? wire : _channel.Outgoing.Encrypt(wire));
            if (reply.CloseAfterThis) _closing = true;
            if (reply.EncryptAfterThis && _channel is null && Session.SharedSecret is { } secret)
            {
                _channel = EncryptedChannel.ForControlServer(secret);
                _parser.Feed(_channel.Incoming.Decrypt(_parser.TakeRemaining()));
            }
        }
        return new([.. output], _closing);
    }

    public void Dispose()
    {
        _channel?.Dispose();
        Session.Close();
    }
}
