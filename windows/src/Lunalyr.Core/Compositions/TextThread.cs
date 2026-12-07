// Text messages (the Mac's TextMessagesLayout.swift, Test Builds 180–191: its TextThread model, ThreadFlow's rows and
// the thread's grouped corners): Lunalyr's own code (git blame -w -M -C finds no line from the Verso import), ported as
// it is. The lyrics as a chat thread: each line a message bubble whose words come in as they are sung, earlier bubbles
// scrolling up; bracketed backing vocals (and the song's credits) reply from the other side as smaller violet bubbles; a
// song without backing vocals goes back and forth by verse and chorus; a long gap shows a typing bubble with three dots;
// a word symbol becomes one colour-emoji reaction on the bubble's corner. Every motion is a function of song time.
// Drawn by Lunalyr.Render's TextThreadPainter (the layout, Karaoke's Text messages look, and the chat screen's chat).

using System.Globalization;
using System.Text;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Parsing;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions;

/// <summary>One word or glued run in a bubble.</summary>
/// <param name="Key">The run's first visible token: what its accent and reading are planned under.</param>
public sealed record ThreadWord(string Text, double Start, double End, LyricWord Key)
{
    /// <summary>Its word symbol and action word, if it has either.</summary>
    public RunAccent Accent { get; init; }
    public string? Reading { get; init; }
    /// <summary>The run as one word (its text and times): what its reveal and preview are worked out from.</summary>
    public LyricWord Source { get; } = new(Text, Start, End);
}

/// <summary>One bubble: a line's lead words, or one of its backing groups (or a credit).</summary>
/// <param name="Line">The line's row in the song (credits from <see cref="TextThread.CreditLines"/>).</param>
/// <param name="Part">0 for the lead words; 1, 2… for backing groups.</param>
public sealed record ThreadMessage(int Line, int Part, IReadOnlyList<ThreadWord> Words, bool Backing, bool WordTimed)
{
    public string? Translation { get; init; }
    /// <summary>Karaoke: when the whole bubble arrives, ahead of its singing; null arrives with its first word.</summary>
    public double? Arrive { get; init; }
    /// <summary>Karaoke: when the count of 3, 2, 1 into this line starts.</summary>
    public double? Countdown { get; init; }
    /// <summary>Lead words drawn on the sent side, full size: every other chunk of a song with no backing vocals
    /// (<see cref="TextThread.AlternatingSides"/>).</summary>
    public bool Sent { get; init; }

    public double Start => Words.Count > 0 ? Words[0].Start : 0;
    /// <summary>Shown whole when it arrives (karaoke, or timed only by the line); otherwise it grows word by word.</summary>
    public bool Whole => Arrive is not null || !WordTimed;
    public double End
    {
        get
        {
            if (Words.Count == 0) return Start;
            var end = double.NegativeInfinity;
            foreach (var word in Words) end = Math.Max(end, word.End);
            return end;
        }
    }

    public int Id => unchecked(Line * 32 + Part);
}

/// <summary>A bubble's one reaction: the colour emoji for its word's symbol.</summary>
/// <param name="Action">The word's action, if any.</param>
public sealed record ThreadReaction(string Symbol, double Start, WordAction? Action = null)
{
    public string? Emoji => TextThread.Emoji(Symbol);
}

/// <summary>One element of the thread: a bubble (by its index in the messages), or the typing bubble.</summary>
public readonly record struct ThreadElement(int Message, double From, double To, bool IsTyping)
{
    public static ThreadElement Bubble(int message) => new(message, 0, 0, false);
    public static ThreadElement Typing(double from, double to) => new(-1, from, to, true);
}

/// <summary>A bubble's or typing bubble's pose: the room it takes in the thread, its opacity and scale, and whether it is drawn.</summary>
public readonly record struct ThreadPose(double Room, double Opacity, double Scale, bool Shown);

/// <summary>A word's glide into its bubble (<see cref="TextThread.GlidePose"/>): drop and blur in ems.</summary>
public readonly record struct WordGlide(double Scale, double Drop, double Opacity, double Blur);

/// <summary>The reaction's emoji flying from over the bubble into its badge (<see cref="TextThread.Flight"/>).</summary>
/// <param name="Scale">Against the emoji's size in its badge.</param>
/// <param name="Travel">0 over the bubble, 1 in the badge.</param>
/// <param name="Angle">Degrees.</param>
public readonly record struct ReactionFlight(bool Shown, double Scale, double Travel, double Angle);

