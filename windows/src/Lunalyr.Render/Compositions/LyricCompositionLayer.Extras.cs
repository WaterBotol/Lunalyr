// The wallpaper extras around the lyric, shared by every composition: the song's credits (the Mac's CreditsLayer,
// Lunalyr's own, ported) and the "Cutout · Highlight" tiles pressed behind sung words (LyricHighlightTile.swift,
// Lunalyr's own, ported), in the colour the highlight setting picks.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Render.Scene;
using Vortice;
using Vortice.Direct2D1;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions;

internal abstract partial class LyricCompositionLayer
{
    private readonly HighlightMark[] _marks = new HighlightMark[32];
    private IReadOnlyList<CreditCue> _cues = [];
    private CreditBand[] _creditBands = [];
    private readonly Dictionary<int, LinePlan> _creditPlans = [];
    private int _creditSeed;

    /// <summary>The bands the credit cues hold, and when: backing vocals keep to the other band meanwhile.</summary>
    protected ReadOnlySpan<CreditBand> CreditBands => _creditBands;

    /// <summary>The credit cues of the scene's song (empty when credits are off).</summary>
    protected IReadOnlyList<CreditCue> Cues => _cues;

    private void InvalidateExtras()
    {
        foreach (var plan in _creditPlans.Values) plan.Dispose();
        _creditPlans.Clear();
        _cues = [];
        _creditBands = [];
        _cueLines = null;
    }

    /// <summary>
    /// The song's credit cues, worked out once per scene (they depend on its lines, title and artist) and again when
    /// the opening title they wait for moves (<see cref="CreditsNotBefore"/>).
    /// </summary>
    private void SyncExtras(SceneSnapshot scene, IReadOnlyList<LyricLine>? lines)
    {
        _cueLines = null;
        if (lines is null || !scene.Style.Credits) return;
        _cueLines = lines;
        _cues = CreditCues.Cues(lines, scene.Title, scene.Artist, EstimatedWords.Distributor(Breaker), _cuesNotBefore);
        _creditBands = CreditCues.Bands(_cues);
        _creditSeed = (int)(RollingWords.Fnv1a((scene.Title ?? "") + "\u001f" + (scene.Artist ?? "")) & 0x3FFF_FFFF);
    }

    private IReadOnlyList<LyricLine>? _cueLines;
    private double _cuesNotBefore;

    /// <summary>When the song's credits may first arrive: once the opening title has left (the Mac's notBefore).</summary>
    protected double CreditsWait => _cuesNotBefore;

    /// <summary>Credits wait for the opening title to leave: none arrives before <paramref name="notBefore"/>.</summary>
    private void CreditsNotBefore(double notBefore)
    {
        if (notBefore == _cuesNotBefore) return;
        _cuesNotBefore = notBefore;
        if (_cueLines is not { } lines || SceneShown is not { } scene) return;
        foreach (var plan in _creditPlans.Values) plan.Dispose();
        _creditPlans.Clear();
        SyncExtras(scene, lines);
    }

    // ---- Highlight tiles ---------------------------------------------------------------------------------------------

    /// <summary>A cutout tile's tilt as drawn, degrees: none under Reduce Motion (the Mac's <c>CutoutTile</c>).</summary>
    protected double TileTilt => ReduceMotion ? 0 : CutoutTile.Tilt;

    /// <summary>
    /// The tiles of one run's sung words (<paramref name="segments"/>) on its <paramref name="label"/>: behind it, or
    /// (with <paramref name="overlay"/>) the label's ink in the tile's text colour where the tiles have pressed in.
    /// </summary>
    /// <param name="sweep">In Sung sweep, how far the run has been sung (the text on its tiles sweeps to full with it).</param>
    private void DrawRunTiles(ID2D1DeviceContext dc, ReadOnlySpan<HighlightSegment> segments, Ink label, in Matrix3x2 labelWorld,
                              double pointSize, bool rightToLeft, double time, double visibility, bool overlay, bool carried = false,
                              double? sweep = null)
    {
        var count = HighlightSegment.Marks(segments, time, ReduceMotion, _marks, carried);
        for (var k = 0; k < count; k++) DrawTile(dc, label, labelWorld, pointSize, rightToLeft, _marks[k], visibility, overlay, sweep);
    }

