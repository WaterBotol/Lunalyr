// The lyric stage shared by the compositions: which lines are drawn and how they hand over (the Mac's LyricLayer,
// Lunalyr's own, ported), Editorial-style word-timed lines (ScatteredLyricText: the Verso-derived metrics and rows are
// re-implemented from docs/compositions/editorial.md), line-timed phrases, backing vocals, instrumental breaks, plain
// lyrics and the calm status text.

using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Parsing;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Core.Motion;
using Lunalyr.Render.Pacing;
using Lunalyr.Render.Scene;
using Vortice.Direct2D1;
using Vortice.DirectWrite;
using Vortice.Mathematics;
using Box = Lunalyr.Core.Motion.Box;
using Double3 = Lunalyr.Core.Colour.Double3;
using Segment = Lunalyr.Core.Motion.Segment;

using Lunalyr.Render.Compositions.Stage;

namespace Lunalyr.Render.Compositions;

/// <summary>A lyric composition drawn on one surface. Pure in song time: the pixels depend only on the scene and the time.</summary>
internal abstract partial class LyricCompositionLayer : IRenderLayer
{
    private const int MaxPlans = 12;
    private readonly CategoryLogger _log;
    private AheadWork? _aheadWork;
    private bool _logged;

    protected LyricCompositionLayer(CompositionKind kind, IWordBreaker breaker, Logger? logger)
    {
        Kind = kind;
        Breaker = breaker;
        _log = (logger ?? Logger.Null).Render;
        Rules = new StageRules(RollsWordTimed: kind.ArrivalOnly());
        if (kind.FillsStage()) Rules = Rules with { FillsStage = true };
    }

    protected CompositionKind Kind { get; }
    protected IWordBreaker Breaker { get; }
    protected StageRules Rules { get; private set; }
    /// <summary>How this composition reveals sung words and previews the next one (the scene's style, per layout).</summary>
    protected WordRevealOptions Options { get; private set; } = new();
    protected TextKit? Kit { get; private set; }
    protected Vector2 SurfaceSize { get; private set; }
    protected float Scale { get; private set; } = 1;
    protected ViewportMetrics Metrics { get; private set; }
    protected LyricSheet? Sheet { get; private set; }
    protected SceneSnapshot? SceneShown { get; private set; }
    /// <summary>The entrance the style chose (one entrance, "Match the style" or a mix).</summary>
    protected EntranceChoice Choice { get; private set; } = new(WordArrival.Fade);
    /// <summary>The layer's own entrance when no word decides it (a mix gives each word its own: see <see cref="Choice"/>).</summary>
    protected WordArrival Arrival { get; private set; } = WordArrival.Fade;
    /// <summary>The palette's still text colour: status text, plain lyrics and anything not set word by word.</summary>
    protected Vector4 TextColour { get; private set; } = Vector4.One;
    protected Vector4 ReadingColour => new(TextColour.X, TextColour.Y, TextColour.Z, TextColour.W * 0.72f);
    protected long Frame { get; private set; }

    // The lyric ink (the Mac's Album drift): settled once per palette, then drifted by song time.
    private Palette? _inkPalette;
    private LyricStyle? _inkStyle;
    private LyricInk _ink = LyricInk.White;
    private InkSettling? _settling;
    /// <summary>"Music reactive": an ink per voice level (<see cref="LyricInks.ReactiveLevels"/>), settled when first needed.</summary>
    private readonly LyricInk?[] _reactive = new LyricInk?[LyricInks.ReactiveLevels];
    /// <summary>"Music reactive": each line's loudest moment, by row, worked out once per song.</summary>
    private readonly Dictionary<int, int> _lineLevels = [];

    /// <summary>The scene's settled ink (see <see cref="InkSettling"/>), waited for here the first time it is needed.</summary>
    private LyricInk SettledInk
    {
        get
        {
            if (_settling is { } settling)
            {
                _ink = settling.Ink;
                _settling = null;
            }
            return _ink;
        }
    }

    /// <summary>
    /// The ink for words sung around <paramref name="songSeconds"/>. The Mac drifts its ink through the album's
    /// colours on the wall clock (about 45 s a loop) and redraws every glyph each frame; here the colours are baked
    /// when a line is set, so a line takes the drift at its own start time. Keyed by song time, a frame still depends
    /// only on the scene and the time.
    /// </summary>
    protected LyricInk InkAt(double songSeconds)
    {
        var style = StyleShown;
        // "Music reactive": each line takes the cover's colours brighter and deeper as its singing grows, by its loudest
        // moment (the Mac follows the voice frame by frame; here a line's colours are baked when it is set).
        var ink = style.ColourMode == LyricColourMode.MusicReactive && SceneShown is { } scene ? ReactiveInk(scene, songSeconds) : SettledInk;
        ink.Phase = LyricInks.DriftPhase(songSeconds, ReduceMotion, style.ColourSpeed);
        return ink;
    }

    private LyricInk ReactiveInk(SceneSnapshot scene, double songSeconds)
    {
        var level = ReduceMotion ? LyricInks.ReactiveLevel(LyricInks.ReactiveRest) : LineLevel(songSeconds);
        return _reactive[level] ??= LyricInks.Settled(scene.Palette, scene.Style, level / (double)(LyricInks.ReactiveLevels - 1));
    }

    /// <summary>The voice level of the line sung at <paramref name="songSeconds"/>: its loudest word onset, or the rest level.</summary>
    private int LineLevel(double songSeconds)
    {
        var lines = Sheet?.Lines;
        if (lines is null) return LyricInks.ReactiveLevel(LyricInks.ReactiveRest);
        var row = -1;
        for (var i = 0; i < lines.Count; i++)
        {
            if (lines[i].Start > songSeconds + 0.001) break;
            row = i;
        }
        if (row < 0 || !lines[row].WordTimed || lines[row].Words.Count == 0) return LyricInks.ReactiveLevel(LyricInks.ReactiveRest);
        if (_lineLevels.TryGetValue(row, out var known)) return known;
        var words = lines[row].Words;
        var loudest = 0.0;
        foreach (var word in words) loudest = Math.Max(loudest, OrganicMotion.VocalIntensity(words, word.Start));
        return _lineLevels[row] = LyricInks.ReactiveLevel(loudest);
    }

    /// <summary>
    /// The scene asks for less motion (<see cref="SceneSnapshot.ReduceMotion"/>, the Mac's <c>lyricReduceMotion</c>):
    /// entrances, swells, drifts, travel and blur become plain fades.
    /// </summary>
    protected bool ReduceMotion => SceneShown?.ReduceMotion == true;

    /// <summary>The style of the scene shown (the default before the first).</summary>
    protected LyricStyle StyleShown => SceneShown?.Style ?? LyricStyle.Default;

    /// <summary>
    /// How far a word sung from <paramref name="start"/> to <paramref name="end"/> has risen, in ems (negative is up): Sung
    /// sweep's lift (<see cref="SungSweep.Lift"/>, the Mac's Test Build 177), none in other colour modes or under Reduce
    /// Motion. Drawn only: the layout never moves for it.
    /// </summary>
    protected double SungLift(double start, double end, double time) =>
        SungSweep.Lift(StyleShown.ColourMode, ReduceMotion, start, end, time);

    /// <summary>
    /// Whether line <paramref name="row"/>'s action word is a chorus repeat that moves gently (the Mac's
    /// <c>gentleLines</c>): worked out from the whole song, the same for every layout.
    /// </summary>
    protected bool GentleRow(int row) =>
        Sheet is { } sheet && StyleShown is { ActionWords: true } style && row >= 0 && row < sheet.Lines.Count
        && ActionRepeats.Of(sheet.Lines, style.WordLists, Breaker, style.BackingVocals).Contains(row);

    private readonly LivelyLetters _lively = new();

    /// <summary>
    /// When the line being drawn starts to leave (the Mac's <c>lyricLineExit</c>, 43363d7): an action word still moving
    /// then settles as the line goes. Infinite (no settling) outside a line, and for rolling stages and previews, as on
    /// the Mac.
    /// </summary>
    protected double ActionExit { get; set; } = double.PositiveInfinity;

    /// <summary>"Action word strength" at <paramref name="time"/>, eased to nothing over 0.35 s once the line starts to leave.</summary>
    private double ActionStrength(double time) => StyleShown.ActionStrength * WordActionMotion.Settling(time, ActionExit);

    /// <summary>
    /// Spin's whirlwind and dark's vignette round a word (behind it, or the whirlwind's near half in front), in the frame
    /// <paramref name="baseWorld"/> places the word's unit in before its pose (unit layout pixels → device).
    /// </summary>
    protected void DrawLivelyAround(ID2D1DeviceContext dc, in Matrix3x2 baseWorld, Vector2 centre, Vector2 box, in LivelyPose pose,
                                    double elapsed, double size, Vector4 glowInk, float opacity, bool front)
    {
        if (!(pose.Twister > 0.005) && !(pose.Vignette > 0.005)) return;
        _lively.DrawAround(dc, LivelyWord.Frame(pose, size, centre) * baseWorld, centre, box, pose, elapsed, size,
                           new Vector4(glowInk.X, glowInk.Y, glowInk.Z, 1), opacity, front);
    }

    /// <summary>Whether every token of a run has arrived (no per-token opacities, or all of them full).</summary>
    protected static bool Revealed(ReadOnlySpan<double> tokenOpacities)
    {
        foreach (var opacity in tokenOpacities)
            if (opacity < 0.98) return false;
        return true;
    }

    /// <summary>
    /// Draws <paramref name="label"/> letter by letter, with its particles, while <paramref name="accent"/>'s action runs
    /// (the Mac's per-glyph pass, 16 Nov 2026); false when nothing is running (Reduce Motion, before or after the
    /// motion, or a label without letters), and the caller draws the label whole. <paramref name="world"/> maps the
    /// label's layout pixels (from its centre) to the device, the pose already in it; <paramref name="cue"/> is the colour
    /// laid over every letter (the pose's tint, a sweep's colour), none at alpha 0.
    /// </summary>
    protected bool DrawLively(ID2D1DeviceContext dc, Ink label, in Matrix3x2 world, float worldScale, in RunAccent accent,
                              double onset, double end, double time, double size, Vector4 basis, Vector4 glowInk,
                              in LivelyPose pose, float opacity, float shadow, GlowSpec glow, Vector4 cue, bool particles = true,
                              float clipLeft = float.NegativeInfinity, float clipRight = float.PositiveInfinity,
                              int slotIndex = -1, int slotCount = 0)
    {
        if (label.Letters is null) return false;
        if (LivelyState.For(accent, time - onset, end - onset, ActionStrength(time), ReduceMotion, size,
                            new Vector4(glowInk.X, glowInk.Y, glowInk.Z, 1), pose.Dy) is not { } state)
            return false;
        return _lively.Draw(dc, label, world, worldScale, state, opacity, shadow, basis with { W = 1 }, cue, glow, particles,
                            clipLeft, clipRight, slotIndex, slotCount);
    }

    /// <summary>
    /// As <see cref="DrawLively"/>, for a label drawn through a transform that turns in depth (<paramref name="world"/>:
    /// its layout pixels from its centre → device): drawn flat, then turned as one (Hinge's pages, a spin mid-turn).
    /// <paramref name="around"/> draws with it in the label's own layout pixels (behind, then in front).
    /// </summary>
    protected bool DrawLivelyProjected(ID2D1DeviceContext dc, Ink label, in Matrix4x4 world, in RunAccent accent, double onset,
                                       double end, double time, double size, Vector4 basis, Vector4 glowInk, in LivelyPose pose,
                                       float opacity, float shadow, GlowSpec glow, Vector4 cue, bool particles = true,
                                       Action<Matrix3x2, bool>? around = null)
    {
        if (label.Letters is null) return false;
        if (LivelyState.For(accent, time - onset, end - onset, ActionStrength(time), ReduceMotion, size,
                            new Vector4(glowInk.X, glowInk.Y, glowInk.Z, 1), pose.Dy) is not { } state)
            return false;
        return _lively.DrawProjected(dc, label, world, state, opacity, shadow, basis with { W = 1 }, cue, glow, particles, around);
    }

    /// <summary>The whirlwind and vignette as a frame-relative drawing, for <see cref="DrawLivelyProjected"/>'s image.</summary>
    protected Action<Matrix3x2, bool>? LivelyAround(ID2D1DeviceContext dc, Vector2 labelCentreInUnit, Vector2 centre, Vector2 box,
                                                    LivelyPose pose, double elapsed, double size, Vector4 glowInk)
    {
        if (!(pose.Twister > 0.005) && !(pose.Vignette > 0.005)) return null;
        return (labelToImage, front) => DrawLivelyAround(dc, Matrix3x2.CreateTranslation(-labelCentreInUnit) * labelToImage, centre, box,
                                                         pose, elapsed, size, glowInk, 1, front);
    }

    /// <summary>The whole-word pose of <paramref name="accent"/>'s action at <paramref name="time"/> for a word sung from <paramref name="onset"/> to <paramref name="end"/>.</summary>
    protected LivelyPose ActionPose(in RunAccent accent, double onset, double end, double time) =>
        accent.Action is null ? LivelyPose.Identity
            : LivelyWord.Pose(accent, time - onset, end - onset, ActionStrength(time), ReduceMotion);

    /// <summary>
    /// The time <paramref name="action"/>'s curves have run at <paramref name="time"/> for a word sung from
    /// <paramref name="onset"/> to <paramref name="end"/>: elapsed × its pace (the Mac's Test Build 177), as
    /// <see cref="DrawLivelyAround"/>'s whirlwind needs it. A symbol's pop-in and fade stay on real time.
    /// </summary>
    protected static double ActionElapsed(WordAction? action, double onset, double end, double time) =>
        LivelyWord.Paced(action, time - onset, end - onset);

    /// <summary>The colours of a word at <paramref name="slot"/> along its line, sung around <paramref name="songSeconds"/>.</summary>
    protected LyricInkSample InkSample(double songSeconds, double slot, ulong seed) => InkAt(songSeconds).Sample(slot, seed);

