// Karaoke mode's stage (the Mac's KaraokeStage.swift, Test Build 178's 39988e5 and Test Builds 180–191: cf423e4,
// 9787454, 96abb8e, 2f93017, 063c541, 6d50ea5; Lunalyr's own lines). The schedule, layout, countdown, backing and stacks
// are Core's (KaraokeSchedule, KaraokeLayout, KaraokeCountdown, KaraokeBacking, KaraokeStack); this sets the text and
// draws each look: Stage (two rows at the foot, the top one from the left margin, the bottom one ending at the right),
// Neon (KaraokeStage.Neon.cs), Band (KaraokeStage.Band.cs) and Scroll (KaraokeStage.Scroll.cs). Letters are painted with
// KaraokeType's finish (Karaoke/KaraokePainter.cs); the title card and corner title are in KaraokeStage.Title.cs.
// Lyrics round 3 (063c541): a duet's lines are sung in the duet colour (KaraokeDuet), Stage and Neon set the translation
// under the romanisation, never wiped, and the word being sung lights with the singer's voice (KaraokeVoiceLit).

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Render.Compositions.Karaoke;
using Vortice.Direct2D1;

namespace Lunalyr.Render.Compositions;

/// <summary>Where and how the karaoke stage is drawn this frame.</summary>
/// <param name="Origin">The lyric layer's top-left on the surface (a floating window's box inset).</param>
/// <param name="Size">The lyric layer's size.</param>
/// <param name="TypeSize">Stage's and Neon's type size (<see cref="KaraokeLayout.TypeSize(double, double)"/>); the other looks scale from it.</param>
/// <param name="Look">The look drawn.</param>
/// <param name="ReduceMotion">Band's and Scroll's rolls, Scroll's word lift and the sub-lines' rise become cross-fades.</param>
/// <param name="ScrollRest">Scroll's unsung colour: the layer's lyric colours, drawn as picked (the Sung sweep's grey when null).</param>
/// <param name="ScrollSung">Scroll's sung colour (white when null).</param>
/// <param name="LyricScale">Karaoke's scale (<see cref="KaraokeLayout.Scale(double)"/>, the Mac's <c>scale</c>): Band's band grows with its square root.</param>
/// <param name="DuetParts">Where a duet's parts come from (<see cref="KaraokeDuet"/>); none by default.</param>
/// <param name="DuetColour">The duet part's sung colour (coral when null).</param>
/// <param name="Voice">The singer's voice, lighting the word being sung (voice-lit), or null while nothing listens.</param>
internal readonly record struct KaraokeFrame(Vector2 Origin, Vector2 Size, double TypeSize, KaraokeLook Look = KaraokeLook.Stage,
                                            bool ReduceMotion = false, Vector4? ScrollRest = null, Vector4? ScrollSung = null,
                                            double LyricScale = 1, KaraokeDuetParts DuetParts = KaraokeDuetParts.Off,
                                            KaraokeRgb? DuetColour = null, KaraokeVoiceLight? Voice = null);

/// <summary>A karaoke line's text as the stage sets it, by the line's index (see <see cref="KaraokeText"/>).</summary>
internal delegate KaraokeText KaraokeTextSource(int row);

/// <summary>Karaoke mode's stage on one surface: the song's schedule, each showing line's letters, and the drawing.</summary>
internal sealed partial class KaraokeStage : IDisposable
{
    /// <summary>The letters still to be sung: white.</summary>
    public static readonly Vector4 Unsung = new(1, 1, 1, 1);
    /// <summary>The karaoke blue the owner picked from the renders: Stage's (and Scroll's badge's) sung colour.</summary>
    public static readonly Vector4 KaraokeBlue = new(0.16f, 0.45f, 1.0f, 1);
    /// <summary>Stage's sung colour (the karaoke blue).</summary>
    public static readonly Vector4 Sung = KaraokeBlue;
    /// <summary>Neon's sung glow, and Band's sung colour (the Mac's <c>neonGlow</c>, <c>bandGold</c>).</summary>
    public static readonly Vector4 NeonGlow = new(1.0f, 0.22f, 0.62f, 1), BandGold = new(1.0f, 0.78f, 0.24f, 1);
    /// <summary>Backing words: light grey, sung aqua.</summary>
    public static readonly Vector4 BackingUnsung = new(0.86f, 0.86f, 0.86f, 1), BackingAqua = new(0.15f, 0.82f, 0.85f, 1);
    /// <summary>Each row's margin from its side, as a share of the width.</summary>
    public const double MarginShare = KaraokeLayout.MarginShare;

