// Text messages' drawing (the Mac's TextThreadView, ThreadStack, ThreadFlow, MessageBubble, TypingBubble, ReactionBadge,
// ReactionFlightView, ThreadWordView, ReplyQuote, BubbleMotion and ThreadAvatar in TextMessagesLayout.swift, Test Builds
// 180–203): Lunalyr's own code (git blame -w -M -C finds no line from the Verso import), ported as it is. The thread is
// stacked up from the stage's foot in a column, each element taking room by its pose and drawn whole as its pose has it
// (blurred, moved and faded together); a bubble is laid out whole from the start, its words wrapped into rows from its
// leading edge, and its words come in as they are sung. A line that pictures something arrives as a card: its picture
// over its words and a caption under them (MessageCard, drawn by MessageCardScene). The whole thread then goes through
// its top edge (ThreadTopEdgeDrawer). Standalone (it reads no layer state), so the layout, Karaoke's Text messages look and the chat
// screen all draw through it.

using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Motion;
using Vortice.Direct2D1;
using Vortice.DirectWrite;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions.Stage;

/// <summary>The colours of one side's bubbles (the Mac's <c>ThreadBubbleStyle</c>), straight alpha.</summary>
/// <param name="Rest">A word before the sweep reaches it.</param>
/// <param name="Sung">A word once it has.</param>
internal sealed record ThreadBubbleStyle(Vector4 Fill, Vector4 Stroke, Vector4 Rest, Vector4 Sung, Vector4 Reading, Vector4 Dots, bool Sweeps)
{
    /// <summary>A reading's strength against its word's.</summary>
    public const double ReadingShare = 0.8;

    private static Vector4 White(double alpha) => new(1, 1, 1, (float)alpha);

    /// <summary>The singer's dark glass (<see cref="TextThread.Glass"/>), its faint white edge.</summary>
    private static Vector4 GlassFill => new((float)TextThread.Glass, (float)TextThread.Glass, (float)TextThread.Glass, (float)TextThread.GlassOpacity);

    /// <summary>The violet the owner picked.</summary>
    public static Vector4 VioletFill => new((float)TextThread.VioletRed, (float)TextThread.VioletGreen, (float)TextThread.VioletBlue, 1);

    /// <summary>
    /// The sent side (the right): violet, or with Custom gradient the user's own first colour (<paramref name="own"/>,
    /// held, not drifting through the others). The type is white, as a chat app sets it, swept from faint to white as
    /// it is sung (owner, 30 Nov).
    /// </summary>
    public static ThreadBubbleStyle Violet(Vector4? own = null) =>
        new(own ?? VioletFill, default, White(LyricHighlight.UnsweptText), White(1), White(0.75), White(0.8), true);

    /// <summary>The received side (the left): dark glass with white type, whatever the lyric colours (owner, 30 Nov).</summary>
    public static ThreadBubbleStyle Grey { get; } =
        new(GlassFill, White(TextThread.GlassEdge), White(LyricHighlight.UnsweptText), White(1), White(0.7), White(0.55), true);

    /// <summary>Karaoke's singer: dark glass, its words in Karaoke's own rest and sung colours.</summary>
    public static ThreadBubbleStyle KaraokeGrey(Vector4 rest, Vector4 sung) =>
        new(GlassFill, White(TextThread.GlassEdge), rest, sung, rest, rest, true);
}

/// <summary>Docked (the chat screen): the chat's box on the surface and the picture beside the singer's bubbles.</summary>
/// <param name="Chat">The chat's box, in surface pixels.</param>
/// <param name="Avatar">The song's cover, square, or null for the grey stand-in.</param>
internal sealed record ThreadDocking(Vortice.RawRectF Chat, ID2D1Bitmap? Avatar = null);

/// <summary>What one frame of the thread is drawn with.</summary>
internal readonly record struct ThreadFrame
{
    /// <summary>The stage, in surface pixels.</summary>
    public required Vortice.RawRectF Stage { get; init; }
    /// <summary>The bubbles' type size, in pixels.</summary>
    public required double Em { get; init; }
    public required ThreadBubbleStyle Lead { get; init; }
    public required ThreadBubbleStyle Reply { get; init; }
    /// <summary>Typing bubbles in the gaps (the Interludes setting).</summary>
    public bool Typing { get; init; }
    /// <summary>The messages begin with the song's first line: a typing bubble waits in the lead-in.</summary>
    public bool SongStart { get; init; }
    /// <summary>Room kept at the foot, clear of a kept title card, in pixels.</summary>
    public double FootInset { get; init; }
    public bool ReduceMotion { get; init; }
    /// <summary>The words glide in (Match the style); otherwise each takes <see cref="Choice"/>'s entrance.</summary>
    public bool Glides { get; init; } = true;
    public EntranceChoice Choice { get; init; } = new(WordArrival.Automatic);
    public WordRevealOptions Reveal { get; init; } = new();
    /// <summary>"Action word strength", for the words' actions (0 turns them off).</summary>
    public double ActionStrength { get; init; } = 1;
    /// <summary>The surface's DPI scale (for hairlines).</summary>
    public float Scale { get; init; } = 1;
    /// <summary>Docked into the chat screen's chat: laid out as a chat app's conversation, going back under its header.</summary>
    public ThreadDocking? Dock { get; init; }
    /// <summary>The bubbles' reactions by message id, worked out with the bubbles before the thread's
    /// (<see cref="TextThread.Reactions"/>); null works them out from the messages alone.</summary>
    public IReadOnlyDictionary<int, ThreadReaction>? Reactions { get; init; }

    /// <summary>Karaoke's Text messages look: the thread keeps still around the singer (no section leaves).</summary>
    public bool Karaoke { get; init; }

    /// <summary>Picture cards by message id (<see cref="MessageCardShow"/>); null or empty for none.</summary>
    public IReadOnlyDictionary<int, MessageCard>? Cards { get; init; }
    /// <summary>Who the call card names: the song's cover and artist.</summary>
    public ThreadCaller Caller { get; init; } = ThreadCaller.Unknown;
    /// <summary>The cards' photographs.</summary>
    public MessageCardPictures? Pictures { get; init; }

    public ThreadFrame() { }
}

/// <summary>Who the call card says is calling (the Mac's <c>MessageCard.Caller</c>): the song's artist, with its cover.</summary>
internal sealed record ThreadCaller(ID2D1Bitmap? Cover, string Artist)
{
    public static ThreadCaller Unknown { get; } = new(null, "Unknown");
}

/// <summary>Draws a Text messages thread (see the file's header). One per surface; all calls on the render thread.</summary>
internal sealed class TextThreadPainter : IDisposable
{
    private readonly ID2D1DeviceContext _dc;
    private readonly TextKit _kit;
    private readonly IDWriteFactory _dwrite;
    private readonly ID2D1SolidColorBrush _brush;
    private readonly ID2D1Factory _factory;
    private ThreadTopEdgeDrawer? _edge;
    private ID2D1Bitmap1? _zone;
    private SizeI _zoneSize;
    /// <summary>Where the elements are being drawn: the surface, or (moved up) the edge's picture.</summary>
    private Matrix3x2 _offset = Matrix3x2.Identity;
    private Vortice.Direct2D1.Effects.GaussianBlur? _blur;
    private ID2D1Image? _blurOut;
    private readonly Dictionary<(string Text, float Size, Face Face, int Kind), Entry<Ink>> _inks = [];
    private readonly Dictionary<GeometryKey, Entry<ID2D1Geometry>> _shapes = [];
    private readonly Dictionary<ThreadMessage, Entry<BubbleLayout>> _layouts = new(ReferenceEqualityComparer.Instance);
    private readonly List<int> _visible = [];
    private readonly List<ThreadPose> _poses = [];
    private readonly List<Placed> _placed = [];
    private IReadOnlyDictionary<int, ThreadReaction> _reactions = new Dictionary<int, ThreadReaction>();
    private static readonly Dictionary<int, MessageCard> NoCards = [];
    /// <summary>This frame's cards by message id: none where the stage is too small for them.</summary>
    private IReadOnlyDictionary<int, MessageCard> _cards = NoCards;
    private MessageCardScene? _scene;
    private readonly Dictionary<int, Entry<CardArt>> _cardArt = [];
    private readonly Dictionary<CoverArt, Entry<ID2D1Bitmap1>> _photos = new(ReferenceEqualityComparer.Instance);
    private long _frame;

    private sealed class Entry<T>(T value)
    {
        public T Value = value;
        public long Used;
    }

    private readonly record struct GeometryKey(int W, int H, int TL, int BL, int BR, int TR, int CutX, int CutY, int CutW, int CutH, int CutR);

    public TextThreadPainter(ID2D1DeviceContext dc, IDWriteFactory dwrite)
    {
        _dc = dc;
        _dwrite = dwrite;
        _kit = new TextKit(dc, dwrite) { Defers = false };
        _kit.SetFamily(TextKitFamily);
        _brush = dc.CreateSolidColorBrush(new Color4(1, 1, 1, 1));
        _factory = dc.Factory;
    }

    /// <summary>The thread's face: Segoe UI Variable Text, or Segoe UI where Windows 10 has no variable face.</summary>
    private static string TextKitFamily => TextThread.ChatFace;