    private readonly Dictionary<int, LinePlan> _plans = [];
    private readonly Dictionary<int, LinePlan> _phrases = [];
    // Three leaving lines (each drawn twice while a held one cross-fades under Reduce Motion), the line and its preview.
    private readonly DrawnLine[] _drawn = new DrawnLine[9];
    private readonly StackedLine[] _stacked = new StackedLine[9];
    /// <summary>This frame's lyric opacity (an instrumental break fades the lines), for the translations they hand to the
    /// slots at the screen's edges.</summary>
    private double _lyricOpacity = 1;
    /// <summary>While a word-timed line draws: the screen edge its translation sits at (Top or Bottom of the screen), for
    /// Echo to quiet its repeats on that side; null otherwise.</summary>
    private TranslationPlacement? _echoTranslationEdge;
    private readonly double[] _offsets = new double[9];
    private IReadOnlyList<string>? _plainLines;
    /// <summary>The colour the plain lyrics were baked in.</summary>
    private Vector4 _plainColour;
    private Ink?[] _plain = [];
    private double _plainFit = 1;
    private double _plainHeight;
    private double[] _plainY = [];
    private Ink? _status;
    private string? _statusText;
    private double _statusSince = double.NaN;
    private string[]? _readingParts;
    // Entrance extras: the swipe's colours and ribbon, highlight tiles, constellation links.
    private ID2D1SolidColorBrush? _paint;
    private ID2D1StrokeStyle? _roundCaps;
    private ID2D1RectangleGeometry? _unitSquare;
    private ID2D1GradientStopCollection? _ribbonStops;
    private ID2D1LinearGradientBrush? _ribbon;
    private LyricSwipePalette _swipe = LyricSwipePalette.Default;
    private readonly Box[] _linkBoxes = new Box[ConstellationGeometry.MaxWords];
    private readonly Segment[] _linkScratch = new Segment[ConstellationGeometry.MaxWords - 1];

    public bool IsAnimating { get; private set; }

    /// <summary>
    /// In the floating title card's own window, how far its card is up this frame (0 to 1): the window's shade goes with it,
    /// so it never sits empty once a start-of-song card has left (the Mac's b11a1ab3).
    /// </summary>
    public double TitlePresence { get; private set; }

    /// <summary>The render-thread time spent setting lines up (for the line-setup benchmark).</summary>
    internal Diagnostics.SetupMeter Meter { get; } = new();

    // Setting lines up a slice at a time: a line is laid out when it is needed (or 1.5 s ahead) and its text baked
    // within the pass's allowance (AheadWork) over the next frames, or at the latest when it is first drawn.
    private bool _spreads = true;

    /// <summary>A line (or credit) was laid out ahead this frame.</summary>
    private bool _laidOutAhead;
    private bool _aheadOpen;
    private long _aheadStart;
    private long _aheadDeadline;

    /// <summary>
    /// Whether line setup is spread over frames (the default). Off, lines are set exactly as before this was added: each
    /// laid out and baked whole on the frame that first needs it (or 1.5 s ahead, the line after the one being sung),
    /// and every line on the stage measured each frame. What is drawn is the same either way (the frame-identity tests
    /// compare the two). Set it before <see cref="CreateResources"/>.
    /// </summary>
    internal bool SpreadsSetup
    {
        get => _spreads;
        set
        {
            _spreads = value;
            if (Kit is { } kit) kit.Defers = value;
        }
    }

    /// <summary>True while text laid out ahead is still waiting to be baked.</summary>
    internal bool SetupPending => Kit?.HasPending == true;

    public void CreateResources(ID2D1DeviceContext dc, IDWriteFactory dwrite, Vector2 size, float scale)
    {
        ReleaseResources();
        Kit = new TextKit(dc, dwrite) { Defers = _spreads, Meter = Meter };
        _paint = dc.CreateSolidColorBrush(new Color4(1, 1, 1, 1));
        using (var factory = dc.Factory)
        {
            _roundCaps = factory.CreateStrokeStyle(new StrokeStyleProperties
            {
                StartCap = CapStyle.Round, EndCap = CapStyle.Round, DashCap = CapStyle.Round, LineJoin = LineJoin.Round,
            });
            _unitSquare = factory.CreateRectangleGeometry(new Vortice.RawRectF(0, 0, 1, 1));
        }
        Resize(size, scale);
    }

    public void Resize(Vector2 size, float scale)
    {
        SurfaceSize = size;
        Scale = scale > 0 && float.IsFinite(scale) ? scale : 1;
        Invalidate();
    }

    public void ReleaseResources()
    {
        Invalidate();
        ReleaseOpening();
        ReleaseDots();
        ReleaseKaraoke();
        _paint?.Dispose();
        _paint = null;
        _lively.Dispose();
        _roundCaps?.Dispose();
        _roundCaps = null;
        _unitSquare?.Dispose();
        _unitSquare = null;
        DropRibbon();
        Kit?.Dispose();
        Kit = null;
    }

    public void Dispose() => ReleaseResources();

    /// <summary>Drops everything set for the current scene; it is set again when next needed.</summary>
    protected virtual void Invalidate()
    {
        foreach (var plan in _plans.Values) plan.Dispose();
        _plans.Clear();
        foreach (var plan in _phrases.Values) plan.Dispose();
        _phrases.Clear();
        foreach (var ink in _plain) ink?.Dispose();
        _plain = [];
        _plainLines = null;
        _status?.Dispose();
        _status = null;
        DropTrackName();
        SceneShown = null;
        Sheet = null;
        InvalidateExtras();
        InvalidateTranslations();
        InvalidateKaraoke();
    }

    public void Render(in FrameContext frame)
    {
        if (Kit is null) return;
        // Accented letters the lyric face lacks are written plainly (LyricGlyphSwap).
        var scene = PlainLetters(frame.Scene);
        if (ReferenceEquals(scene, frame.Scene)) RenderScene(frame);
        else RenderScene(frame with { Scene = scene });
    }

    private void RenderScene(in FrameContext frame)
    {
        Frame++;
        _aheadWork = frame.AheadWork;
        _aheadOpen = false;
        _laidOutAhead = false;
        var dc = frame.Dc;
        var saved = dc.Transform;
        try
        {
            Sync(Measured(frame.Scene, frame.StageUnbacked));
            IsAnimating = false;
            NextMoveAt = double.PositiveInfinity;
            TitlePresence = 0;
            // Karaoke's own title stands in for the opening title over synced lyrics (the Mac's 9787454).
            var karaoke = KaraokeShown(frame);
            var opening = karaoke ? null : PrepareOpening(frame);
            if (karaoke) _openingSchedule = null;
            var time = frame.SongSeconds;
            // The floating song title card's own window draws only the card.
            if (frame.Scene.Style.FloatingTitleOnly) { }
            // Karaoke mode draws its stage over the whole lyric layer in the layout's place (the layout is left as it is).
            else if (karaoke)
            {
                DrawKaraoke(dc, frame);
            }
            else if (Sheet is { Count: > 0 } && double.IsFinite(time))
            {
                DrawSynced(dc, time, frame.WallSeconds);
                IsAnimating = frame.IsPlaying;
            }
            else if (frame.Scene.Lyrics is LyricResult.Plain { Lines.Count: > 0 } plain)
            {
                DrawPlain(dc, plain.Lines);
            }
            else if (!string.IsNullOrWhiteSpace(frame.Scene.Status))
            {
                // A verdict that the song has no lyrics shows as "When none are found" says; waits always show.
                if (frame.Scene.NoneFound) DrawNoneFound(dc, frame.Scene, frame.WallSeconds);
                else DrawStatus(dc, frame.Scene.Status!, frame.WallSeconds);
            }
            else
            {
                // Nothing to say: a status shown again later eases in again.
                _statusText = null;
            }
            if (!karaoke) DrawOpening(dc, opening, frame);
            // What is left of the pass's allowance bakes what has been laid out ahead; a frame that laid a line out
            // leaves its baking to the next (a slice begun near the end of the allowance would run past it).
            if (Kit is { HasPending: true } kit && !_laidOutAhead && BeginAhead()) kit.RunPending(_aheadDeadline);
            EndAhead();
            Trim();
        }
        catch (Exception exception) when (exception is not OutOfMemoryException)
        {
            if (!_logged) _log.Error($"The {Kind} lyric layer could not draw a frame", exception);
            _logged = true;
        }
        finally
        {
            dc.Transform = saved;
        }
    }

    /// <summary>
    /// The song's opening title alone, for a layout that draws the rest of the scene itself over the whole layer (Book's
    /// page): the scene is taken in as <see cref="Render"/> takes it, and the card is drawn over what is there. True while
    /// the card moves or is about to (the frame clock runs).
    /// </summary>
    protected bool RenderOpening(in FrameContext frame)
    {
        if (Kit is null) return false;
        var scene = PlainLetters(frame.Scene);
        var shown = ReferenceEquals(scene, frame.Scene) ? frame : frame with { Scene = scene };
        Frame++;
        var dc = shown.Dc;
        var saved = dc.Transform;
        try
        {
            Sync(Measured(shown.Scene, shown.StageUnbacked));
            IsAnimating = false;
            NextMoveAt = double.PositiveInfinity;
            TitlePresence = 0;
            DrawOpening(dc, PrepareOpening(shown), shown);
            Trim();
        }
        catch (Exception exception) when (exception is not OutOfMemoryException)
        {
            if (!_logged) _log.Error($"The {Kind} lyric layer could not draw its opening title", exception);
            _logged = true;
        }
        finally
        {
            dc.Transform = saved;
        }
        return IsAnimating;
    }

    private (Palette Source, double Step, SceneSnapshot Scene, SceneSnapshot Measured)? _measured;

    /// <summary>
    /// The scene with the background's measured brightness behind the stage in place of the cover's estimate, in steps
    /// of 0.05 (so a picture's small changes don't set every line again): dark lyrics then switch on a bright imported
    /// picture or "Your wallpaper" too, and stay light over a dark effect whatever the cover (StageMeter). The same scene
    /// while nothing is measured.
    /// </summary>
    private SceneSnapshot Measured(SceneSnapshot scene, double? unbacked)
    {
        if (unbacked is not { } value || !double.IsFinite(value)) return scene;
        var step = Math.Round(Math.Clamp(value, 0, 1) * 20) / 20;
        if (_measured is { } m && ReferenceEquals(m.Scene, scene) && m.Step == step) return m.Measured;
        // The backing and the ink's contrast follow the measured backdrop too, as the cover's estimate set them
        // (PaletteMapper: the automatic backing for pastel text).
        var measured = scene with { Palette = scene.Palette with { TextUnbacked = step, TextBackdrop = Core.Colour.LyricBackdrop.Backed(step, pastelText: true) } };
        _measured = (scene.Palette, step, scene, measured);
        return measured;
    }

    /// <summary>Notices a new scene: new lyrics, readings, style or colours set everything again.</summary>
    private void Sync(SceneSnapshot scene)
    {
        var old = SceneShown;
        if (old is not null && ReferenceEquals(old.Lyrics, scene.Lyrics) && SameReadings(old.Readings, scene.Readings)
            && SameWordReadings(old.WordReadings, scene.WordReadings) && old.Style == scene.Style && LyricInks.SameInk(old.Palette, scene.Palette)
            && old.ReduceMotion == scene.ReduceMotion
            // The kept title card's claim on the stage's foot sets the lines' fit (a song title arriving late moves it).
            && FootInsetFor(scene) == TitleFootInset)
        {
            SceneShown = scene;
            return;
        }
        Invalidate();
        SceneShown = scene;
        Kit!.SetFamily(scene.Style.FontFamily);
        // The floating window keeps room for the kept song title's row (the Mac's d849c49).
        // The stage is laid out in the floating window's box; centred in the window, it lands on the box, and what it draws
        // may reach into the margin round it (the Mac's 7e2b22b9).
        var inset = (float)Math.Max(0, scene.Style.FloatingInset);
        Metrics = scene.Style.FloatingTextSize is { } textSize
            ? ViewportMetrics.ForText(Math.Max(1, SurfaceSize.X - 2 * inset), Math.Max(1, SurfaceSize.Y - 2 * inset), Scale, textSize, scene.Style.SizeFraction,
                                      titleRow: scene.Style is { OpeningTitle: true, OpeningTitleKeep: true },
                                      rowScale: scene.Style.OpeningTitleRow.Scale, rowAtBottom: scene.Style.OpeningTitleRow.Bottom)
            : ViewportMetrics.For(SurfaceSize.X, SurfaceSize.Y, Scale, scene.Style.SizeFraction);
        TitleFootInset = FootInsetFor(scene);
        // Each word's entrance comes from the choice (a mix picks per word); "Cutout · Highlight" adds a tile and the
        // words still enter as the layout has them enter.
        Choice = scene.Style.EntranceFor(Kind);
        // "Reveal sung words", the faint next-word preview and its lead, as the style sets them for this layout.
        Options = scene.Style.RevealOptionsFor(Kind);
        Rules = Rules with { RevealsWords = Options.RevealsWords, PreviewsNextWord = Options.PreviewsNextWord, PreviewLead = Options.PreviewLead };
        Arrival = Choice.For(Kind, 0).Motion(Kind);
        if ((!ReferenceEquals(_inkPalette, scene.Palette) && !(_inkPalette is not null && LyricInks.SameInk(_inkPalette, scene.Palette)))
            || _inkStyle is null || !LyricInks.SameInk(_inkStyle, scene.Style))
        {
            // Worked out off the render thread; it is waited for only when first needed.
            _settling = new InkSettling(scene.Palette, scene.Style);
            _inkStyle = scene.Style;
            Array.Clear(_reactive);
            _inkPalette = scene.Palette;
            var stops = new Double3[scene.Palette.ArtworkStops.Count];
            for (var i = 0; i < stops.Length; i++)
            {
                var stop = scene.Palette.ArtworkStops[i];
                stops[i] = new Double3(stop.X, stop.Y, stop.Z);
            }
            _swipe = LyricSwipePalette.ForCover(stops);
            DropRibbon();
        }
        // Status text and plain lyrics keep the palette's still text colour; timed words take the drifting ink.
        TextColour = scene.Palette.Text;
        _lineLevels.Clear();
        if (scene.Lyrics is LyricResult.Synced synced)
        {
            Sheet = LyricSheet.Build(synced.Lines, !LyricPauseTiming.IsQQ(synced.Provenance.Source));
            SyncExtras(scene, synced.Lines);
            OnLyrics(synced.Lines, scene);
        }
    }

    private static bool SameReadings(IReadOnlyDictionary<int, string> a, IReadOnlyDictionary<int, string> b)
    {
        if (ReferenceEquals(a, b)) return true;
        if (a.Count != b.Count) return false;
        foreach (var (row, reading) in a)
            if (!b.TryGetValue(row, out var other) || other != reading) return false;
        return true;
    }

    // A new readings table comes in a new snapshot; one carried over by `with` is the same object.
    private static bool SameWordReadings(IReadOnlyDictionary<int, IReadOnlyList<LyricWord>> a,
                                         IReadOnlyDictionary<int, IReadOnlyList<LyricWord>> b) =>
        ReferenceEquals(a, b) || (a.Count == 0 && b.Count == 0);

    /// <summary>The scene's reading placement as the romanizer names it.</summary>
    protected RomanizationDisplay ReadingDisplay => SceneShown?.Style.Readings switch
    {
        ReadingPlacement.Below => RomanizationDisplay.Below,
        ReadingPlacement.Instead => RomanizationDisplay.Replace,
        _ => RomanizationDisplay.Off,
    };