    /// <summary>A line is set this long before it starts to appear, so it never appears on the frame it was set.</summary>
    private const double SetAhead = 0.5;
    /// <summary>Pieces not drawn for this many frames are let go.</summary>
    private const long KeepFrames = 90;

    /// <summary>What a piece is, for its cache key.</summary>
    private enum PieceKind { Line, Reading, Translation, Backing, Lane, Numeral, Title }

    private readonly KaraokePainter _paint = new();
    private KaraokeFonts? _fonts;
    private IReadOnlyList<LyricLine>? _lines;
    private KaraokeTextSource? _textOf;
    private readonly Dictionary<int, KaraokeText> _texts = [];
    private readonly Dictionary<(PieceKind Kind, int Row, int Part, float Size, bool Neon, string Text), KaraokePiece?> _pieces = [];
    private readonly List<(PieceKind, int, int, float, bool, string)> _drop = [];
    private long _frame;
    private KaraokeStackPlan? _plan, _bandPlan;
    private IReadOnlyDictionary<int, KaraokeRgb> _partColours = new Dictionary<int, KaraokeRgb>();
    private (KaraokeSchedule Schedule, KaraokeDuetParts Parts, KaraokeRgb Colour)? _partsFor;
    private TextKit? _kit;
    private bool _ownFace = true;
    private KaraokeType.Script _script = KaraokeType.Script.Latin;
    private double _time;
    private KaraokeFrame _f;

    /// <summary>The song's karaoke plan (empty until <see cref="Prepare"/>).</summary>
    public KaraokeSchedule Schedule { get; private set; } = KaraokeSchedule.Empty;

    /// <summary>Some sung line has a reading drawn under it.</summary>
    public bool HasReadings { get; private set; }

    /// <summary>The rows' spacing the look drawn last set (the Mac's <c>latestPlan</c>), for the Cheer pad's lane; null before.</summary>
    public KaraokeStackPlan? LatestPlan { get; private set; }

    /// <summary>
    /// Takes in the song's <paramref name="lines"/> (once per song: the same list again keeps what is set), each line's
    /// text as <paramref name="textOf"/> gives it by row; set in karaoke's own faces, or the lyric font when
    /// <paramref name="ownFace"/> is false.
    /// </summary>
    public void Prepare(IReadOnlyList<LyricLine> lines, KaraokeTextSource textOf, bool ownFace = true)
    {
        if (ReferenceEquals(lines, _lines) && ownFace == _ownFace) return;
        Reset();
        _lines = lines;
        _textOf = textOf;
        _ownFace = ownFace;
        Schedule = KaraokeSchedule.Build(lines);
        _script = KaraokeType.ScriptOf(lines.Select(l => l.Text));
        foreach (var line in Schedule.Lines)
            if (ReadingOf(line) is not null) HasReadings = true;
    }

    /// <summary>Lets go of the song (new lyrics, readings, style or size): it is taken in again when next drawn.</summary>
    public void Reset()
    {
        DropPieces();
        _lines = null;
        _textOf = null;
        _texts.Clear();
        _plan = null;
        _bandPlan = null;
        LatestPlan = null;
        _partsFor = null;
        Schedule = KaraokeSchedule.Empty;
        HasReadings = false;
    }

    private KaraokeText TextOf(int row)
    {
        if (!_texts.TryGetValue(row, out var text)) _texts[row] = text = _textOf!(row);
        return text;
    }

    /// <summary>The text <paramref name="line"/> sets and wipes: its lead (backing words lifted out), unless its reading stands in its place.</summary>
    private (string Text, IReadOnlyList<LyricWord> Words) LeadOf(in KaraokeLine line)
    {
        var text = TextOf(line.Row);
        if (Schedule.Backing.TryGetValue(line.Row, out var backing) && text.Text == _lines![line.Row].Text)
            return (backing.Lead.Text, backing.Lead.Words);
        return (text.Text, text.Words);
    }