    public void Dispose()
    {
        foreach (var ink in _inks.Values) ink.Value.Dispose();
        _inks.Clear();
        foreach (var shape in _shapes.Values) shape.Value.Dispose();
        _shapes.Clear();
        _layouts.Clear();
        foreach (var art in _cardArt.Values) art.Value.Bitmap.Dispose();
        _cardArt.Clear();
        foreach (var photo in _photos.Values) photo.Value.Dispose();
        _photos.Clear();
        _scene?.Dispose();
        _edge?.Dispose();
        _zone?.Dispose();
        _blurOut?.Dispose();
        _blur?.Dispose();
        _brush.Dispose();
        _factory.Dispose();
        _kit.Dispose();
    }

    // ---- One bubble's layout (the Mac's MessageBubble and ThreadFlow) -------------------------------------------------

    private sealed class BubbleLayout
    {
        public double Size;
        public double MaxBubble;
        public Ink?[] Words = [];
        public Ink?[] Readings = [];
        /// <summary>Each word's top-left within the content, and its fit (a word wider than the bubble shrinks).</summary>
        public Vector2[] Origins = [];
        public float[] Fits = [];
        public bool[] RightToLeft = [];
        /// <summary>A translation's reply: its text, set as running text across the bubble.</summary>
        public Ink? Translation;
        public double ContentWidth, ContentHeight;
        public double Width, Height;
        public double PadX, PadY;
        /// <summary>The words' size: smaller and heavier on a card.</summary>
        public double WordSize;
        /// <summary>A card's width (0: a plain bubble), its picture's height over the words, the room under them, and its
        /// caption (symbol, text, and the row's height).</summary>
        public double CardWidth, Art, PadBottom;
        public Ink? CaptionSymbol, CaptionText;
        public float CaptionFit = 1;
        public double CaptionHeight;
    }

    /// <summary>A card's picture as last drawn: its bitmap, at its clock and width.</summary>
    private sealed record CardArt(ID2D1Bitmap1 Bitmap, MessageCardKind Kind, double T, int Width, int Height, object? Picture, object? Cover);

    private BubbleLayout Layout(ThreadMessage message, double size, double maxBubble, MessageCard? card = null, double em = 0)
    {
        var cardWidth = card is null ? 0 : Math.Min(em * MessageCard.WidthEms, maxBubble);
        if (_layouts.TryGetValue(message, out var found) && found.Value.Size == size && found.Value.MaxBubble == maxBubble
            && found.Value.CardWidth == cardWidth)
        {
            found.Used = _frame;
            return found.Value;
        }
        // A card's words: smaller and semibold, under its picture, set from its leading edge.
        var wordSize = card is null ? size : size * MessageCard.WordShare;
        var layout = new BubbleLayout
        {
            Size = size, MaxBubble = maxBubble, PadX = size * 0.66, PadY = size * 0.4, WordSize = wordSize, CardWidth = cardWidth,
            PadBottom = size * (card is null ? 0.4 : 0.16), Art = cardWidth * MessageCardScene.H / MessageCardScene.W,
        };
        var count = message.Words.Count;
        layout.Words = new Ink?[count];
        layout.Readings = new Ink?[count];
        layout.Origins = new Vector2[count];
        layout.Fits = new float[count];
        layout.RightToLeft = new bool[count];
        var available = Math.Max(1, (card is null ? maxBubble : cardWidth) - 2 * layout.PadX);
        var widths = new double[count];
        var heights = new double[count];
        for (var i = 0; i < count; i++)
        {
            var word = message.Words[i];
            var ink = layout.Words[i] = Text(word.Text, wordSize, bold: card is not null);
            var reading = word.Reading is { } read ? layout.Readings[i] = Text(read, size * 0.46) : null;
            // FitWord: one line at its own width, shrunk (never wrapped) when it is wider than the bubble.
            var natural = Math.Max(ink.Box.X, reading?.Box.X ?? 0);
            var fit = natural > available ? (float)Math.Max(0.25, available / natural) : 1;
            layout.Fits[i] = fit;
            widths[i] = natural * fit;
            layout.RightToLeft[i] = ScriptDirection.IsRightToLeft(word.Text);
            heights[i] = (ink.Box.Y + (reading is null ? 0 : wordSize * 0.02 + reading.Box.Y)) * fit;
        }
        double spacing = size * 0.27, rowSpacing = size * 0.04;
        var rows = TextThread.Rows(widths, available, spacing);
        double y = 0, flowWidth = 0;
        foreach (var row in rows)
        {
            if (row.Count == 0) continue;
            var rowHeight = 0.0;
            foreach (var index in row) rowHeight = Math.Max(rowHeight, heights[index]);
            var x = 0.0;
            foreach (var index in row)
            {
                layout.Origins[index] = new Vector2((float)x, (float)(y + rowHeight - heights[index]));
                x += widths[index] + spacing;
            }
            flowWidth = Math.Max(flowWidth, x - spacing);
            y += rowHeight + rowSpacing;
        }
        var flowHeight = Math.Max(0, y - rowSpacing);
        var contentWidth = flowWidth;
        var contentHeight = flowHeight;
        if (message.Translation is { } translation)
        {
            // Set as running text: a translation into Chinese or Thai has no spaces to wrap its rows at.
            var note = layout.Translation = Text(translation, size, wrap: (float)available);
            contentWidth = Math.Max(contentWidth, note.Box.X);
            contentHeight = Math.Max(contentHeight, note.Box.Y);
        }
        layout.ContentWidth = contentWidth;
        layout.ContentHeight = contentHeight;
        if (card is not null)
        {
            // The caption under the words: its symbol and a line, shrunk to seven tenths before it is cut.
            var (symbol, text) = card.Caption;
            layout.CaptionSymbol = MessageCardScene.SymbolGlyph(symbol) is { } glyph ? Glyph(glyph, size * 0.46) : null;
            var caption = layout.CaptionText = Text(text, size * 0.52, face: Face.Regular);
            var room = available - (layout.CaptionSymbol is { } mark ? mark.Box.X + size * 0.18 : 0);
            layout.CaptionFit = caption.Box.X > room ? (float)Math.Max(0.7, room / Math.Max(1, caption.Box.X)) : 1;
            layout.CaptionHeight = Math.Max(layout.CaptionSymbol?.Box.Y ?? 0, caption.Box.Y * layout.CaptionFit);
            layout.Width = cardWidth;
            layout.Height = layout.Art + layout.PadY + contentHeight + layout.PadBottom + layout.CaptionHeight + size * 0.5;
        }
        else
        {
            layout.Width = Math.Max(size * 1.6, contentWidth + 2 * layout.PadX);
            layout.Height = Math.Max(size * 2.04, contentHeight + 2 * layout.PadY);
        }
        _layouts[message] = new Entry<BubbleLayout>(layout) { Used = _frame };
        return layout;
    }

    /// <summary>
    /// A word, reading or note in the thread's face, white (drawn at its colour's alpha), cached by text and size. With
    /// <paramref name="shadow"/>, its soft shadow too (the flying emoji's).
    /// </summary>
    private Ink Text(string text, double size, float wrap = 0, Face face = Face.Quiet, bool shadow = false, bool bold = false)
    {
        var pixels = MathF.Max(1, MathF.Round((float)size * 4) / 4);
        var key = (wrap > 0 ? text + "\u0001" + wrap.ToString(System.Globalization.CultureInfo.InvariantCulture) : text, pixels, face,
                   shadow ? 1 : bold ? 4 : 0);
        if (_inks.TryGetValue(key, out var found))
        {
            found.Used = _frame;
            return found.Value;
        }
        var rightToLeft = ScriptDirection.IsRightToLeft(text);
        using var layout = _kit.Layout(text, face, pixels, TextKit.LocaleFor(text), rightToLeft, wrap);
        if (wrap > 0) layout.TextAlignment = rightToLeft ? TextAlignment.Trailing : TextAlignment.Leading;
        if (bold)
        {
            // A card's words (the Mac's cardFont): semibold, measured again at that weight.
            layout.MaxWidth = 100_000;
            layout.SetFontWeight(FontWeight.SemiBold, new TextRange(0, (uint)text.Length));
            layout.MaxWidth = MathF.Ceiling(layout.Metrics.WidthIncludingTrailingWhitespace + 1);
            layout.MaxHeight = MathF.Ceiling(layout.Metrics.Height + 1);
        }
        // The flying emoji casts a soft shadow (the Mac's .shadow(black 0.25, radius 0.12 em, y 0.05 em)).
        var ink = _kit.Bake(layout, Vector4.One, 1, shadow ? new ShadowSpec(0.25f, pixels * 0.12f, pixels * 0.05f) : ShadowSpec.None);
        _inks[key] = new Entry<Ink>(ink) { Used = _frame };
        return ink;
    }

    /// <summary>A word symbol's icon (a symbol of the user's own with no emoji), white, cached by size.</summary>
    private Ink? Symbol(string symbol, double size)
    {
        if ((SegoeIcons.For(symbol) ?? WordSymbolGlyphs.Glyph(symbol)) is not { } glyph) return null;
        var pixels = MathF.Max(1, MathF.Round((float)size * 4) / 4);
        var key = (glyph, pixels, Face.Quiet, 2);
        if (_inks.TryGetValue(key, out var found))
        {
            found.Used = _frame;
            return found.Value;
        }
        using var layout = _kit.SymbolLayout(glyph, pixels);
        var ink = _kit.Bake(layout, Vector4.One, 1, new ShadowSpec(0.25f, pixels * 0.12f, pixels * 0.05f));
        _inks[key] = new Entry<Ink>(ink) { Used = _frame };
        return ink;
    }

