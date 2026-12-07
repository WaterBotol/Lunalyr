// The real DACP sender: HttpClient over its own connect step, which tries the request's endpoints in order (the
// sender's RTSP address with its IPv6 scope first, then Bonjour's), so a link-local IPv6 phone is reached without
// putting a zone id in a URL. No proxy (the Active-Remote header must only ever reach the sender), no redirects, no
// cookies. Not exercised by tests (it would open a connection to a real device); only AirPlayReceiver creates one, and
// only DacpRemoteControl.SendAsync uses it.

using System.Net;
using System.Net.Sockets;

namespace Lunalyr.Platform.AirPlay;

/// <summary>Sends DACP requests with <see cref="HttpClient"/>.</summary>
public sealed class HttpDacpClient : IDacpHttpClient
{
    private static readonly HttpRequestOptionsKey<IReadOnlyList<IPEndPoint>> EndPointsKey = new("Lunalyr.Dacp.EndPoints");

    private readonly HttpClient _client = new(new SocketsHttpHandler
    {
        UseProxy = false,
        AllowAutoRedirect = false,
        UseCookies = false,
        AutomaticDecompression = DecompressionMethods.None,
        PooledConnectionIdleTimeout = TimeSpan.FromSeconds(10),
        PooledConnectionLifetime = TimeSpan.FromMinutes(1),
        ConnectCallback = ConnectAsync,
    })
    {
        Timeout = Timeout.InfiniteTimeSpan, // DacpRemoteControl's own 2 s applies
    };

    public async Task<int> SendAsync(DacpHttpRequest request, CancellationToken cancellationToken)
    {
        ArgumentNullException.ThrowIfNull(request);
        using var message = new HttpRequestMessage(HttpMethod.Get, request.Url) { Version = HttpVersion.Version11 };
        message.Headers.TryAddWithoutValidation("Active-Remote", request.ActiveRemote);
        message.Options.Set(EndPointsKey, request.EndPoints);
        using var response = await _client.SendAsync(message, HttpCompletionOption.ResponseHeadersRead, cancellationToken).ConfigureAwait(false);
        return (int)response.StatusCode;
    }

    private static async ValueTask<Stream> ConnectAsync(SocketsHttpConnectionContext context, CancellationToken cancellationToken)
    {
        if (!context.InitialRequestMessage.Options.TryGetValue(EndPointsKey, out var endPoints) || endPoints.Count == 0)
            throw new HttpRequestException("No DACP endpoint to connect to.");
        Exception? last = null;
        foreach (var endPoint in endPoints)
        {
            var socket = new Socket(endPoint.AddressFamily, SocketType.Stream, ProtocolType.Tcp) { NoDelay = true };
            try
            {
                await socket.ConnectAsync(endPoint, cancellationToken).ConfigureAwait(false);
                return new NetworkStream(socket, ownsSocket: true);
            }
            catch (SocketException e)
            {
                socket.Dispose();
                last = e;
            }
            catch
            {
                socket.Dispose();
                throw;
            }
        }
        throw new HttpRequestException($"Couldn't connect to the sender's remote control ({endPoints.Count} address{(endPoints.Count == 1 ? "" : "es")} tried).", last);
    }

    public void Dispose() => _client.Dispose();
}