    /// <summary>
    /// One highlight tile on <paramref name="label"/> (drawn with <paramref name="labelWorld"/>, origin at the label's
    /// centre), the one way every layer draws them (the Mac's <c>CutoutTile</c> and <c>LyricHighlightMask</c>). Without
    /// <paramref name="overlay"/>, drawn before the label: flat paper with slightly rounded corners, pressed in from the
    /// word's leading edge and then given Cutout's small tilt about its centre. With it, drawn after the label: the
    /// word in the colour set on the tile where the press has reached, while the tile is strong enough to carry it.
    /// </summary>
    protected void DrawTile(ID2D1DeviceContext dc, Ink label, in Matrix3x2 labelWorld, double pointSize, bool rightToLeft,
                            HighlightMark mark, double visibility, bool overlay, double? sweep = null)
    {
        if (_paint is null || !mark.Pose.IsVisible || !(visibility > 0.002)) return;
        double width = label.Box.X, height = label.Box.Y;
        if (!overlay)
        {
            var rect = mark.Rect(width, height, pointSize, rightToLeft);
            var tile = SettledInk.TileColour;
            _paint.Color = new Color4((float)tile.R, (float)tile.G, (float)tile.B, (float)(tile.A * mark.Pose.Opacity * visibility));
            float w = (float)rect.Width, h = (float)rect.Height;
            dc.Transform = Matrix3x2.CreateScale((float)mark.Pose.Width, 1, new Vector2(rightToLeft ? w : 0, 0))
                * Matrix3x2.CreateScale((float)mark.Pose.Scale, new Vector2(w / 2, h / 2))
                * Matrix3x2.CreateRotation(Radians(TileTilt), new Vector2(w / 2, h / 2))
                * Matrix3x2.CreateTranslation((float)(rect.X - width / 2), (float)(rect.Y - height / 2))
                * labelWorld;
            var radius = Points(CutoutTile.CornerRadius);
            dc.FillRoundedRectangle(new RoundedRectangle(new RawRectF(0, 0, w, h), radius, radius), _paint);
            return;
        }
        var shown = LyricHighlightTiming.TextOpacity(mark.Pose, SettledInk.TileTextSwitch) * visibility;
        if (!(shown > 0.002)) return;
        var pressed = mark.Pressed(width, height, pointSize, rightToLeft);
        DrawTileText(dc, label, labelWorld, new InkClip((float)(pressed.X - width / 2), (float)(pressed.X + pressed.Width - width / 2)),
                     mark.Pose, visibility, sweep, rightToLeft);
    }

    /// <summary>
    /// <paramref name="label"/> in the colour set on a highlight tile at <paramref name="pose"/> (<see cref="TileTextColour"/>),
    /// within <paramref name="on"/>, where the tile has pressed in. In Sung sweep (<paramref name="sweep"/>, how far the word
    /// has been sung) the text on the card is <see cref="Core.Colour.LyricHighlight.UnsweptText"/> of that colour until it is swept to
    /// full from the word's leading edge (the Mac's Test Build 177); under the unswept part the card's own colour covers the
    /// word's letters first, so the word's own colour does not show through. The card keeps its colour.
    /// </summary>
    protected void DrawTileText(ID2D1DeviceContext dc, Ink label, in Matrix3x2 world, InkClip on, HighlightPose pose, double visibility,
                                double? sweep, bool rightToLeft, double share = 1, ReadOnlySpan<double> boundaries = default,
                                ReadOnlySpan<double> opacities = default)
    {
        var text = TileTextColour(pose, visibility, share);
        if (sweep is not { } progress || !(progress < 1))
        {
            label.DrawTinted(dc, world, text, on, boundaries, opacities);
            return;
        }
        float left = on.IsSet ? on.Left : float.NegativeInfinity, right = on.IsSet ? on.Right : float.PositiveInfinity;
        var (from, to) = Core.Colour.SungSweep.Span(label.Box.X, progress, rightToLeft);
        var swept = new InkClip(MathF.Max(left, (float)from), MathF.Min(right, (float)to));
        if (swept.Right > swept.Left) label.DrawTinted(dc, world, text, swept, boundaries, opacities);
        var unswept = rightToLeft ? new InkClip(left, MathF.Min(right, (float)from)) : new InkClip(MathF.Max(left, (float)to), right);
        if (!(unswept.Right > unswept.Left)) return;
        var tile = SettledInk.TileColour;
        var cover = TileTextColour(pose, visibility).W;
        label.DrawTinted(dc, world, new Vector4((float)tile.R, (float)tile.G, (float)tile.B, (float)tile.A * cover), unswept,
                         boundaries, opacities);
        label.DrawTinted(dc, world, text with { W = text.W * (float)Core.Colour.LyricHighlight.UnsweptText }, unswept, boundaries, opacities);
    }

