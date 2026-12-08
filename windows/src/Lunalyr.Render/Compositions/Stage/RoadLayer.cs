// Road (the Mac's StageLayouts/RoadLayout.swift: road, roadWord, RoadWordLight; d075554, cad61a9; Lunalyr's own code, no
// line from the Verso import, ported as it is). The lyrics drive down a road into the screen: each word rushes up from
// below the stage trailing headlight streaks and lands big at the front with a pool of its own light under it; as the
// next lands, the words before slide back along the road, shrinking and rising towards the vanishing point; a held word
// creeps towards the viewer; a new line runs the old one away over a crest. Every word is a flat billboard (scale and
// offset only), placed by RoadGeometry. The road itself (RoadMarkingsLayer) is drawn once under the whole stage.

using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Core.Motion;
using Lunalyr.Render.Scene;
using Vortice.Direct2D1;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions.Stage;

internal sealed class RoadLayer : StageLayer, IRenderLayer
{
    private sealed class RoadLine(StageSource source) : StageLine(source)
    {
        public required RoadPlan Plan { get; init; }
        /// <summary>Each word's size at the front.</summary>
        public double[] Size { get; } = new double[Math.Max(1, source.Runs.Count)];
        /// <summary>Where each word lands across the road, in half road widths.</summary>
        public double[] Across { get; } = new double[Math.Max(1, source.Runs.Count)];
        /// <summary>The colour of each word's light (its sung colour).</summary>
        public Vector4[] Light { get; } = new Vector4[Math.Max(1, source.Runs.Count)];
        // Per-frame scratch.
        public RoadPose[] Poses { get; } = new RoadPose[Math.Max(1, source.Runs.Count)];
        public int[] Order { get; } = new int[Math.Max(1, source.Runs.Count)];
    }

    /// <summary>A word's light in one colour: the streaks' fade and the pool's soft wash.</summary>
    private sealed class LightBrushes(ID2D1GradientStopCollection streakStops, ID2D1LinearGradientBrush streak,
                                      ID2D1GradientStopCollection poolStops, ID2D1RadialGradientBrush pool) : IDisposable
    {
        public ID2D1LinearGradientBrush Streak => streak;
        public ID2D1RadialGradientBrush Pool => pool;

        public void Dispose()
        {
            streak.Dispose(); streakStops.Dispose();
            pool.Dispose(); poolStops.Dispose();
        }
    }

    private readonly Func<RoadMarkings> _markings;
    private readonly CategoryLogger _log;
    private readonly RoadMarkingsLayer _road = new();
    private readonly Dictionary<Vector4, LightBrushes> _lights = [];
    private ID2D1DeviceContext? _lightsOn;
    private bool _logged;

    /// <param name="markings">What the road under the words shows (the hidden <c>custom.roadMarkings</c>), read each frame; none when null.</param>
    public RoadLayer(IWordBreaker breaker, Logger? logger, Func<RoadMarkings>? markings = null)
        : base(CompositionKind.Road, breaker, logger)
    {
        _markings = markings ?? (static () => RoadMarkings.None);
        _log = (logger ?? Logger.Null).Render;
    }

    /// <summary>Road's words sit on the road under them, so the line as a whole neither swells nor slides.</summary>
    protected override bool PinsLine => true;

    protected override void DisposeOwnShapes()
    {
        foreach (var brushes in _lights.Values) brushes.Dispose();
        _lights.Clear();
        _lightsOn = null;
        _road.Release();
    }

    // ---- Setting a line ----------------------------------------------------------------------------------------

