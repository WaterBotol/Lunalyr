// A laid-out text's letters as one Direct2D geometry (DirectWrite's glyph run outlines), for text that is stroked as
// well as filled: karaoke mode's edged letters. Each glyph run is outlined in its own font face, so letters DirectWrite
// takes from a fallback font (Japanese under a Latin lyric face) come out as drawn. Windows' own.

using System.Numerics;
using SharpGen.Runtime;
using Vortice.DCommon;
using Vortice.Direct2D1;
using Vortice.DirectWrite;

namespace Lunalyr.Render.Compositions;

internal sealed class GlyphOutlines : TextRendererBase
{
    private readonly ID2D1Factory _factory;
    private readonly List<ID2D1Geometry> _runs = [];

    private GlyphOutlines(ID2D1Factory factory) => _factory = factory;

    /// <summary>
    /// <paramref name="layout"/>'s letters, its top-left at <paramref name="origin"/>, as one geometry filled by the
    /// winding rule; null for a text with no glyphs. The caller disposes it.
    /// </summary>
    public static ID2D1Geometry? Of(ID2D1Factory factory, IDWriteTextLayout layout, Vector2 origin)
    {
        using var outlines = new GlyphOutlines(factory);
        try
        {
            layout.Draw(IntPtr.Zero, outlines, origin.X, origin.Y);
            if (outlines._runs.Count == 0) return null;
            return factory.CreateGeometryGroup(FillMode.Winding, [.. outlines._runs]);
        }
        finally
        {
            foreach (var run in outlines._runs) run.Dispose();
            outlines._runs.Clear();
        }
    }

    public override void DrawGlyphRun(IntPtr clientDrawingContext, float baselineOriginX, float baselineOriginY, MeasuringMode measuringMode,
                                      GlyphRun glyphRun, GlyphRunDescription glyphRunDescription, IUnknown clientDrawingEffect)
    {
        if (glyphRun.FontFace is not { } face || glyphRun.Indices is not { Length: > 0 } indices) return;
        using var path = _factory.CreatePathGeometry();
        using (var sink = path.Open())
        {
            sink.SetFillMode(FillMode.Winding);
            face.GetGlyphRunOutline(glyphRun.FontEmSize, indices, glyphRun.Advances, glyphRun.Offsets, glyphRun.IsSideways,
                                    glyphRun.BidiLevel % 2 == 1, sink);
            sink.Close();
        }
        _runs.Add(_factory.CreateTransformedGeometry(path, Matrix3x2.CreateTranslation(baselineOriginX, baselineOriginY)));
    }
}
