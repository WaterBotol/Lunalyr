using System.Net;
using Lunalyr.Core.AirPlay.Remote;
using Lunalyr.Core.Logging;
using Lunalyr.Platform.AirPlay;

namespace Lunalyr.Platform.Windows.Tests.AirPlay;

/// <summary>Answers DACP service lookups from a script. Nothing touches mDNS.</summary>
internal sealed class FakeDacpResolver : IDacpServiceResolver
{
    private readonly Lock _gate = new();
    private readonly List<string> _asked = [];

    /// <summary>What a lookup answers (null: not found).</summary>
    public DacpService? Answer { get; set; } = new(3689, [IPAddress.Parse("192.168.1.20")], 7);

    /// <summary>When set, a lookup waits for it (or for its token).</summary>
    public TaskCompletionSource? Hold { get; set; }

    /// <summary>Set when a lookup starts.</summary>
    public TaskCompletionSource Entered { get; private set; } = new(TaskCreationOptions.RunContinuationsAsynchronously);

    public Exception? Fails { get; set; }

    /// <summary>Every service name looked up, in order.</summary>
    public List<string> Asked
    {
        get { lock (_gate) return [.. _asked]; }
    }

    public bool WasCancelled { get; private set; }

    public bool IsDisposed { get; private set; }

    public async Task<DacpService?> ResolveAsync(string serviceName, CancellationToken cancellationToken)
    {
        lock (_gate) _asked.Add(serviceName);
        Entered.TrySetResult();
        if (Hold is { } hold)
        {
            try
            {
                await hold.Task.WaitAsync(cancellationToken);
            }
            catch (OperationCanceledException)
            {
                WasCancelled = true;
                throw;
            }
        }
        if (Fails is { } e) throw e;
        return Answer;
    }

    public void ResetEntered() => Entered = new(TaskCreationOptions.RunContinuationsAsynchronously);

    public void Dispose() => IsDisposed = true;
}

/// <summary>Records DACP requests and answers them from a script. Nothing opens a connection.</summary>
internal sealed class FakeDacpHttp : IDacpHttpClient
{
    private readonly Lock _gate = new();
    private readonly List<DacpHttpRequest> _sent = [];

    /// <summary>The status every request gets.</summary>
    public int Status { get; set; } = 204;

    /// <summary>When set, a request waits for its token (the sender never answers).</summary>
    public bool NeverAnswers { get; set; }

    public Exception? Fails { get; set; }

    public TaskCompletionSource Entered { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);

    public List<DacpHttpRequest> Sent
    {
        get { lock (_gate) return [.. _sent]; }
    }

    public bool IsDisposed { get; private set; }

    public async Task<int> SendAsync(DacpHttpRequest request, CancellationToken cancellationToken)
    {
        lock (_gate) _sent.Add(request);
        Entered.TrySetResult();
        if (NeverAnswers) await Task.Delay(Timeout.Infinite, cancellationToken);
        if (Fails is { } e) throw e;
        return Status;
    }

    public void Dispose() => IsDisposed = true;
}

/// <summary>
/// The sender's remote control: found only when a command is sent, kept for that sender, and each command a GET with
/// Active-Remote that is true only on 204 or 200 within 2 s. Fakes only: no mDNS, no HTTP, no device.
/// </summary>
public sealed class DacpRemoteControlTests : IDisposable
{
    private static readonly DacpRemote Remote = new("1A2B3C4D5E6F7081", "1986535575");
    private static readonly IPAddress Phone = IPAddress.Parse("192.168.1.20");

    private readonly FakeDacpResolver _resolver = new();
    private readonly FakeDacpHttp _http = new();
    private readonly TimerTimeProvider _time = new();
    private readonly CapturingSink _log = new();
    private readonly DacpRemoteControl _control;

    public DacpRemoteControlTests() =>
        _control = new DacpRemoteControl(_resolver, _http, new Logger(LogLevel.Debug, _log), _time);

    public void Dispose() => _control.Dispose();

    [Fact]
    public async Task NothingIsResolvedOrSentUntilACommandIs()
    {
        Assert.False(await _control.SendAsync(DacpCommand.Pause)); // no sender's remote control yet
        Assert.Empty(_resolver.Asked);
        Assert.Empty(_http.Sent);

        _control.Attach(Remote, Phone);
        _control.Attach(Remote, Phone);
        Assert.True(_control.IsAttached);
        Assert.Empty(_resolver.Asked);
        Assert.Empty(_http.Sent);

        Assert.True(await _control.SendAsync(DacpCommand.Pause));
        Assert.Equal(["iTunes_Ctrl_1A2B3C4D5E6F7081._dacp._tcp.local"], _resolver.Asked);
        var request = Assert.Single(_http.Sent);
        Assert.Equal("http://192.168.1.20:3689/ctrl-int/1/pause", request.Url.ToString());
        Assert.Equal("1986535575", request.ActiveRemote);
        Assert.Equal([new IPEndPoint(Phone, 3689)], request.EndPoints);

        // The service is kept for this sender: later commands don't look it up again.
        Assert.True(await _control.SendAsync(DacpCommand.NextItem));
        Assert.True(await _control.SendAsync(DacpCommand.SeekTo(TimeSpan.FromSeconds(83.5))));
        Assert.Single(_resolver.Asked);
        Assert.Equal(["/ctrl-int/1/pause", "/ctrl-int/1/nextitem", "/ctrl-int/1/setproperty?dacp.playingtime=83500"],
            _http.Sent.Select(r => r.Url.PathAndQuery));
    }