/// <summary>A bubble's corner radii.</summary>
public readonly record struct ThreadCorners(double TopLeading, double BottomLeading, double BottomTrailing, double TopTrailing);

/// <summary>Karaoke's plan for one sung line, as the thread reads it (the Mac's <c>KaraokeSchedule.Entry</c>).</summary>
/// <param name="Line">The line in the song's lines.</param>
/// <param name="Appear">When the line has come in.</param>
/// <param name="Countdown">When the count of 3, 2, 1 into it starts (a verse's first line after a gap), or null.</param>
/// <param name="SungUntil">When its singing ends, backing words included.</param>
public readonly record struct ThreadKaraokeEntry(int Line, double Appear, double? Countdown, double SungUntil);

/// <summary>The Text messages layout's model: building the thread, its timing, its motion and its geometry.</summary>
public static class TextThread
{
    // ---- Building ---------------------------------------------------------------------------------------------------

    /// <summary>
    /// One line's bubbles: its lead words, then each bracketed backing group as a reply of its own (when
    /// <paramref name="liftsBacking"/>, the Backing vocals setting, lifts them out). <paramref name="accents"/> and
    /// <paramref name="readings"/> are keyed by the first visible token of each glued run.
    /// </summary>
    public static List<ThreadMessage> Messages(int line, IReadOnlyList<LyricWord> words, IReadOnlyList<bool> glue, bool wordTimed,
                                               bool liftsBacking, IReadOnlyDictionary<LyricWord, RunAccent>? accents = null,
                                               IReadOnlyDictionary<LyricWord, string>? readings = null, string? translation = null)
    {
        ArgumentNullException.ThrowIfNull(words);
        ArgumentNullException.ThrowIfNull(glue);
        var parts = new List<(IReadOnlyList<LyricWord> Words, IReadOnlyList<bool> Glue, bool Backing)>();
        if (liftsBacking && wordTimed)
        {
            var split = BackingVocals.Split(words, glue);
            parts.Add((split.Main, split.MainGlue, false));
            foreach (var group in split.Backing) parts.Add((group.Words, group.Glue, true));
        }
        else
        {
            parts.Add((words, glue, false));
        }
        var note = translation?.Trim();
        var result = new List<ThreadMessage>(parts.Count);
        for (var offset = 0; offset < parts.Count; offset++)
        {
            var part = parts[offset];
            var runs = Runs(part.Words, part.Glue, part.Backing ? null : accents, part.Backing ? null : readings);
            if (runs.Count == 0) continue;
            result.Add(new ThreadMessage(line, offset, runs, part.Backing, wordTimed)
            {
                Translation = part.Backing || string.IsNullOrEmpty(note) ? null : note,
            });
        }
        return result;
    }

    /// <summary>
    /// Glued tokens joined into one bubble word each (a syllable-timed "beau·ti·ful", a character-timed 夜空に); runs with
    /// nothing to read are left out.
    /// </summary>
    public static List<ThreadWord> Runs(IReadOnlyList<LyricWord> words, IReadOnlyList<bool> glue,
                                        IReadOnlyDictionary<LyricWord, RunAccent>? accents = null,
                                        IReadOnlyDictionary<LyricWord, string>? readings = null)
    {
        ArgumentNullException.ThrowIfNull(words);
        ArgumentNullException.ThrowIfNull(glue);
        var result = new List<ThreadWord>();
        foreach (var (start, end) in LyricRuns.Ranges(glue, words.Count))
        {
            var text = new StringBuilder();
            for (var i = start; i < end; i++) text.Append(words[i].Text);
            var joined = text.ToString().Trim();
            if (!LyricRuns.IsVisible(joined)) continue;
            var first = words[start];
            var last = words[end - 1];
            var lead = first;
            for (var i = start; i < end; i++)
                if (LyricRuns.IsVisible(words[i].Text)) { lead = words[i]; break; }
            var reading = new List<string>();
            if (readings is not null)
                for (var i = start; i < end; i++)
                    if (readings.TryGetValue(words[i], out var read)) reading.Add(read);
            var accent = default(RunAccent);
            if (accents is not null && !(accents.TryGetValue(lead, out accent) && !accent.IsEmpty))
                accents.TryGetValue(first, out accent);
            result.Add(new ThreadWord(joined, first.Start, Math.Max(last.End, first.Start), lead)
            {
                Accent = accent,
                Reading = reading.Count == 0 ? null : string.Join(" ", reading),
            });
        }
        return result;
    }