    /// <summary>A card caption's symbol: a Segoe Fluent Icons glyph, white, cached by size.</summary>
    private Ink Glyph(string glyph, double size)
    {
        var pixels = MathF.Max(1, MathF.Round((float)size * 4) / 4);
        var key = (glyph, pixels, Face.Quiet, 5);
        if (_inks.TryGetValue(key, out var found))
        {
            found.Used = _frame;
            return found.Value;
        }
        using var layout = _kit.SymbolLayout(glyph, pixels);
        var ink = _kit.Bake(layout, Vector4.One, 1, ShadowSpec.None);
        _inks[key] = new Entry<Ink>(ink) { Used = _frame };
        return ink;
    }

    /// <summary>
    /// A reply's quote or its label (the Mac's <c>ReplyQuote</c>): white, with the quote's soft shadow, wrapped at
    /// <paramref name="wrap"/> (0 for one line) to at most two lines, the second ending in "…" where it is cut.
    /// </summary>
    private Ink QuoteText(string text, double size, float wrap, float shadow)
    {
        var pixels = MathF.Max(1, MathF.Round((float)size * 4) / 4);
        var key = (text + "" + wrap.ToString(System.Globalization.CultureInfo.InvariantCulture), pixels, Face.Quiet, 3);
        if (_inks.TryGetValue(key, out var found))
        {
            found.Used = _frame;
            return found.Value;
        }
        var rightToLeft = ScriptDirection.IsRightToLeft(text);
        using var layout = _kit.Layout(text, Face.Quiet, pixels, TextKit.LocaleFor(text), rightToLeft, wrap);
        if (wrap > 0)
        {
            layout.TextAlignment = rightToLeft ? TextAlignment.Trailing : TextAlignment.Leading;
            var lines = layout.LineMetrics;
            if (lines.Length > 2)
            {
                // .lineLimit(2): the rest of it trimmed off the second line.
                layout.MaxHeight = lines[0].Height + lines[1].Height;
                using var sign = _dwrite.CreateEllipsisTrimmingSign(layout);
                layout.SetTrimming(new Trimming { Granularity = TrimmingGranularity.Character }, sign);
            }
        }
        var ink = _kit.Bake(layout, Vector4.One, 1, new ShadowSpec(0.25f, shadow, 0));
        _inks[key] = new Entry<Ink>(ink) { Used = _frame };
        return ink;
    }

    /// <summary>A reply's quote, laid out (the Mac's <c>ReplyQuote</c>): its label, its quote in a faint box with a bar
    /// down its outer edge, and the room the whole takes over its bubble.</summary>
    private readonly record struct QuoteLayout(Ink Label, Ink Text, double Bar, double BoxWidth, double BoxHeight, double Width, double Height);

    private QuoteLayout Quote(string quote, double size, int side, double maxBubble, float scale)
    {
        var shadow = (float)(size * 0.08);
        var label = QuoteText(side == 0 ? "Replied to you" : "You replied", size * 0.62, 0, shadow);
        var bar = Math.Max(2 * scale, size * 0.08);
        var wrap = (float)Math.Max(1, maxBubble - bar - size * 0.2 - size * 0.88);
        var text = QuoteText(quote, size * 0.8, wrap, shadow);
        double boxWidth = text.Box.X + size * 0.88, boxHeight = text.Box.Y + size * 0.52;
        var width = Math.Max(label.Box.X + size * 0.84, bar + size * 0.2 + boxWidth);
        var height = label.Box.Y + size * 0.16 + boxHeight + size * 0.14;
        return new QuoteLayout(label, text, bar, boxWidth, boxHeight, width, height);
    }

    // ---- The thread (the Mac's TextThreadView and ThreadStack) --------------------------------------------------------

    /// <summary>One element where the stack puts it: its frame (the quote over a reply included), and its bubble's box.</summary>
    private readonly record struct Placed(int Element, double X, double Y, double Width, double Height, Vortice.RawRectF Box, int Side,
                                          double Size, ThreadCorners Corners, double Room, QuoteLayout? Quote);

    /// <summary>Draws the thread at <paramref name="time"/>. Restores the device context's transform.</summary>
    public void Draw(IReadOnlyList<ThreadMessage> messages, double time, in ThreadFrame frame)
    {
        ArgumentNullException.ThrowIfNull(messages);
        _frame++;
        var dc = _dc;
        var saved = dc.Transform;
        try
        {
            var elements = TextThread.Elements(messages, frame.Typing, frame.SongStart);
            // Karaoke keeps still around the singer; the chat screen keeps a section's bubbles, as a chat keeps its history.
            var sections = frame.Karaoke ? ThreadSections.None : TextThread.Sections(messages, frame.SongStart, clears: frame.Dock is null);
            _reactions = frame.Reactions ?? TextThread.Reactions(messages);
            _poses.Clear();
            foreach (var element in elements) _poses.Add(TextThread.Pose(element, messages, time, frame.ReduceMotion, sections));
            _visible.Clear();
            for (var i = 0; i < elements.Count; i++)
                if (_poses[i].Shown) _visible.Add(i);
            var keep = frame.Dock is null ? TextThread.Kept : TextThread.KeptDocked;
            if (_visible.Count > keep) _visible.RemoveRange(0, _visible.Count - keep);
            if (_visible.Count == 0) return;

            var stage = frame.Stage;
            double stageWidth = stage.Right - stage.Left, stageHeight = stage.Bottom - stage.Top;
            var em = frame.Em;
            // A small floating panel has no room for pictures.
            _cards = frame.Cards is { Count: > 0 } cards && (frame.Dock is not null || stageHeight - frame.FootInset >= em * MessageCard.StageEms)
                ? cards : NoCards;
            double maxBubble, columnLeft, columnWidth, boxTop, boxHeight, bottom;
            if (frame.Dock is { } dock)
            {
                // A chat app's conversation: the edges, the picture column, the newest at the foot, older ones going off
                // the top unfaded.
                var chat = dock.Chat;
                var geometry = TextThread.DockGeometry(chat.Right - chat.Left, em);
                maxBubble = geometry.MaxBubble;
                columnLeft = chat.Left + geometry.Leading;
                columnWidth = geometry.Column;
                boxTop = chat.Top;
                boxHeight = chat.Bottom - chat.Top;
                bottom = chat.Bottom - TextThread.DockEdge * em / TextThread.DockType - frame.FootInset;
                stageHeight = boxHeight;
            }
            else
            {
                var geometry = TextThread.Geometry(stageWidth, em);
                maxBubble = geometry.MaxBubble;
                columnWidth = geometry.Column;
                columnLeft = stage.Left + stageWidth / 2 + geometry.Offset - columnWidth / 2;
                boxHeight = Math.Max(0, stageHeight - em * 0.5);
                boxTop = stage.Top + (stageHeight - boxHeight) / 2;
                bottom = boxTop + boxHeight - (em * 0.75 + frame.FootInset);
            }
            var columnRight = columnLeft + columnWidth;

            // Stacked up from the foot: each element takes room by its pose, so a new bubble pushes the thread up smoothly.
            _placed.Clear();
            var y = bottom;
            for (var k = _visible.Count - 1; k >= 0; k--)
            {
                var index = _visible[k];
                var element = elements[index];
                var pose = _poses[index];
                if (element.IsTyping)
                {
                    var side = NextSide(elements, index, messages) ?? TextThread.SingerSide;
                    double width = em * (3 * 0.3 + 2 * 0.2) + 2 * em * 0.62, height = em * 1.2 + 2 * em * 0.4;
                    var x = side == 1 ? columnRight - width : columnLeft;
                    var box = new Vortice.RawRectF((float)x, (float)(y - height), (float)(x + width), (float)y);
                    _placed.Add(new Placed(index, x, y - height, width, height, box, side, em, default, 0, null));
                    y -= (height + em * 0.5) * pose.Room;
                }
                else
                {
                    var message = messages[element.Message];
                    var side = TextThread.Side(message);
                    var sameAbove = k != 0 && JoinsAbove(index, elements, messages, sections)
                        && SameSide(elements[index - 1], side, messages);
                    var below = JoinsBelow(index, elements, messages, sections) && SameSide(elements[index + 1], side, messages)
                        ? _poses[index + 1].Room : 0;
                    var size = TextThread.Size(message, em);
                    var card = _cards.GetValueOrDefault(message.Id);
                    var bubble = Layout(message, size, maxBubble, card, em);
                    // A card has no reaction.
                    var room = card is null ? ReactionRoom(message, size, time, frame.ReduceMotion) : 0;
                    QuoteLayout? quote = message.Quote is { } said ? Quote(said, size, side, maxBubble, frame.Scale) : null;
                    var over = quote?.Height ?? 0;
                    var height = over + bubble.Height + room;
                    var width = Math.Max(bubble.Width, quote?.Width ?? 0);
                    var x = side == 1 ? columnRight - width : columnLeft;
                    var boxLeft = side == 1 ? columnRight - bubble.Width : columnLeft;
                    var bubbleTop = y - height + over;
                    var box = new Vortice.RawRectF((float)boxLeft, (float)bubbleTop, (float)(boxLeft + bubble.Width), (float)(bubbleTop + bubble.Height));
                    _placed.Add(new Placed(index, x, y - height, width, height, box, side, size,
                                           TextThread.Corners(side, size, sameAbove, below), room, quote));
                    y -= (height + (sameAbove ? em * 0.12 : em * 0.5)) * pose.Room;
                }
            }

            // The thread's top edge: blurrier and blurrier going up, fading out at the top. Below it the thread is drawn
            // as it is; the edge's rows are drawn into a picture of their own first, which the edge then blurs band by
            // band. (Not a command list: one plays its effects back as they last stood.)
            var pixels = dc.PixelSize;
            Vortice.RawRectF area;
            ThreadTopEdge edge;
            float top;
            if (frame.Dock is { } docked)
            {
                // Clipped to the chat, going back under its header.
                area = docked.Chat;
                edge = ThreadTopEdge.Docked(em, area.Bottom - area.Top);
                top = area.Top;
            }
            else
            {
                // Open below and to the sides: a bubble flying in comes from under the stage's edge.
                area = new Vortice.RawRectF(0, 0, pixels.Width, pixels.Height);
                edge = ThreadTopEdge.Free(em, boxHeight, NewestCard(elements, messages));
                top = (float)boxTop;
            }
            var foot = top + (float)edge.Zone;
            Pictures(elements, messages, time, frame, sections);
            dc.Transform = Matrix3x2.Identity;
            if (area.Bottom > foot)
            {
                dc.PushAxisAlignedClip(new Vortice.RawRectF(area.Left, MathF.Max(area.Top, foot), area.Right, area.Bottom), AntialiasMode.Aliased);
                try
                {
                    DrawElements(elements, messages, time, frame, em, stageHeight);
                }
                finally
                {
                    dc.Transform = Matrix3x2.Identity;
                    dc.PopAxisAlignedClip();
                }
            }
            var from = MathF.Floor(MathF.Max(area.Top, top));
            // A few rows past the foot, so its first bands have what lies under them to blur.
            var to = MathF.Ceiling(MathF.Min(area.Bottom, foot) + EdgeSpill);
            if (to - from >= 1 && Zone(pixels.Width, (int)(to - from)) is { } zone)
            {
                var target = dc.Target;
                dc.Target = zone;
                try
                {
                    dc.Transform = Matrix3x2.Identity;
                    dc.Clear(new Color4(0, 0, 0, 0));
                    _offset = Matrix3x2.CreateTranslation(0, -from);
                    DrawElements(elements, messages, time, frame, em, stageHeight);
                }
                finally
                {
                    _offset = Matrix3x2.Identity;
                    dc.Target = target;
                    target?.Dispose();
                }
                _edge ??= new ThreadTopEdgeDrawer(dc);
                _edge.Draw(zone, new Vector2(0, from), edge, top, frame.ReduceMotion,
                           new Vortice.RawRectF(area.Left, area.Top, area.Right, MathF.Min(area.Bottom, foot)));
            }
        }
        finally
        {
            dc.Transform = saved;
            Trim();
        }
    }

