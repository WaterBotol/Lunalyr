// Where Key fit's music comes from: the PC's own audio (the visualisers' loopback capture, shared), or a test's fake.
// Ported from the Mac's KaraokeMusicSource (KaraokeKeyFit.swift, 310ef90; Test Builds 180–191, Lunalyr's own lines).
// Scoring never asks for any permission for it: it listens only where the capture is already known to work.

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>
/// One decoded chunk of the PC's audio: <paramref name="left"/>, <paramref name="right"/> (empty for mono), the rate,
/// and the host time (s) of its first frame. Called on a background thread; copy what you keep.
/// </summary>
public delegate void KaraokeMusicSink(ReadOnlySpan<float> left, ReadOnlySpan<float> right, double rate, double hostTime);

/// <summary>The PC's own audio for Key fit and Melody.</summary>
public interface IKaraokeMusicSource
{
    /// <summary>Whether the capture can run without asking for anything: system audio has worked on this PC before. Never asks.</summary>
    bool Permitted { get; }

    /// <summary>The output's latency (s): what the loopback hears is heard from the speakers this much later.</summary>
    double OutputLatency { get; }

    /// <summary>Starts wanting the music: <paramref name="deliver"/> gets each chunk until <see cref="Stop"/>.</summary>
    void Start(KaraokeMusicSink deliver);

    void Stop();
}