    /// <summary>
    /// Karaoke: the bubbles of the lines that have arrived at <paramref name="time"/> (at most <paramref name="keep"/>
    /// back) and the next one, each arriving whole at its entry's time, the lead with its countdown. Backing replies are
    /// lifted out as in the layout; there are no reactions or action words in Karaoke. <c>SongStart</c>: the first line is
    /// among them.
    /// </summary>
    /// <param name="readings">Word-by-word readings per line (one per word of the line), where the scene has them.</param>
    /// <param name="sent">Lines whose lead sits on the sent side (<see cref="AlternatingSides"/>).</param>
    public static (List<ThreadMessage> Messages, bool SongStart) Karaoke(IReadOnlyList<LyricLine> lines,
        IReadOnlyDictionary<int, IReadOnlyList<LyricWord>>? readings, IReadOnlyList<ThreadKaraokeEntry> entries, double time,
        int keep, IReadOnlySet<int>? sent = null)
    {
        ArgumentNullException.ThrowIfNull(lines);
        ArgumentNullException.ThrowIfNull(entries);
        var arrived = -1;
        for (var i = 0; i < entries.Count; i++)
            if (entries[i].Appear <= time) arrived = i;
        int low = Math.Max(0, arrived - keep), high = Math.Min(entries.Count - 1, arrived + 1);
        var messages = new List<ThreadMessage>();
        if (entries.Count == 0 || low > high) return (messages, true);
        for (var k = low; k <= high; k++)
        {
            var entry = entries[k];
            if (entry.Line < 0 || entry.Line >= lines.Count) continue;
            var line = lines[entry.Line];
            var glue = LyricRuns.Glue(line, line.Words);
            IReadOnlyList<LyricWord>? read = null;
            readings?.TryGetValue(entry.Line, out read);
            var pairs = LyricReadingPairs.Shares(read, line.Words, glue);
            foreach (var message in Messages(entry.Line, line.Words, glue, line.WordTimed, liftsBacking: true, readings: pairs))
            {
                messages.Add(message with
                {
                    Arrive = entry.Appear,
                    Countdown = message.Backing ? null : entry.Countdown,
                    Sent = !message.Backing && sent?.Contains(entry.Line) == true,
                });
            }
        }
        return (messages, low == 0);
    }

    /// <summary>A line with words to sing: not a break, a credit or an empty line.</summary>
    public static bool IsSung(LyricLine line) => !line.IsInstrumental && line.Credit != true && line.Words.Count > 0;

    /// <summary>
    /// A song with no backing vocals or duet goes back and forth instead (owner, 30 Nov: "alternate every chorus/verse
    /// chunk"): its sung lines fall into chunks, and every other chunk is sent. A chunk ends at an instrumental or blank
    /// row, a gap of <see cref="TypingGap"/> or more, or where the lines turn from a chorus (lines the song sings more
    /// than once) to a verse or back. Empty for a song with backing vocals: they reply.
    /// </summary>
    public static HashSet<int> AlternatingSides(IReadOnlyList<LyricLine> lines, bool liftsBacking)
    {
        ArgumentNullException.ThrowIfNull(lines);
        var sung = new List<int>();
        for (var row = 0; row < lines.Count; row++)
            if (IsSung(lines[row])) sung.Add(row);
        var result = new HashSet<int>();
        if (liftsBacking)
            foreach (var row in sung)
            {
                var words = lines[row].Words;
                if (lines[row].WordTimed && BackingVocals.Split(words, LyricRuns.Glue(lines[row], words)).Backing.Count > 0) return result;
            }
        var keys = new Dictionary<int, string>(sung.Count);
        var counts = new Dictionary<string, int>(StringComparer.Ordinal);
        foreach (var row in sung)
        {
            var key = ChunkKey(lines[row].Text);
            keys[row] = key;
            counts[key] = counts.GetValueOrDefault(key) + 1;
        }
        bool Chorus(int row) => counts.GetValueOrDefault(keys[row]) > 1;
        var sent = false;
        int? previous = null;
        foreach (var row in sung)
        {
            if (previous is { } before)
            {
                var rest = false;
                for (var between = before + 1; between < row; between++)
                    if (lines[between].IsInstrumental || string.IsNullOrWhiteSpace(lines[between].Text)) rest = true;
                var gap = lines[row].Start - lines[before].End >= TypingGap;
                if (rest || gap || Chorus(row) != Chorus(before)) sent = !sent;
            }
            if (sent) result.Add(row);
            previous = row;
        }
        return result;
    }