    /// <summary>The romanisation under <paramref name="line"/> and its words, without the backing words' readings; null for none.</summary>
    private (string Text, IReadOnlyList<LyricWord> Words)? ReadingOf(in KaraokeLine line)
    {
        var text = TextOf(line.Row);
        if (text.Reading is null) return null;
        if (!Schedule.Backing.TryGetValue(line.Row, out var backing)) return (text.Reading, text.ReadingWords);
        return KaraokeSubLines.Reading(text.ReadingWords, backing, backing.Lead.Text);
    }

    /// <summary>The translation under <paramref name="line"/> (Stage and Neon), or null for none.</summary>
    private string? TranslationOf(in KaraokeLine line) => TextOf(line.Row).Translation;

    /// <summary>The song's stacks (Stage and Neon; Band's reading at 0.6 and no translation), worked out once per song.</summary>
    private KaraokeStackPlan PlanFor(bool band)
    {
        var readings = new HashSet<int>();
        var translations = new HashSet<int>();
        if ((band ? _bandPlan : _plan) is null)
            foreach (var line in Schedule.Lines)
            {
                if (ReadingOf(line) is not null) readings.Add(line.Row);
                if (TranslationOf(line) is not null) translations.Add(line.Row);
            }
        // Stage, Neon and Band set backing words on their lane (KaraokeBackingLane): only a line made of them hangs them under itself.
        if (band) return LatestPlan = _bandPlan ??= KaraokeStackPlan.For(Schedule, readings.Contains, _ => false, readingDrop: BandReadingDrop, lane: true);
        return LatestPlan = _plan ??= KaraokeStackPlan.For(Schedule, readings.Contains, translations.Contains, lane: true);
    }

    /// <summary>
    /// Line <paramref name="row"/>'s sung colour: the duet colour for a duet line (<see cref="KaraokeDuet"/>), else the
    /// look's own <paramref name="own"/>.
    /// </summary>
    private Vector4 SungFor(int row, Vector4 own)
    {
        var colour = _f.DuetColour ?? KaraokeRgb.Coral;
        if (_partsFor is not { } made || !ReferenceEquals(made.Schedule, Schedule) || made.Parts != _f.DuetParts || made.Colour != colour)
        {
            _partColours = _lines is null ? new Dictionary<int, KaraokeRgb>() : KaraokeDuet.Colours(_lines, Schedule, _f.DuetParts, colour);
            _partsFor = (Schedule, _f.DuetParts, colour);
        }
        return _partColours.TryGetValue(row, out var part) ? new Vector4((float)part.Red, (float)part.Green, (float)part.Blue, 1) : own;
    }

    // ---- Drawing ----

    /// <summary>Draws the stage at <paramref name="time"/> in <paramref name="frame"/>'s look.</summary>
    public void Draw(ID2D1DeviceContext dc, TextKit kit, in KaraokeFrame frame, double time)
    {
        _paint.Ensure(dc);
        _kit = kit;
        _fonts ??= new KaraokeFonts(kit.DWrite);
        _frame++;
        _time = time;
        _f = frame;
        var saved = dc.Transform;
        try
        {
            switch (KaraokeLooks.Drawn(frame.Look))
            {
                case KaraokeLook.Neon: DrawNeon(); break;
                case KaraokeLook.Band: DrawBand(); break;
                case KaraokeLook.Scroll: DrawScroll(); break;
                default: DrawStage(); break;
            }
        }
        finally
        {
            dc.Transform = saved;
        }
        LetGo();
    }

    /// <summary>A point in the layer, on the surface.</summary>
    private Vector2 At(double x, double y) => _f.Origin + new Vector2((float)x, (float)y);

    private double Width => _f.Size.X;
    private double Height => _f.Size.Y;