    /// <summary>
    /// How line <paramref name="row"/> is set with its word-by-word readings (<see cref="SceneSnapshot.WordReadings"/>):
    /// the words shown (the readings, with "Instead"), their glue, each run's reading and a reading of the whole line.
    /// Null when the scene has none for the line (then <see cref="ReadingOf"/>'s per-line string is used).
    /// </summary>
    /// <param name="glue">How the line's own words run together, when the layout parts them more finely than the
    /// sheet does (the constellations' fragments); the sheet's glue otherwise.</param>
    protected LineReadingSet? WordReadingsOf(int row, IReadOnlyList<bool>? glue = null)
    {
        if (WordReadingList(row) is not { } readings) return null;
        var sheet = Sheet!;
        return LineReadings.For(sheet.Lines[row], readings, ReadingDisplay, glue ?? sheet.Glue[row]);
    }

    /// <summary>Line <paramref name="row"/>'s word-by-word readings as the scene has them (one per word with "Below",
    /// or the words to show "Instead"), or null when readings are off or the scene has none for the line.</summary>
    protected IReadOnlyList<LyricWord>? WordReadingList(int row)
    {
        if (SceneShown is not { } scene || Sheet is not { } sheet || row < 0 || row >= sheet.Count) return null;
        if (ReadingDisplay == RomanizationDisplay.Off || !scene.WordReadings.TryGetValue(row, out var readings) || readings.Count == 0)
            return null;
        return readings;
    }

    /// <summary>New synced lyrics (or readings, size, style): a composition prepares what it sets per song.</summary>
    protected virtual void OnLyrics(IReadOnlyList<LyricLine> lines, SceneSnapshot scene) { }

    // ---- Geometry ------------------------------------------------------------------------------------------------

    protected double BaseSize => Metrics.BaseSize;
    protected SizeD Stage => Metrics.Stage;
    /// <summary>The stage's middle: the surface's, moved clear of the floating window's title row when it has one.</summary>
    protected Vector2 StageCentre => new(SurfaceSize.X / 2, (float)(SurfaceSize.Y / 2 + Metrics.CentreShift));

    private LyricPhraseRuns? _phraseRuns;
    private LyricSheet? _phraseRunsSheet;
    private StageCarry?[] _carries = [];
    private bool[] _carryKnown = [];
    private LyricSheet? _carriesSheet;
    private bool _carriesReduced;
    private Func<int, double?>? _heldUntilOf;

    /// <summary>The phrase runs of the sheet on screen (worked out once per song from the lyrics alone).</summary>
    private LyricPhraseRuns? PhraseRuns()
    {
        if (Sheet is not { } sheet) return null;
        if (!ReferenceEquals(sheet, _phraseRunsSheet))
        {
            _phraseRunsSheet = sheet;
            _phraseRuns = new LyricPhraseRuns(sheet.Lines);
        }
        return _phraseRuns;
    }

    /// <summary>
    /// What line <paramref name="row"/>'s stage carries over from the line before and on into the line after, inside its
    /// phrase run (the Mac's ddb1a3c5); null under Reduce Motion, which fades every line in and out on its own. Every line
    /// of a sheet shares this layer's layout. Kept per sheet, so a frame allocates nothing.
    /// </summary>
    protected StageCarry? CarryOf(int row)
    {
        if (ReduceMotion || Sheet is not { } sheet || row < 0 || row >= sheet.Lines.Count) return null;
        if (!ReferenceEquals(sheet, _carriesSheet) || _carriesReduced != ReduceMotion || _carries.Length != sheet.Lines.Count)
        {
            _carriesSheet = sheet;
            _carriesReduced = ReduceMotion;
            _carries = new StageCarry?[sheet.Lines.Count];
            _carryKnown = new bool[sheet.Lines.Count];
        }
        if (!_carryKnown[row])
        {
            var count = sheet.Lines.Count;
            _carries[row] = PhraseRuns() is { } runs ? StageCarry.Make(row, runs, sheet.Lines, other => other >= 0 && other < count) : null;
            _carryKnown[row] = true;
        }
        return _carries[row];
    }

    /// <summary>When a carrying stage layout holds line <paramref name="row"/> until (its hand-over has played), or null.</summary>
    protected double? HeldUntilOf(int row) =>
        Rules.FillsStage && Kind.CarriesStage() ? StageCarryMotion.HeldUntil(CarryOf(row), Kind) : null;

    /// <summary>
    /// The seed of the phrase run line <paramref name="row"/> is in (LyricPhraseRuns, worked out once per song from the
    /// lyrics alone), or null when it is in none.
    /// </summary>
    protected long? RunSeed(int row)
    {
        return PhraseRuns()?[row]?.Seed;
    }

    /// <summary>A floating window's see-through margin round its box, in pixels (0 elsewhere).</summary>
    protected float BoxInset => (float)Math.Max(0, SceneShown?.Style.FloatingInset ?? 0);

    /// <summary>The surface less that margin: the floating window's box, or the whole surface elsewhere.</summary>
    protected Vector2 BoxSize => new(Math.Max(1, SurfaceSize.X - 2 * BoxInset), Math.Max(1, SurfaceSize.Y - 2 * BoxInset));
    protected Vector2 StageOrigin => new((float)((SurfaceSize.X - Stage.Width) / 2), (float)((SurfaceSize.Y - Stage.Height) / 2 + Metrics.CentreShift));
    protected float Points(double points) => (float)(points * Scale);
    /// <summary>The line's reading, when readings are shown.</summary>
    protected string? ReadingOf(int row)
    {
        if (SceneShown is not { } scene || scene.Style.Readings == ReadingPlacement.Off) return null;
        return scene.Readings.TryGetValue(row, out var reading) && !string.IsNullOrWhiteSpace(reading) ? reading.Trim() : null;
    }

    // ---- The synced stage ------------------------------------------------------------------------------------------

    private struct DrawnLine
    {
        public int Row;
        public bool Outgoing;
        public bool Previewing;
        public double Yield;
        public double PreviewSince;
        public double Opacity;
        public double? Held;
        public bool HeldCross;
    }

    private void DrawSynced(ID2D1DeviceContext dc, double time, double wall)
    {
        var sheet = Sheet!;
        var lines = sheet.Lines;
        var active = sheet.Index.LineAt(time);
        var index = Math.Clamp(active ?? 0, 0, lines.Count - 1);
        var gap = VocalGaps.Find(sheet.VocalWindows, time, SceneShown?.Duration is double length && length > 0 ? length : double.NaN);
        var lyricOpacity = 1 - (gap?.Presence(time) ?? 0);
        _lyricOpacity = lyricOpacity;
        BeginEdgeSlots(time);
        var count = 0;
        // Three back: after two very short lines the one before them can still be leaving.
        for (var row = index - 3; row < index; row++)
        {
            // A carrying stage layout holds a line on the stage until its hand-over to the next has played.
            if (!LineFlow.IsLeaving(row, index, lines, time, Rules, LeavingSpan, _heldUntilOf ??= HeldUntilOf)) continue;
            var held = Rolls(row) ? null : LineFlow.HeldShift(row, lines, time);
            if (Rules.FillsStage) held = null;
            var leaving = new DrawnLine
            {
                Row = row, Outgoing = true, Yield = LineFlow.CarriedYield(row, sheet, time, Rules), Opacity = lyricOpacity,
                Held = held, PreviewSince = double.NegativeInfinity,
            };
            if (ReduceMotion && held is { } shift)
            {
                // Reduce Motion: a held line does not travel aside; it fades out where it was as it fades in where it
                // goes (the Mac's earlierLine).
                if (shift > 0 && shift < 1)
                {
                    _drawn[count++] = leaving with { Held = 0, Opacity = lyricOpacity * (1 - shift) };
                    _drawn[count++] = leaving with { Held = 1, Opacity = lyricOpacity * shift };
                    continue;
                }
                leaving.Held = shift >= 1 ? 1 : 0;
            }
            _drawn[count++] = leaving;
        }
        int? next = active is not null ? LineFlow.NextLinePreview(index, sheet, time, Rules) : null;
        // A carrying stage brings the next line in itself, by its hand-over: a preview of it would sit where the hand-over
        // then draws it again.
        if (next is { } carried && Rules.FillsStage && Kind.CarriesStage() && CarryOf(carried)?.Incoming is not null) next = null;
        var since = sheet.PreviewSince[index];
        _drawn[count++] = new DrawnLine
        {
            Row = index, Yield = next is { } n ? LineFlow.PreviewLevel(lines[n], time, since, Options.PreviewLead) : 0,
            Opacity = lyricOpacity, PreviewSince = double.NegativeInfinity,
        };
        if (next is { } preview)
            _drawn[count++] = new DrawnLine { Row = preview, Previewing = true, PreviewSince = since, Opacity = 1 };

        // Held duet lines rise clear of the lines in the middle, by their measured, fitted size.
        // Spreading setup, the lines are measured only then: a line not drawn yet (a new song's first, before it is
        // sung) is set when it is due, not on the song's first frame.
        // A line with its translation under it keeps its foot clear of a kept title card, rising only as far as it needs to.
        var anyHeld = false;
        var footed = false;
        for (var k = 0; k < count; k++)
        {
            anyHeld |= _drawn[k].Held is > 0;
            footed |= !Rules.FillsStage && LineFootOf(_drawn[k].Row) > 0;
        }
        if (anyHeld || footed || !_spreads)
            for (var k = 0; k < count; k++) _stacked[k] = Stacked(_drawn[k], time);
        if (anyHeld || footed) LineStack.Offsets(_stacked.AsSpan(0, count), Stage.Height, BaseSize * 0.3, _offsets);
        else Array.Clear(_offsets);
        for (var k = 0; k < count; k++)
        {
            ref var line = ref _drawn[k];
            DrawLine(dc, line, time, _offsets[k]);
        }
        // The translations at the screen's edge, one per edge, the latest line's taking over.
        DrawEdgeSlots(dc);
        DrawCredits(dc, time);
        if (SceneShown?.Style.Interludes != false && gap is { } found && found.InterludeCue(time, Options.PreviewLead, DotsAudio(wall)) is { } cue) DrawCue(dc, cue, InterludeYield(time));
        // The next line is set a little ahead of time, not on the frame it first appears: laid out now, within the
        // pass's allowance, and baked a slice at a time over the next frames. The next line is the first one with words
        // after the one being sung (before anything is sung, the song's first). Setting each line whole, as before, it
        // is the line after the one being sung.
        var upcoming = active is null && _spreads ? index : index + 1;
        while (_spreads && upcoming < lines.Count && lines[upcoming].Words.Count == 0 && upcoming < index + 4) upcoming++;
        if (upcoming < lines.Count && lines[upcoming].Words.Count > 0 && !Rolls(upcoming)
            && time > lines[upcoming].Start - 1.5 && !_plans.ContainsKey(upcoming) && !_phrases.ContainsKey(upcoming)
            && !StagePrepared(upcoming) && BeginAhead())
        {
            _laidOutAhead = true;
            if (Rules.FillsStage) { PrepareStage(upcoming); return; }
            _ = lines[upcoming].WordTimed ? Plan(upcoming) : Phrase(upcoming);
        }
    }

    /// <summary>
    /// Opens this frame's work ahead of time when the pass has allowance left (shared by every surface through
    /// <see cref="AheadWork"/>); true while it lasts. Without one (offscreen: previews, lyric cards, tests) work ahead of
    /// time is always allowed, as <see cref="FrameContext.AheadWork"/> says: no clock decides how much a frame does, so
    /// what an offscreen frame leaves for the next never depends on how busy the machine is. (It used to take a frame's
    /// own 2.5 ms of real time, so how much setup was left pending, and with it the state that frames and allocation
    /// counts were compared from, changed with the machine's load.)
    /// </summary>
    private bool BeginAhead()
    {
        if (_aheadWork is null)
        {
            _aheadOpen = true;
            _aheadDeadline = long.MaxValue;
            return true;
        }
        var now = System.Diagnostics.Stopwatch.GetTimestamp();
        if (_aheadOpen) return now < _aheadDeadline;
        var remaining = _aheadWork.Open();
        if (remaining <= 0) return false;
        _aheadOpen = true;
        _aheadStart = now;
        _aheadDeadline = now + remaining;
        return true;
    }

    /// <summary>Counts this frame's work ahead of time against the pass.</summary>
    private void EndAhead()
    {
        if (!_aheadOpen) return;
        _aheadOpen = false;
        _aheadWork?.Spend(System.Diagnostics.Stopwatch.GetTimestamp() - _aheadStart);
    }

    private StackedLine Stacked(in DrawnLine line, double time)
    {
        // A stage layout sets every line in the middle of the stage; it never stacks a held line.
        if (Rules.FillsStage) return default;
        var lines = Sheet!.Lines;
        var row = line.Row;
        if (row < 0 || row >= lines.Count || lines[row].Words.Count == 0 || Rolls(row)) return default;
        // Spreading setup, a line not drawn yet (it starts later and is not a preview) is not set for the stack either.
        if (_spreads && !line.Previewing && !(time >= lines[row].Start)) return default;
        var plan = lines[row].WordTimed ? Plan(row) : Phrase(row);
        if (plan is null) return default;
        var pose = new LyricPhraseTiming(lines[row], LineFlow.HandOver(row, lines, Rules), time);
        return new StackedLine(plan.Content, true, FitFor(row), line.Previewing ? null : pose.Progress * (1 - pose.Exit), line.Held,
                               LineFootOf(row));
    }

    protected bool Rolls(int row) => Sheet is { } sheet && Rules.Rolls(sheet.Lines, row);

    /// <summary>
    /// How line <paramref name="row"/> is fitted to the stage: a line with its translation under it is kept short enough
    /// for its foot to stay clear of a kept title card (<see cref="LineFootOf"/>; the stack lifts it).
    /// </summary>
    private LineFit FitFor(int row)
    {
        if (Rolls(row)) return new LineFit(Stage, 1, 1);
        var available = Kind.HasConnections() ? ConstellationLayout.FitArea(Stage) : Stage;
        var foot = LineFootOf(row);
        if (foot > 0) available = available with { Height = Math.Min(available.Height, Stage.Height - foot) };
        return new LineFit(available, Metrics.UserScale, 0.75);
    }

    /// <summary>The composition a backing group animates in: the lead's when it sets words loose or links them, else Scattered.</summary>
    internal static CompositionKind BackingKind(CompositionKind lead) => lead is CompositionKind.Scattered or CompositionKind.Constellation
        or CompositionKind.ConstellationEditorial or CompositionKind.Echo or CompositionKind.Editorial ? lead : CompositionKind.Scattered;