    /// <summary>A line's text lowercased, letters, marks and numbers only: how a chorus line is recognised again.</summary>
    private static string ChunkKey(string text)
    {
        var kept = new StringBuilder(text.Length);
        foreach (var rune in text.ToLowerInvariant().EnumerateRunes())
        {
            var category = Rune.GetUnicodeCategory(rune);
            if (category is >= UnicodeCategory.UppercaseLetter and <= UnicodeCategory.OtherNumber) kept.Append(rune.ToString());
        }
        return kept.ToString();
    }

    /// <summary>
    /// The song's credits as replies (owner, 30 Nov: "the same as backing vocals"): each credit cue a small sent
    /// bubble, its words arriving as the cue spells them.
    /// </summary>
    public static List<ThreadMessage> Credits(IReadOnlyList<CreditCue> cues)
    {
        ArgumentNullException.ThrowIfNull(cues);
        var result = new List<ThreadMessage>(cues.Count);
        foreach (var cue in cues)
        {
            var runs = Runs(cue.Words, new bool[cue.Words.Count]);
            if (runs.Count == 0) continue;
            result.Add(new ThreadMessage(CreditLines + cue.Id, 0, runs, Backing: true, WordTimed: true));
        }
        return result;
    }

    /// <summary>Credit bubbles' line numbers start here, clear of the song's.</summary>
    public const int CreditLines = 1_000_000;

    /// <summary>
    /// The bubble's one reaction: of its words with a symbol, the first with a strong one (<see cref="LyricWordIcons"/>'s
    /// strong list), else the first. Backing replies wear none.
    /// </summary>
    public static ThreadReaction? Reaction(ThreadMessage message)
    {
        ArgumentNullException.ThrowIfNull(message);
        if (message.Backing) return null;
        ThreadWord? first = null, strong = null;
        foreach (var word in message.Words)
        {
            if (word.Accent.Symbol is null) continue;
            first ??= word;
            if (strong is null && LyricWordIcons.Entry(word.Text) is { Strong: true }) strong = word;
        }
        var chosen = strong ?? first;
        return chosen?.Accent.Symbol is { } symbol ? new ThreadReaction(symbol, chosen.Start, chosen.Accent.Action) : null;
    }

    // ---- Timing -----------------------------------------------------------------------------------------------------

    /// <summary>A gap before a sung line at least this long shows the typing bubble.</summary>
    public const double TypingGap = 2.2;
    /// <summary>The typing bubble arrives this long after the last line ends.</summary>
    public const double TypingDelay = 0.45;
    /// <summary>Karaoke's countdown: a number a second, 3, 2, 1, into each verse (the Mac's <c>KaraokeSchedule.countFrom</c>).</summary>
    public const int CountFrom = 3;

    /// <summary>When a bubble pops in: with its first word's entrance, so it is never an empty pill for long.</summary>
    public static double Appear(ThreadMessage message) => message.Arrive ?? message.Start - 0.04;

    /// <summary>Karaoke: the number counting into <paramref name="message"/> at <paramref name="time"/> (3, 2, 1), or null.</summary>
    public static int? Count(ThreadMessage message, double time)
    {
        if (message.Countdown is not { } from || time < from || time >= message.Start) return null;
        return Math.Min(CountFrom, Math.Max(1, (int)Math.Ceiling(message.Start - time)));
    }

    /// <summary>
    /// Karaoke: whether the typing bubble is up at <paramref name="time"/> (the frame clock keeps its dots moving), by
    /// the entries' arrival times.
    /// </summary>
    public static bool Typing(IReadOnlyList<ThreadKaraokeEntry> entries, double time)
    {
        ArgumentNullException.ThrowIfNull(entries);
        var end = 0.0;
        foreach (var entry in entries)
        {
            if (entry.Appear - end >= TypingGap && time >= end + TypingDelay && time < entry.Appear + 0.2) return true;
            end = Math.Max(end, entry.SungUntil);
        }
        return false;
    }