    protected override StageLine Build(StageSource source)
    {
        var runs = source.Runs;
        var plan = RoadGeometry.Plan(runs);
        var line = new RoadLine(source) { Plan = plan };
        var frame = RoadGeometry.Frame.Of(Stage);
        // A duet keeps to its part's side of the road (a line with no part takes the middle), and the second singer's
        // words are the soft peach, resting at 0.8 (the Mac's roadWord: restColour and liveColour).
        var lane = RoadGeometry.Lane(source.Line.Part);
        var duet = RoadGeometry.DuetTint(source.Line.Part);
        var u = Unit;
        var words = new StageWord[runs.Count];
        for (var i = 0; i < words.Length; i++)
        {
            var run = runs[i];
            var role = i < plan.Roles.Length ? plan.Roles[i] : TorqueRole.Content;
            var size = RoadGeometry.Size(role, u);
            var across = RoadGeometry.Across(lane, i < plan.Lateral.Length ? plan.Lateral[i] : 0);
            // Kept on the stage at the front, however far to one side it lands.
            var width = RoadGeometry.Widest(across, frame);
            var sample = Sample(line, run);
            var sung = duet is { } peach ? Colour(peach) : Colour(sample.Sung);
            var rest = duet is { } restPeach ? Colour(restPeach, 0.8) : Colour(sample.Rest, 0.86);
            // Third, in Sung sweep: the settled colour of a word the sweep has crossed (the Mac's settled, at 0.86; a
            // duet word rests in its peach either way).
            var settled = duet is null ? Colour(sample.Sung, 0.86) : rest;
            Vector4[] colours = sample.Sweeps ? [rest, sung, settled] : [rest, sung];
            var spec = WithReading(new WordSpec(size, colours)
            {
                Accent = Accent(source, i),
                MaxWidth = width, MinimumScale = StageWordFit.Floor,
                Shadow = Shadow(0.24, Math.Max(3, size * 0.05 / Pt), size * 0.02 / Pt), Raster = 1.2f,
            }, source.Readings[i], size, [Colour(sample.Reading), Colour(sample.Sung, LyricHighlight.ReadingOpacity)],
               gap: size * 0.04, maxWidth: width);
            words[i] = Bake(run, run.Text, spec);
            line.Size[i] = size;
            line.Across[i] = across;
            line.Light[i] = sung;
        }
        line.Words = words;
        return line;
    }

    // ---- Drawing ----------------------------------------------------------------------------------------------

    protected override void DrawLine(ID2D1DeviceContext dc, StageLine stageLine, double time, double exitStart, in Matrix4x4 stage,
                                     double alpha, float blur, int shown)
    {
        var line = (RoadLine)stageLine;
        var plan = line.Plan;
        if (plan.Clocks.Length == 0) return;
        // Inside a run the next line's first word pushes this line back (StageCarryMotion.RoadHandover); on its own the
        // line leaves at its exit. Under Reduce Motion the arrivals are steps, and the shared dissolve cross-fades them.
        double? handover = LineCarry?.Outgoing is { } hand ? StageCarryMotion.RoadHandover(hand) : null;
        int? arrived = ReduceMotion ? shown : null;
        var count = Math.Min(line.Runs.Count, line.Words.Length);
        RoadGeometry.Poses(plan, line.Runs, time, line.Speed, exitStart, handover, arrived, line.A.AsSpan(0, count), line.Poses);
        // Far words first, so a nearer word is drawn over them.
        var shownWords = 0;
        for (var id = 0; id < count; id++)
        {
            if (!(line.Poses[id].Opacity > 0.002)) continue;
            var at = shownWords++;
            while (at > 0 && line.Poses[line.Order[at - 1]].Slot < line.Poses[id].Slot)
            {
                line.Order[at] = line.Order[at - 1];
                at--;
            }
            line.Order[at] = id;
        }
        var frame = RoadGeometry.Frame.Of(Stage);
        for (var k = 0; k < shownWords; k++) DrawWord(dc, line, line.Order[k], frame, stage, time, alpha, blur);
    }

    private void DrawWord(ID2D1DeviceContext dc, RoadLine line, int id, in RoadGeometry.Frame frame, in Matrix4x4 stage, double time,
                          double alpha, float blur)
    {
        var pose = line.Poses[id];
        var opacity = pose.Opacity * alpha;
        if (!(opacity > 0.002)) return;
        var run = line.Runs[id];
        var word = line.Words[id];
        var size = line.Size[id];
        var scale = Math.Max(0.001, RoadGeometry.Scale(pose.Slot));
        var point = RoadGeometry.Point(pose.Slot, line.Across[id], frame);
        // Standing on its baseline, not on the foot of its descenders: the box's foot is a descent below the road point,
        // and the box scales about its foot.
        var foot = point.Y + size * RoadGeometry.Descent * scale;
        var centre = new Vector2((float)point.X, (float)(foot - word.Size.Height * scale / 2));
        var unit = Matrix4x4.CreateScale((float)scale, (float)scale, 1) * Matrix4x4.CreateTranslation(centre.X, centre.Y, 0) * stage;
        DrawLight(dc, line, id, word, pose, size, unit, opacity);
        var live = TorqueGeometry.Live(line.Runs, id, time);
        // The live word takes the sung colour (in Sung sweep wiped across it as it is sung, the grey under it).
        DrawLive(dc, line, word, run, 0, word.Labels.Length > 2 ? 2 : 0, 1, time, unit, live, opacity, blur);
        if (word.HasReading)
        {
            if (live < 0.999) DrawReading(dc, line, word, run, 0, time, unit, opacity, blur);
            if (live > 0.001) DrawReading(dc, line, word, run, 1, time, unit, live * opacity, blur);
        }
    }

