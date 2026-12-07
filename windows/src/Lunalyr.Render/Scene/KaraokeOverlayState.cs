// Seam (WP1, Mac Test Builds 180–191): what the karaoke stage draws over its lyrics (the Mac's score strip, end cards
// and night stats, U6, and the Cheer pad's floats, U7), handed over through SceneSnapshot.KaraokeOverlay. A stub until
// the overlays land; that work owns this file and fills it in (a partial record, so it can grow in files of its own).

namespace Lunalyr.Render.Scene;

/// <summary>The karaoke overlays' state. <see cref="None"/> draws nothing.</summary>
public sealed partial record KaraokeOverlayState
{
    public static KaraokeOverlayState None { get; } = new();
}