    /// <summary>The placed elements, oldest first, so a newer bubble sits over an older one's reaction.</summary>
    private void DrawElements(List<ThreadElement> elements, IReadOnlyList<ThreadMessage> messages, double time, in ThreadFrame frame,
                              double em, double stageHeight)
    {
        for (var k = _placed.Count - 1; k >= 0; k--)
        {
            var placed = _placed[k];
            DrawElement(placed, elements, messages, time, _poses[placed.Element], frame, em, stageHeight);
        }
    }

    /// <summary>
    /// How far the newest drawn element is a picture card (0…1), following its room and the one before's, so the top edge
    /// glides (the Mac's <c>TextThread.newestCard</c>).
    /// </summary>
    private double NewestCard(List<ThreadElement> elements, IReadOnlyList<ThreadMessage> messages)
    {
        if (_visible.Count == 0 || _cards.Count == 0) return 0;
        bool Card(int place) => place >= 0 && elements[_visible[place]] is { IsTyping: false } element
            && _cards.ContainsKey(messages[element.Message].Id);
        var last = _visible.Count - 1;
        var room = Math.Clamp(_poses[_visible[last]].Room, 0, 1);
        return (Card(last) ? room : 0) + (Card(last - 1) ? 1 - room : 0);
    }

    /// <summary>
    /// The placed cards' pictures, each drawn into a bitmap of its own at its clock before the thread is drawn (twice: its
    /// sharp rows and its top edge's), and again only when its clock or size has moved: a settled card costs nothing.
    /// </summary>
    private void Pictures(List<ThreadElement> elements, IReadOnlyList<ThreadMessage> messages, double time, in ThreadFrame frame,
                          ThreadSections sections)
    {
        if (_cards.Count == 0) return;
        foreach (var placed in _placed)
        {
            var element = elements[placed.Element];
            if (element.IsTyping) continue;
            var message = messages[element.Message];
            if (_cards.GetValueOrDefault(message.Id) is not { } card) continue;
            var opened = TextThread.Opens(message, sections.Flies.Contains(element.Message));
            var t = MessageCard.Clock(time - opened, frame.ReduceMotion);
            var bubble = _layouts[message].Value;
            int width = Math.Max(1, (int)Math.Ceiling(bubble.CardWidth)), height = Math.Max(1, (int)Math.Ceiling(bubble.Art));
            var picture = MessageCardPictures.Picture(card.Kind) is { } name ? frame.Pictures?.Image(name) : null;
            var photo = picture is null ? null : Photo(picture);
            var cover = card.Kind.Subject == MessageCardSubject.Call ? frame.Caller.Cover : null;
            var found = _cardArt.GetValueOrDefault(message.Id);
            if (found is not null)
            {
                var art = found.Value;
                found.Used = _frame;
                if (art.Kind == card.Kind && art.T == t && art.Width == width && art.Height == height
                    && ReferenceEquals(art.Picture, photo) && ReferenceEquals(art.Cover, cover)) continue;
                if (art.Width != width || art.Height != height)
                {
                    art.Bitmap.Dispose();
                    _cardArt.Remove(message.Id);
                    found = null;
                }
                else
                {
                    found.Value = art with { Kind = card.Kind, T = t, Picture = photo, Cover = cover };
                }
            }
            if (found is null)
            {
                if (width > 16384 || height > 16384) continue;
                var bitmap = _dc.CreateBitmap(new SizeI(width, height), IntPtr.Zero, 0,
                    new BitmapProperties1(new Vortice.DCommon.PixelFormat(Vortice.DXGI.Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied),
                                          96, 96, BitmapOptions.Target));
                found = new Entry<CardArt>(new CardArt(bitmap, card.Kind, t, width, height, photo, cover)) { Used = _frame };
                _cardArt[message.Id] = found;
            }
            var target = _dc.Target;
            _dc.Target = found.Value.Bitmap;
            try
            {
                _dc.Transform = Matrix3x2.Identity;
                _dc.Clear(new Color4(0, 0, 0, 0));
                _scene ??= new MessageCardScene(_dc, _dwrite);
                _scene.Draw(card.Kind, photo, cover, frame.Caller.Artist, t, (float)(bubble.CardWidth / MessageCardScene.W));
            }
            finally
            {
                _dc.Target = target;
                target?.Dispose();
            }
        }
    }

    /// <summary>A card's photograph on this device, made once.</summary>
    private ID2D1Bitmap1 Photo(CoverArt picture)
    {
        if (_photos.TryGetValue(picture, out var found))
        {
            found.Used = _frame;
            return found.Value;
        }
        ID2D1Bitmap1 bitmap;
        unsafe
        {
            fixed (byte* pixels = picture.Pixels)
            {
                bitmap = _dc.CreateBitmap(new SizeI(picture.Width, picture.Height), (IntPtr)pixels, (uint)(picture.Width * 4),
                    new BitmapProperties1(new Vortice.DCommon.PixelFormat(Vortice.DXGI.Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied),
                                          96, 96, BitmapOptions.None));
            }
        }
        _photos[picture] = new Entry<ID2D1Bitmap1>(bitmap) { Used = _frame };
        return bitmap;
    }

    /// <summary>Rows drawn past the edge's foot into its picture.</summary>
    private const float EdgeSpill = 24;

    /// <summary>The picture the edge's rows are drawn into, at least <paramref name="width"/> by <paramref name="height"/>
    /// pixels (kept, and grown when it must be).</summary>
    private ID2D1Bitmap1? Zone(int width, int height)
    {
        if (width <= 0 || height <= 0 || width > 16384 || height > 16384) return null;
        if (_zone is null || _zoneSize.Width < width || _zoneSize.Height < height)
        {
            _zone?.Dispose();
            _zoneSize = new SizeI(Math.Max(width, _zone is null ? 0 : _zoneSize.Width), Math.Max(height, _zone is null ? 0 : _zoneSize.Height));
            _zone = _dc.CreateBitmap(_zoneSize, IntPtr.Zero, 0,
                new BitmapProperties1(new Vortice.DCommon.PixelFormat(Vortice.DXGI.Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied),
                                      96, 96, BitmapOptions.Target));
        }
        return _zone;
    }

    /// <summary>The side of the bubble a typing bubble waits for.</summary>
    private static int? NextSide(List<ThreadElement> elements, int index, IReadOnlyList<ThreadMessage> messages) =>
        index + 1 < elements.Count && !elements[index + 1].IsTyping ? TextThread.Side(messages[elements[index + 1].Message]) : null;

    /// <summary>Whether <paramref name="element"/> is a bubble on <paramref name="side"/> (consecutive bubbles there group).</summary>
    private static bool SameSide(ThreadElement element, int side, IReadOnlyList<ThreadMessage> messages) =>
        !element.IsTyping && TextThread.Side(messages[element.Message]) == side;

    /// <summary>Whether the element above is in the same section, and the bubble here no quoted reply: a section leaves
    /// without changing the next one's corners or gaps.</summary>
    private static bool JoinsAbove(int index, List<ThreadElement> elements, IReadOnlyList<ThreadMessage> messages, ThreadSections sections)
    {
        if (index <= 0) return false;
        ThreadElement above = elements[index - 1], here = elements[index];
        if (above.IsTyping || here.IsTyping) return true;
        return messages[here.Message].Quote is null && sections.Leave(above.Message) == sections.Leave(here.Message);
    }

