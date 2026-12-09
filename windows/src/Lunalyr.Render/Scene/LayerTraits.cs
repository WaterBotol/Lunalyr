namespace Lunalyr.Render.Scene;

/// <summary>
/// A background that leaves what is beneath the wallpaper visible ("Your wallpaper"): the engine gives its surfaces a
/// see-through swap chain while one is on screen, and a crossfade into it fades out what it replaces instead of leaving
/// it drawn underneath (the Mac's <c>BackgroundCrossfade</c> with <c>isOpaque</c> false). Every other layer is opaque.
/// </summary>
public interface ISeeThroughLayer;

/// <summary>
/// A background with nothing to draw until something has loaded (a picture decoding, a video's first frame): the
/// crossfade into it holds at its start until <see cref="HasFirstFrame"/> turns true, or a few seconds pass, so it
/// never fades in from black (the Mac's <c>onFirstFrame</c>).
/// </summary>
public interface IFirstFrameLayer
{
    /// <summary>Whether the layer has drawn, or can draw, its first frame. Read on the render thread.</summary>
    bool HasFirstFrame { get; }

    /// <summary>What the fade into this layer waits for (the Mac's transitionGate, 5857455).</summary>
    Pacing.TransitionGate Gate => Pacing.TransitionGate.FirstFrame;
}

/// <summary>
/// A layer whose stillness depends on the song clock (karaoke mode's stage): <see cref="IRenderLayer.IsAnimating"/> false
/// says the frame drawn last stays right only until <see cref="NextMoveAt"/>, a song time at which the engine draws again
/// while the song plays, though nothing else changed.
/// </summary>
public interface ISongPacedLayer
{
    /// <summary>The song time from which the layer moves again; infinity when nothing will (or the clock does not pace it).</summary>
    double NextMoveAt { get; }
}

/// <summary>
/// A lyric layer that can cover the whole surface (Book's page): while it does, the wallpaper beneath can't be seen, so
/// the surface pauses it and leaves it undrawn, a plain colour in its place, until the layer stops covering (the Mac's
/// <c>BookCoversWallpaper</c>, d149288). Asked on the render thread before the backgrounds are drawn.
/// </summary>
public interface IWallpaperCover
{
    /// <summary>The colour (straight RGBA) in the wallpaper's place while the layer covers it in this frame; null when it doesn't.</summary>
    System.Numerics.Vector4? Covers(in FrameContext frame);
}