    /// <summary>
    /// A highlight tile filling <paramref name="rect"/> (in <paramref name="world"/>'s units, which place a whole unit
    /// about its centre): pressed in from the leading edge by the pose's width, given the cutout tilt, at the pose's
    /// opacity. The way the rolling stages tile a word with its reading (the Mac's <c>CutoutTile</c> behind a
    /// <c>RollingUnit</c>).
    /// </summary>
    protected void DrawTileRect(ID2D1DeviceContext dc, in Matrix3x2 world, RectD rect, HighlightPose pose, bool rightToLeft,
                                double visibility)
    {
        if (_paint is null || !pose.IsVisible || !(visibility > 0.002) || !(rect.Width > 0) || !(rect.Height > 0)) return;
        var tile = SettledInk.TileColour;
        _paint.Color = new Color4((float)tile.R, (float)tile.G, (float)tile.B, (float)(tile.A * pose.Opacity * visibility));
        float w = (float)rect.Width, h = (float)rect.Height;
        dc.Transform = Matrix3x2.CreateScale((float)pose.Width, 1, new Vector2(rightToLeft ? w : 0, 0))
            * Matrix3x2.CreateScale((float)pose.Scale, new Vector2(w / 2, h / 2))
            * Matrix3x2.CreateRotation(Radians(TileTilt), new Vector2(w / 2, h / 2))
            * Matrix3x2.CreateTranslation((float)rect.X, (float)rect.Y)
            * world;
        var radius = Points(CutoutTile.CornerRadius);
        dc.FillRoundedRectangle(new RoundedRectangle(new RawRectF(0, 0, w, h), radius, radius), _paint);
    }

    /// <summary>
    /// The colour a word takes on a highlight tile at <paramref name="pose"/> (straight alpha): the ink's tile text, as
    /// strong as the tile is to carry it, times <paramref name="visibility"/> and <paramref name="share"/> (a reading
    /// takes <c>LyricHighlight.ReadingOpacity</c>).
    /// </summary>
    protected Vector4 TileTextColour(HighlightPose pose, double visibility, double share = 1)
    {
        var shown = LyricHighlightTiming.TextOpacity(pose, SettledInk.TileTextSwitch) * visibility * share;
        var colour = SettledInk.TileText;
        return new Vector4((float)colour.R, (float)colour.G, (float)colour.B, (float)(colour.A * shown));
    }

    // ---- Credits ---------------------------------------------------------------------------------------------------

    /// <summary>
    /// The song's credits, over the lyric: each cue spelled out word by word in the backing vocals' typography
    /// (<see cref="BackingKind(CompositionKind, string?)"/>: Editorial's, or the Scattered family's own) at most of the lead's size and its full brightness, in a thin band along the top or foot of the stage, clear of the middle
    /// where the lyric sits; each lifts away toward its edge.
    /// </summary>
    private void DrawCredits(ID2D1DeviceContext dc, double time)
    {
        if (_cues.Count == 0) return;
        var box = new SizeD(Stage.Width * 0.7, Stage.Height * 0.16);
        var origin = StageOrigin;
        foreach (var cue in _cues)
        {
            var level = CreditCues.Level(cue, time);
            if (!(level > 0.004))
            {
                // Spreading setup, a credit is set up to 1.5 s before it arrives, as the lines are.
                if (SpreadsSetup && time < cue.Start && time > cue.Start - 1.5 && !_creditPlans.ContainsKey(cue.Id) && BeginAhead())
                {
                    CreditPlan(cue, box);
                    _laidOutAhead = true;
                }
                continue;
            }
            var plan = CreditPlan(cue, box);
            var exit = LayerExit.Pose(LayerExitKind.Credit, CreditCues.ExitProgress(cue, time), box.Height, cue.Top, ReduceMotion);
            var scale = plan.Fit * exit.Scale;
            var centre = new Vector2(origin.X + (float)(Stage.Width * 0.5),
                                     origin.Y + (float)(Stage.Height * (cue.Top ? 0.1 : 0.9) + exit.Offset));
            var content = Matrix3x2.CreateTranslation(-(float)(plan.Content.Width / 2), -(float)(plan.Content.Height / 2))
                * Matrix3x2.CreateScale((float)scale) * Matrix3x2.CreateTranslation(centre);
            DrawWordTimed(dc, plan, time, cue.End, double.NegativeInfinity, content, scale, level, 1, 0);
        }
    }

    private LinePlan CreditPlan(CreditCue cue, SizeD box)
    {
        if (_creditPlans.TryGetValue(cue.Id, out var found)) return found;
        // Credits are not sung: "Remix (Night Edit) by: …" keeps its brackets in the line rather than losing them to
        // backing vocals. They are set as backing vocals are (the lead's composition when it sets words loose or links
        // them, else Editorial, or the one chosen for backing vocals).
        var glue = new bool[cue.Words.Count];
        var kind = BackingFor(Kind);
        var plan = BuildPlan(cue.Words, glue, BaseSize * 0.72, _creditSeed + cue.Id, cue.Start, wordTimed: true,
                             editorial: kind.HasEditorialTypography(), null, null, new LineFit(box, 1, 1), box.Width,
                             kind: kind, lineEnd: cue.End);
        _creditPlans[cue.Id] = plan;
        return plan;
    }
}