    /// <summary>
    /// The composition a backing group (or a credit) animates in: the one chosen under "Backing vocals animate like", else
    /// <see cref="BackingKind(CompositionKind)"/> (the Mac's <c>BackingVocals.style(forLead:chosen:)</c>).
    /// </summary>
    internal static CompositionKind BackingKind(CompositionKind lead, string? chosen) => chosen switch
    {
        "scattered" => CompositionKind.Scattered,
        "constellation" => CompositionKind.Constellation,
        "constellationEditorial" => CompositionKind.ConstellationEditorial,
        "echo" => CompositionKind.Echo,
        "editorial" => CompositionKind.Editorial,
        _ => BackingKind(lead),
    };

    /// <summary>
    /// How much of Editorial's typography a line gets: "Editorial amount" with "Add Editorial typography" on, else all of it
    /// where the composition has it of its own (<paramref name="own"/>) and none elsewhere (the Mac's
    /// <c>ScatteredTypography.metrics</c>).
    /// </summary>
    protected double EditorialAmountFor(bool own) =>
        StyleShown.EditorialTypography ? (double.IsFinite(StyleShown.EditorialAmount) ? Math.Clamp(StyleShown.EditorialAmount, 0, 1) : 1) : own ? 1 : 0;

    /// <summary>The composition this scene's backing groups animate in, for lead <paramref name="lead"/>.</summary>
    protected CompositionKind BackingFor(CompositionKind lead) => BackingKind(lead, StyleShown.BackingStyle);

    private void DrawLine(ID2D1DeviceContext dc, in DrawnLine drawn, double time, double offset)
    {
        var lines = Sheet!.Lines;
        var row = drawn.Row;
        if (row < 0 || row >= lines.Count) return;
        var line = lines[row];
        if (line.Words.Count == 0 || !(drawn.Previewing || time >= line.Start)) return;
        // Inside a run a carrying stage carries on from the line before and into the line after; a preview is drawn on its own.
        var carry = drawn.Previewing || !Rules.FillsStage || !Kind.CarriesStage() ? null : CarryOf(row);
        var held = carry is null ? null : StageCarryMotion.HeldUntil(carry, Kind);
        // A stage layout's held line clears the stage for the next (the Mac's leavesBy:, never for a preview).
        var leavesBy = drawn.Previewing ? null : LineFlow.StageClearance(row, lines, Rules.FillsStage, held);
        var pose = new LyricPhraseTiming(line, LineFlow.HandOver(row, lines, Rules), time, held, leavesBy);
        var rolls = Rolls(row);
        var handsOffPreview = line.WordTimed && !drawn.Outgoing && Options.RevealsWords && Options.PreviewsNextWord;
        // A carrying layout's own hand-over is the line's entrance: the line does not also fade in.
        var carriedIn = carry?.Incoming is not null;
        var stagePresence = drawn.Previewing ? 1
            : rolls ? LineFlow.RollingPresence(Rolls(row + 1), drawn.Outgoing, pose.Exit)
            : line.WordTimed ? (handsOffPreview || carriedIn ? 1 : pose.Progress)
            : pose.Presence;
        if (!(stagePresence > 0.001)) return;
        var handoff = LineFlow.TimingHandoffPresence(row, lines, time);
        var opacity = drawn.Opacity * handoff;
        if (!(opacity > 0.001)) return;
        if (rolls)
        {
            DrawRolling(dc, row, time, stagePresence * opacity);
            DrawRollingTranslation(dc, row, pose.Progress * (1 - pose.Exit) * opacity);
            return;
        }
        if (Rules.FillsStage)
        {
            // A stage layout draws nothing for a preview (the Mac's firstRunOnly is a clear stage).
            if (!drawn.Previewing)
            {
                DrawStage(dc, row, time, pose, stagePresence, opacity, drawn.Yield, carry, held);
                OfferEdgeTranslation(row, pose.Progress * (1 - pose.Exit) * HandoverFade(carry, time) * handoff * _lyricOpacity);
            }
            return;
        }
        var heldScale = 1 - LineStack.HeldShrink * Math.Min(1, drawn.Held ?? 0);
        if (line.WordTimed)
        {
            var plan = Plan(row);
            if (plan is null) return;
            var exitStart = drawn.Previewing ? double.PositiveInfinity : LineFlow.StageExitStart(line, pose);
            // Reduce Motion: the line fades; it does not slide or swell.
            var still = ReduceMotion;
            var swell = still ? 1 : 0.965 + 0.035 * pose.Arrival - 0.012 * pose.Exit;
            var makesWay = drawn.Outgoing ? LineFlow.IncomingArrival(row, lines, time, Rules) : 0;
            var slide = still ? 0 : ((1 - pose.Arrival) * 0.20 - pose.Exit * 0.10 - 0.30 * makesWay) * BaseSize;
            var content = ContentToDevice(plan, offset, heldScale);
            // Echo quiets its repeats on the side the line's translation sits at (the Mac's 6370deb).
            _echoTranslationEdge = TranslationPlace.AtEdge() && ShowsTranslation(row) ? TranslationPlace : null;
            try
            {
                DrawBacking(dc, plan, time, opacity, row, exitStart);
                DrawWordTimed(dc, plan, time, exitStart, drawn.PreviewSince, content, plan.Fit * heldScale,
                              stagePresence * opacity, swell, slide, stagePresence * (1 - pose.Exit));
            }
            finally
            {
                _echoTranslationEdge = null;
            }
            DrawLineReading(dc, plan, content, plan.Fit * heldScale, pose.Progress * (1 - pose.Exit) * opacity);
            if (!drawn.Previewing) OfferEdgeTranslation(row, pose.Progress * (1 - pose.Exit) * handoff * _lyricOpacity);
        }
        else
        {
            var plan = Phrase(row);
            if (plan is null) return;
            var heldPreview = !drawn.Previewing && row > 0 && time - line.Start < 1
                && LineFlow.NextLinePreview(row - 1, Sheet!, Math.BitDecrement(line.Start), Rules) == row;
            DrawPhrase(dc, plan, line, row, time, pose, drawn, heldPreview, offset, heldScale, opacity);
            if (!drawn.Previewing) OfferEdgeTranslation(row, pose.Progress * (1 - pose.Exit) * handoff * _lyricOpacity);
        }
    }

    /// <summary>The rolling stage for line <paramref name="row"/> (Spoken).</summary>
    protected virtual void DrawRolling(ID2D1DeviceContext dc, int row, double time, double presence) { }

    /// <summary>
    /// A stage layout's line <paramref name="row"/> (Hinge, Broadside, Portal, Mosaic, Torque, Fable): the line's
    /// presence, the hand-over opacity and how far it yields to the next line's preview.
    /// </summary>
    /// <param name="carry">What the line's stage carries over from the line before and into the line after (null on its own).</param>
    /// <param name="heldUntil">When a carrying line is held until (already in <paramref name="pose"/>).</param>
    protected virtual void DrawStage(ID2D1DeviceContext dc, int row, double time, in LyricPhraseTiming pose, double presence,
                                     double opacity, double yield, StageCarry? carry = null, double? heldUntil = null) { }

    /// <summary>
    /// Text beside a carrying stage (a translation, a whole-line reading) leaves as the hand-over to the next line starts,
    /// so it never sits over the next line's (the Mac's e6959bca); 1 otherwise.
    /// </summary>
    protected double HandoverFade(StageCarry? carry, double time) =>
        StageCarryMotion.HandoverStart(carry, Kind) is { } start ? 1 - LyricMotion.Settle(time - start, LyricPhraseTiming.ExitDuration) : 1;

    /// <summary>Sets a stage layout's line ahead of time (laid out and baked), not on the frame it first appears.</summary>
    protected virtual void PrepareStage(int row) { }

    /// <summary>True when a stage layout has already set <paramref name="row"/> (its own cache, not the plans).</summary>
    protected virtual bool StagePrepared(int row) => false;

    /// <summary>How long a line takes to leave once its exit has begun (Hinge folds for longer).</summary>
    protected virtual double LeavingSpan => LyricPhraseTiming.ExitSpan;

    /// <summary>Maps a plan's content (top-left origin, layout pixels) onto the stage, fitted and placed.</summary>
    private Matrix3x2 ContentToDevice(LinePlan plan, double offset, double heldScale) =>
        Matrix3x2.CreateTranslation(-(float)(plan.Content.Width / 2), -(float)(plan.Content.Height / 2))
        * Matrix3x2.CreateScale((float)(plan.Fit * heldScale))
        * Matrix3x2.CreateTranslation(StageCentre.X, StageCentre.Y + (float)offset);

    // ---- Word-timed lines (Editorial's typography) ------------------------------------------------------------------

    /// <summary>The plan for a word-timed line, set when first needed.</summary>
    protected LinePlan? Plan(int row)
    {
        if (_plans.TryGetValue(row, out var found)) { found.LastUsed = Frame; return found; }
        Meter.Enter();
        try
        {
            var plan = SetPlan(row);
            plan.LastUsed = Frame;
            _plans[row] = plan;
            return plan;
        }
        finally
        {
            Meter.Exit();
        }
    }

    private LinePlan SetPlan(int row)
    {
        var line = Sheet!.Lines[row];
        IReadOnlyList<bool> lineGlue = Sheet.Glue[row];
        var connections = Kind.HasConnections() && line.WordTimed;
        // Scattered and Echo part only a long unspaced run, into words (LyricRuns.LongRun): whole, most of a Japanese or
        // Chinese line was one block that shrank to fit the stage (the Mac's GlueParting.longRuns, Test Build 149).
        var longRuns = Kind.PartsLongRuns();
        var written = lineGlue;
        // A constellation is a web of fragments: an unspaced line is parted into its phrases, or it is one fragment
        // with nothing to link. It is parted before its readings are paired with its runs, so each fragment reads its
        // own words.
        if (connections) lineGlue = LyricRuns.SplittingWords(line.Words, lineGlue, Breaker);
        else if (longRuns) lineGlue = LyricRuns.SplittingWords(line.Words, lineGlue, Breaker, LyricRuns.Parting.Words, LyricRuns.LongRun);
        // With word-by-word readings "Instead", the readings are set in the words' place.
        var set = WordReadingsOf(row, lineGlue);
        var glue = set?.Glue ?? lineGlue;
        if (set is { Replaced: true }) written = glue;
        if (connections && set is { Replaced: true }) glue = LyricRuns.SplittingWords(set.Words, glue, Breaker);
        else if (longRuns && set is { Replaced: true })
            glue = LyricRuns.SplittingWords(set.Words, glue, Breaker, LyricRuns.Parting.Words, LyricRuns.LongRun);
        IReadOnlyList<LyricWord> words = set?.Words ?? line.Words;
        // Echo's repeats are the line as written, its phrases spaced only where the line spaces them (the Mac's phraseGlue).
        _echoPhraseGlue = Kind == CompositionKind.Echo && longRuns && written.Count == glue.Count ? written : null;
        IReadOnlyList<bool> mainGlue = glue;
        var groups = Array.Empty<BackingGroup>() as IReadOnlyList<BackingGroup>;
        // "Backing vocals in the background" off: bracketed backing words stay in the line.
        if (line.WordTimed && StyleShown.BackingVocals)
        {
            var split = BackingVocals.Split(words, glue);
            if (split.Backing.Count > 0)
            {
                words = split.Main;
                mainGlue = split.MainGlue;
                groups = split.Backing;
                // After a backing split the repeats take the main words' glue, as the Mac's do.
                _echoPhraseGlue = null;
            }
        }
        var (runReadings, lineReading) = set is not null ? (set.RunReadings(words, mainGlue), set.LineReading) : Readings(row, words, mainGlue);
        // Each run's reading share by share, so it fills in as the run is sung.
        var runShares = set?.RunShares(words, mainGlue);
        // Dense web layouts set long lines smaller.
        var lineBase = connections ? BaseSize * ConstellationLayout.DensityScale(line.Words) : BaseSize;
        // "Cutout · Highlight": each sung word gets a tile, held until the line ends (see Decorate).
        // Word symbols and action words: this lyric line's own words only (not when its romanisation is shown instead).
        _accentLine = set is not { Replaced: true };
        try
        {
            return BuildPlan(words, mainGlue, lineBase, row, line.Start, wordTimed: true, editorial: Kind.HasEditorialTypography(),
                             runReadings, lineReading, FitFor(row), Stage.Width, groups, row, kind: Kind, lineEnd: line.End,
                             runShares: runShares, translation: LineTranslationOf(row));
        }
        finally
        {
            _accentLine = false;
            _echoPhraseGlue = null;
        }
    }

    /// <summary>True while a lead lyric line is set (credits, backing groups and romanised lines never take accents).</summary>
    private bool _accentLine;

    /// <summary>While an Echo line is set: its glue as written, for the repeats behind it, when its runs were parted
    /// further (a long unspaced run). Null otherwise.</summary>
    private IReadOnlyList<bool>? _echoPhraseGlue;

    /// <summary>A line's reading, split over its runs when it has one part per run, otherwise for the whole line.</summary>
    private (string?[]? Runs, string? Line) Readings(int row, IReadOnlyList<LyricWord> words, IReadOnlyList<bool> glue)
    {
        if (ReadingOf(row) is not { } reading) return (null, null);
        // A reading that reads just like the lyric is not drawn twice.
        if (!LyricReadingPairs.IsDistinct(reading, string.Concat(words.Select(word => word.Text)))) return (null, null);
        var (visible, visibleGlue) = LyricRuns.Visible(words, glue);
        var ranges = LyricRuns.Ranges(visibleGlue, visible.Count);
        _readingParts = reading.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        if (ranges.Count > 1 && _readingParts.Length == ranges.Count)
        {
            var result = new string?[ranges.Count];
            for (var r = 0; r < ranges.Count; r++)
            {
                var (start, end) = ranges[r];
                var label = string.Concat(visible.Skip(start).Take(end - start).Select(word => word.Text));
                result[r] = LyricReadingPairs.IsDistinct(_readingParts[r], label) ? _readingParts[r] : null;
            }
            return (result, null);
        }
        if (ranges.Count == 1) return (new string?[] { reading }, null);
        return (null, reading);
    }

    /// <param name="inkTime">The song time whose drift the line's colours take (its start).</param>
    /// <param name="kind">The composition the line is set in (the layer's own by default): its typography, entrances, links and echo.</param>
    /// <param name="lineEnd">The line's end, where highlight tiles release.</param>
    protected LinePlan BuildPlan(IReadOnlyList<LyricWord> words, IReadOnlyList<bool> glue, double baseSize, int lineIndex,
                                 double inkTime, bool wordTimed, bool editorial, string?[]? runReadings, string? lineReading,
                                 LineFit fit, double maxWidth, IReadOnlyList<BackingGroup>? groups = null, int backingSeed = 0,
                                 bool heavy = false, CompositionKind? kind = null, double lineEnd = double.NaN,
                                 IReadOnlyList<ReadingShares?>? runShares = null, string? translation = null)
    {
        Meter.Enter();
        try
        {
            return SetLine(words, glue, baseSize, lineIndex, inkTime, wordTimed, editorial, runReadings, lineReading, fit, maxWidth,
                           groups, backingSeed, heavy, kind, lineEnd, runShares, translation);
        }
        finally
        {
            Meter.Exit();
        }
    }