    /// <summary>
    /// The light a word carries (the Mac's <c>RoadWordLight</c>), in the word's own box: streaks below it while it rushes
    /// in, long and bright at the word and fading to nothing, spread across it like headlights in the rain (a soft glow
    /// under each, and a thin bright core); and a pool of light on the road under it at the front, squashed into the
    /// road's perspective, with no edge of its own.
    /// </summary>
    private void DrawLight(ID2D1DeviceContext dc, RoadLine line, int id, StageWord word, in RoadPose pose, double size,
                           in Matrix4x4 unit, double opacity)
    {
        if (!(pose.Pool > 0.01) && !(pose.Streak > 0.01)) return;
        var brushes = LightFor(dc, line.Light[id]);
        var flat = Homography.Flat(unit);
        var width = word.Label.Width;
        var left = word.LabelOffset.X - width / 2;
        // The baseline, where the word stands on the road.
        var baseline = word.LabelOffset.Y + word.Label.Height / 2 - size * RoadGeometry.Descent;
        if (pose.Pool > 0.01)
        {
            var radius = (float)(width * 0.48);
            dc.Transform = Matrix3x2.CreateScale(1, 0.16f)
                * Matrix3x2.CreateTranslation((float)(left + width / 2), (float)(baseline + size * 0.04)) * flat;
            var pool = brushes.Pool;
            pool.Center = Vector2.Zero;
            pool.GradientOriginOffset = Vector2.Zero;
            pool.RadiusX = radius;
            pool.RadiusY = radius;
            pool.Opacity = (float)Math.Clamp(pose.Pool * opacity, 0, 1);
            dc.FillEllipse(new Ellipse(Vector2.Zero, radius, radius), pool);
        }
        if (pose.Streak > 0.01)
        {
            dc.Transform = flat;
            Span<double> lanes = stackalloc double[4];
            var count = RoadGeometry.StreakLanes(width, size, lanes);
            var streak = brushes.Streak;
            var top = baseline - size * 0.3;
            var spread = size * 0.06;
            for (var pass = 0; pass < 2; pass++)
            {
                for (var i = 0; i < count; i++)
                {
                    var x = left + lanes[i];
                    var wobble = 0.55 + 0.45 * Math.Abs(Math.Sin(i * 2.3 + 0.7));
                    var length = size * 2.6 * pose.Streak * wobble;
                    var thickness = Math.Max(Pt, size * (pass == 0 ? 0.11 : 0.022));
                    var strength = (pass == 0 ? 0.45 : 0.9) * pose.Streak * opacity;
                    var height = length + size * 0.3;
                    streak.StartPoint = new Vector2((float)x, (float)top);
                    streak.EndPoint = new Vector2((float)x, (float)(top + height));
                    if (pass == 1)
                    {
                        Beam(dc, streak, x, top, thickness, height, strength);
                        continue;
                    }
                    // The glow: blurred on the Mac; here three widening, fainter copies.
                    Beam(dc, streak, x, top, thickness, height, strength * 0.5);
                    Beam(dc, streak, x, top - spread / 2, thickness + spread, height + spread, strength * 0.3);
                    Beam(dc, streak, x, top - spread, thickness + 2 * spread, height + 2 * spread, strength * 0.2);
                }
            }
        }
    }

    private static void Beam(ID2D1DeviceContext dc, ID2D1LinearGradientBrush brush, double x, double top, double thickness, double height,
                             double strength)
    {
        if (!(strength > 0.002)) return;
        brush.Opacity = (float)Math.Clamp(strength, 0, 1);
        var r = (float)(thickness / 2);
        dc.FillRoundedRectangle(new RoundedRectangle(new System.Drawing.RectangleF((float)(x - thickness / 2), (float)top, (float)thickness, (float)height), r, r),
                                brush);
    }

    /// <summary>The light brushes in <paramref name="colour"/>, made once per colour and device.</summary>
    private LightBrushes LightFor(ID2D1DeviceContext dc, Vector4 colour)
    {
        if (!ReferenceEquals(_lightsOn, dc))
        {
            foreach (var old in _lights.Values) old.Dispose();
            _lights.Clear();
            _lightsOn = dc;
        }
        if (_lights.TryGetValue(colour, out var found)) return found;
        if (_lights.Count >= 32)
        {
            foreach (var old in _lights.Values) old.Dispose();
            _lights.Clear();
        }
        Color4 At(float alpha) => new(colour.X, colour.Y, colour.Z, colour.W * alpha);
        var streakStops = dc.CreateGradientStopCollection([new GradientStop(0, At(1)), new GradientStop(1, At(0))], Gamma.StandardRgb, ExtendMode.Clamp);
        var streak = dc.CreateLinearGradientBrush(new LinearGradientBrushProperties(Vector2.Zero, Vector2.UnitY), streakStops);
        var poolStops = dc.CreateGradientStopCollection(
            [new GradientStop(0, At(0.16f)), new GradientStop(0.45f, At(0.06f)), new GradientStop(1, At(0))], Gamma.StandardRgb, ExtendMode.Clamp);
        var pool = dc.CreateRadialGradientBrush(new RadialGradientBrushProperties(), poolStops);
        var brushes = new LightBrushes(streakStops, streak, poolStops, pool);
        _lights[colour] = brushes;
        return brushes;
    }