    private static bool JoinsBelow(int index, List<ThreadElement> elements, IReadOnlyList<ThreadMessage> messages, ThreadSections sections)
    {
        if (index + 1 >= elements.Count) return false;
        ThreadElement below = elements[index + 1], here = elements[index];
        if (below.IsTyping || here.IsTyping) return true;
        return messages[below.Message].Quote is null && sections.Leave(below.Message) == sections.Leave(here.Message);
    }

    // ---- Elements ---------------------------------------------------------------------------------------------------

    /// <summary>The room a reaction's badge takes under its bubble once it lands.</summary>
    private double ReactionRoom(ThreadMessage message, double size, double time, bool reduceMotion)
    {
        if (_reactions.GetValueOrDefault(message.Id) is not { } reaction) return 0;
        var badge = size * TextThread.ReactionHeight;
        return badge * 0.6 * Easing.Smoothstep((time - reaction.Start - (reduceMotion ? 0 : TextThread.ReactionLand - 0.25)) / 0.2);
    }

    /// <summary>
    /// A bubble against its place, as its pose has it (the Mac's <c>BubbleMotion</c>): from its side's bottom corner,
    /// sized, swung by its tilt (its inner end down), out towards its own edge, and dropped or lifted.
    /// </summary>
    private static Matrix3x2 Motion(in Placed placed, in ThreadPose pose, double em, double stageHeight)
    {
        var outward = placed.Side == 0 ? -1 : 1;
        var anchor = new Vector2((float)(placed.Side == 0 ? placed.X : placed.X + placed.Width), (float)(placed.Y + placed.Height));
        var down = pose.Drop * placed.Height + pose.DropEms * em - pose.Lift * stageHeight;
        return Matrix3x2.CreateTranslation(-anchor)
            * Matrix3x2.CreateScale((float)pose.Width, (float)pose.Height)
            * Matrix3x2.CreateRotation((float)(-outward * pose.Tilt * Math.PI / 180))
            * Matrix3x2.CreateTranslation(anchor + new Vector2((float)(outward * pose.Out * em), (float)down));
    }

    /// <summary>
    /// One element as its pose has it: the whole of it (a reply's quote included) blurred, moved and faded together, as
    /// the Mac's <c>.blur</c>, <c>BubbleMotion</c> and <c>.opacity</c> take a composited view.
    /// </summary>
    private void DrawElement(in Placed placed, List<ThreadElement> elements, IReadOnlyList<ThreadMessage> messages, double time,
                             in ThreadPose pose, in ThreadFrame frame, double em, double stageHeight)
    {
        if (!(pose.Opacity > 0.002)) return;
        var motion = Motion(placed, pose, em, stageHeight) * _offset;
        var element = elements[placed.Element];
        var layer = pose.Opacity < 0.999;
        if (layer)
        {
            _dc.Transform = Matrix3x2.Identity;
            var parameters = new LayerParameters1
            {
                ContentBounds = new Vortice.RawRectF(-1e7f, -1e7f, 1e7f, 1e7f), MaskTransform = Matrix3x2.Identity,
                Opacity = (float)Math.Clamp(pose.Opacity, 0, 1), LayerOptions = LayerOptions1.None,
            };
            _dc.PushLayer(ref parameters, null);
        }
        try
        {
            var sigma = (float)(pose.Blur * em * 0.5);
            if (sigma < 0.2f)
            {
                DrawContents(placed, element, elements, messages, time, frame, motion);
                return;
            }
            // Recorded where it stands, blurred, then moved into its pose.
            using var list = _dc.CreateCommandList();
            var previous = _dc.Target;
            _dc.Target = list;
            try
            {
                DrawContents(placed, element, elements, messages, time, frame, Matrix3x2.Identity);
            }
            finally
            {
                _dc.Target = previous;
                previous?.Dispose();
            }
            list.Close();
            _blur ??= new Vortice.Direct2D1.Effects.GaussianBlur(_dc) { BorderMode = BorderMode.Soft, Optimization = GaussianBlurOptimization.Balanced };
            _blurOut ??= _blur.Output;
            _blur.SetInput(0, list, true);
            _blur.StandardDeviation = sigma;
            _dc.Transform = motion;
            _dc.DrawImage(_blurOut, InterpolationMode.Linear, CompositeMode.SourceOver);
            _blur.SetInput(0, null, true);
        }
        finally
        {
            if (layer)
            {
                _dc.Transform = Matrix3x2.Identity;
                _dc.PopLayer();
            }
        }
    }

    private void DrawContents(in Placed placed, ThreadElement element, List<ThreadElement> elements, IReadOnlyList<ThreadMessage> messages,
                              double time, in ThreadFrame frame, in Matrix3x2 world)
    {
        if (element.IsTyping) DrawTyping(placed, element, elements, messages, time, frame, world);
        else DrawBubble(placed, messages[element.Message], elements, messages, time, frame, world);
    }

    /// <summary>The typing bubble: three dots, in turn, on the side of the bubble it waits for.</summary>
    private void DrawTyping(in Placed placed, ThreadElement element, List<ThreadElement> elements, IReadOnlyList<ThreadMessage> messages,
                            double time, in ThreadFrame frame, in Matrix3x2 world)
    {
        var style = placed.Side == TextThread.SingerSide ? frame.Lead : frame.Reply;
        var size = placed.Size;
        var radius = (float)(size * TextThread.CornerEms);
        _dc.Transform = world;
        Fill(placed.Box, radius, style.Fill);
        var dot = size * 0.3;
        var x = placed.X + size * 0.62;
        var middle = placed.Y + placed.Height / 2;
        for (var i = 0; i < 3; i++)
        {
            var phase = (time - element.From - i * 0.16) / 1.1;
            var wave = Math.Max(0, Math.Sin(2 * Math.PI * phase));
            var lift = frame.ReduceMotion ? 0 : -size * 0.16 * wave;
            var colour = style.Dots with { W = style.Dots.W * (float)(0.4 + 0.6 * wave) };
            _brush.Color = new Color4(colour);
            _dc.FillEllipse(new Ellipse(new Vector2((float)(x + dot / 2), (float)(middle + lift)), (float)dot / 2, (float)dot / 2), _brush);
            x += dot + size * 0.2;
        }
        if (frame.Dock is { } dock && AvatarHere(placed.Element, placed.Side, false, elements, messages) is { } opacity)
            DrawAvatar(dock, placed, opacity, size, world);
    }

    /// <summary>One message bubble (a reply with its quote over it), its words or translation, reaction, countdown and
    /// (docked) the singer's picture.</summary>
    private void DrawBubble(in Placed placed, ThreadMessage message, List<ThreadElement> elements, IReadOnlyList<ThreadMessage> messages,
                            double time, in ThreadFrame frame, in Matrix3x2 world)
    {
        var size = placed.Size;
        var left = placed.Side == 0;
        // Received grey on the left, sent violet on the right.
        var style = placed.Side == TextThread.SingerSide ? frame.Lead : frame.Reply;
        var bubble = _layouts[message].Value;
        var box = placed.Box;
        if (placed.Quote is { } quote) DrawQuote(quote, placed, size, world);
        if (bubble.CardWidth > 0 && _cardArt.GetValueOrDefault(message.Id)?.Value is { } art)
        {
            DrawCard(placed, message, bubble, art, time, style, frame, world);
            if (TextThread.Count(message, time) is { } counted)
                DrawCount(message, counted, size, box, left, time, world, frame.ReduceMotion);
            if (frame.Dock is { } docked && AvatarHere(placed.Element, placed.Side, message.Backing, elements, messages) is { } shown)
                DrawAvatar(docked, placed, shown, size, world);
            return;
        }
        var reaction = _reactions.GetValueOrDefault(message.Id);
        var badge = size * TextThread.ReactionHeight;
        var ring = size * TextThread.ReactionRing;
        // The badge pops as the flying emoji lands in it.
        var pop = reaction is null ? 0
            : frame.ReduceMotion ? (time < reaction.Start ? 0 : Easing.Smoothstep((time - reaction.Start) / 0.2))
            : time < reaction.Start + TextThread.ReactionLand ? 0 : TextThread.Spring(time - reaction.Start - TextThread.ReactionLand, 0.4);
        var badgeCentre = new Vector2(
            (float)(left ? box.Left + (size * TextThread.ReactionWidth + ring * 2) / 2 + size * 0.35
                         : box.Right - (size * TextThread.ReactionWidth + ring * 2) / 2 - size * 0.35),
            (float)(box.Bottom - (badge + ring * 2) / 2 + badge * 0.74));

        // The bubble, with the ring round its badge cut through it, so the ring is the wallpaper's own colour.
        var shape = Bubble(box, placed.Corners, reaction is not null && pop > 0.001 ? (badgeCentre, pop, size) : null);
        _dc.Transform = Matrix3x2.CreateTranslation(box.Left, box.Top) * world;
        _brush.Color = new Color4(style.Fill);
        _dc.FillGeometry(shape, _brush);
        // Its faint edge, a point wide (the Mac's strokeBorder).
        if (style.Stroke.W > 0.002f)
        {
            _brush.Color = new Color4(style.Stroke);
            _dc.DrawGeometry(shape, _brush, frame.Scale);
        }

        DrawWords(message, bubble, box, time, style, world, frame);

        if (reaction is not null && pop > 0.001)
            DrawBadge(reaction, size, badgeCentre, pop, time, world, frame.ReduceMotion);
        if (reaction is not null && !frame.ReduceMotion)
            DrawFlight(reaction, size, box, left, time, world);
        if (TextThread.Count(message, time) is { } count)
            DrawCount(message, count, size, box, left, time, world, frame.ReduceMotion);
        if (frame.Dock is { } dock && AvatarHere(placed.Element, placed.Side, message.Backing, elements, messages) is { } opacity)
            DrawAvatar(dock, placed, opacity, size, world);
    }

