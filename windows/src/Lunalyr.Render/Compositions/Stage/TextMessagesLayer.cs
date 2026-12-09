// Text messages, the lyric layout (the Mac's LyricLayer.textThread in LyricLayerView.swift, Test Builds 180–191): Lunalyr's
// own code, ported as it is. The lines up to the one after the current, as bubbles with their backing replies,
// reactions, readings and translations; the song's credits reply among them; the typing bubble takes the interlude
// dots' place; a line that pictures something arrives as a picture card when its picture is here in time (Test Build
// 199's MessageCard, without the views from above). Drawn by TextThreadPainter.

using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Render.Scene;
using Vortice.Direct2D1;

namespace Lunalyr.Render.Compositions.Stage;

/// <summary>
/// The Text messages layer. The shared lyric stage still runs underneath for everything a layout shares (the scene, the
/// opening title, plain lyrics, status text, Karaoke mode), but with the credits, interlude dots and translations the
/// thread carries itself turned off, and it sets no lines (the layout fills the stage, drawing nothing per line); the
/// thread is drawn over it.
/// </summary>
internal sealed class TextMessagesLayer : LyricCompositionLayer, IRenderLayer
{
    private readonly CategoryLogger _log;
    private readonly Func<ChatDock?> _dock;
    private readonly Func<bool> _messageCards;
    private readonly MessageCardPictures _pictures;
    private TextThreadPainter? _painter;
    private bool _logged;

    /// <param name="dock">The chat screen, read each frame on the main display (null: not docked).</param>
    /// <param name="messageCards">The "Picture cards" setting (<see cref="MessageCard.SettingKey"/>), read each frame
    /// (null: on).</param>
    /// <param name="pictures">The cards' photographs (null: the bundled ones, <see cref="MessageCardPhotos.Shared"/>).</param>
    public TextMessagesLayer(IWordBreaker breaker, Logger? logger, Func<ChatDock?>? dock = null, Func<bool>? messageCards = null,
                             MessageCardPictures? pictures = null)
        : base(CompositionKind.TextMessages, breaker, logger)
    {
        _log = (logger ?? Logger.Null).Render;
        _dock = dock ?? (static () => null);
        _messageCards = messageCards ?? (static () => true);
        _pictures = pictures ?? MessageCardPhotos.Shared;
    }

    // ---- The shared stage, quieted ------------------------------------------------------------------------------------

    private SceneSnapshot? _quietSource;
    private SceneSnapshot? _quiet;
    private bool _quietDocked;

    /// <summary>
    /// The scene the shared stage draws: no credits, interlude dots or translations, which the thread has as replies, its
    /// typing bubble and its bubbles' notes; docked, no opening title either (the chat screen's header names the song).
    /// The same object while the scene is (the stage keys its work on it).
    /// </summary>
    private SceneSnapshot Quiet(SceneSnapshot scene, bool docked)
    {
        if (ReferenceEquals(scene, _quietSource) && docked == _quietDocked && _quiet is not null) return _quiet;
        _quietSource = scene;
        _quietDocked = docked;
        var style = scene.Style with { Credits = false, Interludes = false, Translations = false };
        if (docked) style = style with { OpeningTitle = false };
        _quiet = style == scene.Style ? scene : scene with { Style = style };
        return _quiet;
    }

    void IRenderLayer.Render(in FrameContext frame)
    {
        var scene = frame.Scene;
        // Karaoke mode and the floating title card's own window draw as the shared stage has them.
        var threaded = !scene.Karaoke && !scene.Style.FloatingTitleOnly;
        if (!threaded)
        {
            Render(frame);
            return;
        }
        // Docked into the chat screen's chat: on the main display's wallpaper only, never in a floating window.
        var dock = frame.IsMainDisplay && scene.Style.FloatingTextSize is null ? _dock() : null;
        Render(frame with { Scene = Quiet(scene, dock is not null) });
        var dc = frame.Dc;
        var saved = dc.Transform;
        try
        {
            DrawThread(frame, dock);
        }
        catch (Exception exception) when (exception is not OutOfMemoryException)
        {
            if (!_logged) _log.Error("The Text messages layer could not draw its thread", exception);
            _logged = true;
        }
        finally
        {
            dc.Transform = saved;
        }
    }

