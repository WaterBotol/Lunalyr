// Text messages (the Mac's TextMessagesLayout.swift, Test Builds 180–203: its TextThread model, ThreadFlow's rows and
// the thread's grouped corners): Lunalyr's own code (git blame -w -M -C finds no line from the Verso import), ported as
// it is. The lyrics as a chat thread: each line a message bubble whose words come in as they are sung, earlier bubbles
// scrolling up; the main voice changes side every verse or chorus (grey on the left, violet on the right), and bracketed
// backing vocals reply at full size from across their line's bubble, as do the song's credits (smaller) and a line's
// translation (small, quoting the line it answers); a long gap shows a typing bubble with three dots; a word symbol
// becomes one colour-emoji reaction on the bubble's corner, never the same one twice in a row. A bubble opens from a
// tilted sliver under its place (a verse's or chorus's first flies in from outside), and at a new section the old one's
// bubbles whip up and away together. Every motion is a function of song time.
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
/// <param name="Part">0 for the lead words; 1, 2… for backing groups (<see cref="TextThread.TranslationPart"/> for a
/// translation's reply).</param>
public sealed record ThreadMessage(int Line, int Part, IReadOnlyList<ThreadWord> Words, bool Backing, bool WordTimed)
{
    /// <summary>A translation's own bubble (<see cref="Part"/> is <see cref="TextThread.TranslationPart"/>): what it says.
    /// It replies from across its line's bubble, so it counts as <see cref="Backing"/>, has no words, and arrives at
    /// <see cref="Arrive"/>.</summary>
    public string? Translation { get; init; }
    /// <summary>When the line it translates is sung until.</summary>
    public double? Translates { get; init; }
    /// <summary>What that line says, shown faintly over its reply (a chat app's quoted reply).</summary>
    public string? Quote { get; init; }
    /// <summary>Karaoke: when the whole bubble arrives, ahead of its singing; null arrives with its first word.</summary>
    public double? Arrive { get; init; }
    /// <summary>Karaoke: when the count of 3, 2, 1 into this line starts.</summary>
    public double? Countdown { get; init; }
    /// <summary>On the sent side (the right, violet). The thread sets it from the song's <see cref="ThreadSides"/>; on its
    /// own a lead bubble is received and a backing reply or credit sent.</summary>
    public bool Sent { get; init; }
    /// <summary>The song's chunk (verse or chorus) it belongs to (<see cref="ThreadSides"/>): a reaction looks back only
    /// within it.</summary>
    public int Chunk { get; init; }

    public double Start => Words.Count > 0 ? Words[0].Start : Arrive ?? 0;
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

/// <summary>
/// A bubble's or typing bubble's pose (<see cref="TextThread.Pose"/>): the room it takes in the thread, how it stands
/// against its place, and whether it is drawn at all. The defaults are a settled bubble.
/// </summary>
public readonly record struct ThreadPose
{
    public double Room { get; init; } = 1;
    public double Opacity { get; init; } = 1;
    /// <summary>Its size across and up, from its side's bottom corner.</summary>
    public double Width { get; init; } = 1;
    public double Height { get; init; } = 1;
    /// <summary>Degrees, its inner end swinging down.</summary>
    public double Tilt { get; init; }
    /// <summary>Ems towards its own edge of the stage.</summary>
    public double Out { get; init; }
    /// <summary>Below its place, in its own heights.</summary>
    public double Drop { get; init; }
    /// <summary>Below its place, in ems.</summary>
    public double DropEms { get; init; }
    /// <summary>Above its place, in stage heights.</summary>
    public double Lift { get; init; }
    /// <summary>Ems.</summary>
    public double Blur { get; init; }
    public bool Shown { get; init; } = true;

    public ThreadPose() { }
}

/// <summary>
/// Where a thread's sections (verses and choruses, <see cref="ThreadMessage.Chunk"/>) turn over
/// (<see cref="TextThread.Sections"/>): the old section's bubbles whip up and away together, and the new one's first
/// flies in.
/// </summary>
public sealed class ThreadSections
{
    /// <summary>When each message starts to leave; null stays.</summary>
    public IReadOnlyList<double?> Leaves { get; init; } = [];
    /// <summary>Messages that fly in.</summary>
    public IReadOnlySet<int> Flies { get; init; } = new HashSet<int>();

