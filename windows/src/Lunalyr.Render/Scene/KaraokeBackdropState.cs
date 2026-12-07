// What the karaoke background (the Mac's KaraokeScenes, KaraokeVideoLoop and K-drama backdrop, U3) tells the layers
// through SceneSnapshot.KaraokeBackdrop: only what changes rarely, so the scene isn't handed over again every moment.
// Which scene or background draws is the layer id itself (AppController.KaraokeBackground.cs); the dramas' player state
// reaches their layer through the music video feed, as YouTube's player does. A partial record, so it can grow in files
// of its own.

namespace Lunalyr.Render.Scene;

/// <summary>The karaoke background's state as the layers read it. <see cref="None"/> while Karaoke is off.</summary>
public sealed partial record KaraokeBackdropState
{
    public static KaraokeBackdropState None { get; } = new();

    /// <summary>"My Videos": the folder whose videos play (the Mac's KaraokeOptions.videoFolder), or null.</summary>
    public string? VideoFolder { get; init; }
}
