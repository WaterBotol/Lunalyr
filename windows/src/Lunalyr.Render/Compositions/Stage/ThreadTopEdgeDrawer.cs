// Text messages' top edge (the Mac's ThreadTopEdge and its wlThreadEdge shader in TextMessagesLayout.swift and
// Shaders.metal, Test Build 196's 2aa7834): Lunalyr's own code (git blame -w -M -C finds no line from the Verso import),
// ported as it is. Going up through the edge's zone the thread blurs more and more, as under a phone app's header, and
// fades out over the last of it. The shader blurs each row by its own height; here the zone is cut into bands a few
// pixels tall, each drawn through one Gaussian blur at the standard deviation of its middle row, and the fade is a
// smoothstep gradient over them. Standalone: it draws any image.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Motion;
using Vortice.Direct2D1;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions.Stage;

/// <summary>Draws an image with <see cref="ThreadTopEdge"/>'s blur and fade at its top. All calls on the render thread.</summary>
internal sealed class ThreadTopEdgeDrawer(ID2D1DeviceContext dc) : IDisposable
{
    /// <summary>The tallest band, in pixels, and the step the standard deviation is rounded to between bands.</summary>
    private const float BandMost = 6, SigmaStep = 0.35f;
    /// <summary>Below this a band is drawn sharp (the shader's 0.15).</summary>
    private const float Sharp = 0.15f;

    private Vortice.Direct2D1.Effects.GaussianBlur? _blur;
    private ID2D1Image? _blurOut;
    private ID2D1GradientStopCollection? _stops;
    private ID2D1LinearGradientBrush? _fade;

    /// <summary>
    /// Draws <paramref name="content"/> (in device pixels, its origin at <paramref name="origin"/>) with the edge
    /// <paramref name="top"/> pixels down: sharp from the zone's foot down, blurrier band by band up to the top, fading
    /// over the last of it, and nothing above <paramref name="top"/> when it fades. <paramref name="still"/> (Reduce
    /// Motion): it only fades. <paramref name="area"/> bounds what is drawn.
    /// </summary>
    public void Draw(ID2D1Image content, Vector2 origin, ThreadTopEdge edge, float top, bool still, Vortice.RawRectF area)
    {
        dc.Transform = Matrix3x2.Identity;
        var foot = top + (float)Math.Max(0, edge.Zone);
        // Sharp from the zone's foot down.
        if (area.Bottom > foot)
        {
            dc.PushAxisAlignedClip(Rows(area, MathF.Max(area.Top, foot), area.Bottom), AntialiasMode.Aliased);
            dc.DrawImage(content, origin, null, InterpolationMode.Linear, CompositeMode.SourceOver);
            dc.PopAxisAlignedClip();
        }
        float from = MathF.Max(area.Top, edge.Fade > 0 ? top : float.NegativeInfinity), to = MathF.Min(area.Bottom, foot);
        if (!(to > from)) return;
        var faded = edge.Fade > 0;
        if (faded)
        {
            var parameters = new LayerParameters1
            {
                ContentBounds = Rows(area, from, to), MaskTransform = Matrix3x2.Identity, Opacity = 1,
                OpacityBrush = Fade(top, (float)edge.Fade), LayerOptions = LayerOptions1.None,
            };
            dc.PushLayer(ref parameters, null);
        }
        try
        {
            if (still)
            {
                dc.PushAxisAlignedClip(Rows(area, from, to), AntialiasMode.Aliased);
                dc.DrawImage(content, origin, null, InterpolationMode.Linear, CompositeMode.SourceOver);
                dc.PopAxisAlignedClip();
                return;
            }
            _blur ??= new Vortice.Direct2D1.Effects.GaussianBlur(dc) { BorderMode = BorderMode.Soft, Optimization = GaussianBlurOptimization.Balanced };
            _blurOut ??= _blur.Output;
            _blur.SetInput(0, content, true);
            // Up from the foot, a band at a time: each as tall as its rounded blur holds (at most BandMost).
            var y = to;
            while (y > from)
            {
                var sigma = Rounded((float)edge.Sigma(y - 0.5f - top));
                var upper = y - 1;
                while (upper > from && y - upper < BandMost && Rounded((float)edge.Sigma(upper - 0.5f - top)) == sigma) upper--;
                upper = MathF.Max(from, upper);
                var middle = (float)edge.Sigma((upper + y) / 2 - top);
                dc.PushAxisAlignedClip(Rows(area, upper, y), AntialiasMode.Aliased);
                if (middle < Sharp)
                {
                    dc.DrawImage(content, origin, null, InterpolationMode.Linear, CompositeMode.SourceOver);
                }
                else
                {
                    _blur.StandardDeviation = middle;
                    dc.DrawImage(_blurOut, origin, null, InterpolationMode.Linear, CompositeMode.SourceOver);
                }
                dc.PopAxisAlignedClip();
                y = upper;
            }
            _blur.SetInput(0, null, true);
        }
        finally
        {
            if (faded) dc.PopLayer();
        }
    }

    private static Vortice.RawRectF Rows(Vortice.RawRectF area, float top, float bottom) => new(area.Left, top, area.Right, bottom);

    private static float Rounded(float sigma) => sigma < Sharp ? 0 : MathF.Round(sigma / SigmaStep);

    /// <summary>Clear at <paramref name="top"/> to whole <paramref name="fade"/> below it, as a smoothstep.</summary>
    private ID2D1LinearGradientBrush Fade(float top, float fade)
    {
        if (_fade is null)
        {
            const int count = 9;
            var stops = new GradientStop[count];
            for (var i = 0; i < count; i++)
            {
                var t = i / (float)(count - 1);
                stops[i] = new GradientStop(t, new Color4(0, 0, 0, (float)Easing.Smoothstep(t)));
            }
            _stops = dc.CreateGradientStopCollection(stops, Gamma.Linear, ExtendMode.Clamp);
            _fade = dc.CreateLinearGradientBrush(new LinearGradientBrushProperties(Vector2.Zero, Vector2.UnitY), _stops);
        }
        _fade.StartPoint = new Vector2(0, top);
        _fade.EndPoint = new Vector2(0, top + MathF.Max(1, fade));
        return _fade;
    }

    public void Dispose()
    {
        _blurOut?.Dispose();
        _blur?.Dispose();
        _fade?.Dispose();
        _stops?.Dispose();
    }
}
