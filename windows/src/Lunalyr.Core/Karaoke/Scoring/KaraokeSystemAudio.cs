// Key fit's music from the visualisers' System audio controller: a listener on its capture, which runs a quiet session
// of its own while the visuals don't want one. Re-implemented for Windows from the Mac's behaviour (310ef90, c5649fe:
// the scorer listens through AudioReactiveController's listeners), not translated.

using Lunalyr.Core.Visualisers.Capture;

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>The PC's own audio, as a listener on <paramref name="controller"/>.</summary>
/// <param name="permitted">Whether the capture may run for scoring (false under --demo, whose signal isn't the song).</param>
/// <param name="id">The listener's name in the controller's diagnostics.</param>
public sealed class KaraokeSystemAudio(SystemAudioController controller, Func<bool> permitted, string id = "karaoke scoring")
    : IKaraokeMusicSource
{
    public bool Permitted => permitted();

    public double OutputLatency => controller.OutputLatency ?? 0;

    public void Start(KaraokeMusicSink deliver)
    {
        controller.Samples.Add(id, deliver);
        controller.Listen(true, id);
    }

    public void Stop()
    {
        controller.Listen(false, id);
        controller.Samples.Remove(id);
    }
}