    /// <summary>
    /// The thread's elements in order: each bubble, with a typing bubble before a lead bubble that follows a long enough
    /// gap (and before the song's first line). Backing replies never get one.
    /// </summary>
    public static List<ThreadElement> Elements(IReadOnlyList<ThreadMessage> messages, bool typing, bool songStart)
    {
        ArgumentNullException.ThrowIfNull(messages);
        var result = new List<ThreadElement>(messages.Count + 2);
        double? previousEnd = songStart ? 0 : null;
        for (var index = 0; index < messages.Count; index++)
        {
            var message = messages[index];
            var arrives = Appear(message);
            if (typing && !message.Backing && previousEnd is { } end && arrives - end >= TypingGap)
                result.Add(ThreadElement.Typing(end + TypingDelay, arrives));
            result.Add(ThreadElement.Bubble(index));
            previousEnd = Math.Max(previousEnd ?? message.End, message.End);
        }
        return result;
    }

    /// <summary>
    /// Whether the typing bubble is up at <paramref name="time"/> (the frame clock keeps its dots moving): between two
    /// sung lines far enough apart.
    /// </summary>
    public static bool Typing(IReadOnlyList<LyricLine> lines, double time)
    {
        ArgumentNullException.ThrowIfNull(lines);
        LyricLine? before = null, next = null;
        foreach (var line in lines)
        {
            if (!IsSung(line)) continue;
            if (line.Start > time) { next = line; break; }
            before = line;
        }
        if (next is null) return false;
        var end = 0.0;
        if (before is not null)
        {
            end = double.NegativeInfinity;
            foreach (var word in before.Words) end = Math.Max(end, word.End);
        }
        var arrives = next.Start - 0.04;
        return arrives - end >= TypingGap && time >= end + TypingDelay && time < arrives + 0.2;
    }

    /// <summary>1 − (1 − from) e^(−9t) cos(13t): a quick spring with a small overshoot.</summary>
    public static double Spring(double elapsed, double from)
    {
        if (!(elapsed > 0)) return from;
        return 1 - (1 - from) * Math.Exp(-9 * elapsed) * Math.Cos(13 * elapsed);
    }

    /// <summary>An element's pose at <paramref name="time"/>.</summary>
    public static ThreadPose Pose(ThreadElement element, IReadOnlyList<ThreadMessage> messages, double time, bool reduceMotion)
    {
        ArgumentNullException.ThrowIfNull(messages);
        if (!element.IsTyping)
        {
            var elapsed = time - Appear(messages[element.Message]);
            var room = Easing.Smoothstep(elapsed / 0.14);
            return new ThreadPose(room, Easing.Smoothstep(elapsed / (reduceMotion ? 0.25 : 0.1)),
                                  reduceMotion ? 1 : Spring(elapsed, 0.8), elapsed >= 0);
        }
        var arrive = Easing.Smoothstep((time - element.From) / 0.3);
        var leave = 1 - Easing.Smoothstep((time - element.To) / 0.18);
        return new ThreadPose(arrive * leave, arrive * leave, reduceMotion ? 1 : 0.8 + 0.2 * arrive,
                              time >= element.From && time < element.To + 0.18);
    }

    // ---- Look -------------------------------------------------------------------------------------------------------

    /// <summary>The replies' bubble: the violet the owner picked (29 Nov 2026), #747AF2, drawn as picked.</summary>
    public const double VioletRed = 0x74 / 255.0, VioletGreen = 0x7A / 255.0, VioletBlue = 0xF2 / 255.0;
    /// <summary>The singer's bubble (dark glass, at <see cref="GlassOpacity"/>), and its edge (white at <see cref="GlassEdge"/>).</summary>
    public const double Glass = 0.15, GlassOpacity = 0.85, GlassEdge = 0.07;
    /// <summary>The countdown's badge.</summary>
    public const double Badge = 0.3;
    /// <summary>The reaction badge: a dark pill, wider than tall, as a chat app's (owner, 30 Nov), in ems of the bubble's type.</summary>
    public const double ReactionFill = 0.2, ReactionHeight = 1.2, ReactionWidth = 1.8;
    /// <summary>The reaction pill's corner, in ems (grown by the ring round it).</summary>
    public static double ReactionCorner(double size, double grow = 0) => size * ReactionHeight * 0.45 + grow;
    /// <summary>The gap cut round the reaction badge, in ems.</summary>
    public const double ReactionRing = 0.13;
    /// <summary>Bubble type against the stage's base size.</summary>
    public const double TypeShare = 0.54;

