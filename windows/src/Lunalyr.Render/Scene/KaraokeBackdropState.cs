// Seam (WP1, Mac Test Builds 180–191): what the karaoke background (the Mac's KaraokeScenes, KaraokeVideoLoop and
// K-drama backdrop, U3) tells the layers through SceneSnapshot.KaraokeBackdrop. A stub until the karaoke background lands;
// that work owns this file and fills it in (a partial record, so it can grow in files of its own).

namespace Lunalyr.Render.Scene;

/// <summary>The karaoke background's state as the layers read it. <see cref="None"/> while Karaoke is off.</summary>
public sealed partial record KaraokeBackdropState
{
    public static KaraokeBackdropState None { get; } = new();
}