    /// <summary>The look's type size: Stage's and Neon's as given, Band's and Scroll's in proportion (KaraokeType.Size).</summary>
    private double TypeFor(KaraokeLook look) => look switch
    {
        KaraokeLook.Band => Math.Max(KaraokeLayout.SmallestType, Math.Round(_f.TypeSize * KaraokeType.Size.Band / KaraokeType.Size.Stage, MidpointRounding.AwayFromZero)),
        KaraokeLook.Scroll => Math.Max(KaraokeLayout.SmallestType, Math.Round(_f.TypeSize * KaraokeType.Size.Scroll / KaraokeType.Size.Stage, MidpointRounding.AwayFromZero)),
        _ => _f.TypeSize,
    };

    /// <summary>The look's own colour: the title's rule, the countdown's badge (the Mac's <c>KaraokeLook.accent</c>).</summary>
    public static Vector4 Accent(KaraokeLook look) => look switch
    {
        KaraokeLook.Neon => NeonGlow,
        KaraokeLook.Band => BandGold,
        _ => KaraokeBlue,
    };

    // ---- Stage ----

    private void DrawStage()
    {
        var type = _f.TypeSize;
        var margin = Width * MarginShare;
        var room = Width - 2 * margin;
        // The rows part by the deepest stack any line of the song hangs under itself, worked out once per song.
        var plan = PlanFor(band: false);
        var (top, bottom) = plan.Baselines(Height, type, 0);
        foreach (var line in Schedule.Lines)
        {
            if (_time < line.Appear - SetAhead || _time > line.Leave + KaraokeSchedule.LeaveSpan + 0.05) continue;
            var (text, words) = LeadOf(line);
            var piece = Piece(PieceKind.Line, line.Row, 0, text, words, type, KaraokeType.Role.Lyric, line.Start, line.End, false);
            var presence = line.Presence(_time);
            if (!(presence > 0.002)) continue;
            var baseline = line.StageRow == 0 ? top : bottom;
            var fit = piece is null ? 1 : Math.Min(1, room / Math.Max(piece.Width, 1));
            var x = piece is null ? margin : line.StageRow == 0 ? margin : Width - margin - piece.Width * fit;
            // A duet line is sung in the duet colour.
            var sung = SungFor(line.Row, Sung);
            if (piece is not null)
            {
                var shape = VoiceLit(piece, At(x, baseline), fit, presence, sung, motion: true);
                _paint.Paint(piece, At(x, baseline), fit, presence, piece.WipeAt(_time), Unsung, sung, KaraokeType.ShadowOpacity, shape: shape);
            }
            var stack = plan.StackOf(line.Row);
            if (piece is not null && ReadingOf(line) is var (readingText, readingWords))
            {
                var reading = Piece(PieceKind.Reading, line.Row, 0, readingText, readingWords, type * KaraokeType.Share.Reading,
                                    KaraokeType.Role.Reading, line.Start, line.End, false);
                if (reading is not null)
                {
                    var readingFit = Math.Min(fit, room / Math.Max(reading.Width, 1));
                    var rx = line.StageRow == 0 ? x : Width - margin - reading.Width * readingFit;
                    var y = baseline + type * stack.Reading + type * KaraokeSubLines.Drop(line, 1, _time, _f.ReduceMotion);
                    _paint.Paint(reading, At(rx, y), readingFit, KaraokeSubLines.Presence(line, 1, _time, _f.ReduceMotion),
                                 reading.WipeAt(_time), Unsung, sung, KaraokeType.ShadowOpacity);
                }
            }
            if (piece is not null && TranslationPiece(line, type, neon: false) is { } translation)
            {
                // Set whole and never wiped: it says what the line means, not when.
                var setFit = Math.Min(fit, room / Math.Max(translation.Width, 1));
                var tx = line.StageRow == 0 ? x : Width - margin - translation.Width * setFit;
                var y = baseline + type * stack.Translation + type * KaraokeSubLines.Drop(line, 2, _time, _f.ReduceMotion);
                _paint.Paint(translation, At(tx, y), setFit, KaraokeSubLines.Presence(line, 2, _time, _f.ReduceMotion),
                             translation.Unwiped, Unsung, sung, KaraokeType.ShadowOpacity);
            }
            if (KaraokeBackingLane.UnderLine(Schedule, line.Row, KaraokeLook.Stage))
                DrawBacking(line, piece, x, baseline, fit, type, type * stack.Backing, margin, line.StageRow == 0 ? Align.Leading : Align.Trailing,
                            presence, 1, neon: false);
        }
        // Backing words on their own lane above the rows (KaraokeBackingLane).
        DrawLane(KaraokeLook.Stage, type, top);
        // A verse's first line takes the top row, from the left margin.
        DrawCountdowns(type, Sung, null, line => KaraokeCountdown.BadgeCentre(margin, line.StageRow == 0 ? top : bottom, type));
    }