    private LinePlan SetLine(IReadOnlyList<LyricWord> words, IReadOnlyList<bool> glue, double baseSize, int lineIndex,
                             double inkTime, bool wordTimed, bool editorial, string?[]? runReadings, string? lineReading,
                             LineFit fit, double maxWidth, IReadOnlyList<BackingGroup>? groups, int backingSeed,
                             bool heavy, CompositionKind? kind, double lineEnd, IReadOnlyList<ReadingShares?>? runShares,
                             string? translation)
    {
        var ink = InkAt(inkTime);
        // Dark lyrics bake their shadows as a light halo.
        Kit!.Dark = (float)ink.Dark;
        var planKind = kind ?? Kind;
        var editorialAmount = EditorialAmountFor(editorial);
        var spec = new PlanSpec(
            BaseSize: baseSize, MinimumSize: 11 * Scale, LineIndex: lineIndex, WordTimed: wordTimed, Editorial: editorialAmount > 0,
            Heavy: heavy, MaxWidth: maxWidth, Fit: fit,
            RasterBoost: wordTimed ? 1.12 : 1.0,
            Shadow: wordTimed ? new ShadowSpec(0.52f, Points(7) * 0.5f, Points(2)) : new ShadowSpec(0.32f, Points(8) * 0.5f, Points(2)),
            Colour: TextColour, ReadingColour: LyricInks.Vector(ink.Base.Reading), LineReadingSize: baseSize * 0.38,
            LineReadingWidth: Stage.Width * 0.8, LineReadingShadow: new ShadowSpec(0.3f, Points(6) * 0.5f, Points(2)), Ink: ink,
            Kind: FlowKind(planKind), Spread: StyleShown.ConstellationSpread, EditorialAmount: editorialAmount,
            RandomFonts: StyleShown.RandomFonts,
            TranslationSize: BaseSize * LineTranslations.Share * Metrics.UserScale,
            TranslationAbove: TranslationPlace == TranslationPlacement.Above,
            FillStage: Stage,
            // Word symbols and action words: lead lyric lines only, never a romanisation shown instead of the words.
            Symbols: _accentLine && StyleShown.WordSymbols,
            Actions: _accentLine && StyleShown.ActionWords,
            WordLists: StyleShown.WordLists,
            GentleActions: _accentLine && StyleShown.ActionWords && GentleRow(lineIndex));
        var plan = LinePlans.Build(Kit!, words, glue, spec, runReadings, lineReading, runShares, translation);
        var phraseGlue = _echoPhraseGlue is { } written && written.Count == glue.Count ? written : null;
        _echoPhraseGlue = null;
        Decorate(plan, planKind, words, glue, lineEnd, lineIndex, baseSize, Stage, ink, phraseGlue);
        // Echo: every line of a phrase run drifts its repeats on the run's path (the Mac's ddb1a3c5).
        if (plan.Echo is { } echoPlan) echoPlan.DriftSeed = RunSeed(lineIndex);
        if (groups is { Count: > 0 })
        {
            var box = BackingVocalLayout.Box(Stage);
            var backingKind = BackingFor(planKind);
            var backing = new BackingPlan[groups.Count];
            for (var g = 0; g < groups.Count; g++)
            {
                var group = groups[g];
                var sub = LinePlans.Build(Kit!, group.Words, group.Glue, spec with
                {
                    BaseSize = baseSize * 0.5, LineIndex = backingSeed + group.Id,
                    Editorial = EditorialAmountFor(backingKind.HasEditorialTypography()) > 0,
                    EditorialAmount = EditorialAmountFor(backingKind.HasEditorialTypography()), Heavy = false,
                    MaxWidth = box.Width, Fit = new LineFit(box, 1, 1), Kind = FlowKind(backingKind), FillStage = null,
                    Symbols = false, Actions = false,
                }, null, null);
                Decorate(sub, backingKind, group.Words, group.Glue, double.NaN, backingSeed + group.Id, baseSize * 0.5, box, ink);
                backing[g] = new BackingPlan(group, sub);
            }
            plan.Backing = backing;
        }
        return plan;
    }

    /// <summary>
    /// The flow layout a line is set in: its own for the flow layouts, else Editorial's typography (backing vocals and
    /// credits under the rolling and stage layouts, which set no whole lines of their own).
    /// </summary>
    internal static CompositionKind FlowKind(CompositionKind kind) => kind is CompositionKind.Scattered
        or CompositionKind.Constellation or CompositionKind.ConstellationEditorial or CompositionKind.Echo
        ? kind : CompositionKind.Editorial;

    /// <summary>
    /// What a plan needs beyond its words, worked out once: each run's entrance (a mix picks per run), the highlight
    /// tiles' words, the constellation's links and Echo's phrase.
    /// </summary>
    /// <param name="phraseGlue">Echo: the glue its repeats are set by, when the runs were parted further than the line
    /// itself parts them; null repeats the line by <paramref name="glue"/>.</param>
    private void Decorate(LinePlan plan, CompositionKind kind, IReadOnlyList<LyricWord> words, IReadOnlyList<bool> glue,
                          double lineEnd, int seed, double baseSize, SizeD stage, LyricInk ink, IReadOnlyList<bool>? phraseGlue = null)
    {
        var typography = plan.Typography;
        var runs = typography.Runs;
        var n = runs.Count;
        plan.Chosen = new WordArrival[n];
        plan.Motions = new WordArrival[n];
        plan.HeldX = new double[n];
        plan.HeldY = new double[n];
        // Every flow layout but Echo lands its words without overshoot.
        plan.Settles = FlowKind(kind) != CompositionKind.Echo;
        var highlights = false;
        for (var r = 0; r < n; r++)
        {
            var chosen = Choice.For(kind, runs[r].Seed);
            plan.Chosen[r] = chosen;
            plan.Motions[r] = chosen.Motion(kind);
            highlights |= chosen.HighlightsSungWords();
            // A held word swells: glyph by glyph where the script allows it (each about its own foot, so the word
            // hardly widens), else the whole shaped word (joined scripts).
            if (ScriptDirection.AllowsGlyphMotion(runs[r].Label))
            {
                plan.HeldY[r] = 0.05;
                plan.HeldX[r] = 0.05 / Math.Max(1, new System.Globalization.StringInfo(runs[r].Label).LengthInTextElements);
            }
            else
            {
                plan.HeldX[r] = plan.HeldY[r] = 0.07;
            }
        }
        if (!typography.WordTimed || n == 0) return;
        var (visible, _) = LyricRuns.Visible(words, glue);
        if (highlights)
        {
            var release = LyricHighlightTiming.LineEnd(double.IsFinite(lineEnd) ? lineEnd : null, visible);
            plan.Release = release;
            plan.Segments = HighlightSegment.Of(typography, words, glue, Breaker, release);
        }
        if (kind.HasConnections() && n >= 2 && n <= ConstellationGeometry.MaxWords)
        {
            // Each run's box is its fixed slot less its inset, where the slot sits on the wave: it never changes as
            // words enter, light and swell.
            for (var r = 0; r < n; r++)
            {
                var unit = plan.Runs[r];
                var metrics = runs[r].Metrics;
                var envelope = ConstellationGeometry.WordEnvelope(unit.Unit.Width, unit.Unit.Height, 1, Math.Abs(metrics.Rotation) + 0.5);
                _linkBoxes[r] = new Box(unit.Centre.X - envelope.Width / 2, unit.Centre.Y + metrics.WaveOffset - envelope.Height / 2,
                                        envelope.Width, envelope.Height);
            }
            var count = ConstellationGeometry.BuildConnections(_linkBoxes.AsSpan(0, n), new Box(0, 0, plan.Block.Width, plan.Block.Height),
                                                               ConstellationLayout.LinkClearance * Scale, _linkScratch);
            plan.Links = _linkScratch.AsSpan(0, count).ToArray();
        }
        if (kind == CompositionKind.Echo)
        {
            var text = LyricRuns.Text(words, phraseGlue ?? glue);
            if (string.IsNullOrWhiteSpace(text)) return;
            var rightToLeft = ScriptDirection.LineIsRightToLeft(visible.Select(word => word.Text));
            var largest = 0.0;
            foreach (var ghost in EchoBackdrop.Repeats) largest = Math.Max(largest, ghost.SizeShare);
            using var layout = Kit!.Layout(text, Face.Regular, (float)(baseSize * largest), TextKit.LocaleFor(text), rightToLeft);
            // The repeats take the ink's colour at the middle of the line.
            var tint = LyricInks.Vector(ink.Sample(0.5, EchoBackdrop.Magnitude(seed)).Rest);
            var raster = (float)Math.Clamp(plan.Fit, 0.2, 2);
            plan.Echo = new EchoPlan(Kit.Bake(layout, tint, raster, ShadowSpec.None), largest, rightToLeft)
            {
                BaseSize = baseSize, Stage = stage, Seed = seed,
            };
        }
    }

    /// <summary>
    /// A word-timed line set as Editorial sets it: each run lit, swelled, floated and revealed by its own timing; the
    /// whole block eased in (swell and slide), placed by <paramref name="content"/>. Echo's repeats and a
    /// constellation's links are drawn behind the words.
    /// </summary>
    /// <param name="echoPresence">How present Echo's repeats are (the line's presence less its exit).</param>
    protected void DrawWordTimed(ID2D1DeviceContext dc, LinePlan plan, double time, double exitStart, double previewSince,
                                 in Matrix3x2 content, double contentScale, double opacity, double swell, double slide,
                                 double echoPresence = 1)
    {
        // Its action word settles as the line leaves.
        var outer = ActionExit;
        ActionExit = exitStart;
        try
        {
            DrawWordTimedLine(dc, plan, time, exitStart, previewSince, content, contentScale, opacity, swell, slide, echoPresence);
        }
        finally
        {
            ActionExit = outer;
        }
    }