    /// <summary>
    /// A picture card (the Mac's <c>MessageBubble</c> with a card): its picture over its words, clipped to the bubble's top
    /// corners, the words on the card's dark fill, the caption under them as the picture settles, and a faint edge over
    /// the whole, so a dark picture has one too.
    /// </summary>
    private void DrawCard(in Placed placed, ThreadMessage message, BubbleLayout bubble, CardArt art, double time, ThreadBubbleStyle style,
                          in ThreadFrame frame, in Matrix3x2 world)
    {
        var box = placed.Box;
        var size = bubble.Size;
        var shape = Bubble(box, placed.Corners, null);
        var origin = Matrix3x2.CreateTranslation(box.Left, box.Top) * world;
        _dc.Transform = origin;
        _brush.Color = new Color4((float)MessageCard.FillRed, (float)MessageCard.FillGreen, (float)MessageCard.FillBlue, 1);
        _dc.FillGeometry(shape, _brush);
        var top = Bubble(new Vortice.RawRectF(0, 0, (float)bubble.Width, (float)bubble.Art),
                         placed.Corners with { BottomLeading = 0, BottomTrailing = 0 }, null);
        var parameters = new LayerParameters1
        {
            ContentBounds = new Vortice.RawRectF(0, 0, (float)bubble.Width, (float)bubble.Art), GeometricMask = top,
            MaskAntialiasMode = AntialiasMode.PerPrimitive, MaskTransform = Matrix3x2.Identity, Opacity = 1, LayerOptions = LayerOptions1.None,
        };
        _dc.PushLayer(ref parameters, null);
        _dc.DrawBitmap(art.Bitmap, new Vortice.RawRectF(0, 0, art.Width, art.Height), 1, InterpolationMode.Linear, null, null);
        _dc.PopLayer();

        DrawWords(message, bubble, box, time, style, world, frame);

        // The caption: its symbol and a line, faint, coming in as the picture settles.
        var opacity = (float)(0.62 * Easing.Smoothstep((art.T - 0.35) / 0.35));
        if (opacity > 0.002f && bubble.CaptionText is { } text)
        {
            var rowTop = box.Top + bubble.Art + bubble.PadY + bubble.ContentHeight + bubble.PadBottom;
            var middle = (float)(rowTop + bubble.CaptionHeight / 2);
            var x = (float)(box.Left + bubble.PadX);
            var scale = WorldScale(world);
            if (bubble.CaptionSymbol is { } symbol)
            {
                symbol.Draw(_dc, Matrix3x2.CreateTranslation(x + symbol.Box.X / 2, middle) * world, scale, opacity, 0, GlowSpec.None, 0);
                x += symbol.Box.X + (float)(size * 0.18);
            }
            var fit = bubble.CaptionFit;
            var room = (float)(box.Right - bubble.PadX - x);
            var clip = text.Box.X * fit > room + 0.5f ? InkClip.Leading(room / (text.Box.X * fit), text.Box.X, false) : InkClip.None;
            text.Draw(_dc, Matrix3x2.CreateScale(fit) * Matrix3x2.CreateTranslation(x + text.Box.X * fit / 2, middle) * world, scale * fit,
                      opacity, 0, GlowSpec.None, 0, clip: clip);
        }

        _dc.Transform = origin;
        _brush.Color = new Color4(1, 1, 1, 0.1f);
        _dc.DrawGeometry(shape, _brush, frame.Scale);
    }

    /// <summary>
    /// What a reply answers, over its bubble, as Instagram shows it (the Mac's <c>ReplyQuote</c>): a tiny label, then the
    /// line small and faint in a box, with a bar down its outer edge.
    /// </summary>
    private void DrawQuote(in QuoteLayout quote, in Placed placed, double size, in Matrix3x2 world)
    {
        var left = placed.Side == 0;
        double edge = left ? placed.X : placed.X + placed.Width, top = placed.Y;
        var label = quote.Label;
        var labelX = left ? edge + size * 0.42 : edge - size * 0.42 - label.Box.X;
        label.Draw(_dc, Matrix3x2.CreateTranslation(new Vector2((float)labelX, (float)top) + label.Box / 2) * world,
                   WorldScale(world), 0.55f, 0, GlowSpec.None, 1);
        var rowTop = top + label.Box.Y + size * 0.16;
        var barX = left ? edge : edge - quote.Bar;
        var boxX = left ? edge + quote.Bar + size * 0.2 : edge - quote.Bar - size * 0.2 - quote.BoxWidth;
        _dc.Transform = world;
        Fill(new Vortice.RawRectF((float)boxX, (float)rowTop, (float)(boxX + quote.BoxWidth), (float)(rowTop + quote.BoxHeight)),
             (float)(size * 0.42), new Vector4((float)TextThread.Glass, (float)TextThread.Glass, (float)TextThread.Glass, 0.5f));
        Fill(new Vortice.RawRectF((float)barX, (float)rowTop, (float)(barX + quote.Bar), (float)(rowTop + quote.BoxHeight)),
             (float)(quote.Bar / 2), new Vector4(1, 1, 1, 0.35f));
        var text = quote.Text;
        text.Draw(_dc, Matrix3x2.CreateTranslation(new Vector2((float)(boxX + size * 0.44), (float)(rowTop + size * 0.26)) + text.Box / 2) * world,
                  WorldScale(world), 0.6f, 0, GlowSpec.None, 1);
    }

    private static float WorldScale(in Matrix3x2 world) => MathF.Sqrt(MathF.Abs(world.GetDeterminant()));