    /// <summary>The translation under <paramref name="line"/> set at <paramref name="type"/>'s translation size, or null for none.</summary>
    private KaraokePiece? TranslationPiece(in KaraokeLine line, double type, bool neon) =>
        TranslationOf(line) is { } words
            ? Piece(PieceKind.Translation, line.Row, 0, words, [], Math.Round(type * KaraokeType.Share.Translation, MidpointRounding.AwayFromZero),
                    KaraokeType.Role.Translation, 0, 0, neon)
            : null;

    // ---- Voice-lit (the Mac's KaraokeVoiceLit.swift) ----

    /// <summary>
    /// The word of <paramref name="piece"/> lit by the singer's voice, its glow drawn under the letters in
    /// <paramref name="colour"/> (light only); and, with motion, how the word swells and bends as it is painted. Null when
    /// no word is lit (no voice, a gap, or the letters fade out).
    /// </summary>
    private KaraokeWordShape? VoiceLit(KaraokePiece piece, Vector2 origin, double scale, double opacity, Vector4 colour, bool motion)
    {
        if (_f.Voice is not { } voice || piece.Spans.Length == 0 || !(opacity > 0.002)) return null;
        var words = new (double Start, double End)[piece.Spans.Length];
        for (var i = 0; i < words.Length; i++) words[i] = (piece.Spans[i].Start, piece.Spans[i].End);
        if (voice.LitWord(words, _time) is not var (index, strength)) return null;
        var span = piece.Spans[index];
        var (swell, left, right) = motion ? voice.Shape(strength, span.Start, span.End, _time) : (1, 0, 0);
        var shape = new KaraokeWordShape(index, swell, left, right);
        _paint.PaintVoiceGlow(piece, shape, origin, scale, opacity, strength, colour);
        return motion && shape.Moves ? shape : null;
    }

    // ---- Backing words (the Mac's KaraokeBacking.swift drawBacking) ----

    private enum Align { Leading, Centre, Trailing }

    /// <summary>
    /// <paramref name="line"/>'s backing groups, each under its anchor word of <paramref name="lead"/> (set at
    /// <paramref name="x"/>, <paramref name="baseline"/>, scaled by <paramref name="fit"/>), <paramref name="below"/> under
    /// its baseline, kept inside <paramref name="margin"/>. With no lead, the groups go where it would, one after another.
    /// Neon draws them in its tubes, lit aqua.
    /// </summary>
    private void DrawBacking(in KaraokeLine line, KaraokePiece? lead, double x, double baseline, double fit, double type, double below,
                             double margin, Align align, double opacity, double lineScale, bool neon)
    {
        if (!(opacity > 0.002) || !Schedule.Backing.TryGetValue(line.Row, out var backing)) return;
        var size = Math.Round(type * KaraokeType.Share.Backing, MidpointRounding.AwayFromZero);
        var texts = new List<KaraokePiece?>(backing.Groups.Count);
        for (var g = 0; g < backing.Groups.Count; g++)
        {
            var group = backing.Groups[g];
            texts.Add(Piece(PieceKind.Backing, line.Row, g, group.Text, group.Words, size, KaraokeType.Role.Lyric, group.Start, group.End, neon));
        }
        var room = Width - 2 * margin;
        var alone = backing.Lead.Words.Count == 0;
        var gap = size * 0.35;
        var total = texts.Sum(t => t?.Width ?? 0) + gap * Math.Max(0, texts.Count - 1);
        var aloneScale = Math.Min(lineScale, room / Math.Max(total, 1));
        var cursor = align switch
        {
            Align.Leading => margin,
            Align.Centre => (Width - total * aloneScale) / 2,
            _ => Width - margin - total * aloneScale,
        };
        for (var g = 0; g < backing.Groups.Count; g++)
        {
            if (texts[g] is not { } text) continue;
            double atX, atY, scale;
            if (alone)
            {
                scale = aloneScale;
                atX = cursor;
                atY = baseline;
                cursor += (text.Width + gap) * scale;
            }
            else
            {
                scale = Math.Min(lineScale, room / Math.Max(text.Width, 1));
                var anchor = backing.Groups[g].Anchor;
                var left = lead is not null && anchor < lead.WordLefts.Length && double.IsFinite(lead.WordLefts[anchor]) ? lead.WordLefts[anchor] * fit : 0;
                atX = Math.Min(Math.Max(x + left, margin), Width - margin - text.Width * scale);
                atY = baseline + below;
            }
            if (neon) _paint.PaintNeon(text, At(atX, atY), scale, opacity, text.WipeAt(_time), BackingAqua);
            else _paint.Paint(text, At(atX, atY), scale, opacity, text.WipeAt(_time), BackingUnsung, BackingAqua, KaraokeType.ShadowOpacity);
        }
    }