    private void DrawWordTimedLine(ID2D1DeviceContext dc, LinePlan plan, double time, double exitStart, double previewSince,
                                   in Matrix3x2 content, double contentScale, double opacity, double swell, double slide,
                                   double echoPresence)
    {
        var typography = plan.Typography;
        var tokens = typography.Tokens;
        if (tokens.Count == 0) return;
        int? next = null;
        for (var i = 0; i < tokens.Count; i++)
            if (tokens[i].Source.Start > time) { next = i; break; }
        var energy = OrganicMotion.VocalIntensity(plan.Words, time);
        var highlighted = plan.Segments is not null;
        var reduce = ReduceMotion;
        // How present the in, hold and out are (1: today's look, exactly).
        var presence = WordPresence.At(StyleShown.WordPresence);
        for (var i = 0; i < tokens.Count; i++)
        {
            var eligible = i > 0 ? tokens[i - 1].Source.Start : previewSince;
            // A highlighted word leaves with its line, carrying its tile (the Mac's 436adda): no hold past the exit.
            plan.TokenFrames[i] = EditorialTokenFrame.Make(tokens[i], next, time, energy, exitStart, reduce, eligible, Options);
        }
        var runs = typography.Runs;
        for (var r = 0; r < runs.Count; r++)
        {
            var run = runs[r];
            plan.RunFrames[r] = EditorialRunFrame.Make(run, plan.TokenFrames, Options.RevealsWords,
                                                       plan.TokenOpacities.AsSpan(run.TokenStart, run.TokenCount));
            plan.Order[r] = r;
        }
        // A word being sung sits above its neighbours.
        var order = plan.Order.AsSpan(0, runs.Count);
        var hot = 0;
        for (var r = 0; r < order.Length; r++)
            if (plan.RunFrames[r].Heat <= 0.05) order[hot++] = r;
        for (var r = 0; r < runs.Count; r++)
            if (plan.RunFrames[r].Heat > 0.05) order[hot++] = r;

        var origin = plan.BlockOrigin;
        var blockCentre = new Vector2((float)(origin.X + plan.Block.Width / 2), (float)(plan.Block.Height / 2));
        var block = Matrix3x2.CreateTranslation(-blockCentre) * Matrix3x2.CreateScale((float)swell)
            * Matrix3x2.CreateTranslation(blockCentre.X, blockCentre.Y + (float)slide) * content;
        if (plan.Echo is { } echo) DrawEcho(dc, plan, echo, time, blockCentre, block, contentScale * swell, opacity * echoPresence);
        if (plan.Links.Length > 0) DrawLinks(dc, plan, Matrix3x2.CreateTranslation((float)origin.X, (float)origin.Y) * block, opacity);
        foreach (var r in order)
        {
            var run = runs[r];
            var ink = plan.Runs[r];
            ref readonly var frame = ref plan.RunFrames[r];
            var size = run.Metrics.Size;
            var leave = frame.Leave;
            // Reduce Motion: the exit is a plain fade, with no drift, turn or blur (the Mac's WordFloat).
            var travel = reduce ? 0 : leave;
            var presentation = frame.Presentation;
            var visibility = presentation.Opacity * (1 - leave) * opacity;
            if (!(visibility > 0.002)) continue;
            var heat = Math.Min(1, frame.Heat);
            var motion = plan.Motions[r];
            // Words come in along the reading direction: from the right, or from the left in a right-to-left line.
            var direction = run.RightToLeft ? -1.0 : 1.0;
            // The calm layouts land without overshoot (their spring held at its rest); Echo keeps its small one.
            var arrival = plan.Settles ? Math.Min(1, presentation.Arrival) : presentation.Arrival;
            var transform = EntranceTransform.Make(presentation.Progress, arrival, motion, size, direction, reduce);
            if (!presence.IsToday && !reduce)
            {
                // Further in: the travel, turn and pop scale; a soft entrance (no travel of its own) gains a rise and a
                // grow of its own, so it arrives rather than only fading up.
                var soft = transform.OffsetX == 0 && transform.OffsetY == 0;
                var remaining = 1 - transform.Eased;
                var extra = presence.In - 1;
                transform = transform with
                {
                    OffsetX = transform.OffsetX * presence.In,
                    OffsetY = transform.OffsetY * presence.In + (soft ? remaining * size * 0.32 * extra : 0),
                    Turn = transform.Turn * presence.In,
                    Scale = (1 - (1 - transform.Scale) * presence.In) * (soft ? 1 - 0.12 * extra * remaining : 1),
                };
            }
            // Settled words hold still while they are read: the flow layouts no longer float idle words about.
            var drift = WordPose.Rest;
            var lateral = LyricMotion.Jitter(run.Seed, 12) * 0.10;
            // A word with a symbol swells about itself and by its own width, so the room kept for the symbol never
            // pushes it into the gap before it.
            var swellCap = EditorialRunFrame.CappedSwell(
                presence.IsToday ? EditorialRunFrame.Swell(frame.Heat, frame.Glow, frame.DriftScale, reduce)
                    : 1 + (EditorialRunFrame.Swell(frame.Heat, frame.Glow, frame.DriftScale, reduce) - 1) * presence.Hold, run.Inset.Width,
                ink.Symbol is null ? ink.Unit.Width : ink.Label.Box.X);
            // A held word's letters swell only with motion (the Mac's HeldGlyphRenderer takes no sustain under Reduce Motion).
            var holding = !reduce && run.Sustain > 0.02 ? run.Sustain * Easing.Smoothstep(frame.Fill) : 0;
            var floatScale = drift.Scale * (1 - 0.04 * travel * presence.Out);
            // An action word's motion (the Mac's lively pose, 16 Nov 2026), inside the word's slot so its anchor doesn't
            // drift: about the unit's centre, travel in ems. A spin's turn in depth is drawn in perspective below.
            var action = ink.Action is { } act
                ? ActionPose(new RunAccent(null, act, ink.Gentle) { Share = ink.ActionShare }, tokens[run.TokenStart].Source.Start,
                             tokens[run.TokenStart + Math.Max(0, run.TokenCount - 1)].Source.End, time)
                : LivelyPose.Identity;
            var lively = action.IsIdentity ? Matrix4x4.Identity : LivelyWord.Transform(action, size, Vector2.Zero, ink.Unit);
            var turning = !Homography.IsAffine(lively);
            // Sung sweep: the word rises a little as it is sung, and stays up (drawn only: its slot never moves).
            var lift = SungLift(tokens[run.TokenStart].Source.Start, tokens[run.TokenStart + Math.Max(0, run.TokenCount - 1)].Source.End, time) * size;
            var restLocal =
                Matrix3x2.CreateRotation(Radians(run.Metrics.Rotation))
                * (ink.Symbol is null ? Matrix3x2.CreateScale((float)swellCap)
                    : Matrix3x2.CreateScale((float)swellCap, new Vector2(ink.LabelOffset.X, 0)))
                * Matrix3x2.CreateRotation(Radians(reduce ? 0 : frame.DriftAngle * presence.Hold))
                * Matrix3x2.CreateTranslation((float)(reduce ? 0 : frame.DriftX * size * presence.Hold), (float)(reduce ? 0 : frame.DriftY * size * presence.Hold))
                * Entrance(transform)
                * Matrix3x2.CreateScale((float)floatScale)
                * Matrix3x2.CreateRotation(Radians(drift.Angle + LyricMotion.Jitter(run.Seed, 13) * 3 * travel * presence.Out))
                * Matrix3x2.CreateTranslation((float)((drift.X + lateral * travel * presence.Out) * size), (float)((drift.Y - 0.26 * travel * presence.Out) * size))
                * Matrix3x2.CreateTranslation((float)(origin.X + ink.Centre.X), (float)(origin.Y + ink.Centre.Y + run.Metrics.WaveOffset + lift))
                * block;
            var local = turning ? restLocal : Homography.Flat(lively) * restLocal;
            var onset = tokens[run.TokenStart].Source.Start;
            // The action's own time (elapsed × its pace, the Mac's Test Build 177), for its whirlwind.
            var actionElapsed = ActionElapsed(ink.Action, onset, tokens[run.TokenStart + Math.Max(0, run.TokenCount - 1)].Source.End, time);
            var unitBox = new Vector2((float)ink.Unit.Width, (float)ink.Unit.Height);
            var glowInk = new Vector4(ink.Glow.X, ink.Glow.Y, ink.Glow.Z, 1);
            var heldUp = 1 + plan.HeldY[r] * holding;
            var scale = contentScale * swell * swellCap * heldUp * transform.Scale * floatScale * Math.Sqrt(Math.Abs(action.Sx * action.Sy));
            visibility *= action.Opacity;
            DrawLivelyAround(dc, restLocal, Vector2.Zero, unitBox, action, actionElapsed, size, glowInk, (float)visibility, front: false);
            if (turning)
            {
                // Mid-spin: the word, its symbol and its reading turn as one, in perspective (no tile, sweep or blur).
                var depth = lively * Homography.Of(local);
                var spinGlow = LivelyWord.Glow(action, new Vector4(ink.Glow.X, ink.Glow.Y, ink.Glow.Z, 1), size);
                // Its letters twist inside the turn (the inner ones lead, the outer ones trail): drawn flat, then turned.
                var spinTokens = frame.RevealsByToken ? plan.TokenOpacities.AsSpan(run.TokenStart, run.TokenCount) : default;
                var spinShadow = (float)((0.28 + 0.24 * heat) / 0.52);
                if (!(ink.Action is { } spinAction && Revealed(spinTokens)
                      && DrawLivelyProjected(dc, ink.Label, Matrix4x4.CreateTranslation(ink.LabelOffset.X, ink.LabelOffset.Y, 0) * depth,
                                             new RunAccent(null, spinAction, ink.Gentle) { Share = ink.ActionShare }, onset,
                                             tokens[run.TokenStart + Math.Max(0, run.TokenCount - 1)].Source.End, time, size, ink.RestColour,
                                             glowInk, action, (float)visibility, spinShadow, spinGlow, default)))
                    StageLayer.DrawInk(dc, ink.Label, depth, ink.LabelOffset, visibility, 0, spinShadow, run.Boundaries, spinTokens,
                                       run.RightToLeft, spinGlow);
                if (ink.Symbol is { } spinning)
                    StageLayer.DrawInk(dc, spinning, depth, ink.SymbolOffset,
                                       visibility * WordActionMotion.SymbolOpacity(time - tokens[run.TokenStart].Source.Start));
                if (ink.Reading is { } spunReading)
                    StageLayer.DrawInk(dc, spunReading, depth, ink.ReadingOffset,
                                       visibility * frame.ReadingOpacity(plan.TokenOpacities.AsSpan(run.TokenStart, run.TokenCount)));
                DrawLivelyAround(dc, restLocal, Vector2.Zero, unitBox, action, actionElapsed, size, glowInk, (float)visibility, front: true);
                continue;
            }
            var blur = Combine(Points(motion.Blur(presentation.Progress, reduce) * presence.In), Points(2.4 * travel * presence.Out)) * (float)scale;
            // "Cutout · Highlight": the tiles behind this run's sung words, and how strong the strongest is.
            var tiled = 0.0;
            var segments = highlighted && plan.Chosen[r].HighlightsSungWords() ? plan.Segments![r] : null;
            // A line that leaves carries its tiles out whole with its words; one that never leaves (a preview) lets them
            // go from its end on the exit curve.
            var carried = double.IsFinite(exitStart);
            if (segments is not null)
                foreach (var segment in segments)
                    tiled = Math.Max(tiled, LyricHighlightTiming.Pose(time, segment.Onset, carried ? double.PositiveInfinity : segment.Release, reduce).Opacity);
            var glowStrength = frame.Glow * (1 - tiled);
            var glow = glowStrength > 0.002
                ? new GlowSpec(new Vector4(ink.Glow.X, ink.Glow.Y, ink.Glow.Z, (float)Math.Min(1, 0.6 * glowStrength * frame.Fill * presence.Glow)),
                               Points(10 + 22 * frame.Glow * presence.Glow) * (float)scale)
                : GlowSpec.None;
            // An action's glow: a shadow in the word's own glow colour (the stronger of the two shows).
            var actionGlow = LivelyWord.Glow(action, new Vector4(ink.Glow.X, ink.Glow.Y, ink.Glow.Z, 1), size);
            if (actionGlow.Visible && actionGlow.Colour.W > glow.Colour.W)
                glow = actionGlow with { Radius = (float)(actionGlow.Radius * scale) };
            var shadow = (float)((0.28 + 0.24 * heat) / 0.52);
            var tokenOpacities = frame.RevealsByToken ? plan.TokenOpacities.AsSpan(run.TokenStart, run.TokenCount) : default;
            // A held word grows about its foot: glyph by glyph it barely widens (the Mac swells each glyph in place).
            var labelHeight = ink.Label.Box.Y;
            var held = holding > 0
                ? Matrix3x2.CreateScale((float)(1 + plan.HeldX[r] * holding), (float)heldUp, new Vector2(0, labelHeight / 2))
                : Matrix3x2.Identity;
            var labelWorld = held * Matrix3x2.CreateTranslation(ink.LabelOffset) * local;
            // A cutout is unmasked from its leading edge while it arrives.
            var clip = InkClip.Leading(motion.PaperShown(transform.Eased), ink.Unit.Width, direction < 0);
            var tiles = segments is not null && tiled > 0.001;
            // A tiled word fading out is one piece: tile, word and the text on it composited, then faded together, so
            // the word never shows through its own tile.
            var composited = tiles && visibility < 0.999;
            var drawnVisibility = visibility;
            if (composited)
            {
                dc.PushLayer(new LayerParameters1
                {
                    ContentBounds = new Vortice.RawRectF(float.NegativeInfinity, float.NegativeInfinity, float.PositiveInfinity, float.PositiveInfinity),
                    MaskTransform = Matrix3x2.Identity, MaskAntialiasMode = AntialiasMode.PerPrimitive,
                    Opacity = (float)visibility, LayerOptions = LayerOptions1.None,
                }, null!);
                visibility = 1;
            }
            if (tiles) DrawRunTiles(dc, segments!, ink.Label, labelWorld, size, run.RightToLeft, time, visibility, overlay: false, carried);
            // An action word's letters move on their own while its action runs (the Mac's per-glyph pass): once every
            // token of it is there, off a tile and unclipped. A sweep's colour then tints the whole word as it fills.
            var lettersDrawn = false;
            if (ink.Action is { } livelyAction && !tiles && !clip.IsSet && Revealed(tokenOpacities))
            {
                var basis = ink.Sung is not null
                    ? Vector4.Lerp(ink.RestColour, ink.SungColour, (float)Math.Clamp(SungSweep.Progress(run, tokens, time), 0, 1))
                    : ink.RestColour;
                var cue = ink.Sung is not null || action.Tints ? LivelyWord.Tinted(action, basis with { W = 1 }, 1) : default;
                lettersDrawn = DrawLively(dc, ink.Label, labelWorld, (float)scale, new RunAccent(null, livelyAction, ink.Gentle) { Share = ink.ActionShare },
                                          tokens[run.TokenStart].Source.Start,
                                          tokens[run.TokenStart + Math.Max(0, run.TokenCount - 1)].Source.End, time, size, basis,
                                          new Vector4(ink.Glow.X, ink.Glow.Y, ink.Glow.Z, 1), action, (float)visibility, shadow, glow, cue);
            }
            if (!lettersDrawn)
                ink.Label.Draw(dc, labelWorld, (float)scale, (float)visibility, blur, glow, shadow,
                               run.Boundaries, tokenOpacities, run.RightToLeft, clip);
            // "Sung sweep": the sung colour fills the word from its leading edge as it is sung (the Mac's SungText).
            if (ink.Sung is { } sung && !tiles && !clip.IsSet && !lettersDrawn)
            {
                var tint = SungSweep.Progress(run, tokens, time);
                if (tint > 0)
                {
                    var (from, to) = SungSweep.Span(ink.Label.Box.X, tint, run.RightToLeft);
                    sung.DrawBetween(dc, labelWorld, (float)scale, (float)visibility, blur, (float)from, (float)to,
                                     run.Boundaries, tokenOpacities, run.RightToLeft);
                }
            }
            if (tiles)
                DrawRunTiles(dc, segments!, ink.Label, labelWorld, size, run.RightToLeft, time, visibility, overlay: true, carried,
                             ink.Sung is not null ? SungSweep.Progress(run, tokens, time) : null);
            if (composited)
            {
                dc.PopLayer();
                visibility = drawnVisibility;
            }
            if (ink.HasAccent)
                DrawAccent(dc, run, tokens, ink, labelWorld, local, scale, visibility, blur, glow, shadow, action, time, clip, lettersDrawn, reduce);
            DrawLivelyAround(dc, restLocal, Vector2.Zero, unitBox, action, actionElapsed, size, glowInk, (float)visibility, front: true);
            if (ink.Reading is { } reading)
            {
                var runTokens = plan.TokenOpacities.AsSpan(run.TokenStart, run.TokenCount);
                var readingOpacity = frame.ReadingOpacity(runTokens);
                // A glued run's reading fills in with it: each token's share from its onset, never ahead of the
                // token itself where the run reveals token by token (the Mac's ScatteredRunFrame.readingReveal).
                var shares = default(ReadOnlySpan<double>);
                if (ink.ReadingSlices is { } slices)
                {
                    var syllables = default(ReadOnlySpan<double>);
                    if (frame.RevealsByToken && runTokens.Length == slices.Owners.Length)
                    {
                        ReadingShares.RelativeToFirst(runTokens, slices.Syllables);
                        syllables = slices.Syllables;
                    }
                    shares = slices.Opacities(time, syllables, reduce);
                }
                reading.Draw(dc, Matrix3x2.CreateTranslation(ink.ReadingOffset) * local, (float)scale,
                             (float)(visibility * readingOpacity), blur, GlowSpec.None, shadow,
                             ink.ReadingSlices?.Boundaries, shares, clip: clip);
            }
            if (LyricSwipe.Shows(motion, presentation.Progress, reduce))
                DrawSwipe(dc, local, ink.Unit, presentation.Progress, direction, motion, opacity);
        }
    }

    /// <summary>
    /// A run's word symbol and its action's colour cue (the Mac's ad5a6a6 and cba108f): the symbol fades in over 0.3 s
    /// from its word's onset in the word's own colour, crossing to the sung colour as a sweep fills the word; an action
    /// that warms or cools the word lays the multiplied colour over it (never lighter).
    /// </summary>
    private static void DrawAccent(ID2D1DeviceContext dc, EditorialRun run, IReadOnlyList<EditorialToken> tokens, RunInk ink,
                                   in Matrix3x2 labelWorld, in Matrix3x2 local, double scale, double visibility, float blur,
                                   GlowSpec glow, float shadow, in LivelyPose action, double time, InkClip clip,
                                   bool lettersDrawn = false, bool reduce = false)
    {
        var onset = tokens[run.TokenStart].Source.Start;
        var sweep = ink.SymbolSung is not null || action.Tints ? SungSweep.Progress(run, tokens, time) : 0;
        var basis = Vector4.Lerp(ink.RestColour, ink.SungColour, (float)Math.Clamp(sweep, 0, 1));
        if (action.Tints && !lettersDrawn)
            ink.Label.DrawTinted(dc, labelWorld, LivelyWord.Tinted(action, basis with { W = 1 }, visibility), clip);
        if (ink.Symbol is not { } symbol) return;
        var shown = visibility * WordActionMotion.SymbolOpacity(time - onset);
        if (!(shown > 0.002)) return;
        // It pops in, echoing the word's action (the Mac's symbol entrance); under Reduce Motion it only fades.
        var entrance = LivelyWord.SymbolEntrance(ink.Action, time - onset, reduce, run.Metrics.Size, symbol.Box, out var cool);
        var world = entrance * Matrix3x2.CreateTranslation(ink.SymbolOffset) * local;
        symbol.Draw(dc, world, (float)scale, (float)shown, blur, glow, shadow);
        if (ink.SymbolSung is { } sung && sweep > 0.002)
            sung.Draw(dc, world, (float)scale, (float)(shown * Math.Clamp(sweep, 0, 1)), blur, GlowSpec.None, 0);
        if (action.Tints)
            symbol.DrawTinted(dc, world, LivelyWord.Tinted(action, basis with { W = 1 }, shown), InkClip.None);
        if (cool > 0.005)
            symbol.DrawTinted(dc, world, LivelyWord.Tinted(LivelyPose.Identity with { Cool = cool }, basis with { W = 1 }, shown), InkClip.None);
    }