    /// <summary>The stage sets no lines of its own: the thread is the layout.</summary>
    protected override bool StagePrepared(int row) => true;

    protected override void Invalidate()
    {
        base.Invalidate();
        _painter?.Dispose();
        _painter = null;
        _messagesKey = default;
        _messages.Clear();
        _sides = null;
        _reactions = [];
        _credits = null;
        _avatar?.Dispose();
        _avatar = null;
        _avatarFor = null;
        _songCards.Clear();
    }

    // ---- The thread -----------------------------------------------------------------------------------------------

    private readonly List<ThreadMessage> _messages = [];
    private (LyricSheet? Sheet, int Low, int High, int Credits, bool Docked, LyricStyle? Style) _messagesKey;
    private ThreadSides? _sides;
    private Dictionary<int, ThreadReaction> _reactions = [];
    private List<ThreadMessage>? _credits;
    private double _creditsWait = double.NaN;
    private static readonly List<ThreadMessage> NoCredits = [];

    private void DrawThread(in FrameContext frame, ChatDock? chat)
    {
        ThreadDocking? dock = null;
        if (chat is { } d)
        {
            // The chat screen's sidebar and header, drawn plain beneath the windows over them that draw their contents
            // and take the clicks; the thread docks in the chat under the header.
            var parts = d.Parts(frame.Size, frame.Scale);
            _painter ??= new TextThreadPainter(frame.Dc, frame.DWrite);
            _painter.Panels(parts, frame.Scale);
            var (left, top, right, bottom) = ChatScreenLayout.Pixels(parts.Pane, frame.Scale);
            if (right > left && bottom > top)
                dock = new ThreadDocking(new Vortice.RawRectF(left, top, right, bottom), Avatar(frame.Dc, frame.Scene.Cover));
        }
        var time = frame.SongSeconds;
        if (Sheet is not { Count: > 0 } sheet || !double.IsFinite(time) || SceneShown is null) return;
        if (frame.Scene.Lyrics is not LyricResult.Synced) return;
        var style = frame.Scene.Style;
        var lines = sheet.Lines;
        var index = Math.Clamp(sheet.Index.LineAt(time) ?? 0, 0, lines.Count - 1);
        var back = dock is null ? TextThread.LinesBack : TextThread.LinesBackDocked;
        var low = Math.Max(0, index - back);
        // Up to the next sung line, past any instrumental rows, so its typing bubble and bubble arrive on time.
        var high = Math.Min(lines.Count - 1, index + 1);
        while (high < lines.Count - 1 && !TextThread.IsSung(lines[high])) high++;
        var credits = CreditReplies(style, lines, frame.Scene);
        var from = lines[low].Start;
        var creditCount = 0;
        foreach (var credit in credits)
            if (credit.Start >= from - 30 && credit.Start <= time + 1) creditCount++;
        var key = (sheet, low, high, creditCount, dock is not null, style);
        if (key != _messagesKey)
        {
            _messagesKey = key;
            Build(sheet, low, high, style, credits, from, time);
        }
        _painter ??= new TextThreadPainter(frame.Dc, frame.DWrite);
        // The song's first sung line: the typing bubble waits in its lead-in.
        var first = lines.Count;
        foreach (var message in _messages)
            if (!message.Backing && message.Line < TextThread.CreditLines) first = Math.Min(first, message.Line);
        var songStart = true;
        for (var row = 0; row < Math.Min(first, lines.Count); row++)
            if (TextThread.IsSung(lines[row])) { songStart = false; break; }
        var ink = InkAt(time);
        Vector4? own = ink.Mode == LyricColourMode.CustomGradient ? LyricInks.Vector(Perceptual.ToColour(ink.Stops.S0)) : null;
        var stage = new Vortice.RawRectF(StageOrigin.X, StageOrigin.Y, StageOrigin.X + (float)Stage.Width, StageOrigin.Y + (float)Stage.Height);
        var em = dock is null
            ? TextThread.TypeSize(BaseSize * Metrics.UserScale, Stage.Width, Stage.Height)
            : TextThread.DockType * Scale * Metrics.UserScale;
        // The lines that arrive with a picture, if it is here in time; the call card names the song's artist, with its cover.
        var cards = _messageCards() ? ShownCards(lines, low, style.BackingVocals, time) : null;
        var caller = cards is { Count: > 0 }
            ? new ThreadCaller(Avatar(frame.Dc, frame.Scene.Cover), frame.Scene.Artist is { Length: > 0 } artist ? artist : "Unknown")
            : ThreadCaller.Unknown;
        _painter.Draw(_messages, time, new ThreadFrame
        {
            Stage = stage, Em = em, Lead = ThreadBubbleStyle.Grey, Reply = ThreadBubbleStyle.Violet(own),
            Typing = style.Interludes, SongStart = songStart, FootInset = TitleFootInset, ReduceMotion = ReduceMotion,
            Glides = Choice.Selected == WordArrival.Automatic, Choice = Choice, Reveal = Options,
            ActionStrength = style.ActionWords ? style.ActionStrength : 0, Scale = Scale, Dock = dock, Reactions = _reactions,
            Cards = cards, Caller = caller, Pictures = _pictures,
        });
    }