    // ---- The backing lane (the Mac's KaraokeBackingLane.swift drawLane) ----

    /// <summary>
    /// The backing lane above the rows (Stage, Neon) or the line being sung (Band), its baseline
    /// <see cref="KaraokeBackingLane.Rise"/> type sizes above <paramref name="topBaseline"/>: centred, clear of a verse badge
    /// at Stage's left margin, with room for its own aqua badge counting in.
    /// </summary>
    private void DrawLane(KaraokeLook look, double type, double topBaseline)
    {
        var items = Schedule.Lane.Items;
        if (items.Count == 0) return;
        var size = Math.Round(type * KaraokeBackingLane.Size, MidpointRounding.AwayFromZero);
        var baseline = topBaseline - type * KaraokeBackingLane.Rise(look);
        var room = Width * (1 - 2 * MarginShare) - 2 * type * 2.4;
        var neon = look == KaraokeLook.Neon;
        foreach (var item in items)
        {
            if (_time < item.Appear - 0.05 || _time > item.Leave + KaraokeSchedule.LeaveSpan + 0.05) continue;
            var presence = KaraokeBackingLane.Presence(item, _time);
            if (!(presence > 0.002)) continue;
            if (Piece(PieceKind.Lane, item.Line, 0, item.Text, item.Words, size, KaraokeType.Role.Lyric, item.Start, item.End, neon) is not { } text) continue;
            var fit = Math.Min(1, room / Math.Max(text.Width, 1));
            var x = (Width - text.Width * fit) / 2;
            if (neon) _paint.PaintNeon(text, At(x, baseline), fit, presence, text.WipeAt(_time), BackingAqua);
            else _paint.Paint(text, At(x, baseline), fit, presence, text.WipeAt(_time), BackingUnsung, BackingAqua, KaraokeType.ShadowOpacity);
            if (KaraokeBackingLane.Count(item, _time) is { } count)
                DrawBadge(count with { Opacity = count.Opacity * presence }, At(x - size * 1.2, baseline - size * 0.36), size, BackingAqua,
                          neon ? BackingAqua : null);
        }
    }

    // ---- The countdown (the Mac's KaraokeCountdown.swift) ----

    /// <summary>Every countdown showing at this moment, each badge at <paramref name="centre"/> in <paramref name="fill"/>.</summary>
    private void DrawCountdowns(double type, Vector4 fill, Vector4? glow, Func<KaraokeLine, (double X, double Y)> centre)
    {
        for (var k = 0; k < Schedule.Lines.Count; k++)
        {
            if (KaraokeCountdown.Count(Schedule, k, _time) is not { } count) continue;
            var (cx, cy) = centre(Schedule.Lines[k]);
            DrawBadge(count, At(cx, cy), type, fill, glow);
        }
    }