    /// <summary>
    /// The bubble's words: laid out whole from the start, each coming in as it is sung (a previewed next word joins
    /// faintly), swept from faint to white with a soft glow round what is sung; a line-timed or karaoke bubble shows
    /// whole. Each word's reading sits under it, swept with it; a translation's reply is its text.
    /// </summary>
    private void DrawWords(ThreadMessage message, BubbleLayout bubble, Vortice.RawRectF box, double time, ThreadBubbleStyle style,
                           in Matrix3x2 world, in ThreadFrame frame)
    {
        var size = bubble.WordSize;
        var onCard = bubble.CardWidth > 0;
        // A card's words from its leading edge, under its picture.
        var origin = onCard
            ? new Vector2((float)(box.Left + bubble.PadX), (float)(box.Top + bubble.Art + bubble.PadY))
            : new Vector2((float)(box.Left + bubble.PadX + Math.Max(0, (bubble.Width - 2 * bubble.PadX - bubble.ContentWidth) / 2)),
                          (float)(box.Top + bubble.PadY + Math.Max(0, (bubble.Height - 2 * bubble.PadY - bubble.ContentHeight) / 2)));
        if (bubble.Translation is { } note)
            note.Draw(_dc, Matrix3x2.CreateTranslation(origin + note.Box / 2) * world, WorldScale(world), style.Sung.W, 0, GlowSpec.None, 0);
        var glides = !message.Whole && frame.Glides;
        int? next = null;
        for (var i = 0; i < message.Words.Count; i++)
            if (message.Words[i].Start > time) { next = i; break; }
        for (var i = 0; i < message.Words.Count; i++)
        {
            var word = message.Words[i];
            var ink = bubble.Words[i];
            if (ink is null) continue;
            WordPresentation presentation;
            if (message.Whole)
            {
                presentation = WordPresentation.Whole;
            }
            else
            {
                var eligible = i > 0 ? message.Words[i - 1].Start : TextThread.Appear(message);
                presentation = TextThread.Presentation(word, i, next, time, frame.Reveal with { RevealsWords = true }, eligible);
            }
            // A word still to come is laid out (the bubble is its whole size from the start) but not drawn.
            if (!(time >= word.Start || presentation.Opacity > 0.001)) continue;
            var fit = bubble.Fits[i];
            var reading = bubble.Readings[i];
            var wordWidth = Math.Max(ink.Box.X, reading?.Box.X ?? 0) * fit;
            var topLeft = origin + bubble.Origins[i];
            var wordCentre = new Vector2((float)(topLeft.X + wordWidth / 2), topLeft.Y + ink.Box.Y * fit / 2);
            var foot = new Vector2(topLeft.X, topLeft.Y + (float)((ink.Box.Y + (reading is null ? 0 : size * 0.02 + reading.Box.Y)) * fit));

            // The word's entrance: the glide with Match the style, else the chosen entrance.
            var entrance = Matrix3x2.Identity;
            var opacity = 1.0;
            var blur = 0.0;
            if (glides)
            {
                // Before its onset (Show next word): faintly where its glide starts, below its place and small, not where
                // it will settle (owner, 1 Dec). From its onset that same copy glides up into place, no fainter than its
                // preview was. It is already there to read, so it doesn't come out of a blur. A word with a reading under
                // it rises from less far down: the whole drop put the reading over the bubble's foot (on a card, over its
                // caption).
                var glide = TextThread.Glide(word, time);
                var pose = TextThread.GlidePose(glide);
                var previewed = frame.Reveal.PreviewsNextWord;
                var dropShare = reading is null && !onCard ? 1 : TextThread.ReadingDropShare;
                opacity = glide <= 0 ? presentation.Opacity
                    : previewed ? Math.Max(pose.Opacity, Math.Min(presentation.Opacity, TextThread.PreviewGhost)) : pose.Opacity;
                if (!frame.ReduceMotion)
                {
                    entrance = Matrix3x2.CreateScale((float)pose.Scale, foot) * Matrix3x2.CreateTranslation(0, (float)(pose.Drop * dropShare * size));
                    if (!previewed) blur = pose.Blur * size;
                }
            }
            else if (!message.Whole)
            {
                var arrival = frame.Choice.For(CompositionKind.TextMessages, TimedWordKey.SeedOf(word.Text, word.Start)).Motion(CompositionKind.TextMessages);
                if (StageShared.ChosenEntrance(arrival, presentation.Progress, size, 1, frame.ReduceMotion) is { } chosen)
                    entrance = Matrix3x2.CreateTranslation(-wordCentre) * LyricEntrance(chosen) * Matrix3x2.CreateTranslation(wordCentre);
                opacity = presentation.Opacity;
                blur = arrival.Blur(presentation.Progress, frame.ReduceMotion) * frame.Scale;
            }
            // The word's action (its whole-word pose; the letters' own pass is the layouts').
            if (word.Accent.Action is not null && frame.ActionStrength > 0)
            {
                var acting = LivelyWord.Pose(word.Accent, time - word.Start, word.End - word.Start, frame.ActionStrength, frame.ReduceMotion);
                if (!acting.IsIdentity)
                {
                    entrance = Matrix3x2.CreateTranslation(-wordCentre)
                        * Matrix3x2.CreateScale((float)acting.Sx, (float)acting.Sy)
                        * Matrix3x2.CreateTranslation(wordCentre) * LivelyWord.Frame(acting, size, wordCentre) * entrance;
                    opacity *= acting.Opacity;
                }
            }
            var placedWorld = entrance * world;
            var worldScale = WorldScale(placedWorld);
            var wordWorld = Matrix3x2.CreateScale(fit) * Matrix3x2.CreateTranslation(wordCentre) * placedWorld;
            var progress = Math.Min(1, Math.Max(0, (time - word.Start) / Math.Max(0.12, word.End - word.Start)));
            var rightToLeft = bubble.RightToLeft[i];
            if (style.Sweeps)
            {
                ink.Draw(_dc, wordWorld, worldScale * fit, (float)(opacity * style.Rest.W), (float)blur, GlowSpec.None, 0);
                if (progress > 0)
                {
                    var glow = new GlowSpec(style.Sung with { W = (float)TextThread.GlowOpacity }, (float)(size * TextThread.GlowRadius * worldScale));
                    ink.Draw(_dc, wordWorld, worldScale * fit, (float)(opacity * style.Sung.W), (float)blur, glow, 0,
                             clip: InkClip.Leading(progress, ink.Box.X, rightToLeft));
                }
            }
            else
            {
                ink.Draw(_dc, wordWorld, worldScale * fit, (float)(opacity * style.Sung.W), (float)blur, GlowSpec.None, 0);
            }
            if (reading is not null)
            {
                var readingCentre = new Vector2(wordCentre.X, (float)(topLeft.Y + (ink.Box.Y + size * 0.02 + reading.Box.Y / 2) * fit));
                var readingWorld = Matrix3x2.CreateScale(fit) * Matrix3x2.CreateTranslation(readingCentre) * placedWorld;
                if (style.Sweeps)
                {
                    // Swept with its word: what is still to be sung waits as faint as the lyric over it, instead of
                    // standing lit from the first character.
                    var share = (float)ThreadBubbleStyle.ReadingShare;
                    reading.Draw(_dc, readingWorld, worldScale * fit, (float)(opacity * style.Rest.W) * share, (float)blur, GlowSpec.None, 0);
                    if (progress > 0)
                        reading.Draw(_dc, readingWorld, worldScale * fit, (float)(opacity * style.Sung.W) * share, (float)blur, GlowSpec.None, 0,
                                     clip: InkClip.Leading(progress, reading.Box.X, rightToLeft));
                }
                else
                {
                    reading.Draw(_dc, readingWorld, worldScale * fit, (float)(opacity * style.Reading.W), (float)blur, GlowSpec.None, 0);
                }
            }
        }
    }

    /// <summary>An entrance's transform about the word's centre (the layouts' <c>Entrance</c>).</summary>
    private static Matrix3x2 LyricEntrance(in EntranceTransform transform)
    {
        var fold = (float)Math.Cos(transform.Fold * Math.PI / 180);
        return Matrix3x2.CreateScale((float)transform.Scale, (float)transform.Scale * fold)
            * Matrix3x2.CreateRotation((float)(transform.Turn * Math.PI / 180))
            * Matrix3x2.CreateTranslation((float)transform.OffsetX, (float)transform.OffsetY);
    }

    // ---- Reactions --------------------------------------------------------------------------------------------------

    /// <summary>The reaction's emoji, or its symbol where there is none.</summary>
    private Ink? ReactionInk(ThreadReaction reaction, double size) =>
        reaction.Emoji is { } emoji ? Text(emoji, size * 0.8, shadow: true) : Symbol(reaction.Symbol, size * 0.54);

    /// <summary>The reaction badge, a dark pill over the bubble's outer foot, holding the word's colour emoji.</summary>
    private void DrawBadge(ThreadReaction reaction, double size, Vector2 centre, double pop, double time, in Matrix3x2 world, bool reduceMotion)
    {
        var popped = Matrix3x2.CreateScale((float)pop, centre) * world;
        _dc.Transform = popped;
        double width = size * TextThread.ReactionWidth, height = size * TextThread.ReactionHeight;
        var radius = (float)TextThread.ReactionCorner(size);
        Fill(new Vortice.RawRectF((float)(centre.X - width / 2), (float)(centre.Y - height / 2), (float)(centre.X + width / 2), (float)(centre.Y + height / 2)),
             radius, new Vector4((float)TextThread.ReactionFill, (float)TextThread.ReactionFill, (float)TextThread.ReactionFill, 1));
        // The emoji takes over from the flying one as that lands and settles with a bounce; under Reduce Motion it fades in.
        var elapsed = time - reaction.Start - TextThread.FlightEnd;
        var since = elapsed + TextThread.FlightEnd - TextThread.ReactionLand;
        var scale = reduceMotion ? 1 : elapsed < 0 ? 0 : TextThread.Spring(elapsed, 1.3);
        var opacity = reduceMotion ? Easing.Smoothstep(since / 0.25) : elapsed < 0 ? 0 : 1;
        if (!(opacity > 0.002) || !(scale > 0.001) || ReactionInk(reaction, size) is not { } ink) return;
        var inkWorld = Matrix3x2.CreateScale((float)scale) * Matrix3x2.CreateTranslation(centre) * popped;
        ink.Draw(_dc, inkWorld, MathF.Sqrt(MathF.Abs(inkWorld.GetDeterminant())), (float)opacity, 0, GlowSpec.None, 0);
    }

    /// <summary>
    /// The emoji's flight from over the bubble into its badge (<see cref="TextThread.Flight"/>): it pops up big just above
    /// the bubble, towards its outer side so the words stay readable, wobbles, then drops into the badge.
    /// </summary>
    private void DrawFlight(ThreadReaction reaction, double size, Vortice.RawRectF box, bool left, double time, in Matrix3x2 world)
    {
        var flight = TextThread.Flight(time - reaction.Start);
        if (!flight.Shown || !(flight.Scale > 0.001) || ReactionInk(reaction, size) is not { } ink) return;
        double width = box.Right - box.Left, height = box.Bottom - box.Top;
        double badge = size * TextThread.ReactionHeight, ring = size * TextThread.ReactionRing;
        var landX = size * 0.35 + (size * TextThread.ReactionWidth + ring * 2) / 2;
        var to = new Vector2((float)(left ? landX : width - landX), (float)(height - (badge + ring * 2) / 2 + badge * 0.74));
        var from = new Vector2((float)(left ? Math.Min(width * 0.35, size * 3) : Math.Max(width * 0.65, width - size * 3)), (float)(-size * 0.75));
        var at = new Vector2(box.Left, box.Top) + from + (to - from) * (float)flight.Travel;
        var inkWorld = Matrix3x2.CreateScale((float)flight.Scale) * Matrix3x2.CreateRotation((float)(flight.Angle * Math.PI / 180))
            * Matrix3x2.CreateTranslation(at) * world;
        ink.Draw(_dc, inkWorld, MathF.Sqrt(MathF.Abs(inkWorld.GetDeterminant())), 1, 0, GlowSpec.None, 1);
    }

    /// <summary>Karaoke: 3, 2, 1 into the line, on its top outer corner, each number popping in as it comes up.</summary>
    private void DrawCount(ThreadMessage message, int count, double size, Vortice.RawRectF box, bool left, double time, in Matrix3x2 world,
                           bool reduceMotion)
    {
        var since = time - Math.Max(message.Countdown ?? double.NegativeInfinity, message.Start - count);
        var scale = reduceMotion ? 1 : TextThread.Spring(since, 0.6);
        var radius = size * 0.55;
        var centre = new Vector2((float)(left ? box.Left + radius - size * 0.3 : box.Right - radius + size * 0.3), (float)(box.Top + radius - size * 0.4));
        var popped = Matrix3x2.CreateScale((float)scale, centre) * world;
        _dc.Transform = popped;
        var grey = (float)TextThread.Badge;
        _brush.Color = new Color4(grey, grey, grey, 1);
        _dc.FillEllipse(new Ellipse(centre, (float)radius, (float)radius), _brush);
        var number = Text(count.ToString(System.Globalization.CultureInfo.InvariantCulture), size * 0.62, face: Face.Hero);
        number.Draw(_dc, Matrix3x2.CreateTranslation(centre) * popped, (float)scale, 1, 0, GlowSpec.None, 0);
    }

