// What a receiver session needs from the platform: ports for the streams SETUP asks for, the local addresses to
// report, the single "active sender" slot, and somewhere to deliver events. The platform owns sockets, mDNS, decoding
// and audio output; the session only decides what to answer.

using Lunalyr.Core.AirPlay.Advertising;

namespace Lunalyr.Core.AirPlay;

/// <summary>The platform side of a receiver session. Called on whatever thread drives the session.</summary>
public interface IAirPlayReceiverHost
{
    /// <summary>This machine's addresses as strings (reported in SETUP's timingPeerInfo).</summary>
    IReadOnlyList<string> LocalAddresses { get; }

    /// <summary>True while some session holds the receiver (statusFlags bit 17 in /info).</summary>
    bool IsReceiverInUse { get; }

    /// <summary>
    /// Claims the single active-sender slot for <paramref name="session"/>. True when it now holds it (or already
    /// did); false when another session does (the sender gets 453).
    /// </summary>
    bool TryClaimReceiver(AirPlayReceiverSession session);

    /// <summary>Gives the slot back. Called once per claim, on full TEARDOWN or when the connection closes.</summary>
    void ReleaseReceiver(AirPlayReceiverSession session);

    /// <summary>Listens for the sender's event connection (TCP) and returns the port.</summary>
    int OpenEventListener(AirPlayReceiverSession session);

    /// <summary>Listens for the buffered (type 103) audio connection (TCP) and returns the port.</summary>
    int OpenBufferedDataListener(AirPlayReceiverSession session, AirPlayStreamSetup stream);

    /// <summary>Binds the realtime (type 96) audio port (UDP) and returns it.</summary>
    int OpenRealtimeDataPort(AirPlayReceiverSession session, AirPlayStreamSetup stream);

    /// <summary>Binds the control port (UDP) for <paramref name="stream"/> and returns it.</summary>
    int OpenControlPort(AirPlayReceiverSession session, AirPlayStreamSetup stream);

    /// <summary>Delivers an event from <paramref name="session"/>.</summary>
    void OnEvent(AirPlayReceiverSession session, AirPlayReceiverEvent receiverEvent);
}

/// <summary>The receiver's fixed settings.</summary>
/// <param name="Name">The display name ("Lunalyr").</param>
/// <param name="Identity">The kept identity.</param>
/// <param name="AppVersion">The app version, advertised as fv.</param>
/// <param name="InitialVolume">The volume in dB until a sender sets one.</param>
public sealed record AirPlayReceiverOptions(string Name, AirPlayIdentity Identity, string AppVersion,
    double InitialVolume = AirPlayReceiverOptions.DefaultInitialVolume)
{
    public const double DefaultInitialVolume = -20;
}