    /// <summary>
    /// The bubbles' type size: <see cref="TypeShare"/> of the base, but small enough that a small stage (the floating
    /// lyrics, a narrow display) still holds a readable bubble and a few of them.
    /// </summary>
    public static double TypeSize(double baseSize, double stageWidth, double stageHeight) =>
        Math.Min(baseSize * TypeShare, Math.Min(stageWidth / 18, stageHeight / 7));

    /// <summary>Backing replies against the singer's type.</summary>
    public const double BackingShare = 0.78;
    /// <summary>The widest bubble: at most this share of the stage, or this many ems.</summary>
    public const double BubbleStageShare = 0.62, BubbleEms = 17.3;
    /// <summary>The thread's column against the widest bubble: room on the left for backing replies.</summary>
    public const double ColumnShare = 1.3;

    /// <summary>The singer's side: 0, the left, where a chat's received messages sit. Backing replies take the other.</summary>
    public const int SingerSide = 0;

    /// <summary>
    /// The widest bubble, the column, and how far the column sits right of the stage's centre: the singer's widest bubble
    /// is centred on the stage (they are most of the thread), and replies reach further out on the other side. The
    /// replies' side keeps 5 % of the stage clear at its edge: where the column is that wide, the singer's bubbles give up
    /// a little of their centring.
    /// </summary>
    public static (double MaxBubble, double Column, double Offset) Geometry(double stageWidth, double em)
    {
        var maxBubble = Math.Min(stageWidth * BubbleStageShare, em * BubbleEms);
        var column = Math.Min(stageWidth * 0.9, maxBubble * ColumnShare);
        var reach = Math.Min((column - maxBubble) / 2, Math.Max(0, (stageWidth * 0.9 - column) / 2));
        return (maxBubble, column, SingerSide == 0 ? reach : -reach);
    }

    /// <summary>The thread's type: the system face, regular, as a chat app sets its messages; it does not follow the lyric font.</summary>
    public const string ChatFace = "Segoe UI Variable Text";
    /// <summary>Where Windows 10 has no variable Segoe UI.</summary>
    public const string ChatFaceFallback = "Segoe UI";

    /// <summary>
    /// How a word comes into its bubble with Match the style (owner, 30 Nov: soft, "not springy", in "continual motion"):
    /// it fades in softly and keeps gliding up into place for as long as it is sung, arriving as it ends. The span is the
    /// word's own length, 0.2 to 1.6 s.
    /// </summary>
    public const double GlideShortest = 0.2, GlideLongest = 1.6;
    /// <summary>How faint a previewed word's copy is as the word glides in over it.</summary>
    public const double PreviewGhost = 0.3;
    /// <summary>Where it starts: this far below its place (ems), at this size.</summary>
    public const double GlideDrop = 0.6, GlideFrom = 0.8;
    /// <summary>It comes out of a blur this wide (in ems), sharpening as it glides.</summary>
    public const double GlideBlur = 0.12;
    /// <summary>How much of the span the fade takes.</summary>
    public const double GlideFade = 0.35;
    /// <summary>The glow round sung words: its opacity and radius (in ems).</summary>
    public const double GlowOpacity = 0.55, GlowRadius = 0.16;

    /// <summary>The word's progress through its glide: 0 at its onset, 1 as it ends.</summary>
    public static double Glide(ThreadWord word, double time)
    {
        ArgumentNullException.ThrowIfNull(word);
        var span = Math.Min(GlideLongest, Math.Max(GlideShortest, word.End - word.Start));
        return Math.Min(1, Math.Max(0, (time - word.Start) / span));
    }

    /// <summary>Eased out all the way (no overshoot, no stop before the end).</summary>
    public static WordGlide GlidePose(double progress)
    {
        if (!(progress > 0)) return new WordGlide(GlideFrom, GlideDrop, 0, GlideBlur);
        var eased = 1 - Math.Pow(1 - progress, 3);
        var fade = 1 - Math.Pow(1 - Math.Min(1, progress / GlideFade), 2);
        return new WordGlide(GlideFrom + (1 - GlideFrom) * eased, GlideDrop * (1 - eased), fade, GlideBlur * (1 - eased));
    }