    // ---- Docked: the singer's picture ---------------------------------------------------------------------------------

    /// <summary>
    /// The singer's picture on this element, docked: the last of a run of the singer's bubbles (a typing bubble after them
    /// carries it on), fading out as the next one of the run comes in. Null where it is not drawn.
    /// </summary>
    private double? AvatarHere(int index, int side, bool backing, List<ThreadElement> elements, IReadOnlyList<ThreadMessage> messages)
    {
        if (backing || side != TextThread.SingerSide) return null;
        if (index + 1 >= elements.Count) return 1;
        var next = elements[index + 1];
        var continues = next.IsTyping || (TextThread.Side(messages[next.Message]) == side && !messages[next.Message].Backing);
        if (!continues) return 1;
        var opacity = Math.Max(0, 1 - _poses[index + 1].Opacity);
        return opacity > 0.001 ? opacity : null;
    }

    /// <summary>The song's cover, square with round corners, beside the element's foot (the grey stand-in without one).</summary>
    private void DrawAvatar(ThreadDocking dock, in Placed placed, double opacity, double em, in Matrix3x2 world)
    {
        var scale = em / TextThread.DockType;
        // Docked bubbles are the singer's size; a backing reply never carries the picture.
        var size = TextThread.DockAvatar * scale;
        var gap = TextThread.DockAvatarGap * scale;
        var bottom = placed.Box.Bottom;
        var rect = new Vortice.RawRectF(placed.Box.Left - (float)(gap + size), (float)(bottom - size), placed.Box.Left - (float)gap, bottom);
        var radius = (float)(size * 0.16);
        _dc.Transform = world;
        Fill(rect, radius, new Vector4(0.2f, 0.2f, 0.2f, (float)opacity));
        if (dock.Avatar is not { } image) return;
        using var clip = _factory.CreateRoundedRectangleGeometry(new RoundedRectangle(rect, radius, radius));
        var parameters = new LayerParameters1
        {
            ContentBounds = rect, GeometricMask = clip, MaskAntialiasMode = AntialiasMode.PerPrimitive, MaskTransform = Matrix3x2.Identity,
            Opacity = (float)Math.Clamp(opacity, 0, 1), LayerOptions = LayerOptions1.None,
        };
        _dc.PushLayer(ref parameters, null);
        try
        {
            // Filling the square (aspect fill).
            var pixel = image.Size;
            var cover = Math.Max(size / Math.Max(1, pixel.Width), size / Math.Max(1, pixel.Height));
            double w = pixel.Width * cover, h = pixel.Height * cover;
            var x = rect.Left + (size - w) / 2;
            var y = rect.Top + (size - h) / 2;
            _dc.DrawBitmap(image, new Vortice.RawRectF((float)x, (float)y, (float)(x + w), (float)(y + h)), 1, BitmapInterpolationMode.Linear, null);
        }
        finally
        {
            _dc.PopLayer();
        }
    }

    // ---- Docked: the chat screen's panels ------------------------------------------------------------------------------

    /// <summary>
    /// The chat screen's sidebar and header as the wallpaper draws them (the Mac's <c>ChatChrome</c> under its panels):
    /// their fill and dividers, at <paramref name="scale"/> pixels a point. Their contents are the windows' over them.
    /// </summary>
    public void Panels(in ChatScreenParts parts, float scale)
    {
        _dc.Transform = Matrix3x2.Identity;
        var fill = new Vector4((float)ChatChromeGeometry.PanelWhite, (float)ChatChromeGeometry.PanelWhite, (float)ChatChromeGeometry.PanelWhite, 1);
        var divider = new Vector4(1, 1, 1, (float)ChatChromeGeometry.DividerOpacity);
        var line = Math.Max(1, (int)Math.Round(scale));
        if (parts.Sidebar is { } side)
        {
            var (l, t, r, b) = ChatScreenLayout.Pixels(side, scale);
            Fill(new Vortice.RawRectF(l, t, r, b), 0, fill);
            Fill(new Vortice.RawRectF(r - line, t, r, b), 0, divider);
        }
        var (hl, ht, hr, hb) = ChatScreenLayout.Pixels(parts.Header, scale);
        Fill(new Vortice.RawRectF(hl, ht, hr, hb), 0, fill);
        Fill(new Vortice.RawRectF(hl, hb - line, hr, hb), 0, divider);
    }

    // ---- Shapes -----------------------------------------------------------------------------------------------------

    private void Fill(Vortice.RawRectF rect, float radius, Vector4 colour)
    {
        _brush.Color = new Color4(colour);
        _dc.FillRoundedRectangle(new RoundedRectangle(rect, radius, radius), _brush);
    }

    /// <summary>
    /// A bubble's shape, the size of <paramref name="box"/> with its top-left at the origin, with its own corner radii, and
    /// the reaction ring's pill cut out of it when <paramref name="cut"/> is set. Cached: a settled bubble's shape is made
    /// once.
    /// </summary>
    private ID2D1Geometry Bubble(Vortice.RawRectF box, ThreadCorners corners, (Vector2 Centre, double Pop, double Size)? cut)
    {
        static int Q(double value) => (int)Math.Round(value * 2);
        float w = box.Right - box.Left, h = box.Bottom - box.Top;
        var limit = Math.Min(w, h) / 2;
        float tl = (float)Math.Min(corners.TopLeading, limit), bl = (float)Math.Min(corners.BottomLeading, limit),
              br = (float)Math.Min(corners.BottomTrailing, limit), tr = (float)Math.Min(corners.TopTrailing, limit);
        double cutW = 0, cutH = 0, cutR = 0;
        Vector2 cutAt = default;
        if (cut is { } ring)
        {
            var grow = ring.Size * TextThread.ReactionRing;
            cutW = (ring.Size * TextThread.ReactionWidth + grow * 2) * ring.Pop;
            cutH = (ring.Size * TextThread.ReactionHeight + grow * 2) * ring.Pop;
            cutR = TextThread.ReactionCorner(ring.Size, grow) * ring.Pop;
            cutAt = ring.Centre - new Vector2(box.Left, box.Top);
        }
        var key = new GeometryKey(Q(w), Q(h), Q(tl), Q(bl), Q(br), Q(tr), Q(cutAt.X), Q(cutAt.Y), Q(cutW), Q(cutH), Q(cutR));
        if (!_shapes.TryGetValue(key, out var found))
        {
            var path = _factory.CreatePathGeometry();
            using (var sink = path.Open())
            {
                sink.BeginFigure(new Vector2(tl, 0), FigureBegin.Filled);
                sink.AddLine(new Vector2(w - tr, 0));
                Arc(sink, new Vector2(w, tr), tr);
                sink.AddLine(new Vector2(w, h - br));
                Arc(sink, new Vector2(w - br, h), br);
                sink.AddLine(new Vector2(bl, h));
                Arc(sink, new Vector2(0, h - bl), bl);
                sink.AddLine(new Vector2(0, tl));
                Arc(sink, new Vector2(tl, 0), tl);
                sink.EndFigure(FigureEnd.Closed);
                sink.Close();
            }
            ID2D1Geometry shape = path;
            if (cutW > 0.5 && cutH > 0.5)
            {
                using var pill = _factory.CreateRoundedRectangleGeometry(new RoundedRectangle(
                    new Vortice.RawRectF((float)(cutAt.X - cutW / 2), (float)(cutAt.Y - cutH / 2), (float)(cutAt.X + cutW / 2), (float)(cutAt.Y + cutH / 2)),
                    (float)cutR, (float)cutR));
                var cutOut = _factory.CreatePathGeometry();
                using (var sink = cutOut.Open())
                {
                    path.CombineWithGeometry(pill, CombineMode.Exclude, null, 0.25f, sink);
                    sink.Close();
                }
                path.Dispose();
                shape = cutOut;
            }
            found = new Entry<ID2D1Geometry>(shape);
            _shapes[key] = found;
        }
        found.Used = _frame;
        // At the origin: the caller places it at the box's corner.
        return found.Value;
    }

    private static void Arc(ID2D1GeometrySink sink, Vector2 to, float radius)
    {
        if (radius <= 0.01f) sink.AddLine(to);
        else sink.AddArc(new ArcSegment { Point = to, Size = new Vortice.Mathematics.Size(radius, radius), RotationAngle = 0, SweepDirection = SweepDirection.Clockwise, ArcSize = ArcSize.Small });
    }

    /// <summary>Drops what has not been drawn for a while.</summary>
    private void Trim()
    {
        if (_frame % 120 != 0) return;
        var stale = _frame - 240;
        foreach (var (key, entry) in _inks.ToArray())
            if (entry.Used < stale) { entry.Value.Dispose(); _inks.Remove(key); }
        foreach (var (key, entry) in _shapes.ToArray())
            if (entry.Used < stale) { entry.Value.Dispose(); _shapes.Remove(key); }
        foreach (var (key, entry) in _layouts.ToArray())
            if (entry.Used < stale) _layouts.Remove(key);
        foreach (var (key, entry) in _cardArt.ToArray())
            if (entry.Used < stale) { entry.Value.Bitmap.Dispose(); _cardArt.Remove(key); }
        foreach (var (key, entry) in _photos.ToArray())
            if (entry.Used < stale) { entry.Value.Dispose(); _photos.Remove(key); }
    }
}