    /// <summary>
    /// Echo's repeats of the phrase behind the live line: receding in steps above it and mirrored below it, in two
    /// strengths, each wandering slowly and revealed with the line. Those on the side the line's translation sits at
    /// (<see cref="_echoTranslationEdge"/>) step back to <see cref="EchoBackdrop.QuietUnderTranslation"/>.
    /// </summary>
    private void DrawEcho(ID2D1DeviceContext dc, LinePlan plan, EchoPlan echo, double time, Vector2 blockCentre,
                          in Matrix3x2 block, double blockScale, double presence)
    {
        if (!(presence > 0.002)) return;
        var phrase = echo.Phrase;
        var revealed = Options.RevealsWords ? WordReveal.LineRevealed(plan.Words, time) : 1;
        if (!(revealed > 0)) return;
        for (var slot = 0; slot < EchoBackdrop.Repeats.Count; slot++)
        {
            // The repeats step off the live line's top and bottom edges, so they need its height.
            var pose = EchoBackdrop.Pose(slot, echo.Seed, time, echo.BaseSize, ReduceMotion, plan.Block.Height, echo.DriftSeed);
            var ghost = pose.Repeat;
            var alpha = EchoBackdrop.Opacity(ghost, presence, StyleShown.EchoStrength)
                * EchoBackdrop.Strength(ghost.Mirrored, _echoTranslationEdge);
            if (!(alpha > 0.002)) continue;
            var relative = ghost.SizeShare / echo.BakedScale;
            var size = new SizeD(phrase.Box.X * relative, phrase.Box.Y * relative);
            var fit = EchoBackdrop.Fit(size, echo.Stage, pose);
            if (!(fit > 0)) continue;
            var k = (float)(relative * fit);
            var world = Matrix3x2.CreateScale(k)
                * Matrix3x2.CreateRotation(Radians(pose.Angle))
                * Matrix3x2.CreateScale(1, ghost.Mirrored ? -1 : 1)
                * Matrix3x2.CreateTranslation((float)pose.X, (float)pose.Y)
                * Matrix3x2.CreateTranslation(blockCentre) * block;
            DrawSwept(dc, phrase, world, (float)(k * blockScale), (float)alpha, revealed, EchoBackdrop.Feather, echo.RightToLeft);
        }
    }

    /// <summary>
    /// Text revealed through a soft sweep in reading order (the Mac's <c>LyricSweepMask</c>): solid up to the sweep, then
    /// a feathered edge drawn as a few strips of falling opacity.
    /// </summary>
    private static void DrawSwept(ID2D1DeviceContext dc, Ink ink, in Matrix3x2 world, float worldScale, float opacity,
                                  double progress, double feather, bool rightToLeft)
    {
        var (solid, clear) = LyricSweep.Edges(progress, feather);
        if (solid >= 1)
        {
            ink.Draw(dc, world, worldScale, opacity, 0, GlowSpec.None, 0);
            return;
        }
        var width = ink.Box.X;
        if (solid > 0) ink.Draw(dc, world, worldScale, opacity, 0, GlowSpec.None, 0, clip: SweepSpan(-1, solid, width, rightToLeft));
        const int strips = 6;
        var step = (clear - solid) / strips;
        if (!(step > 0)) return;
        for (var s = 0; s < strips; s++)
        {
            var from = solid + s * step;
            var alpha = LyricSweep.Alpha(from + step / 2, progress, feather);
            if (alpha > 0.002)
                ink.Draw(dc, world, worldScale, (float)(opacity * alpha), 0, GlowSpec.None, 0,
                         clip: SweepSpan(from, from + step, width, rightToLeft));
        }
    }

    /// <summary>A stretch of a label between two reading-order positions (0…1), as a clip about the label's centre.</summary>
    private static InkClip SweepSpan(double from, double to, float width, bool rightToLeft)
    {
        float X(double along) => (float)(rightToLeft ? width / 2 - along * width : -width / 2 + along * width);
        return rightToLeft ? new InkClip(X(to), X(from)) : new InkClip(X(from), X(to));
    }

    /// <summary>A constellation's hairlines, each with a dot at both ends, lit with the heat of the words they join.</summary>
    private void DrawLinks(ID2D1DeviceContext dc, LinePlan plan, in Matrix3x2 blockToDevice, double opacity)
    {
        var links = StyleShown.ConstellationLinkOpacity;
        if (_paint is null || !(links > 0)) return;
        var link = SettledInk.Link;
        dc.Transform = blockToDevice;
        var width = Points(ConstellationLayout.LinkWidth);
        var dot = Points(ConstellationLayout.DotRadius);
        var tokens = plan.TokenFrames;
        var runs = plan.Typography.Runs;
        foreach (var edge in plan.Links)
        {
            ref readonly var a = ref plan.RunFrames[edge.From];
            ref readonly var b = ref plan.RunFrames[edge.To];
            var shownA = a.Visible * (1 - tokens[runs[edge.From].TokenStart].Leave);
            var shownB = b.Visible * (1 - tokens[runs[edge.To].TokenStart].Leave);
            var alpha = ConstellationLayout.LinkAlpha(links, Math.Max(a.Heat, b.Heat),
                                                      Math.Min(shownA, shownB)) * opacity * link.A;
            if (!(alpha > 0.002)) continue;
            _paint.Color = new Color4((float)link.R, (float)link.G, (float)link.B, (float)alpha);
            var from = new Vector2((float)edge.Ax, (float)edge.Ay);
            var to = new Vector2((float)edge.Bx, (float)edge.By);
            dc.DrawLine(from, to, _paint, width, _roundCaps);
            dc.FillEllipse(new Ellipse(from, dot, dot), _paint);
            dc.FillEllipse(new Ellipse(to, dot, dot), _paint);
        }
    }

    /// <summary>
    /// Pushes a layer for a piece drawn as one (a Cutout label): at <paramref name="opacity"/>, within
    /// <paramref name="bounds"/> (in <paramref name="world"/>'s units about its origin) and, when <paramref name="clip"/>
    /// is set, cut to its stretch across. Pop it with <c>PopLayer</c>.
    /// </summary>
    protected void PushPieceLayer(ID2D1DeviceContext dc, in Matrix3x2 world, Vortice.RawRectF bounds, float opacity, InkClip clip)
    {
        dc.Transform = world;
        var layer = new LayerParameters1
        {
            ContentBounds = bounds,
            MaskAntialiasMode = AntialiasMode.PerPrimitive,
            MaskTransform = Matrix3x2.Identity,
            Opacity = opacity,
            LayerOptions = LayerOptions1.None,
        };
        if (clip.IsSet && _unitSquare is not null)
        {
            var left = MathF.Max(clip.Left, bounds.Left);
            var right = MathF.Max(left, MathF.Min(clip.Right, bounds.Right));
            layer.GeometricMask = _unitSquare;
            layer.MaskTransform = Matrix3x2.CreateScale(right - left, bounds.Bottom - bounds.Top)
                * Matrix3x2.CreateTranslation(left, bounds.Top);
        }
        dc.PushLayer(ref layer, null);
    }

    /// <summary>
    /// Pushes a layer that keeps only what is drawn within <paramref name="rect"/> (in <paramref name="world"/>'s units,
    /// so it turns and scales with them): where a turning Cutout label covers its word. False, with nothing pushed, for
    /// an empty rectangle; otherwise pop it with <c>PopLayer</c>.
    /// </summary>
    protected bool PushRectLayer(ID2D1DeviceContext dc, in Matrix3x2 world, Vortice.RawRectF rect)
    {
        if (_unitSquare is null || !(rect.Right > rect.Left) || !(rect.Bottom > rect.Top)) return false;
        dc.Transform = world;
        var layer = new LayerParameters1
        {
            ContentBounds = rect,
            GeometricMask = _unitSquare,
            MaskAntialiasMode = AntialiasMode.PerPrimitive,
            MaskTransform = Matrix3x2.CreateScale(rect.Right - rect.Left, rect.Bottom - rect.Top)
                * Matrix3x2.CreateTranslation(rect.Left, rect.Top),
            Opacity = 1,
            LayerOptions = LayerOptions1.None,
        };
        dc.PushLayer(ref layer, null);
        return true;
    }

    /// <summary>
    /// Satin Ribbon or Split Ink over a word (or a phrase) while it arrives, clipped to its box of size
    /// <paramref name="box"/> centred on the origin of <paramref name="boxWorld"/>.
    /// </summary>
    protected void DrawSwipe(ID2D1DeviceContext dc, in Matrix3x2 boxWorld, SizeD box, double progress, double direction,
                           WordArrival style, double opacity)
    {
        if (_paint is null || _unitSquare is null) return;
        var alpha = (float)(LyricSwipe.Opacity(progress) * opacity);
        if (!(alpha > 0.002f) || !(box.Width > 0) || !(box.Height > 0)) return;
        float w = (float)box.Width, h = (float)box.Height;
        // Box coordinates: top-left origin.
        var toBox = Matrix3x2.CreateTranslation(-w / 2, -h / 2) * boxWorld;
        dc.Transform = toBox;
        var layer = new LayerParameters1
        {
            ContentBounds = new Vortice.RawRectF(0, 0, w, h),
            GeometricMask = _unitSquare,
            MaskAntialiasMode = AntialiasMode.PerPrimitive,
            MaskTransform = Matrix3x2.CreateScale(w, h),
            Opacity = 1,
            LayerOptions = LayerOptions1.None,
        };
        dc.PushLayer(ref layer, null);
        if (style == WordArrival.SatinRibbon)
        {
            var ribbon = Ribbon();
            var bar = LyricSwipe.Ribbon(progress, direction, w, h);
            float bw = (float)bar.Width, bh = (float)bar.Height;
            dc.Transform = Matrix3x2.CreateRotation(Radians(bar.Turn), new Vector2(bw / 2, bh / 2))
                * Matrix3x2.CreateTranslation((float)bar.X, (float)bar.Y) * toBox;
            if (ribbon is not null)
            {
                ribbon.StartPoint = new Vector2(0, 0);
                ribbon.EndPoint = new Vector2(bw, 0);
                ribbon.Opacity = alpha;
                dc.FillRectangle(new Vortice.RawRectF(0, 0, bw, bh), ribbon);
            }
        }
        else
        {
            var (top, edge, bottom) = LyricSwipe.Split(progress, direction, w, h);
            Bar(dc, top, _swipe.Ink, 0.68f * alpha);
            Bar(dc, edge, _swipe.Highlight, 0.88f * alpha);
            Bar(dc, bottom, _swipe.Ink, 0.52f * alpha);
        }
        dc.PopLayer();
    }

    private void Bar(ID2D1DeviceContext dc, SwipeBar bar, Double3 colour, float alpha)
    {
        _paint!.Color = new Color4((float)colour.X, (float)colour.Y, (float)colour.Z, alpha);
        dc.FillRectangle(new Vortice.RawRectF((float)bar.X, (float)bar.Y, (float)(bar.X + bar.Width), (float)(bar.Y + bar.Height)), _paint);
    }

    /// <summary>Satin Ribbon's band: clear, the ribbon colour at 23%, the highlight at 65%, clear; made when first needed.</summary>
    private ID2D1LinearGradientBrush? Ribbon()
    {
        if (_ribbon is not null || Kit is null) return _ribbon;
        var ribbon = _swipe.Ribbon;
        var highlight = _swipe.Highlight;
        _ribbonStops = Kit.Draw.CreateGradientStopCollection(
        [
            new GradientStop(0, new Color4((float)ribbon.X, (float)ribbon.Y, (float)ribbon.Z, 0)),
            new GradientStop(1f / 3, new Color4((float)ribbon.X, (float)ribbon.Y, (float)ribbon.Z, 0.23f)),
            new GradientStop(2f / 3, new Color4((float)highlight.X, (float)highlight.Y, (float)highlight.Z, 0.65f)),
            new GradientStop(1, new Color4((float)highlight.X, (float)highlight.Y, (float)highlight.Z, 0)),
        ]);
        _ribbon = Kit.Draw.CreateLinearGradientBrush(new LinearGradientBrushProperties(new Vector2(0, 0), new Vector2(1, 0)), _ribbonStops);
        return _ribbon;
    }

    private void DropRibbon()
    {
        _ribbon?.Dispose();
        _ribbon = null;
        _ribbonStops?.Dispose();
        _ribbonStops = null;
    }

    /// <summary>The line's reading and its translation under it, arriving and leaving with the line.</summary>
    private static void DrawLineReading(ID2D1DeviceContext dc, LinePlan plan, in Matrix3x2 content, double scale, double opacity)
    {
        if (!(opacity > 0.002)) return;
        if (plan.LineReading is { } reading)
        {
            var world = Matrix3x2.CreateTranslation((float)plan.ReadingCentre.X, (float)plan.ReadingCentre.Y) * content;
            reading.Draw(dc, world, (float)scale, (float)opacity, 0, GlowSpec.None, 1);
        }
        if (plan.Translation is { } translation)
        {
            var world = translation.Leaning
                * Matrix3x2.CreateTranslation((float)plan.TranslationCentre.X, (float)plan.TranslationCentre.Y) * content;
            translation.Draw(dc, world, (float)scale, (float)opacity, 0, GlowSpec.None, 1);
        }
    }

    private void DrawBacking(ID2D1DeviceContext dc, LinePlan plan, double time, double opacity, int seed, double lineExit)
    {
        foreach (var backing in plan.Backing) DrawBackingGroup(dc, backing, time, opacity, seed, lineExit);
    }