    [Fact]
    public async Task TheLogNamesTheCommandAndStatusButNeverActiveRemote()
    {
        _control.Attach(Remote, Phone);
        Assert.True(await _control.SendAsync(DacpCommand.Pause));
        _http.Status = 403;
        Assert.False(await _control.SendAsync(DacpCommand.Play));
        var text = _log.Text;
        Assert.Contains("AirPlay: DACP pause → 204 (port 3689)", text, StringComparison.Ordinal);
        Assert.Contains("AirPlay: DACP play → 403 (not taken) (port 3689)", text, StringComparison.Ordinal);
        Assert.Contains("DNS-SD resolved iTunes_Ctrl_1A2B3C4D5E6F7081._dacp._tcp.local: port 3689, 1 address", text, StringComparison.Ordinal);
        Assert.DoesNotContain("1986535575", text, StringComparison.Ordinal);
        Assert.DoesNotContain("1986535575", _http.Sent[0].ToString(), StringComparison.Ordinal);
    }

    [Theory]
    [InlineData(204, true)]
    [InlineData(200, true)]
    [InlineData(400, false)]
    [InlineData(403, false)]
    [InlineData(500, false)]
    public async Task OnlyNoContentOrOkIsTaken(int status, bool taken)
    {
        _http.Status = status;
        _control.Attach(Remote, Phone);
        Assert.Equal(taken, await _control.SendAsync(DacpCommand.Pause));
    }

    [Fact]
    public async Task AServiceThatIsntFoundSendsNothingAndIsLookedUpAgainNextTime()
    {
        _resolver.Answer = null;
        _control.Attach(Remote, Phone);
        Assert.False(await _control.SendAsync(DacpCommand.Pause));
        Assert.Empty(_http.Sent);
        _resolver.Fails = new InvalidOperationException("DnsServiceResolve failed: 87");
        Assert.False(await _control.SendAsync(DacpCommand.Pause));
        Assert.Empty(_http.Sent);
        _resolver.Fails = null;
        _resolver.Answer = new DacpService(3689, [Phone], 7);
        Assert.True(await _control.SendAsync(DacpCommand.Pause));
        Assert.Equal(3, _resolver.Asked.Count);
        Assert.Contains("wasn't found", _log.Text, StringComparison.Ordinal);
    }

    [Fact]
    public async Task ALookupThatTakesTooLongGivesUp()
    {
        _resolver.Hold = new TaskCompletionSource();
        _control.Attach(Remote, Phone);
        var send = _control.SendAsync(DacpCommand.Pause);
        await _resolver.Entered.Task.WaitAsync(TimeSpan.FromSeconds(10), TestContext.Current.CancellationToken);
        _time.Advance(DacpRemoteControl.ResolveTimeout);
        Assert.False(await send.WaitAsync(TimeSpan.FromSeconds(10), TestContext.Current.CancellationToken));
        Assert.Empty(_http.Sent);
        Assert.True(_resolver.WasCancelled);
        Assert.Contains("DNS-SD did not find iTunes_Ctrl_1A2B3C4D5E6F7081._dacp._tcp.local within 3 s", _log.Text, StringComparison.Ordinal);
    }

    [Fact]
    public async Task ACommandWithNoAnswerWithinTwoSecondsIsFalseAndTheServiceIsFoundAgain()
    {
        _http.NeverAnswers = true;
        _control.Attach(Remote, Phone);
        var send = _control.SendAsync(DacpCommand.Pause);
        await _http.Entered.Task.WaitAsync(TimeSpan.FromSeconds(10), TestContext.Current.CancellationToken);
        _time.Advance(TimeSpan.FromSeconds(1.9));
        Assert.False(send.IsCompleted);
        _time.Advance(TimeSpan.FromSeconds(0.1));
        Assert.False(await send.WaitAsync(TimeSpan.FromSeconds(10), TestContext.Current.CancellationToken));
        Assert.Contains("AirPlay: DACP pause got no answer within 2 s", _log.Text, StringComparison.Ordinal);

        // The phone's remote-control port may have changed: the next command looks it up again.
        _http.NeverAnswers = false;
        Assert.True(await _control.SendAsync(DacpCommand.Pause));
        Assert.Equal(2, _resolver.Asked.Count);
    }

    [Fact]
    public async Task AnUnreachableSenderIsFalse()
    {
        _http.Fails = new HttpRequestException("Couldn't connect to the sender's remote control (1 address tried).");
        _control.Attach(Remote, Phone);
        Assert.False(await _control.SendAsync(DacpCommand.NextItem));
        Assert.Contains("AirPlay: DACP nextitem failed (port 3689)", _log.Text, StringComparison.Ordinal);
        _http.Fails = null;
        Assert.True(await _control.SendAsync(DacpCommand.NextItem));
        Assert.Equal(2, _resolver.Asked.Count);
    }