    public static ThreadSections None { get; } = new();

    public double? Leave(int index) => index >= 0 && index < Leaves.Count ? Leaves[index] : null;
}

/// <summary>A word's glide into its bubble (<see cref="TextThread.GlidePose"/>): drop and blur in ems.</summary>
public readonly record struct WordGlide(double Scale, double Drop, double Opacity, double Blur);

/// <summary>
/// The thread's top edge (the Mac's <c>TextThread.TopEdge</c>): going up through <see cref="Zone"/> the bubbles blur more
/// and more, to a standard deviation of <see cref="Radius"/> at the top itself, and fade out over the last
/// <see cref="Fade"/> of it. All in pixels.
/// </summary>
public readonly record struct ThreadTopEdge(double Zone, double Fade, double Radius)
{
    /// <summary>The chat screen: three or four bubbles under its header.</summary>
    public static ThreadTopEdge Docked(double em, double height) =>
        new(Math.Min(em * 12, height * 0.45), Math.Min(em * 3.6, height * 0.15), em * 0.5);

    /// <summary>
    /// On the wallpaper, over the top of the thread's own <paramref name="height"/>; a short thread keeps its newest
    /// bubbles sharp. <paramref name="card"/>: how far its newest bubble is a picture card, which is taller.
    /// </summary>
    public static ThreadTopEdge Free(double em, double height, double card = 0)
    {
        var sharp = em * (8 + (CardSharpEms - 8) * card);
        return new ThreadTopEdge(Math.Max(height * 0.2, Math.Min(height * 0.56, height - sharp)), height * 0.22, em * 0.4);
    }

    /// <summary>How much of a free thread stays sharp over a picture card, in ems (the Mac's <c>MessageCard.sharpEms</c>).</summary>
    public const double CardSharpEms = 10.4;

    /// <summary>The blur's standard deviation <paramref name="y"/> below the edge's top: none from <see cref="Zone"/>
    /// down, <see cref="Radius"/> at the top itself.</summary>
    public double Sigma(double y) => y >= Zone || !(Zone > 0) ? 0 : Radius * Math.Pow(Math.Clamp(1 - y / Zone, 0, 1), 1.5);
}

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

/// <summary>
/// Which side each bubble of a song takes (<see cref="TextThread.Sides"/>; owner, 1 Dec: "always alternate every like
/// verse", and "credits, backing, duet always the opposite side of the main"). The main voice goes back and forth by
/// chunk (<see cref="MainSent"/>); a backing reply goes across from the lead bubble it answers, a credit across from the
/// main voice, and a duet's second singer takes the other side.
/// </summary>
public sealed class ThreadSides
{
    /// <summary>Sung rows whose main voice is on the sent side.</summary>
    public HashSet<int> MainSent { get; } = [];
    /// <summary>Rows sung by a duet's second singer (<see cref="LyricPart.Duet"/>).</summary>
    public HashSet<int> Duet { get; } = [];
    /// <summary>Each sung row's chunk, counting from 0.</summary>
    public Dictionary<int, int> Chunks { get; } = [];
    /// <summary>The row whose lead bubble a row's backing vocals answer: its own, or, for a row that is all backing vocals,
    /// the last one sung with lead words.</summary>
    public Dictionary<int, int> Leads { get; } = [];
    /// <summary>The sung rows and their starts, in order: a credit has no row, so it goes by the line being sung when it
    /// comes.</summary>
    public List<int> Rows { get; } = [];
    public List<double> Starts { get; } = [];

    /// <summary>Whether the main voice is on the sent side at <paramref name="time"/>: the last sung row begun by then (the
    /// first, before the song starts).</summary>
    public bool MainSentAt(double time)
    {
        if (Rows.Count == 0) return false;
        var index = Starts.FindLastIndex(start => start <= time + 0.05);
        return MainSent.Contains(index >= 0 ? Rows[index] : Rows[0]);
    }

