using Lunalyr.Core.AirPlay.Remote;
using Lunalyr.Core.AirPlay.Timeline;
using Lunalyr.Platform.AirPlay;

namespace Lunalyr.Platform.Windows.Tests.NowPlaying;

/// <summary>
/// A scripted stand-in for the AirPlay receiver: what a sender "casts" is set by the test, and Start/Stop only record
/// that they were called. Remote-control commands are only recorded. No socket, Bonjour, HTTP or audio output exists
/// anywhere behind it.
/// </summary>
internal sealed class FakeAirPlayReceiver : IAirPlayReceiver
{
    private readonly Lock _gate = new();

    public bool IsRunning { get; private set; }

    public string? LastStartError { get; private set; }

    /// <summary>What the next <see cref="Start"/> answers; a failure sets <see cref="LastStartError"/> to "Port 7000 is in use".</summary>
    public bool StartSucceeds { get; set; } = true;

    /// <summary>"start" and "stop", in order, from whichever thread called them.</summary>
    public List<string> Calls
    {
        get { lock (_gate) return [.. _calls]; }
    }

    private readonly List<string> _calls = [];

    /// <summary>Called inside <see cref="Start"/> and <see cref="Stop"/> (tests check the thread).</summary>
    public Action? OnSwitch { get; set; }

    public bool IsDisposed { get; private set; }

    public bool Start()
    {
        OnSwitch?.Invoke();
        lock (_gate) _calls.Add("start");
        LastStartError = StartSucceeds ? null : "Port 7000 is in use";
        IsRunning = StartSucceeds;
        return StartSucceeds;
    }

    public void Stop()
    {
        OnSwitch?.Invoke();
        lock (_gate) _calls.Add("stop");
        var was = IsRunning;
        IsRunning = false;
        if (was && Current.IsConnected) Leave();
    }

    public void Dispose()
    {
        Stop();
        IsDisposed = true;
    }

    public AirPlaySenderSnapshot Current { get; private set; } = AirPlaySenderSnapshot.None;

    /// <summary>What <see cref="ReadTimeline"/> answers.</summary>
    public AirPlayTimelineReading Timeline { get; set; }

    public int TimelineReads { get; private set; }

    public event Action<AirPlaySenderSnapshot>? Changed;

    public AirPlayTimelineReading ReadTimeline()
    {
        TimelineReads++;
        return Current.IsConnected ? Timeline : default;
    }

    public bool HasSubscribers => Changed is not null;

    /// <summary>A sender's remote control, as <see cref="Cast"/> gives it with <c>remote: true</c>.</summary>
    public static DacpRemote Remote { get; } = new("1A2B3C4D5E6F7081", "1986535575");

    /// <summary>Every remote-control command sent, in order.</summary>
    public List<DacpCommand> RemoteCommands
    {
        get { lock (_gate) return [.. _remoteCommands]; }
    }

    private readonly List<DacpCommand> _remoteCommands = [];

    /// <summary>What <see cref="SendRemoteCommandAsync"/> answers.</summary>
    public bool RemoteAnswers { get; set; } = true;

    public Task<bool> SendRemoteCommandAsync(DacpCommand command)
    {
        lock (_gate) _remoteCommands.Add(command);
        return Task.FromResult(RemoteAnswers);
    }

    /// <summary>The receiver's event for a new snapshot.</summary>
    public void Send(AirPlaySenderSnapshot snapshot)
    {
        Current = snapshot;
        Changed?.Invoke(snapshot);
    }

    /// <summary>
    /// An iPhone AirPlaying YOASOBI (the Mac's SystemNowPlayingTests.airPlay): <paramref name="elapsed"/> seconds in,
    /// as of now (the Mac's "elapsed 10, stamped 5 s ago" is an elapsed of 15 read now).
    /// </summary>
    /// <paramref name="remote"/>: the sender has given its remote control (DACP-ID and Active-Remote).
    public void Cast(string title = "Encore", bool playing = true, double elapsed = 15, byte[]? artwork = null, DateTimeOffset? startedAt = null,
        string? artist = "YOASOBI", bool remote = false)
    {
        var duration = TimeSpan.FromSeconds(271.44);
        Timeline = new AirPlayTimelineReading(TimeSpan.FromSeconds(elapsed), duration, playing);
        Send(new AirPlaySenderSnapshot(true, "iPhone", "iPhone17,1", title, artist, "THE BOOK", duration, artwork,
            artwork is null ? null : "image/png", playing, Timeline, 0, startedAt, remote ? Remote : null));
    }

    /// <summary>The sender leaves.</summary>
    public void Leave()
    {
        Timeline = default;
        Send(AirPlaySenderSnapshot.None);
    }
}