    [Fact]
    public async Task TheSenderLeavingCancelsALookupAndForgetsIt()
    {
        _resolver.Hold = new TaskCompletionSource();
        _control.Attach(Remote, Phone);
        var send = _control.SendAsync(DacpCommand.Pause);
        await _resolver.Entered.Task.WaitAsync(TimeSpan.FromSeconds(10), TestContext.Current.CancellationToken);
        _control.Detach();
        Assert.False(await send.WaitAsync(TimeSpan.FromSeconds(10), TestContext.Current.CancellationToken));
        Assert.True(_resolver.WasCancelled);
        Assert.False(_control.IsAttached);
        Assert.Empty(_http.Sent);
        Assert.False(await _control.SendAsync(DacpCommand.Play));
        Assert.Single(_resolver.Asked);
    }

    [Fact]
    public async Task CommandsWaitingForTheSameLookupShareIt()
    {
        _resolver.Hold = new TaskCompletionSource();
        _control.Attach(Remote, Phone);
        var first = _control.SendAsync(DacpCommand.Pause);
        var second = _control.SendAsync(DacpCommand.NextItem);
        await _resolver.Entered.Task.WaitAsync(TimeSpan.FromSeconds(10), TestContext.Current.CancellationToken);
        _resolver.Hold.SetResult();
        Assert.True(await first.WaitAsync(TimeSpan.FromSeconds(10), TestContext.Current.CancellationToken));
        Assert.True(await second.WaitAsync(TimeSpan.FromSeconds(10), TestContext.Current.CancellationToken));
        Assert.Single(_resolver.Asked);
        Assert.Equal(2, _http.Sent.Count);
    }

    [Fact]
    public async Task ANewActiveRemoteKeepsTheServiceAndANewSenderLooksItsOwnUp()
    {
        _control.Attach(Remote, Phone);
        Assert.True(await _control.SendAsync(DacpCommand.Pause));
        _control.Attach(new DacpRemote(Remote.DacpId, "42"), Phone);
        Assert.True(await _control.SendAsync(DacpCommand.Play));
        Assert.Single(_resolver.Asked);
        Assert.Equal("42", _http.Sent[^1].ActiveRemote);

        _control.Attach(new DacpRemote("FFFF000011112222", "7"), IPAddress.Parse("192.168.1.21"));
        Assert.True(await _control.SendAsync(DacpCommand.Play));
        Assert.Equal("iTunes_Ctrl_FFFF000011112222._dacp._tcp.local", _resolver.Asked[^1]);
        Assert.Equal("7", _http.Sent[^1].ActiveRemote);
        Assert.Equal(IPAddress.Parse("192.168.1.21"), _http.Sent[^1].EndPoints[0].Address);
    }

    [Fact]
    public void TheSendersOwnAddressComesFirstThenBonjoursWithIPv6Scoped()
    {
        var linkLocal = IPAddress.Parse("fe80::1c2d:3e4f:5a6b:7c8d");
        var service = new DacpService(3689, [linkLocal, IPAddress.Parse("192.168.1.20"), IPAddress.Parse("::ffff:192.168.1.20")], 12);

        // The RTSP connection came over IPv6 link-local with its own scope: that comes first, the URL host unscoped.
        var scoped = IPAddress.Parse("fe80::1c2d:3e4f:5a6b:7c8d%9");
        var request = DacpRemoteControl.BuildRequest(DacpCommand.Pause, Remote, service, scoped);
        Assert.Equal(
            [new IPEndPoint(scoped, 3689), new IPEndPoint(IPAddress.Parse("192.168.1.20"), 3689), new IPEndPoint(IPAddress.Parse("fe80::1c2d:3e4f:5a6b:7c8d%12"), 3689)],
            request.EndPoints);
        Assert.Equal("http://[fe80::1c2d:3e4f:5a6b:7c8d]:3689/ctrl-int/1/pause", request.Url.ToString());
        Assert.Equal(9, request.EndPoints[0].Address.ScopeId);
        Assert.Equal(12, request.EndPoints[2].Address.ScopeId);

        // No sender address known: Bonjour's, IPv4 first.
        var bonjour = DacpRemoteControl.BuildRequest(DacpCommand.SeekTo(TimeSpan.FromSeconds(1)), Remote, service, null);
        Assert.Equal("http://192.168.1.20:3689/ctrl-int/1/setproperty?dacp.playingtime=1000", bonjour.Url.ToString());
        Assert.Equal(2, bonjour.EndPoints.Count);

        Assert.Throws<ArgumentException>(() => DacpRemoteControl.BuildRequest(DacpCommand.Pause, Remote, new DacpService(3689, []), null));
    }

    [Fact]
    public void DisposingClosesTheResolverAndHttp()
    {
        _control.Dispose();
        Assert.True(_resolver.IsDisposed);
        Assert.True(_http.IsDisposed);
    }
}