    /// <summary>
    /// Docked: the thread laid out as a chat app lays out a desktop conversation (the chat screen; owner, 30 Nov: "lined
    /// up" with Instagram's messages, then 1.6x, then 2x their size). Received bubbles start after a picture column at the
    /// chat's left edge, sent ones end at its right edge, the newest at the foot, nothing faded. Sizes are the chat app's
    /// (15 pt text, 16 pt margins, a 28 pt picture 8 pt from its bubble) times <see cref="DockScale"/>.
    /// </summary>
    public const double DockScale = 2;
    public const double DockType = 15 * DockScale, DockEdge = 16 * DockScale, DockAvatar = 28 * DockScale, DockAvatarGap = 8 * DockScale;
    /// <summary>The widest docked bubble against the chat's width.</summary>
    public const double DockBubbleShare = 0.6;

    /// <summary>
    /// Docked: the widest bubble, the column the bubbles sit in, and the room before it (the edge and the picture
    /// column), for a chat <paramref name="width"/> wide with type <paramref name="em"/> (the size slider scales it all).
    /// </summary>
    public static (double MaxBubble, double Column, double Leading) DockGeometry(double width, double em)
    {
        var scale = em / DockType;
        var leading = (DockEdge + DockAvatar + DockAvatarGap) * scale;
        var column = Math.Max(0, width - leading - DockEdge * scale);
        return (Math.Min(column, width * DockBubbleShare), column, leading);
    }

    /// <summary>Bubble corners in ems of the bubble's type: round, short of a pill, and tight where one side's bubbles stack.</summary>
    public const double CornerEms = 0.55, TightEms = 0.2;

    /// <summary>
    /// Big round corners; tight ones on the sender's side where the bubble meets another from the same side (easing in
    /// as the one below arrives).
    /// </summary>
    public static ThreadCorners Corners(int side, double size, bool sameAbove, double sameBelow)
    {
        double big = size * CornerEms, tight = size * TightEms;
        var top = sameAbove ? tight : big;
        var bottom = big + (tight - big) * sameBelow;
        return side == 0 ? new ThreadCorners(top, bottom, big, big) : new ThreadCorners(big, big, bottom, top);
    }

    /// <summary>The singer on the received side (the left), backing replies and sent chunks on the other.</summary>
    public static int Side(ThreadMessage message)
    {
        ArgumentNullException.ThrowIfNull(message);
        return message.Backing || message.Sent ? 1 - SingerSide : SingerSide;
    }

    /// <summary>When the flying emoji reaches its badge, and when it is gone, in seconds after its word's onset.</summary>
    public const double ReactionLand = 0.6, FlightEnd = 0.72;
    /// <summary>The flying emoji's size at its biggest, against the badge's.</summary>
    public const double FlightScale = 2.4;

    /// <summary>
    /// A reaction comes in lively (owner, 30 Nov): its emoji pops up big just above the bubble with a wobble, then drops
    /// into its badge, which pops as it lands; <paramref name="t"/> is seconds after its word's onset.
    /// </summary>
    public static ReactionFlight Flight(double t)
    {
        if (!(t >= 0) || t >= FlightEnd) return new ReactionFlight(false, 0, 1, 0);
        var travel = Easing.Smoothstep((t - 0.4) / (ReactionLand - 0.4));
        var size = FlightScale + (1 - FlightScale) * travel;
        var angle = 16 * Math.Exp(-5 * t) * Math.Sin(17 * t);
        return new ReactionFlight(true, Math.Max(0, Spring(t, 0)) * size, travel, angle);
    }

    /// <summary>
    /// A colour emoji for a word symbol: the default lists' SF Symbols, outline or filled alike. Null for a symbol of the
    /// user's own with no match: the badge then shows the symbol itself.
    /// </summary>
    public static string? Emoji(string symbol)
    {
        ArgumentNullException.ThrowIfNull(symbol);
        var name = symbol.EndsWith(".fill", StringComparison.Ordinal) ? symbol[..^5] : symbol;
        return EmojiByBase.GetValueOrDefault(name);
    }

