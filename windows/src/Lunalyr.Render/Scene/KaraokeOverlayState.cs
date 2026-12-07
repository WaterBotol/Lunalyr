// Seam (WP1, Mac Test Builds 180–191): what the karaoke stage draws over its lyrics (the Mac's score strip, end cards
// and night stats, U6, and the Cheer pad's floats, U7), handed over through SceneSnapshot.KaraokeOverlay. Filled in by
// the overlays' work (WP5): the live objects travel by reference, so a frame reads scoring's newest board and the
// board's newest floats without the scene being published again; Revision changes when something the render thread
// can't see coming arrives (a result, a float), so the scene is published and a frame drawn.

using Lunalyr.Core.Karaoke.CheerPad;
using Lunalyr.Core.Karaoke.Night;
using Lunalyr.Core.Karaoke.Scoring;

namespace Lunalyr.Render.Scene;

/// <summary>The karaoke overlays' state. <see cref="None"/> draws nothing.</summary>
public sealed partial record KaraokeOverlayState
{
    public static KaraokeOverlayState None { get; } = new();

    /// <summary>Scoring's published state (status, live board, result, card time, ranking), or null while scoring isn't wired.</summary>
    public IKaraokeScoring? Scoring { get; init; }

    /// <summary>Tonight's ranges, shared by every surface's score stage.</summary>
    public KaraokeNight? Night { get; init; }

    /// <summary>The Cheer pad's floats in the air, shared by every surface.</summary>
    public KaraokeCheerBoard? Cheers { get; init; }

    /// <summary>Scoring on with a mic picked: the strip shows this song (and the corner title moves top right).</summary>
    public bool StripShows { get; init; }

    /// <summary>Changes when a result or a float arrives, so the scene is published again and a frame drawn.</summary>
    public int Revision { get; init; }
}