    // ---- The road under the stage ---------------------------------------------------------------------------------

    private LyricSheet? _travelSheet;
    private int _travelIndex = -1;
    private double[] _onsets = [];
    private double[] _crests = [];
    private LyricSheet? _energySheet;
    private double _energy = 0.5;

    void IRenderLayer.Render(in FrameContext frame)
    {
        var markings = _markings();
        if (markings != RoadMarkings.None && !frame.Scene.Karaoke && !frame.Scene.Style.FloatingTitleOnly)
        {
            var dc = frame.Dc;
            var saved = dc.Transform;
            try
            {
                DrawRoad(dc, frame.SongSeconds, markings);
            }
            catch (Exception exception) when (exception is not OutOfMemoryException)
            {
                if (!_logged) _log.Error("The Road layer could not draw its road", exception);
                _logged = true;
            }
            finally
            {
                dc.Transform = saved;
            }
        }
        Render(frame);
    }

    /// <summary>
    /// The road (the Mac's <c>roadLayer</c> in LyricLayerView): under every line, at the lyrics' opacity (gone in a long
    /// instrumental break). Its surges come from the words sung around <paramref name="time"/>, its crests from each
    /// word-timed line's first onset, its cruising speed from the song's energy. It reads the sheet the stage drew last.
    /// </summary>
    private void DrawRoad(ID2D1DeviceContext dc, double time, RoadMarkings markings)
    {
        if (Sheet is not { Count: > 0 } sheet || !double.IsFinite(time) || !(Stage.Width > 0)) return;
        var lines = sheet.Lines;
        var index = Math.Clamp(sheet.Index.LineAt(time) ?? 0, 0, lines.Count - 1);
        var gap = VocalGaps.Find(sheet.VocalWindows, time, SceneShown?.Duration is double length && length > 0 ? length : double.NaN);
        var opacity = 1 - (gap?.Presence(time) ?? 0);
        if (!(opacity > 0.002)) return;
        if (!ReferenceEquals(sheet, _energySheet))
        {
            _energySheet = sheet;
            _energy = TrackCharacter.Of(lines, null, SceneShown?.Title, SceneShown?.Artist).Energy;
        }
        if (!ReferenceEquals(sheet, _travelSheet) || index != _travelIndex)
        {
            _travelSheet = sheet;
            _travelIndex = index;
            var onsets = new List<double>();
            var crests = new List<double>();
            var first = true;
            for (var row = 0; row < lines.Count && row <= index + 1; row++)
            {
                if (!lines[row].WordTimed) continue;
                foreach (var word in lines[row].Words) onsets.Add(word.Start);
                if (!first && LyricPhraseRuns.FirstOnset(lines[row]) is { } onset) crests.Add(onset - StageMotion.Lead);
                first = false;
            }
            _onsets = [.. onsets];
            _crests = [.. crests];
        }
        var reduce = ReduceMotion;
        var travel = reduce ? 0 : RoadGeometry.Travel(time, _energy, _onsets, _crests);
        var lift = reduce ? 0 : RoadGeometry.CrestLift(time, _crests);
        // The light's colour: the lyrics' own, mid-line.
        var tint = Colour(InkSample(time, 0.5, 0).Sung);
        var origin = StageOrigin;
        _road.Draw(dc, Matrix3x2.CreateTranslation(origin), Stage, Pt, markings, travel, lift, tint, opacity);
    }
}

/// <summary>Creates Road layers ("road"): each word rushes up the road and lands big; earlier words slide back towards the horizon.</summary>
/// <param name="markings">What the road under the words shows (the hidden <c>custom.roadMarkings</c>), read each frame; none when null.</param>
public sealed class RoadFactory(IWordBreaker? breaker = null, Logger? logger = null, Func<RoadMarkings>? markings = null) : IRenderLayerFactory
{
    public const string FactoryId = "road";
    public string Id => FactoryId;
    public IRenderLayer Create() => new RoadLayer(breaker ?? SimpleWordBreaker.Instance, logger, markings);
}
