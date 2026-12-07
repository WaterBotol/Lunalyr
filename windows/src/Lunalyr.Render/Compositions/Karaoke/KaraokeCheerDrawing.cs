// Cheer pad emoji on the karaoke screen (U7; the Mac's KaraokeCheerLayer.swift, b9f8b37, re-implemented from its
// behaviour): each float at its pose up the lane at the right edge (Core's KaraokeCheerMotion), the emoji in Segoe UI
// Emoji's colour glyphs, over a soft shadow (black 35 %, blur 8 at 1080p). The Mac runs a clock of its own while an emoji
// is in the air; here the lyric layer stays awake until the last one has gone (LyricCompositionLayer.KaraokeOverlays.cs).
// The Mac follows the system's Reduce Motion; here the scene's (SceneSnapshot.ReduceMotion), as the stage does.

using System.Numerics;
using Lunalyr.Core.Karaoke.CheerPad;
using Vortice.DirectWrite;

namespace Lunalyr.Render.Compositions;

internal static class KaraokeCheerDrawing
{
    /// <summary>Draws the floats alive at <paramref name="wall"/> on <paramref name="board"/> up <paramref name="lane"/>.</summary>
    public static void Draw(KaraokeOverlayInk ink, KaraokeCheerBoard board, in KaraokeCheerLane lane, double wall, bool reduceMotion)
    {
        var floats = board.Alive(wall, reduceMotion);
        if (floats.Count == 0) return;
        var shadow = (float)(lane.Size / KaraokeCheerLane.SizeShare / 1080);
        var saved = ink.Transform;
        try
        {
            foreach (var cheer in floats)
            {
                if (KaraokeCheerMotion.Pose(wall - cheer.Born, cheer.Seed, lane, reduceMotion) is not { Opacity: > 0.002 } pose) continue;
                var text = ink.Set(cheer.Emoji, OverlayFace.Emoji, (float)Math.Max(1, lane.Size * pose.Scale), FontWeight.Regular);
                ink.Transform = Matrix3x2.CreateRotation((float)(pose.Tilt * Math.PI / 180)) *
                                Matrix3x2.CreateTranslation((float)pose.X, (float)pose.Y) * saved;
                // Centred on the pose: the glyph's box about its middle.
                var height = text.Layout.Metrics.Height;
                ink.Shadowed(0.35 * pose.Opacity, 8 * shadow, 4 * shadow,
                             () => ink.Layered(pose.Opacity, () => ink.Draw(text, -text.Width / 2, -height / 2 + text.Ascent, Vector4.One)));
            }
        }
        finally
        {
            ink.Transform = saved;
        }
    }
}