    /// <summary>
    /// A backing group: small, dim and behind the lead, in a band near the top or foot of the stage. It fades with its
    /// line: gone by the time the line is (<paramref name="lineExit"/>, when the line starts to leave, plus its exit span),
    /// never cut off mid-fade as the line leaves the stage (the Mac's 0cf93d5).
    /// </summary>
    protected void DrawBackingGroup(ID2D1DeviceContext dc, BackingPlan backing, double time, double opacity, int seed,
                                    double lineExit = double.PositiveInfinity)
    {
        var group = backing.Group;
        var span = LeavingSpan;
        var level = BackingVocalLayout.Level(group, time, lineExit, span);
        if (!(level > 0.004)) return;
        var box = BackingVocalLayout.Box(Stage);
        // Reduce Motion: backing vocals neither drift nor sink as they leave; they only fade (the Mac's layerExit).
        var (sink, shrink) = ReduceMotion ? (0.0, 1.0) : BackingVocalLayout.Exit(BackingVocalLayout.ExitProgress(group, time, lineExit, span), box.Height);
        var position = BackingVocalLayout.Position(group, seed, Stage, BaseSize, time, ReduceMotion, CreditBands);
        var hold = BackingVocalLayout.Timing(group, lineExit, span).Hold;
        var plan = backing.Plan;
        var scale = plan.Fit * shrink;
        var content = Matrix3x2.CreateTranslation(-(float)(plan.Content.Width / 2), -(float)(plan.Content.Height / 2))
            * Matrix3x2.CreateScale((float)scale)
            * Matrix3x2.CreateTranslation(StageOrigin.X + (float)position.X, StageOrigin.Y + (float)(position.Y + sink));
        DrawWordTimed(dc, plan, time, hold, double.NegativeInfinity, content, scale, 0.62 * level * opacity, 1, 0);
    }

    // ---- Line-timed phrases ----------------------------------------------------------------------------------------

    /// <summary>The plan for a line-timed line: one level phrase, every word one size.</summary>
    private LinePlan? Phrase(int row)
    {
        if (_phrases.TryGetValue(row, out var found)) { found.LastUsed = Frame; return found; }
        Meter.Enter();
        try
        {
            var line = Sheet!.Lines[row];
            var set = WordReadingsOf(row);
            var glue = set?.Glue ?? Sheet.Glue[row];
            var words = set?.Words ?? line.Words;
            var (runReadings, lineReading) = set is not null ? (set.RunReadings(words, glue), set.LineReading) : Readings(row, words, glue);
            var phraseBase = BaseSize * (Kind == CompositionKind.Spoken ? 1.26 : 1.06);
            var plan = BuildPlan(words, glue, phraseBase, row, line.Start, wordTimed: false, editorial: false, runReadings, lineReading,
                                 FitFor(row), Stage.Width, translation: LineTranslationOf(row));
            plan.LastUsed = Frame;
            _phrases[row] = plan;
            return plan;
        }
        finally
        {
            Meter.Exit();
        }
    }

    private void DrawPhrase(ID2D1DeviceContext dc, LinePlan plan, LyricLine line, int row, double time, LyricPhraseTiming pose,
                            in DrawnLine drawn, bool heldPreview, double offset, double heldScale, double opacity)
    {
        var previewing = drawn.Previewing;
        var pointSize = plan.Runs.Length > 0 ? plan.Typography.Runs[0].Metrics.Size : BaseSize;
        var previewOpacity = WordReveal.Visibility(time, line.Start, line.End, true, true, Options.PreviewLead)
            * Easing.Smoothstep((time - drawn.PreviewSince) / LineFlow.PreviewRamp);
        var visibility = pose.Presence * (1 - 0.5 * drawn.Yield);
        var holdsFirstRun = !previewing && heldPreview && (pose.Progress < 1 || pose.Arrival != 1) && pose.Exit <= 0;
        var content = ContentToDevice(plan, offset, heldScale);
        var scale = plan.Fit * heldScale;
        var progress = previewing ? 1 : pose.Progress;
        // A line sung as one has no words to highlight one by one: it enters as its layout has it enter.
        var motion = Choice.For(Kind, TimedWordKey.SeedOf(line.Text, line.Start)).Motion(Kind);
        var direction = row % 2 == 0 ? 1.0 : -1.0;
        var transform = EntranceTransform.Make(progress, previewing ? 1 : pose.Arrival, motion, pointSize, direction, ReduceMotion);
        var phrase = Matrix3x2.CreateTranslation(-(float)(plan.Content.Width / 2), -(float)(plan.Content.Height / 2))
            * Entrance(transform)
            * Matrix3x2.CreateTranslation((float)(plan.Content.Width / 2), (float)(plan.Content.Height / 2)) * content;
        var entranceScale = scale * transform.Scale;
        var blur = Points(motion.Blur(progress, ReduceMotion)) * (float)entranceScale;
        // A cutout phrase is unmasked from its leading edge (in the block's own width).
        var shown = motion.PaperShown(transform.Eased);
        var width = plan.Block.Width;
        var (cropLeft, cropRight) = shown >= 1 ? (double.NegativeInfinity, double.PositiveInfinity)
            : direction >= 0 ? (double.NegativeInfinity, shown * width) : (width - shown * width, double.PositiveInfinity);
        var alpha = previewing ? 1 : visibility;
        // The line itself (in preview: only its first word, where it will be).
        DrawPhraseRuns(dc, plan, phrase, entranceScale, alpha * opacity, blur, firstRunOnly: previewing ? previewOpacity : null,
                       hidesFirstRun: holdsFirstRun, readings: true, cropLeft, cropRight);
        // "Sung sweep": a line sung as one fills with the sung colour over its time, from its leading edge.
        if (!previewing && plan.Runs.Length > 0 && plan.Runs[0].Sung is not null && SungSweep.Progress(line, time) is var tint and > 0)
        {
            var (from, to) = SungSweep.Span(width, tint, plan.Typography.RightToLeft);
            DrawPhraseRuns(dc, plan, phrase, entranceScale, alpha * opacity, blur, firstRunOnly: null, hidesFirstRun: holdsFirstRun,
                           readings: false, Math.Max(cropLeft, from + width / 2), Math.Min(cropRight, to + width / 2), sung: true);
        }
        if (!previewing && LyricSwipe.Shows(motion, progress, ReduceMotion))
        {
            var origin = plan.BlockOrigin;
            DrawSwipe(dc, Matrix3x2.CreateTranslation((float)(origin.X + width / 2), (float)(origin.Y + plan.Block.Height / 2)) * phrase,
                      plan.Block, progress, direction, motion, opacity);
        }
        if (holdsFirstRun)
        {
            // The previewed first word stays where the preview showed it while the rest makes its entrance, its reading
            // with it (the line's own copy of both is hidden meanwhile).
            DrawPhraseRuns(dc, plan, content, scale, opacity, 0,
                           firstRunOnly: LineFlow.HeldFirstRunOpacity(pose.Presence) * (1 - 0.5 * drawn.Yield),
                           hidesFirstRun: false, readings: true, double.NegativeInfinity, double.PositiveInfinity);
        }
        if (!previewing) DrawLineReading(dc, plan, content, scale, pose.Progress * (1 - pose.Exit) * opacity);
    }

    private static void DrawPhraseRuns(ID2D1DeviceContext dc, LinePlan plan, in Matrix3x2 content, double scale, double opacity,
                                       float blur, double? firstRunOnly, bool hidesFirstRun, bool readings,
                                       double cropLeft, double cropRight, bool sung = false)
    {
        var origin = plan.BlockOrigin;
        for (var r = 0; r < plan.Runs.Length; r++)
        {
            var alpha = firstRunOnly is { } only ? (r == 0 ? only : 0) : hidesFirstRun && r == 0 ? 0 : 1;
            alpha *= opacity;
            if (!(alpha > 0.002)) continue;
            var ink = plan.Runs[r];
            // The crop is in block coordinates; each label is centred on its slot.
            var clip = double.IsNegativeInfinity(cropLeft) && double.IsPositiveInfinity(cropRight) ? InkClip.None
                : new InkClip((float)(cropLeft - ink.Centre.X), (float)(cropRight - ink.Centre.X));
            var local = Matrix3x2.CreateTranslation((float)(origin.X + ink.Centre.X), (float)(origin.Y + ink.Centre.Y)) * content;
            if (sung)
            {
                // The sung colour, over the label, only inside the crop.
                if (ink.Sung is { } fill && !(clip.IsSet && !(clip.Right > clip.Left)))
                    fill.DrawBetween(dc, Matrix3x2.CreateTranslation(ink.LabelOffset) * local, (float)scale, (float)alpha, blur,
                                     clip.IsSet ? clip.Left : float.NegativeInfinity, clip.IsSet ? clip.Right : float.PositiveInfinity);
                continue;
            }
            ink.Label.Draw(dc, Matrix3x2.CreateTranslation(ink.LabelOffset) * local, (float)scale, (float)alpha, blur, GlowSpec.None, 1, clip: clip);
            // Previewed, and handed over, with its word (the Mac's fbce9a6): a preview's first word shows its own reading.
            if (readings && ink.Reading is { } reading)
                reading.Draw(dc, Matrix3x2.CreateTranslation(ink.ReadingOffset) * local, (float)scale, (float)alpha, blur, GlowSpec.None, 1, clip: clip);
        }
    }

    // ---- Instrumental breaks, plain lyrics, status -----------------------------------------------------------------

    /// <summary>Unsynced lyrics: the whole block, fitted to the stage and still.</summary>
    private void DrawPlain(ID2D1DeviceContext dc, IReadOnlyList<string> lines)
    {
        // Sung sweep has nothing to sweep along in unsynced lyrics: they are Static white (LyricColourModes.ForUntimed).
        // Otherwise they keep the palette's still text colour.
        var chosen = StyleShown.ColourMode;
        var still = chosen.ForUntimed() != chosen ? LyricInks.Vector(LyricInk.White.Base.Rest) : TextColour;
        if (!ReferenceEquals(lines, _plainLines) || still != _plainColour)
        {
            foreach (var ink in _plain) ink?.Dispose();
            _plainLines = lines;
            _plainColour = still;
            var size = BaseSize * Metrics.UserScale * 0.3;
            var spacing = size * 0.42;
            var layouts = new IDWriteTextLayout?[lines.Count];
            var heights = new double[lines.Count];
            double total = 0;
            try
            {
                for (var i = 0; i < lines.Count; i++)
                {
                    var text = lines[i].Trim();
                    if (text.Length > 0)
                    {
                        layouts[i] = Kit!.Layout(text, Face.Regular, (float)size, TextKit.LocaleFor(text),
                                                 ScriptDirection.IsRightToLeft(text), (float)Stage.Width);
                        heights[i] = layouts[i]!.Metrics.Height;
                    }
                    else
                    {
                        heights[i] = size * 1.3;
                    }
                    total += heights[i] + (i > 0 ? spacing : 0);
                }
                _plainFit = LyricStageFit.PresentationScale(new SizeD(Stage.Width, total), Stage, 1, 1);
                _plainHeight = total;
                _plain = new Ink?[lines.Count];
                _plainY = new double[lines.Count];
                double y = 0;
                var colour = new Vector4(still.X, still.Y, still.Z, still.W * 0.78f);
                for (var i = 0; i < lines.Count; i++)
                {
                    _plainY[i] = y + heights[i] / 2;
                    y += heights[i] + spacing;
                    if (layouts[i] is { } layout)
                        _plain[i] = Kit!.Bake(layout, colour, (float)Math.Clamp(_plainFit, 0.1, 2), new ShadowSpec(0.4f, Points(8) * 0.5f, Points(2)));
                }
            }
            finally
            {
                foreach (var layout in layouts) layout?.Dispose();
            }
        }
        for (var i = 0; i < _plain.Length; i++)
        {
            if (_plain[i] is not { } ink) continue;
            var world = Matrix3x2.CreateTranslation(0, (float)(_plainY[i] - _plainHeight / 2)) * Matrix3x2.CreateScale((float)_plainFit)
                * Matrix3x2.CreateTranslation(StageCentre);
            ink.Draw(dc, world, (float)_plainFit, 1, 0, GlowSpec.None, 1);
        }
    }

    /// <summary>
    /// The calm status text ("No lyrics found"), easing in when it changes; with <paramref name="brief"/>, held for a
    /// few seconds and then faded away (<see cref="LyricStagePresence.Notice"/>).
    /// </summary>
    private void DrawStatus(ID2D1DeviceContext dc, string status, double wall, bool brief = false)
    {
        if (status != _statusText || _status is null)
        {
            _status?.Dispose();
            // A new snapshot (new colours, a new size) sets the same words again without easing them in again.
            if (status != _statusText || !double.IsFinite(_statusSince)) _statusSince = wall;
            _statusText = status;
            using var layout = Kit!.Layout(status, Face.Quiet, (float)(BaseSize * 0.34), TextKit.LocaleFor(status),
                                           ScriptDirection.IsRightToLeft(status), (float)Stage.Width);
            _status = Kit.Bake(layout, new Vector4(TextColour.X, TextColour.Y, TextColour.Z, TextColour.W * 0.5f), 1, ShadowSpec.None);
        }
        var presence = double.IsFinite(_statusSince) ? LyricMotion.Settle(wall - _statusSince, 0.6) : 1;
        IsAnimating = presence < 1;
        if (brief && double.IsFinite(_statusSince))
        {
            // The clock keeps running through the hold, or a still background would never draw the fade.
            presence *= LyricStagePresence.Notice(_statusSince, wall, WallpaperMotion.NoticeHold, WallpaperMotion.NoticeFade);
            IsAnimating |= wall < _statusSince + WallpaperMotion.NoticeHold + WallpaperMotion.NoticeFade + 0.05;
        }
        _status!.Draw(dc, Matrix3x2.CreateTranslation(StageCentre), 1, (float)presence, 0, GlowSpec.None, 0);
    }

    /// <summary>Keeps only the most recently used line plans.</summary>
    private void Trim()
    {
        Trim(_plans);
        Trim(_phrases);
    }

    private void Trim(Dictionary<int, LinePlan> plans)
    {
        while (plans.Count > MaxPlans)
        {
            var oldest = -1;
            var stamp = long.MaxValue;
            foreach (var (row, plan) in plans)
                if (plan.LastUsed < stamp) { stamp = plan.LastUsed; oldest = row; }
            if (oldest < 0) break;
            plans[oldest].Dispose();
            plans.Remove(oldest);
        }
    }

    // ---- Helpers ---------------------------------------------------------------------------------------------------

    protected static float Radians(double degrees) => (float)(degrees * Math.PI / 180);

    protected static float Combine(float a, float b) => MathF.Sqrt(a * a + b * b);

    /// <summary>An entrance's scale, turn and remaining travel, about the word's centre (fold drawn as a foreshortening).</summary>
    protected static Matrix3x2 Entrance(in EntranceTransform transform)
    {
        var fold = (float)Math.Cos(transform.Fold * Math.PI / 180);
        return Matrix3x2.CreateScale((float)transform.Scale, (float)transform.Scale * fold)
            * Matrix3x2.CreateRotation(Radians(transform.Turn))
            * Matrix3x2.CreateTranslation((float)transform.OffsetX, (float)transform.OffsetY);
    }
}