    /// <summary><paramref name="message"/> with its side and chunk set.</summary>
    public ThreadMessage Placed(ThreadMessage message)
    {
        ArgumentNullException.ThrowIfNull(message);
        return message with
        {
            Sent = Sent(message),
            Chunk = message.Line >= TextThread.CreditLines ? 0 : Chunks.GetValueOrDefault(message.Line),
        };
    }

    /// <summary>Whether <paramref name="message"/> sits on the sent side: a backing reply across from the lead bubble it
    /// answers (owner, 2 Dec: "on the opposite side to the corresponding main line"), whoever sings that one.</summary>
    public bool Sent(ThreadMessage message)
    {
        ArgumentNullException.ThrowIfNull(message);
        if (message.Line >= TextThread.CreditLines) return !MainSentAt(message.Start);
        if (message.Backing) return !LeadSent(Leads.TryGetValue(message.Line, out var lead) ? lead : message.Line);
        return LeadSent(message.Line);
    }

    /// <summary>Whether <paramref name="row"/>'s lead bubble is sent: the main voice's side, or the other for a duet's
    /// second singer.</summary>
    public bool LeadSent(int row)
    {
        var main = MainSent.Contains(row);
        return Duet.Contains(row) ? !main : main;
    }
}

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
        var result = new List<ThreadMessage>(parts.Count + 1);
        for (var offset = 0; offset < parts.Count; offset++)
        {
            var part = parts[offset];
            var runs = Runs(part.Words, part.Glue, part.Backing ? null : accents, part.Backing ? null : readings);
            if (runs.Count == 0) continue;
            result.Add(new ThreadMessage(line, offset, runs, part.Backing, wordTimed) { Sent = part.Backing });
        }
        var lead = result.Find(message => !message.Backing);
        var note = translation?.Trim();
        if (lead is not null && !string.IsNullOrEmpty(note) && Normalised(note) != Normalised(string.Concat(words.Select(word => word.Text))))
        {
            var reply = new ThreadMessage(line, TranslationPart, [], Backing: true, WordTimed: false)
            {
                Translation = note, Translates = lead.End, Quote = Quoted(lead), Arrive = lead.Start + TranslationDelay, Sent = true,
            };
            var at = result.FindIndex(message => message.Backing && message.Start > Appear(reply));
            result.Insert(at < 0 ? result.Count : at, reply);
        }
        return result;
    }

    /// <summary>A bubble's words as one line of text: no spaces inside Japanese, Chinese or Thai.</summary>
    public static string Quoted(ThreadMessage message)
    {
        ArgumentNullException.ThrowIfNull(message);
        var text = new StringBuilder();
        foreach (var word in message.Words)
        {
            var joins = text.Length == 0
                || (LyricRuns.WrittenWithoutSpaces(word.Text) && LyricRuns.WrittenWithoutSpaces(LastCharacter(text.ToString())));
            if (!joins) text.Append(' ');
            text.Append(word.Text);
        }
        return text.ToString();
    }

    /// <summary>The last user-perceived character of <paramref name="text"/> (Swift's <c>suffix(1)</c>).</summary>
    private static string LastCharacter(string text)
    {
        if (text.Length == 0) return text;
        var start = 0;
        var enumerator = StringInfo.GetTextElementEnumerator(text);
        while (enumerator.MoveNext()) start = enumerator.ElementIndex;
        return text[start..];
    }

    /// <summary>A translation's reply comes this long after its line's first word.</summary>
    public const double TranslationDelay = 0.3;
    /// <summary>Its part in its line, past any backing group's.</summary>
    public const int TranslationPart = 31;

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
            // Each share already carries the space before it (LyricReadingPairs.Shares): joined with another, the
            // romaji was set with double spaces.
            var reading = new StringBuilder();
            if (readings is not null)
                for (var i = start; i < end; i++)
                    if (readings.TryGetValue(words[i], out var read)) reading.Append(read);
            var joinedReading = reading.ToString().Trim();
            var accent = default(RunAccent);
            if (accents is not null && !(accents.TryGetValue(lead, out accent) && !accent.IsEmpty))
                accents.TryGetValue(first, out accent);
            result.Add(new ThreadWord(joined, first.Start, Math.Max(last.End, first.Start), lead)
            {
                Accent = accent,
                Reading = joinedReading.Length == 0 ? null : joinedReading,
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
    /// <param name="sides">The song's sides (<see cref="Sides"/>); without them a lead is received and a reply sent.</param>
    public static (List<ThreadMessage> Messages, bool SongStart) Karaoke(IReadOnlyList<LyricLine> lines,
        IReadOnlyDictionary<int, IReadOnlyList<LyricWord>>? readings, IReadOnlyList<ThreadKaraokeEntry> entries, double time,
        int keep, ThreadSides? sides = null)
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
                var whole = message with { Arrive = entry.Appear, Countdown = message.Backing ? null : entry.Countdown };
                messages.Add(sides is null ? whole : sides.Placed(whole));
            }
        }
        return (messages, low == 0);
    }

    /// <summary>A line with words to sing: not a break, a credit or an empty line.</summary>
    public static bool IsSung(LyricLine line) => !line.IsInstrumental && line.Credit != true && line.Words.Count > 0;

    /// <summary>
    /// The song's sides (owner, 1 Dec: "always alternate every like verse", and "credits, backing, duet always the
    /// opposite side of the main"). Its sung lines fall into chunks, and every other chunk's main voice is sent. A chunk
    /// ends at an instrumental or blank row, a gap of <see cref="TypingGap"/> or more, or where the lines turn from a
    /// chorus (lines the song sings more than once) to a verse or back for at least two lines: a lone repeated line in a
    /// verse (or a lone new one in a chorus) stays with its chunk, so the sides don't ping-pong. A duet's singers never
    /// start a chunk: the second singer just takes the other side.
    /// </summary>
    public static ThreadSides Sides(IReadOnlyList<LyricLine> lines)
    {
        ArgumentNullException.ThrowIfNull(lines);
        var sung = new List<int>();
        for (var row = 0; row < lines.Count; row++)
            if (IsSung(lines[row])) sung.Add(row);
        var counts = new Dictionary<string, int>(StringComparer.Ordinal);
        var keys = new string[sung.Count];
        for (var i = 0; i < sung.Count; i++)
        {
            keys[i] = Normalised(lines[sung[i]].Text);
            counts[keys[i]] = counts.GetValueOrDefault(keys[i]) + 1;
        }
        var chorus = new bool[sung.Count];
        for (var i = 0; i < sung.Count; i++) chorus[i] = counts.GetValueOrDefault(keys[i]) > 1;
        // Where a block (between rests and long gaps) begins.
        var startsBlock = new bool[sung.Count];
        for (var i = 1; i < sung.Count; i++)
        {
            int previous = sung[i - 1], row = sung[i];
            var rest = false;
            for (var between = previous + 1; between < row; between++)
                if (lines[between].IsInstrumental || string.IsNullOrWhiteSpace(lines[between].Text)) rest = true;
            startsBlock[i] = rest || lines[row].Start - lines[previous].End >= TypingGap;
        }
        // Whether line i and the next, in the same block, are alike.
        bool Pairs(int i) => i + 1 < sung.Count && !startsBlock[i + 1] && chorus[i + 1] == chorus[i];
        // A block's kind (chorus or verse): its first run of two or more alike, else its first line's.
        bool Kind(int start)
        {
            var j = start;
            while (j + 1 < sung.Count && !startsBlock[j + 1])
            {
                if (Pairs(j)) return chorus[j];
                j++;
            }
            return chorus[start];
        }
        var result = new ThreadSides();
        var sent = false;
        var current = false;
        var chunk = 0;
        int? lastLead = null;
        for (var i = 0; i < sung.Count; i++)
        {
            var row = sung[i];
            if (i == 0)
            {
                current = Kind(0);
            }
            else if (startsBlock[i])
            {
                sent = !sent;
                chunk++;
                current = Kind(i);
            }
            else if (chorus[i] != current && Pairs(i))
            {
                sent = !sent;
                chunk++;
                current = chorus[i];
            }
            result.Chunks[row] = chunk;
            if (sent) result.MainSent.Add(row);
            if (lines[row].Part == LyricPart.Duet) result.Duet.Add(row);
            var lead = HasLead(lines[row]);
            if (lead) lastLead = row;
            result.Leads[row] = lead ? row : lastLead ?? row;
            result.Rows.Add(row);
            result.Starts.Add(lines[row].Start);
        }
        return result;
    }

    /// <summary>Whether a line has words of its own outside its brackets (a line that is all backing vocals has none).</summary>
    public static bool HasLead(LyricLine line)
    {
        ArgumentNullException.ThrowIfNull(line);
        if (!line.WordTimed) return true;
        var split = BackingVocals.Split(line.Words, LyricRuns.Glue(line, line.Words));
        foreach (var word in split.Main)
            if (LyricRuns.IsVisible(word.Text)) return true;
        return false;
    }

    /// <summary>Lower-case letters, marks and digits only: how lines are told apart.</summary>
    public static string Normalised(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        var kept = new StringBuilder(text.Length);
        foreach (var rune in text.ToLowerInvariant().EnumerateRunes())
        {
            var category = Rune.GetUnicodeCategory(rune);
            if (category is >= UnicodeCategory.UppercaseLetter and <= UnicodeCategory.OtherNumber) kept.Append(rune.ToString());
        }
        return kept.ToString();
    }

    /// <summary>
    /// The song's credits as replies (owner, 30 Nov: "the same as backing vocals"): each credit cue a small bubble
    /// across from the main voice (<see cref="ThreadSides"/>), its words arriving as the cue spells them.
    /// </summary>
    public static List<ThreadMessage> Credits(IReadOnlyList<CreditCue> cues)
    {
        ArgumentNullException.ThrowIfNull(cues);
        var result = new List<ThreadMessage>(cues.Count);
        foreach (var cue in cues)
        {
            var runs = Runs(cue.Words, new bool[cue.Words.Count]);
            if (runs.Count == 0) continue;
            result.Add(new ThreadMessage(CreditLines + cue.Id, 0, runs, Backing: true, WordTimed: true) { Sent = true });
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

    /// <summary>How many lead bubbles back a reaction looks.</summary>
    public const int ReactionRun = 4;

    /// <summary>
    /// The thread's reactions, by message id (owner, 1 Dec: the same ☎️ under eight "Send the call out" bubbles in a
    /// row). A lead bubble that repeats, word for word, one of the <see cref="ReactionRun"/> lead bubbles before it in its
    /// chunk wears none; any other wears its first strong word's emoji (else its first's) that none of those bubbles would
    /// wear, or none. A new chunk starts afresh: a chorus coming back after a verse wears its emoji again. Each bubble is
    /// judged by what the ones before it would wear on their own (<see cref="Reaction"/>), not by what they show, so a
    /// bubble's reaction never changes as earlier lines scroll out of the thread: give it the <see cref="ReactionRun"/>
    /// lead bubbles before the first drawn.
    /// </summary>
    public static Dictionary<int, ThreadReaction> Reactions(IEnumerable<ThreadMessage> messages)
    {
        ArgumentNullException.ThrowIfNull(messages);
        var result = new Dictionary<int, ThreadReaction>();
        var recent = new List<(string Text, string? Emoji)>();
        int? chunk = null;
        foreach (var message in messages)
        {
            if (message.Backing) continue;
            if (message.Chunk != chunk) recent.Clear();
            chunk = message.Chunk;
            var text = Normalised(string.Join(" ", message.Words.Select(word => word.Text)));
            if (!recent.Exists(seen => seen.Text == text))
            {
                var worn = new HashSet<string>(StringComparer.Ordinal);
                foreach (var seen in recent)
                    if (seen.Emoji is { } emoji) worn.Add(emoji);
                var marked = message.Words.Where(word => word.Accent.Symbol is not null).ToList();
                var ordered = marked.Where(word => LyricWordIcons.Entry(word.Text) is { Strong: true })
                    .Concat(marked.Where(word => LyricWordIcons.Entry(word.Text) is not { Strong: true }));
                if (ordered.FirstOrDefault(word => !worn.Contains(ReactionKey(word.Accent.Symbol ?? ""))) is { Accent.Symbol: { } symbol } chosen)
                    result[message.Id] = new ThreadReaction(symbol, chosen.Start, chosen.Accent.Action);
            }
            recent.Add((text, Reaction(message) is { } own ? ReactionKey(own.Symbol) : null));
            if (recent.Count > ReactionRun) recent.RemoveAt(0);
        }
        return result;
    }

    /// <summary>What a reaction looks like: its emoji (moon and moon.stars are both 🌙), else its symbol without ".fill".</summary>
    public static string ReactionKey(string symbol)
    {
        ArgumentNullException.ThrowIfNull(symbol);
        return Emoji(symbol) ?? (symbol.EndsWith(".fill", StringComparison.Ordinal) ? symbol[..^5] : symbol);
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
            if (message.Translation is null) previousEnd = Math.Max(previousEnd ?? message.End, message.End);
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

    /// <summary>
    /// How a bubble comes in (owner, 3 Dec: "i dont like how they come in n out"; 30 Nov: "not springy"). It opens from a
    /// small, tilted, blurred sliver under its place while the thread glides up, and a section's first bubble flies in
    /// from below and outside instead. It starts this long before its first word, so it has all but landed as that is
    /// sung.
    /// </summary>
    public const double OpenLead = 0.16, OpenSpan = 0.36, FlySpan = 0.46;
    /// <summary>One that flies in has further to go, so it sets off sooner.</summary>
    public const double FlyLead = 0.3;

    /// <summary>When a bubble starts to come in. Karaoke's and a translation's arrive on their own time, with nothing
    /// sung as they land.</summary>
    public static double Opens(ThreadMessage message, bool flies = false)
    {
        ArgumentNullException.ThrowIfNull(message);
        return message.Arrive ?? message.Start - (flies ? FlyLead : OpenLead);
    }

    /// <summary>The old section goes this long before the new one's first word (or once its own last word is sung, if
    /// that is later), over this long.</summary>
    public const double LeaveLead = 0.44, LeaveSpan = 0.36;

    /// <summary>
    /// Where <paramref name="messages"/>' sections turn over. <paramref name="songStart"/>: the first message is the
    /// song's first, and flies in. <paramref name="clears"/>: the old section leaves; the chat screen keeps it, as a chat
    /// keeps its history.
    /// </summary>
    public static ThreadSections Sections(IReadOnlyList<ThreadMessage> messages, bool songStart = false, bool clears = true)
    {
        ArgumentNullException.ThrowIfNull(messages);
        var leaves = new double?[messages.Count];
        var flies = new HashSet<int>();
        // A credit has no chunk of its own: it goes with the bubbles it came among.
        var chunk = 0;
        foreach (var message in messages)
            if (message.Line < CreditLines) { chunk = message.Chunk; break; }
        var old = new List<int>();
        if (songStart && messages.Count > 0) flies.Add(0);
        for (var index = 0; index < messages.Count; index++)
        {
            var message = messages[index];
            if (message.Line < CreditLines && message.Chunk != chunk)
            {
                chunk = message.Chunk;
                var sung = double.NegativeInfinity;
                foreach (var i in old)
                    if (messages[i].Line < CreditLines) sung = Math.Max(sung, messages[i].Translates ?? messages[i].End);
                var leave = Math.Max(Appear(message) - LeaveLead, sung + 0.04);
                // A credit still being spelled out finishes first.
                if (clears)
                    foreach (var i in old)
                        leaves[i] = messages[i].Line < CreditLines ? leave : Math.Max(leave, messages[i].End + 0.3);
                old.Clear();
                flies.Add(index);
            }
            old.Add(index);
        }
        return new ThreadSections { Leaves = leaves, Flies = flies };
    }

    /// <summary>Fast in, gliding to a stop: 1 − (1 − t)⁴.</summary>
    public static double GlideOut(double t) => 1 - Math.Pow(1 - Math.Min(1, Math.Max(0, t)), 4);

    /// <summary>An element's pose at <paramref name="time"/>.</summary>
    public static ThreadPose Pose(ThreadElement element, IReadOnlyList<ThreadMessage> messages, double time, bool reduceMotion,
                                  ThreadSections? sections = null)
    {
        ArgumentNullException.ThrowIfNull(messages);
        sections ??= ThreadSections.None;
        if (!element.IsTyping)
        {
            var index = element.Message;
            var message = messages[index];
            var flies = sections.Flies.Contains(index);
            var elapsed = time - Opens(message, flies);
            if (!(elapsed >= 0)) return new ThreadPose { Room = 0, Opacity = 0, Shown = false };
            var pose = new ThreadPose();
            if (reduceMotion)
            {
                pose = pose with { Room = Easing.Smoothstep(elapsed / 0.14), Opacity = Easing.Smoothstep(elapsed / 0.25) };
            }
            else
            {
                var left = 1 - GlideOut(elapsed / (flies ? FlySpan : OpenSpan));
                pose = pose with { Room = 1 - left, Opacity = Easing.Smoothstep(elapsed / 0.12) };
                if (flies)
                {
                    pose = pose with
                    {
                        Width = 1 - 0.12 * left, Height = 1 - 0.12 * left, Tilt = 9 * left, Out = 4 * left, DropEms = 5 * left,
                        Blur = 0.5 * left,
                    };
                }
                else
                {
                    // Its top edge stays under the bubble above, which rises as it opens.
                    pose = pose with
                    {
                        Width = 1 - 0.6 * left, Height = 1 - 0.45 * left, Tilt = 4 * left, Drop = 0.5 * left, DropEms = 0.5 * left,
                        Blur = 0.3 * left,
                    };
                }
            }
            if (sections.Leave(index) is { } leave && time > leave)
            {
                var gone = (time - leave) / LeaveSpan;
                if (!(gone < 1)) return new ThreadPose { Room = pose.Room, Opacity = 0, Shown = false };
                pose = pose with
                {
                    Opacity = pose.Opacity * (1 - Easing.Smoothstep((gone - (reduceMotion ? 0 : 0.3)) / (reduceMotion ? 1 : 0.7))),
                };
                if (!reduceMotion)
                {
                    // Faster all the way, stretched and blurred by its speed.
                    pose = pose with
                    {
                        Lift = 0.75 * Math.Pow(gone, 2.4), Height = pose.Height * (1 + 0.22 * gone * gone),
                        Blur = pose.Blur + 0.45 * Math.Pow(gone, 1.4),
                    };
                }
            }
            return pose;
        }
        // It gives up its room exactly as its bubble takes it, so the thread above doesn't hop.
        double from = element.From, to = element.To;
        var next = -1;
        for (var i = 0; i < messages.Count; i++)
            if (!messages[i].Backing && Appear(messages[i]) == to) { next = i; break; }
        var nextFlies = next >= 0 && sections.Flies.Contains(next);
        var goes = next >= 0 ? Opens(messages[next], nextFlies) : to;
        var span = reduceMotion ? 0.14 : nextFlies ? FlySpan : OpenSpan;
        var arrive = reduceMotion ? Easing.Smoothstep((time - from) / 0.3) : GlideOut((time - from) / 0.4);
        var taken = reduceMotion ? Easing.Smoothstep((time - goes) / span) : GlideOut((time - goes) / span);
        var leaving = 1 - Easing.Smoothstep((time - goes) / 0.12);
        var typing = new ThreadPose
        {
            Room = arrive * (1 - taken), Opacity = Easing.Smoothstep((time - from) / 0.2) * leaving,
            Shown = time >= from && time < goes + span,
        };
        if (reduceMotion) return typing;
        // Going, it stays where it was rather than riding up on its bubble into the one above.
        return typing with
        {
            Width = 0.5 + 0.5 * arrive, Height = (0.6 + 0.4 * arrive) * (0.7 + 0.3 * leaving),
            DropEms = 0.6 * (1 - arrive) + 2.5 * taken, Blur = 0.25 * (1 - arrive),
        };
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

    /// <summary>Credits against the singer's type. Backing replies are full size (owner, 2 Dec: "why cant it just be
    /// normal sized").</summary>
    public const double BackingShare = 0.78;
    /// <summary>Translations against the line's type (owner, 3 Dec: "quite small compared to the normal lyric line").</summary>
    public const double TranslationShare = 0.58;

    /// <summary>The type size of <paramref name="message"/>'s bubble.</summary>
    public static double Size(ThreadMessage message, double em)
    {
        ArgumentNullException.ThrowIfNull(message);
        if (message.Translation is not null) return em * TranslationShare;
        return message.Line >= CreditLines ? em * BackingShare : em;
    }
    /// <summary>The widest bubble: at most this share of the stage, or this many ems.</summary>
    public const double BubbleStageShare = 0.62, BubbleEms = 17.3;
    /// <summary>The thread's column against the widest bubble: room on the left for backing replies.</summary>
    public const double ColumnShare = 1.3;

    /// <summary>The song's first side: 0, the left, where a chat's received messages sit (the song is sent to the
    /// listener). The main voice changes side by chunk (<see cref="ThreadSides"/>); backing replies, credits and a duet's
    /// second singer take whichever side it is not on.</summary>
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
    /// <summary>A previewed word glides in from its preview: at least this faint (and no more than its preview was) until
    /// its fade passes it.</summary>
    public const double PreviewGhost = 0.3;
    /// <summary>Where it starts: this far below its place (ems), at this size.</summary>
    public const double GlideDrop = 0.6, GlideFrom = 0.8;
    /// <summary>How much of that drop a word with a reading under it takes: the whole drop put the reading over the
    /// bubble's foot.</summary>
    public const double ReadingDropShare = 0.45;
    /// <summary>It comes out of a blur this wide (in ems), sharpening as it glides.</summary>
    public const double GlideBlur = 0.12;
    /// <summary>How much of the span the fade takes.</summary>
    public const double GlideFade = 0.35;
    /// <summary>The glow round sung words: its opacity and radius (in ems).</summary>
    public const double GlowOpacity = 0.55, GlowRadius = 0.16;

    /// <summary>
    /// A bubble word's presentation (Show next word included). A run of a script written without spaces (a bubble's
    /// 夕焼けの帰り道) is previewed though it reads as more than one word, as the Mac's <c>inRuns</c> has it (9f86259):
    /// counted as a phrase, most of a Japanese song, and its romanisation, had no preview. Its reading shows with it.
    /// </summary>
    public static WordPresentation Presentation(ThreadWord word, int index, int? nextIndex, double time, WordRevealOptions options,
                                                double eligibleSince)
    {
        ArgumentNullException.ThrowIfNull(word);
        var source = word.Source;
        if (!LyricRuns.WrittenWithoutSpaces(source.Text) || PreviewWords.IsPreviewWord(source.Text))
            return WordPresentation.Make(source, index, nextIndex, time, options, eligibleSince: eligibleSince);
        // Counted as one word: its own motion, under a one-word stand-in for the phrase test.
        // (Hand-off: WordPresentation.Make(…, inRuns: true) once WordPresentation takes the Mac's inRuns.)
        var motion = LyricMotion.ForWord(time, source.Start, source.End, source.End - source.Start, double.PositiveInfinity, 0,
                                         TimedWordKey.SeedOf(source.Text, source.Start), 0, false);
        return WordPresentation.Make(new LyricWord(OneWord, source.Start, source.End), index, nextIndex, time, options, motion, eligibleSince);
    }

    /// <summary>A stand-in that reads as one word.</summary>
    private const string OneWord = "a";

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

    /// <summary>The received side (the left) or the sent one, as the song's sides have it (<see cref="ThreadSides"/>).</summary>
    public static int Side(ThreadMessage message)
    {
        ArgumentNullException.ThrowIfNull(message);
        return message.Sent ? 1 - SingerSide : SingerSide;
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