    // ---- Picture cards --------------------------------------------------------------------------------------------

    /// <summary>A song's cards, worked out once, and which came in with their picture (<see cref="MessageCardShow"/>).
    /// Two songs', for while one scene gives way to the next.</summary>
    private sealed record SongCards(IReadOnlyList<LyricLine> Lines, bool Lifts, Dictionary<int, MessageCard> Cards, MessageCardShow Show);
    private readonly List<SongCards> _songCards = [];

    /// <summary>The cards to draw among the rows from <paramref name="low"/>, by message id.</summary>
    private Dictionary<int, MessageCard>? ShownCards(IReadOnlyList<LyricLine> lines, int low, bool lifts, double time)
    {
        var song = _songCards.FirstOrDefault(known => ReferenceEquals(known.Lines, lines) && known.Lifts == lifts);
        if (song is null)
        {
            var chunks = (_sides ??= TextThread.Sides(lines)).Chunks;
            song = new SongCards(lines, lifts, MessageCard.Cards(MessageCard.Leads(lines, lifts, chunks)), new MessageCardShow());
            _songCards.Insert(0, song);
            if (_songCards.Count > 2) _songCards.RemoveAt(2);
        }
        if (song.Cards.Count == 0) return null;
        var rows = new Dictionary<int, MessageCard>();
        foreach (var (row, card) in song.Cards)
            if (row >= low) rows[row] = card;
        return song.Show.Shown(rows, row => lines[row].Start, time, _pictures);
    }

    // ---- Docked: the singer's picture ----------------------------------------------------------------------------

    private ID2D1Bitmap1? _avatar;
    private CoverArt? _avatarFor;

    /// <summary>The song's cover as the singer's picture (the Mac's <c>textThreadAvatar</c>), made once per cover.</summary>
    private unsafe ID2D1Bitmap1? Avatar(ID2D1DeviceContext dc, CoverArt? cover)
    {
        if (cover is null) return null;
        if (ReferenceEquals(cover, _avatarFor) && _avatar is not null) return _avatar;
        _avatar?.Dispose();
        _avatar = null;
        _avatarFor = cover;
        fixed (byte* pixels = cover.Pixels)
        {
            _avatar = dc.CreateBitmap(new Vortice.Mathematics.SizeI(cover.Width, cover.Height), (IntPtr)pixels, (uint)(cover.Width * 4),
                new BitmapProperties1(new Vortice.DCommon.PixelFormat(Vortice.DXGI.Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied),
                    96, 96, BitmapOptions.None));
        }
        return _avatar;
    }