    /// <summary>
    /// A round countdown badge at <paramref name="centre"/>: a disc of radius 0.68 type in <paramref name="fill"/>, a white
    /// ring 0.07 type wide, a soft dark shadow (and, for Neon, a glow), and the number white with the karaoke finish,
    /// centred on its glyphs; all scaled by the number's pop.
    /// </summary>
    private void DrawBadge(KaraokeCount count, Vector2 centre, double type, Vector4 fill, Vector4? glow)
    {
        var numeral = Piece(PieceKind.Numeral, count.Number, 0, count.Number.ToString(System.Globalization.CultureInfo.InvariantCulture), [],
                            type, KaraokeType.Role.Lyric, 0, 1, false);
        var radius = (float)(type * KaraokeCountdown.Radius);
        var scale = (float)count.Scale;
        _paint.Layered(count.Opacity, () =>
        {
            _paint.Transform = Matrix3x2.CreateScale(scale, centre);
            if (glow is { } neon && _paint.DiscMask(radius, (float)(KaraokeCountdown.GlowWidth * type), (float)(KaraokeCountdown.GlowBlur * type)) is { } ring)
                _paint.FillMask(ring, neon, centre);
            if (_paint.DiscMask(radius, 0, (float)(KaraokeCountdown.ShadowRadius * type)) is { } shadow)
                _paint.FillMask(shadow, new Vector4(0, 0, 0, (float)KaraokeCountdown.ShadowOpacity), centre + new Vector2(0, (float)(KaraokeCountdown.ShadowDrop * type)));
            _paint.Disc(centre, radius, fill);
            _paint.Disc(centre, radius, Vector4.One, (float)(KaraokeCountdown.Ring * type));
            if (numeral is null) return;
            var b = numeral.Bounds;
            var mid = new Vector2((b.Left + b.Right) / 2, (b.Top + b.Bottom) / 2);
            _paint.Paint(numeral, centre - mid * scale, scale, 1, numeral.Unwiped, Unsung, Unsung, KaraokeType.ShadowOpacity);
        });
    }

    // ---- Setting text ----

    /// <summary>A piece, set when first needed and kept while it is drawn.</summary>
    private KaraokePiece? Piece(PieceKind kind, int row, int part, string text, IReadOnlyList<LyricWord> words, double size,
                                KaraokeType.Role role, double start, double end, bool neon)
    {
        var key = (kind, row, part, (float)size, neon, text);
        if (!_pieces.TryGetValue(key, out var piece))
        {
            piece = Make(text, words, size, role, start, end, neon);
            _pieces[key] = piece;
        }
        if (piece is not null) piece.LastUsed = _frame;
        return piece;
    }

    private KaraokePiece? Make(string text, IReadOnlyList<LyricWord> words, double size, KaraokeType.Role role, double start, double end, bool neon)
    {
        if (string.IsNullOrWhiteSpace(text)) return null;
        var rightToLeft = Lunalyr.Core.Motion.ScriptDirection.IsRightToLeft(text);
        var locale = TextKit.LocaleFor(text);
        using var layout = _ownFace
            ? _fonts!.Layout(text, role, _script, (float)size, locale, rightToLeft)
            : _kit!.Layout(text, role == KaraokeType.Role.Lyric ? Face.Hero : Face.Quiet, (float)size, locale, rightToLeft);
        return _paint.Make(layout, text, words, size, rightToLeft, start, end, neon);
    }

    /// <summary>Lets go of pieces not drawn for a while (lines gone, or not due after a seek).</summary>
    private void LetGo()
    {
        foreach (var (key, piece) in _pieces)
            if (piece is not null && _frame - piece.LastUsed > KeepFrames) _drop.Add(key);
        foreach (var key in _drop)
            if (_pieces.Remove(key, out var piece)) piece?.Dispose();
        _drop.Clear();
    }

    private void DropPieces()
    {
        foreach (var piece in _pieces.Values) piece?.Dispose();
        _pieces.Clear();
    }

    /// <summary>Lets go of the song and every device resource (the device is lost, or the surface goes away).</summary>
    public void Dispose()
    {
        Reset();
        _fonts?.Dispose();
        _fonts = null;
        _paint.Dispose();
    }
}