    /// <summary>Keyed by the symbol's name without ".fill". The phone is the red ☎️: 📞 is a dark receiver that disappears on the dark badge.</summary>
    public static readonly IReadOnlyDictionary<string, string> EmojiByBase = new Dictionary<string, string>(StringComparer.Ordinal)
    {
        ["airplane"] = "✈️", ["beach.umbrella"] = "🏖️", ["bed.double"] = "🛏️", ["bell"] = "🔔", ["bird"] = "🐦", ["bolt"] = "⚡️",
        ["book"] = "📖", ["bubble.left"] = "💬", ["building.2"] = "🏙️", ["camera"] = "📷", ["camera.macro"] = "🌸", ["car"] = "🚗",
        ["cat"] = "🐱", ["clock"] = "⏰", ["cloud"] = "☁️", ["cloud.bolt"] = "🌩️", ["cloud.bolt.rain"] = "⛈️", ["cloud.rain"] = "🌧️",
        ["crown"] = "👑", ["cup.and.saucer"] = "☕️", ["diamond"] = "💎", ["dog"] = "🐶", ["dollarsign"] = "💵",
        ["door.left.hand.open"] = "🚪", ["drop"] = "💧", ["envelope"] = "✉️", ["eye"] = "👀", ["ferry"] = "🛳️", ["figure.dance"] = "💃",
        ["figure.run"] = "🏃", ["figure.stand"] = "👨", ["figure.stand.dress"] = "👩", ["figure.walk"] = "🚶", ["flame"] = "🔥",
        ["gamecontroller"] = "🎮", ["gift"] = "🎁", ["globe"] = "🌍", ["hand.raised"] = "✋", ["heart"] = "❤️", ["heart.slash"] = "💔",
        ["house"] = "🏠", ["iphone"] = "📱", ["key"] = "🔑", ["leaf"] = "🍃", ["lightbulb"] = "💡", ["link"] = "🔗", ["lock"] = "🔒",
        ["message"] = "💬", ["moon"] = "🌙", ["moon.stars"] = "🌙", ["moon.zzz"] = "💤", ["mountain.2"] = "⛰️", ["mouth"] = "💋",
        ["music.note"] = "🎵", ["party.popper"] = "🎉", ["person"] = "🧍", ["phone"] = "☎️", ["photo"] = "🖼️", ["radio"] = "📻",
        ["rainbow"] = "🌈", ["road.lanes"] = "🛣️", ["sailboat"] = "⛵️", ["smoke"] = "🌫️", ["snowflake"] = "❄️", ["sparkles"] = "✨",
        ["star"] = "⭐️", ["sun.max"] = "☀️", ["theatermasks"] = "🎭", ["tram"] = "🚆", ["tree"] = "🌳", ["wand.and.stars"] = "🪄",
        ["water.waves"] = "🌊", ["waveform.path"] = "〰️", ["wind"] = "💨", ["window.vertical.closed"] = "🪟", ["wineglass"] = "🍷",
    };

    // ---- Rows within a bubble (the Mac's ThreadFlow) ------------------------------------------------------------------

    /// <summary>
    /// A row may run over by this much and still fit: a bubble is measured again at exactly its own width, and the sum of
    /// its words can come out a hair over it.
    /// </summary>
    public const double RowSlack = 1;

    /// <summary>A bubble's words wrapped into rows from the leading edge; a word wider than the bubble keeps a row of its own.</summary>
    public static List<List<int>> Rows(IReadOnlyList<double> widths, double maxWidth, double spacing)
    {
        ArgumentNullException.ThrowIfNull(widths);
        var rows = new List<List<int>> { new() };
        var used = 0.0;
        for (var index = 0; index < widths.Count; index++)
        {
            var row = rows[^1];
            var add = (row.Count == 0 ? 0 : spacing) + widths[index];
            if (row.Count > 0 && used + add > maxWidth + RowSlack)
            {
                rows.Add([index]);
                used = widths[index];
            }
            else
            {
                row.Add(index);
                used += add;
            }
        }
        return rows;
    }

    // ---- How many are kept ----------------------------------------------------------------------------------------

    /// <summary>How many of the newest elements are kept laid out; docked, enough to fill a tall chat to its top.</summary>
    public const int Kept = 9, KeptDocked = 40;
    /// <summary>How many lines back the thread is built from: more than it can show (docked, more again).</summary>
    public const int LinesBack = 10, LinesBackDocked = 30;
}