    /// <summary>The thread's bubbles from row <paramref name="low"/> to <paramref name="high"/>, with the credits among them.</summary>
    private void Build(LyricSheet sheet, int low, int high, LyricStyle style, List<ThreadMessage> credits, double creditsFrom, double time)
    {
        _messages.Clear();
        var lines = sheet.Lines;
        // The main voice changes side every verse or chorus; backing replies, credits and a duet's second singer sit
        // across from it.
        var sides = _sides ??= TextThread.Sides(lines);
        // The lead bubbles just before the thread's first: only for its reactions.
        var context = new List<ThreadMessage>();
        var from = low;
        for (var back = 0; from > 0 && back < TextThread.ReactionRun;)
        {
            from--;
            if (TextThread.IsSung(lines[from])) back++;
        }
        for (var row = from; row <= Math.Max(low, high); row++)
        {
            var line = lines[row];
            if (!TextThread.IsSung(line)) continue;
            // "Instead": the readings in place of the words; "Below": each run's reading under it.
            var list = WordReadingList(row);
            var replaced = ReadingDisplay == RomanizationDisplay.Replace && list is { Count: > 0 };
            var words = replaced ? list! : line.Words;
            IReadOnlyList<bool> glue = replaced ? LyricRuns.Glue(line, words) : sheet.Glue[row];
            var accents = line.WordTimed ? Accents(row, words, glue, style) : null;
            var pairs = ReadingDisplay == RomanizationDisplay.Below && list is not null
                ? LyricReadingPairs.Shares(list, line.Words, glue) : null;
            var translation = style.Translations ? LineTranslations.Of(line) : null;
            foreach (var message in TextThread.Messages(row, words, glue, line.WordTimed, style.BackingVocals, accents, pairs, translation))
                (row >= low ? _messages : context).Add(sides.Placed(message));
        }
        context.AddRange(_messages);
        _reactions = TextThread.Reactions(context);
        // The song's credits reply in the thread, among the lines they came with.
        var added = false;
        foreach (var credit in credits)
        {
            if (!(credit.Start >= creditsFrom - 30 && credit.Start <= time + 1)) continue;
            _messages.Add(sides.Placed(credit));
            added = true;
        }
        if (added)
        {
            var ordered = _messages.Select((message, order) => (message, order))
                .OrderBy(pair => TextThread.Appear(pair.message)).ThenBy(pair => pair.order).Select(pair => pair.message).ToList();
            _messages.Clear();
            _messages.AddRange(ordered);
        }
    }

    /// <summary>A line's word symbols and action word, keyed by each run's first visible token (as the thread looks them up).</summary>
    private Dictionary<LyricWord, RunAccent>? Accents(int row, IReadOnlyList<LyricWord> words, IReadOnlyList<bool> glue, LyricStyle style)
    {
        if (!style.WordSymbols && !style.ActionWords) return null;
        var ranges = LyricRuns.Ranges(glue, words.Count);
        var texts = LyricRuns.Labels(words, glue);
        if (texts.Count != ranges.Count) return null;
        var plan = WordAccents.Plan(texts, style.WordSymbols, style.ActionWords, style.WordLists, style.ActionWords && GentleRow(row));
        var accents = new Dictionary<LyricWord, RunAccent>();
        for (var r = 0; r < ranges.Count; r++)
        {
            if (plan[r].IsEmpty) continue;
            var (start, end) = ranges[r];
            var lead = words[start];
            for (var i = start; i < end; i++)
                if (LyricRuns.IsVisible(words[i].Text)) { lead = words[i]; break; }
            accents[lead] = plan[r];
        }
        return accents;
    }

    /// <summary>The song's credits as replies (worked out once per song), when Credits is on.</summary>
    private List<ThreadMessage> CreditReplies(LyricStyle style, IReadOnlyList<LyricLine> lines, SceneSnapshot scene)
    {
        if (!style.Credits) return NoCredits;
        // They wait for the opening title to leave, as the stage's own credits do (the Mac's notBefore, 338853e).
        if (_credits is not null && CreditsWait == _creditsWait) return _credits;
        _creditsWait = CreditsWait;
        _messagesKey = default;
        return _credits = TextThread.Credits(CreditCues.Cues(lines, scene.Title, scene.Artist, EstimatedWords.Distributor(Breaker),
                                                             CreditsWait));
    }
}

/// <summary>Creates Text messages layers ("textMessages"): the lyrics as a chat thread.</summary>
/// <param name="messageCards">The "Picture cards" setting (<see cref="MessageCard.SettingKey"/>), read each frame (null: on).</param>
/// <param name="pictures">The cards' photographs (null: the bundled ones).</param>
public sealed class TextMessagesFactory(IWordBreaker? breaker = null, Logger? logger = null, Func<bool>? messageCards = null,
                                        MessageCardPictures? pictures = null) : IRenderLayerFactory
{
    public const string FactoryId = "textMessages";
    public string Id => FactoryId;
    public IRenderLayer Create() =>
        new TextMessagesLayer(breaker ?? SimpleWordBreaker.Instance, logger, TextThreadDock.Current, messageCards, pictures);
}
