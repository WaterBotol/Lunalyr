// Book's page (the Mac's BookLayout.swift: BookMetrics, BookMeasure, BookPage and BookTypesetter): Lunalyr's own code
// (git blame -w -M -C finds no line from the Verso import), ported as it is. One song set as a page of a book: prose
// with the lyrics inside it, typeset in a justified column, or (the close-up) into an endless wall of prose (BookWall).
// Windows departure: the faces are measured by whoever draws them (IBookFace: DirectWrite in the app, a fixed table in
// the tests), where the Mac measured them with Core Text here.

using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions.Book;

/// <summary>The page's type, measured in ems.</summary>
public sealed record BookMetrics
{
    /// <summary>The measure, in ems: about 66 characters, as a novel sets it.</summary>
    public double Column { get; init; } = 33;
    /// <summary>Baseline to baseline, in ems.</summary>
    public double Leading { get; init; } = 1.42;
    /// <summary>A paragraph's first-line indent.</summary>
    public double Indent { get; init; } = 1.5;
    /// <summary>Paper either side of the column.</summary>
    public double Margin { get; init; } = 7;
    /// <summary>Paper above the text block and below it.</summary>
    public double Head { get; init; } = 6;
    public double Foot { get; init; } = 8;
    /// <summary>The language the book is written in.</summary>
    public BookLanguage Language { get; init; } = BookLanguage.English;

    /// <summary>The book face (its family; <see cref="BookLanguages.Faces"/> has the ones standing in for it).</summary>
    public string Face => Language.Face();

    public static BookMetrics Book { get; } = new();

    /// <summary>The book in another language: its prose, and a face for its script.</summary>
    public BookMetrics WrittenIn(BookLanguage language)
    {
        if (language == Language) return this;
        // Han, kana and hangul are set with more air between the lines.
        var leading = !language.Spaced() || language == BookLanguage.Korean ? Math.Max(Leading, 1.62) : Leading;
        return this with { Language = language, Leading = leading };
    }
}

/// <summary>A book face as the page measures it, in ems.</summary>
public interface IBookFace
{
    /// <summary>The advance of <paramref name="text"/> set on one line, in ems (in the face's italic when asked).</summary>
    double Width(string text, bool italic);

    /// <summary>The face's ascent, in ems: from the top of a line of type to its baseline.</summary>
    double Ascent { get; }
}

/// <summary>The faces a page is set in, one measure per language.</summary>
public interface IBookTypefaces
{
    BookMeasure Measure(BookLanguage language);
}

/// <summary>Measures strings in ems with the page's face, keeping what it has measured (and the wall's rows set in it).</summary>
public sealed class BookMeasure(IBookFace face)
{
    private readonly Dictionary<string, double> _widths = new(StringComparer.Ordinal);
    private readonly Dictionary<string, double> _italics = new(StringComparer.Ordinal);
    private readonly Dictionary<string, (List<BookPage.Line> Right, List<BookPage.Line> Left)> _rows = new(StringComparer.Ordinal);
    private readonly Lock _lock = new();
    private double? _space;

    public IBookFace Face => face;

    /// <summary>The face's ascent, in ems.</summary>
    public double Ascent => face.Ascent;

    /// <summary>The natural width of a space.</summary>
    public double Space => _space ??= Width(" ");

    public double Width(string text)
    {
        lock (_lock)
        {
            if (_widths.TryGetValue(text, out var known)) return known;
            var width = face.Width(text, false);
            _widths[text] = width;
            return width;
        }
    }

    /// <summary>In the same face's italic (backing vocals are set in it).</summary>
    public double ItalicWidth(string text)
    {
        lock (_lock)
        {
            if (_italics.TryGetValue(text, out var known)) return known;
            var width = face.Width(text, true);
            _italics[text] = width;
            return width;
        }
    }

    /// <summary>A piece of a line as it is set: a backing vocal in italic.</summary>
    public double Width(string text, BookPage.Lyric? lyric) => lyric is { Backing: true } ? ItalicWidth(text) : Width(text);

    /// <summary>
    /// Line <paramref name="k"/> of a wall row from its anchor (negative: before it), setting more of the row when it is
    /// first reached (the Mac's BookWallCache).
    /// </summary>
    internal BookPage.Line WallLine(string key, int k, Func<int, int, (List<BookPage.Line> Right, List<BookPage.Line> Left)> make)
    {
        lock (_lock)
        {
            if (!_rows.TryGetValue(key, out var row)) row = ([], []);
            if (k >= 0 ? row.Right.Count <= k : row.Left.Count < -k)
            {
                if (_rows.Count > 3000) _rows.Clear();
                var right = k >= 0 ? Math.Max(Math.Max(k + 4, 2 * row.Right.Count), 4) : Math.Max(row.Right.Count, 4);
                var left = k < 0 ? Math.Max(Math.Max(-k + 3, 2 * row.Left.Count), 4) : Math.Max(row.Left.Count, 4);
                row = make(right, left);
                _rows[key] = row;
            }
            return k >= 0 ? row.Right[k] : row.Left[-k - 1];
        }
    }
}

/// <summary>
/// One song set as a page of a book: prose with the lyrics inside it, typeset in a justified column. Positions are in
/// ems: x from the column's left edge, y down from the top of the paper.
/// </summary>
public sealed class BookPage : IEquatable<BookPage>
{
    /// <summary>A lyric word (or a timed part of one) as the page holds it.</summary>
    /// <param name="Row">The line of the song.</param>
    /// <param name="Index">Its place in that line.</param>
    /// <param name="Backing">A backing vocal, bracketed in the line ("(oh oh)"): set in italic in a lighter ink, as a play
    /// sets its stage directions, and left out of the highlighter's swipe.</param>
    public readonly record struct Lyric(int Row, int Index, double Start, double End, bool Backing = false);

    /// <summary>A piece of text on one typeset line: a prose word, or a lyric word or a timed part of one.</summary>
    /// <param name="Spaced">A space before it (false for the line's first part and for a syllable glued to the one before).</param>
    public readonly record struct Part(string Text, double X, double Width, bool Spaced, Lyric? Lyric)
    {
        public double MaxX => X + Width;
    }

    /// <summary>A line of type.</summary>
    /// <param name="X">Where its column's left edge is (a block of the wall's).</param>
    public sealed record Line(IReadOnlyList<Part> Parts, double Baseline, double X = 0)
    {
        public bool Equals(Line? other) =>
            other is not null && Baseline == other.Baseline && X == other.X && Parts.SequenceEqual(other.Parts);

        public override int GetHashCode() => HashCode.Combine(Baseline, X, Parts.Count);
    }

    /// <summary>Where one sung line sits on the page.</summary>
    /// <param name="Lines">The typeset lines it is on, in order.</param>
    /// <param name="Frame">The ink it covers, in ems (<see cref="InkTop"/>, <see cref="InkBottom"/>).</param>
    public sealed record Place(int Row, IReadOnlyList<int> Lines, RectD Frame, double Start, double End)
    {
        public bool Equals(Place? other) =>
            other is not null && Row == other.Row && Frame == other.Frame && Start == other.Start && End == other.End
            && Lines.SequenceEqual(other.Lines);

        public override int GetHashCode() => HashCode.Combine(Row, Frame, Start, End);
    }

    /// <summary>
    /// The song's credits as a book sets its colophon: a block of its own in the prose, centred under an asterism, each
    /// credit's role in small capitals over the names. Where the camera waits before the singing starts, or, when the
    /// singing starts at once, after it ends; each credit is inked in as the camera gets there.
    /// </summary>
    /// <param name="Centre">The block's middle across.</param>
    /// <param name="Top">The asterism's baseline.</param>
    /// <param name="Start">When the asterism is inked.</param>
    public sealed record Colophon(IReadOnlyList<Colophon.Credit> Credits, double Centre, double Top, double Width, double Start)
    {
        /// <param name="Role">"Produced by", or null when the credit has no role apart.</param>
        /// <param name="RoleBaseline">Its role's baseline.</param>
        /// <param name="Baseline">Its names' baseline.</param>
        public sealed record Credit(string? Role, string Names, double RoleBaseline, double Baseline, double Start);

        public bool Equals(Colophon? other) =>
            other is not null && Centre == other.Centre && Top == other.Top && Width == other.Width && Start == other.Start
            && Credits.SequenceEqual(other.Credits);

        public override int GetHashCode() => HashCode.Combine(Centre, Top, Credits.Count);

        /// <summary>"Produced by: Someone" as its role and names; a credit without a colon is all names.</summary>
        public static (string? Role, string Names) Split(string credit)
        {
            var colon = credit.IndexOfAny([':', '：']);
            if (colon < 0) return (null, BookText.TrimSpaces(credit));
            var role = BookText.TrimSpaces(credit[..colon]);
            var names = BookText.TrimSpaces(credit[(colon + 1)..]);
            if (role.Length == 0 || names.Length == 0) return (null, BookText.TrimSpaces(credit));
            return (role, names);
        }

        /// <summary>Lines of type each credit takes: its role over its names.</summary>
        public const double RoleGap = 1.0;
        public const double CreditGap = 2.3;
    }

    /// <summary>
    /// A place on the wall away from every lyric, where the camera goes in a break between lines (and before the first,
    /// and after the last).
    /// </summary>
    /// <param name="Set">When the camera sets off for it.</param>
    /// <param name="Roam">How the camera drifts on over the prose through the break, finding nothing; null where it comes
    /// to rest on the credits.</param>
    public sealed record Rest(double Set, PointD Centre, BookCamera.Roam? Roam = null);

    public required IReadOnlyList<Line> Lines { get; init; }
    /// <summary>The song's title set as the chapter's, and its number.</summary>
    public string? Title { get; init; }
    public string? Chapter { get; init; }
    /// <summary>The title's baseline.</summary>
    public double TitleBaseline { get; init; }
    public required BookMetrics Metrics { get; init; }
    /// <summary>The natural width of a space.</summary>
    public required double Space { get; init; }
    /// <summary>Sung lines, in the order they are sung.</summary>
    public required IReadOnlyList<Place> Places { get; init; }
    /// <summary>The paper's whole height.</summary>
    public double Height { get; init; }
    /// <summary>Set as an endless wall of text, not one column.</summary>
    public BookWall? Wall { get; init; }
    /// <summary>Where the camera waits in the song's breaks, on prose alone.</summary>
    public IReadOnlyList<Rest> Rests { get; init; } = [];
    /// <summary>How each sung line is marked, by line of the song.</summary>
    public IReadOnlyDictionary<int, BookHighlight.Mark> Marks { get; set; } = new Dictionary<int, BookHighlight.Mark>();
    /// <summary>The song's credits, set apart in the wall.</summary>
    public Colophon? Credits { get; init; }
    /// <summary>The face's ascent, in ems (as the page was measured).</summary>
    public double Ascent { get; init; } = 0.9;

    public double Width => Metrics.Column + 2 * Metrics.Margin;

    public Place? PlaceOf(int row)
    {
        foreach (var place in Places)
            if (place.Row == row) return place;
        return null;
    }

    /// <summary>The ink of a line of type around its baseline: from the cap height to the descenders.</summary>
    public const double InkTop = 0.78;
    public const double InkBottom = 0.26;

    /// <summary>
    /// The timed words a sung line is made of: its own words when it is word-timed; otherwise its text split at spaces,
    /// the line's time shared out by characters.
    /// </summary>
    public static IReadOnlyList<LyricWord> TimedWords(LyricLine line)
    {
        var words = line.Words.Where(word => BookText.TrimSpaces(word.Text).Length > 0).ToList();
        if (line.WordTimed && words.Count > 0) return words;
        var pieces = line.Text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        if (pieces.Length == 0) return [];
        // A line timed only at its start ends where the next begins: sweep it at a speaking pace instead of over the
        // whole gap.
        var chars = pieces.Sum(BookText.Count);
        var end = line.End;
        if (line.EndFromNextLine == true) end = Math.Min(end, line.Start + 0.6 + chars * 0.075);
        end = Math.Max(end, line.Start + 0.2);
        var share = (end - line.Start) / Math.Max(chars, 1);
        var at = line.Start;
        var timed = new List<LyricWord>(pieces.Length);
        foreach (var piece in pieces)
        {
            var word = new LyricWord(piece, at, at + share * BookText.Count(piece));
            at = word.End;
            timed.Add(word);
        }
        return timed;
    }

    /// <summary>Whether a line of the song is set on the page.</summary>
    public static bool Sung(LyricLine line) => !line.IsInstrumental && line.Credit != true && TimedWords(line).Count > 0;

    /// <summary>
    /// The page for a song. <paramref name="glue"/>[row]: per word of that line, whether it continues the word before
    /// without a space (syllables). <paramref name="prose"/> false sets only the lyrics, a verse to a paragraph.
    /// <paramref name="voices"/>: a duet's singers by line (<see cref="BookHighlight.Voices"/>), none for one singer.
    /// </summary>
    public static BookPage Compose(IReadOnlyList<LyricLine> song, IBookTypefaces faces, long seed,
                                   IReadOnlyDictionary<int, IReadOnlyList<bool>>? glue = null, string? title = null,
                                   bool prose = true, BookMetrics? metrics = null, BookLanguage? language = null,
                                   IReadOnlyList<string>? credits = null, IReadOnlyDictionary<int, BookVoice>? voices = null)
    {
        glue ??= new Dictionary<int, IReadOnlyList<bool>>();
        // Written in the song's own language.
        var written = language ?? BookLanguages.Of(song);
        var set = (metrics ?? BookMetrics.Book).WrittenIn(written);
        var measure = faces.Measure(written);
        var page = prose ? WallPage(song, glue, seed, set, measure, credits ?? [])
                         : ColumnPage(song, glue, seed, title, set, measure);
        page.Marks = BookHighlight.Marks(page, seed, voices ?? new Dictionary<int, BookVoice>());
        return page;
    }

    /// <summary>The glue for a line's timed words, when it matches them one for one.</summary>
    private static IReadOnlyList<bool> GlueOf(IReadOnlyDictionary<int, IReadOnlyList<bool>> glue, int row, int count) =>
        glue.TryGetValue(row, out var found) && found.Count == count ? found : new bool[count];

    /// <summary>The lyric as one string, its words spaced (what its lead and closing are chosen by).</summary>
    private static string Joined(IReadOnlyList<LyricWord> words) => string.Join(" ", words.Select(word => BookText.TrimSpaces(word.Text)));

    /// <summary>The verse as a paragraph: only the lyrics, a verse to a paragraph, in one column under the title.</summary>
    private static BookPage ColumnPage(IReadOnlyList<LyricLine> song, IReadOnlyDictionary<int, IReadOnlyList<bool>> glue, long seed,
                                       string? title, BookMetrics metrics, BookMeasure measure)
    {
        var random = new BookRandom(seed);
        var language = metrics.Language;
        var proseBridges = language.Bridges();
        var proseLeads = language.Leads();
        // The decks are drawn as the Mac draws them, so the title's chapter number comes out the same.
        _ = random.Deck(proseBridges.Count);
        _ = random.Deck(proseLeads.Count);

        var top = metrics.Head;
        string? chapter = null;
        var titleBaseline = 0.0;
        var heading = title?.Trim();
        if (string.IsNullOrEmpty(heading)) heading = null;
        if (heading is not null)
        {
            chapter = Roman(1 + random.Int(12));
            titleBaseline = top + 2.2;
            top = titleBaseline + 3.4;
        }
        var setter = new BookTypesetter(measure, metrics.Column, metrics.Leading, top + 1.0, language);

        // Verses: a paragraph each, a new one after a break in the singing.
        var paragraphs = new List<List<int>>();
        var lastEnd = double.NegativeInfinity;
        for (var row = 0; row < song.Count; row++)
        {
            var line = song[row];
            if (!Sung(line))
            {
                if (line.IsInstrumental && paragraphs.Count > 0 && paragraphs[^1].Count > 0) paragraphs.Add([]);
                continue;
            }
            if (paragraphs.Count == 0 || line.Start - lastEnd > 4.5)
                if (paragraphs.Count == 0 || paragraphs[^1].Count > 0) paragraphs.Add([]);
            paragraphs[^1].Add(row);
            lastEnd = Math.Max(lastEnd, line.End);
        }
        paragraphs.RemoveAll(rows => rows.Count == 0);

        for (var number = 0; number < paragraphs.Count; number++)
        {
            setter.BeginParagraph(number == 0 ? 0 : metrics.Indent);
            foreach (var row in paragraphs[number])
            {
                var words = TimedWords(song[row]);
                setter.AddLyric(words, GlueOf(glue, row, words.Count), row);
            }
            setter.EndParagraph();
        }

        var lines = setter.Lines.ToList();
        var places = PlacesOf(lines, song);
        var bottom = (lines.Count > 0 ? lines[^1].Baseline : top) + metrics.Foot;
        return new BookPage
        {
            Lines = lines, Title = heading, Chapter = chapter, TitleBaseline = titleBaseline, Metrics = metrics,
            Space = measure.Space, Places = places, Height = bottom, Ascent = measure.Ascent,
        };
    }

    /// <summary>
    /// The song set into an endless wall of prose (<see cref="BookWall"/>): each sung line in a row of its own, partway
    /// along and on one line of type where it can be, and the next in another area of the wall.
    /// </summary>
    private static BookPage WallPage(IReadOnlyList<LyricLine> song, IReadOnlyDictionary<int, IReadOnlyList<bool>> glue, long seed,
                                     BookMetrics metrics, BookMeasure measure, IReadOnlyList<string> credits)
    {
        var random = new BookRandom(seed);
        var language = metrics.Language;
        var proseLeads = language.Leads();
        var leads = random.Deck(proseLeads.Count);
        var leadAt = 0;
        var wall = new BookWall(seed, metrics, metrics.Column + (language.Spaced() ? measure.Space : 0), measure);
        var at = new BookWall.Cell(0, 0);
        PointD? last = null;
        var lastStart = double.NegativeInfinity;
        var lastSpan = (Left: 0.0, Right: 0.0);
        var lines = new List<Line>();
        for (var row = 0; row < song.Count; row++)
        {
            if (!Sung(song[row])) continue;
            var words = TimedWords(song[row]);
            var firstStart = words.Count > 0 ? words[0].Start : song[row].Start;
            // A line hard on the heels of the last is set just under it, in view together, so the camera glides down a
            // few lines instead of crossing the wall faster than the words can be read.
            var quickly = last is not null && firstStart - lastStart < BookWall.Follow;
            lastStart = firstStart;
            var rowGlue = GlueOf(glue, row, words.Count);
            var text = Joined(words);
            var startsLower = language.NeedsLead(text);
            var sung = BookWall.Units(words, rowGlue, row, language);
            var sungPieces = sung.Sum(unit => unit.Pieces.Count(piece => piece.Lyric is not null));
            // The lyric and its closing (a quotation closed, if a lead opened one).
            List<BookWall.Unit> UnitsLed(bool led)
            {
                var units = new List<BookWall.Unit>(sung);
                if (language.Closing(text, led) is { } close) units.Add(new BookWall.Unit([new BookWall.Piece(close, null)], false, true));
                return units;
            }
            // Tried a few places and ways in: the first that sets the lyric on one line of type, well away from the last,
            // is kept. Rows a following line can go on: never a lyric's or next to one.
            var near = new List<int>();
            if (quickly)
            {
                for (var step = 2; step <= 12 && near.Count < 4; step++)
                    foreach (var signed in new[] { step, -step })
                        if (near.Count < 4 && Enumerable.Range(-1, 3).All(d => !wall.Rows.ContainsKey(at.Y + signed + d))) near.Add(signed);
            }
            var follows = near.Count > 0;
            (BookWall.Row Spec, BookWall.Cell Cell, List<(int Chunk, Line Line)> Lines, int Score, (double Left, double Right) Span)? best = null;
            for (var attempt = 0; attempt < 16; attempt++)
            {
                var cell = at;
                if (follows)
                {
                    // The nearest rows free, down first, then up.
                    cell = new BookWall.Cell(at.X, at.Y + near[attempt / 4 % near.Count]);
                }
                else if (last is not null)
                {
                    for (var tries = 0; tries < 30; tries++)
                    {
                        var jump = BookWall.Jumps[random.Int(BookWall.Jumps.Count)];
                        // Far out across the wall, the next jump heads back.
                        if (Math.Abs(at.X) >= BookWall.Reach && jump.X * at.X > 0) jump = (-jump.X, jump.Y);
                        cell = new BookWall.Cell(at.X + jump.X, at.Y + jump.Y);
                        if (Enumerable.Range(-1, 3).All(d => !wall.Rows.ContainsKey(cell.Y + d))) break;
                    }
                    while (wall.Rows.ContainsKey(cell.Y)) cell = cell with { Y = cell.Y + 1 };
                }
                // A line that starts in lower case needs one; otherwise only now and then.
                var lead = startsLower || (attempt % 2 == 0 && random.Int(3) == 0)
                    ? proseLeads[leads[(leadAt + attempt / 2) % leads.Length]] : null;
                // Anchored a chunk before, so the lyric lands partway along.
                var anchor = cell.X - (attempt % 4 == 3 ? 1 : 0);
                var rowSeed = random.Seed();
                var skip = random.Int(9);
                var spec = new BookWall.Row(anchor, rowSeed, skip, attempt % 3 == 1, lead, UnitsLed(lead is not null));
                var (right, _) = BookWall.Set(spec, metrics, measure, 6, 0);
                var holding = new List<(int Offset, Line Line)>();
                for (var k = 0; k < right.Count; k++)
                    if (right[k].Parts.Any(part => part.Lyric?.Row == row)) holding.Add((k, right[k]));
                if (holding.Count == 0) continue;
                var held = holding.Sum(entry => entry.Line.Parts.Count(part => part.Lyric?.Row == row));
                if (held != sungPieces) continue;
                var firstChunk = holding[0].Offset;
                var placed = holding.Select(entry => (Chunk: spec.Anchor + entry.Offset, entry.Line)).ToList();
                var sungParts = placed[0].Line.Parts.Where(part => part.Lyric?.Row == row).ToList();
                var left = wall.Left(spec.Anchor + firstChunk);
                var mid = new PointD(left + (sungParts.Count > 0 ? sungParts[0].X : 0), wall.Baseline(cell.Y));
                // Several screens from the last; or, following it, under it: the two together no wider than a close-up shows.
                var span = (Left: left + (sungParts.Count > 0 ? sungParts[0].X : 0), Right: left + (sungParts.Count > 0 ? sungParts[^1].MaxX : 0));
                var together = Math.Max(span.Right, lastSpan.Right) - Math.Min(span.Left, lastSpan.Left);
                var placedWell = follows
                    ? together < BookWall.Together
                    : last is not { } from || BookWall.InDistance(Math.Sqrt((mid.X - from.X) * (mid.X - from.X) + (mid.Y - from.Y) * (mid.Y - from.Y)));
                var score = (holding.Count - 1) * 20 + (placedWell ? 0 : follows ? 10 : 5)
                    + (follows ? (int)together / 6 + Math.Max(0, Math.Abs(cell.Y - at.Y) - 3) * 3 : 0);
                if (best is null || score < best.Value.Score)
                    best = (spec, new BookWall.Cell(spec.Anchor + firstChunk, cell.Y), placed, score, span);
                if (score == 0) break;
            }
            if (best is not { } chosen) continue;
            wall.Rows[chosen.Cell.Y] = chosen.Spec;
            foreach (var (chunk, line) in chosen.Lines)
            {
                lines.Add(line with { X = wall.Left(chunk), Baseline = wall.Baseline(chosen.Cell.Y) });
                wall.Kept.Add(new BookWall.Cell(chunk, chosen.Cell.Y));
            }
            at = chosen.Cell;
            lastSpan = chosen.Span;
            var firstSung = chosen.Lines[0].Line.Parts.FirstOrDefault(part => part.Lyric?.Row == row);
            last = new PointD(wall.Left(chosen.Cell.X) + (firstSung.Lyric is not null ? firstSung.X : 0), wall.Baseline(chosen.Cell.Y));
            leadAt++;
        }
        var places = PlacesOf(lines, song);
        var rests = RestsOf(places, seed);
        var colophon = ColophonOf(credits, wall, rests, places);
        return new BookPage
        {
            Lines = lines, Metrics = metrics, Space = measure.Space, Places = places, Height = 0, Wall = wall, Rests = rests,
            Credits = colophon, Ascent = measure.Ascent,
        };
    }

    /// <summary>
    /// The credits' block (<see cref="Colophon"/>): at the rest before the singing when there is one, else at the last; a
    /// column of the wall cleared for it, a line of air above and below, and the camera's rest moved onto it.
    /// </summary>
    private static Colophon? ColophonOf(IReadOnlyList<string> credits, BookWall wall, List<Rest> rests, IReadOnlyList<Place> places)
    {
        var kept = credits.Select(credit => credit.Trim()).Where(credit => credit.Length > 0).ToList();
        if (kept.Count == 0 || rests.Count == 0 || places.Count == 0) return null;
        var first = places[0];
        var opening = rests[0].Set < 0 && first.Start >= RestGap;
        var index = opening ? 0 : rests.Count - 1;
        var rest = rests[index];
        var leading = wall.Metrics.Leading;
        var split = kept.Select(Colophon.Split).ToList();
        // Its height, in rows: the asterism, then each credit.
        var height = 1.6 + split.Sum(credit => (credit.Role is null ? 0 : Colophon.RoleGap) + Colophon.CreditGap);
        var rows = (int)Math.Ceiling(height / leading) + 1;
        var chunk = (int)Math.Floor(rest.Centre.X / wall.Pitch);
        var top = (int)Math.Round(rest.Centre.Y / leading, MidpointRounding.AwayFromZero) - rows / 2;
        var cells = Enumerable.Range(top - 1, rows + 3).Select(y => new BookWall.Cell(chunk, y)).ToList();
        // Never over a lyric.
        if (cells.Any(wall.Kept.Contains)) return null;
        wall.Cleared.UnionWith(cells);
        // Inked in as the camera comes to rest there, one credit after another: all in before the camera leaves for the
        // first line; at the end, close together, as the track may stop soon after.
        var arrive = opening ? 0.3 : rest.Set + BookCamera.Move * 0.6;
        var room = opening ? first.Start - BookCamera.Lead - arrive - 0.5 - BookInk.Soak * 1.6 : 0;
        var stagger = opening ? Math.Min(0.8, Math.Max(0.15, room / Math.Max(1, split.Count - 1))) : 0.25;
        var y = wall.Baseline(top) + 1.6;
        var output = new List<Colophon.Credit>();
        for (var k = 0; k < split.Count; k++)
        {
            var credit = split[k];
            var roleBaseline = y;
            if (credit.Role is not null) y += Colophon.RoleGap;
            output.Add(new Colophon.Credit(credit.Role, credit.Names, roleBaseline, y, arrive + (opening ? 0.5 : 0.2) + stagger * k));
            y += Colophon.CreditGap;
        }
        var centre = wall.Left(chunk) + wall.Metrics.Column / 2;
        // The camera comes to rest on the credits, to read them.
        rests[index] = rest with { Centre = new PointD(centre, (wall.Baseline(top) + y - Colophon.CreditGap) / 2), Roam = null };
        return new Colophon(output, centre, wall.Baseline(top), wall.Metrics.Column, arrive);
    }

    /// <summary>
    /// A break long enough to leave the lyrics for: the app's own (between phrases, <see cref="LyricPhraseRuns.BreakGap"/>),
    /// with time to get there, wait a moment, and come back for the next line.
    /// </summary>
    public static double RestGap { get; } = Math.Max(LyricPhraseRuns.BreakGap, 3.2);

    /// <summary>Where the camera waits in each break: off in the prose, well clear of every lyric's line (a screen and
    /// more either way).</summary>
    internal static List<Rest> RestsOf(IReadOnlyList<Place> places, long seed)
    {
        if (places.Count == 0) return [];
        var first = places[0];
        var random = new BookRandom(unchecked(seed * 7 + 3));
        const double clearWidth = 34, clearHeight = 22;
        PointD Away(PointD point)
        {
            var best = new PointD(point.X, point.Y + 60);
            var bestRoom = double.NegativeInfinity;
            for (var i = 0; i < 24; i++)
            {
                var angle = random.Unit() * 2 * Math.PI;
                var reach = 45 + random.Unit() * 30;
                var spot = new PointD(point.X + Math.Cos(angle) * reach, point.Y + Math.Sin(angle) * reach * 0.7);
                // How far the nearest lyric is outside the view around it.
                var room = places.Count == 0 ? 0 : places.Min(place =>
                    Math.Max(Math.Abs(place.Frame.MidX - spot.X) - (clearWidth + place.Frame.Width / 2),
                             Math.Abs(place.Frame.MidY - spot.Y) - clearHeight / 2));
                if (room > bestRoom) { best = spot; bestRoom = room; }
                if (room > 4) break;
            }
            return best;
        }
        // The way through the break that keeps furthest from every lyric (but the one just left, for its first seconds):
        // up or down the wall, leaning one way or the other.
        BookCamera.Roam RoamFrom(PointD origin, Place? leaving, double span)
        {
            var best = new BookCamera.Roam(true, 0.2, 1);
            var bestRoom = double.NegativeInfinity;
            var limit = Math.Max(0.5, Math.Min(span, 40));
            foreach (var down in new[] { true, false })
                foreach (var tilt in new[] { 0.2, -0.2, 0.5, -0.5 })
                    foreach (var channel in new[] { 1, 2 })
                    {
                        var roam = new BookCamera.Roam(down, tilt, channel);
                        var room = double.PositiveInfinity;
                        for (var n = 1; n * 0.5 <= limit; n++)
                        {
                            var t = n * 0.5;
                            var offset = roam.Offset(t);
                            var spot = new PointD(origin.X + offset.X, origin.Y + offset.Y);
                            foreach (var place in places)
                            {
                                if (place.Equals(leaving) && t < 4) continue;
                                room = Math.Min(room, Math.Max(Math.Abs(place.Frame.MidX - spot.X) - 16 - place.Frame.Width / 2,
                                                               Math.Abs(place.Frame.MidY - spot.Y) - 10));
                            }
                        }
                        if (room > bestRoom) { best = roam; bestRoom = room; }
                    }
            return best;
        }
        static PointD Centre(Place place) => new(place.Frame.MidX, place.Frame.MidY);
        var rests = new List<Rest>();
        if (first.Start >= RestGap)
        {
            var centre = Away(Centre(first));
            var set = -BookCamera.Move;
            rests.Add(new Rest(set, centre, RoamFrom(centre, null, first.Start - BookCamera.Lead - set)));
        }
        for (var i = 0; i + 1 < places.Count; i++)
        {
            var (a, b) = (places[i], places[i + 1]);
            if (b.Start - a.End < RestGap) continue;
            var set = a.End + 0.3;
            var centre = Away(Centre(a));
            rests.Add(new Rest(set, centre, RoamFrom(Centre(a), a, b.Start - BookCamera.Lead - set)));
        }
        {
            var lastPlace = places[^1];
            var set = lastPlace.End + 0.6;
            var centre = Away(Centre(lastPlace));
            rests.Add(new Rest(set, centre, RoamFrom(Centre(lastPlace), lastPlace, 40)));
        }
        return rests;
    }

    /// <summary>
    /// Whether Book's camera drifts over the prose at <paramref name="time"/> (a break in the singing, before it or after
    /// it), for the app to draw every frame: a slow pan stepped at a low frame rate looks jerky. Ends as the page's places
    /// end: the last timed word's (a line timed only at its start is swept at a speaking pace, <see cref="TimedWords"/>).
    /// </summary>
    public static bool Roams(IReadOnlyList<LyricLine> song, double time)
    {
        // The sung lines either side of the time, looked at alone.
        LyricLine? before = null, after = null;
        foreach (var line in song)
        {
            if (line.IsInstrumental || line.Credit == true) continue;
            if (string.IsNullOrWhiteSpace(line.Text) && line.Words.All(word => string.IsNullOrWhiteSpace(word.Text))) continue;
            if (line.Start <= time) before = line;
            else { after = line; break; }
        }
        if (before is null) return after is not null && after.Start >= RestGap && time < after.Start - BookCamera.Lead;
        var timed = TimedWords(before);
        var end = timed.Count > 0 ? timed[^1].End : before.End;
        if (time <= end) return false;
        if (after is null) return true;
        return after.Start - end >= RestGap && time < after.Start;
    }

    /// <summary>Where each sung line landed.</summary>
    internal static List<Place> PlacesOf(IReadOnlyList<Line> lines, IReadOnlyList<LyricLine> song)
    {
        var found = new Dictionary<int, (List<int> Lines, double MinX, double MaxX, double Top, double Bottom, double Start, double End)>();
        for (var number = 0; number < lines.Count; number++)
        {
            var line = lines[number];
            foreach (var part in line.Parts)
            {
                if (part.Lyric is not { } lyric) continue;
                if (!found.TryGetValue(lyric.Row, out var entry))
                    entry = ([], double.PositiveInfinity, double.NegativeInfinity, double.PositiveInfinity, double.NegativeInfinity,
                             double.PositiveInfinity, double.NegativeInfinity);
                if (entry.Lines.Count == 0 || entry.Lines[^1] != number) entry.Lines.Add(number);
                entry.MinX = Math.Min(entry.MinX, line.X + part.X);
                entry.MaxX = Math.Max(entry.MaxX, line.X + part.MaxX);
                entry.Top = Math.Min(entry.Top, line.Baseline - InkTop);
                entry.Bottom = Math.Max(entry.Bottom, line.Baseline + InkBottom);
                entry.Start = Math.Min(entry.Start, lyric.Start);
                entry.End = Math.Max(entry.End, lyric.End);
                found[lyric.Row] = entry;
            }
        }
        return found.Select(pair =>
            {
                var (row, entry) = (pair.Key, pair.Value);
                return new Place(row, entry.Lines, new RectD(entry.MinX, entry.Top, entry.MaxX - entry.MinX, entry.Bottom - entry.Top),
                                 row >= 0 && row < song.Count ? Math.Min(entry.Start, song[row].Start) : entry.Start, entry.End);
            })
            .OrderBy(place => place.Start).ThenBy(place => place.Row).ToList();
    }

    public static string Roman(int number)
    {
        (int Value, string Numeral)[] table = [(10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")];
        var left = number;
        var output = "";
        foreach (var (value, numeral) in table)
            while (left >= value) { output += numeral; left -= value; }
        return output;
    }

    public bool Equals(BookPage? other) =>
        other is not null && Title == other.Title && Chapter == other.Chapter && TitleBaseline == other.TitleBaseline
        && Metrics == other.Metrics && Space == other.Space && Height == other.Height && Ascent == other.Ascent
        && Lines.SequenceEqual(other.Lines) && Places.SequenceEqual(other.Places) && Rests.SequenceEqual(other.Rests)
        && Equals(Credits, other.Credits) && Equals(Wall, other.Wall)
        && Marks.Count == other.Marks.Count && Marks.All(pair => other.Marks.TryGetValue(pair.Key, out var mark) && mark == pair.Value);

    public override bool Equals(object? obj) => Equals(obj as BookPage);

    public override int GetHashCode() => HashCode.Combine(Lines.Count, Places.Count, Metrics);
}

/// <summary>Sets text into a justified column, line by line (greedy, no hyphens). Cloned so a lyric can be tried a few
/// ways before one is kept.</summary>
public sealed class BookTypesetter
{
    private readonly BookMeasure _measure;
    private readonly double _column;
    private readonly double _leading;
    /// <summary>Where words are not spaced, a justified line is spread between every character instead of at its spaces.</summary>
    private readonly BookLanguage _language;
    private List<BookPage.Line> _lines = [];
    private List<BookPage.Part> _current = [];
    private double _cursor;
    private double _baseline;

    public BookTypesetter(BookMeasure measure, double column, double leading, double top, BookLanguage language = BookLanguage.English)
    {
        _measure = measure;
        _column = column;
        _leading = leading;
        _language = language;
        _baseline = top;
    }

    public IReadOnlyList<BookPage.Line> Lines => _lines;

    /// <summary>Nothing set yet in this paragraph.</summary>
    public bool IsEmptyParagraph { get; private set; } = true;

    public BookTypesetter Clone() => new(_measure, _column, _leading, _baseline, _language)
    {
        _lines = [.. _lines], _current = [.. _current], _cursor = _cursor, IsEmptyParagraph = IsEmptyParagraph,
    };

    public void BeginParagraph(double indent)
    {
        if (_current.Count > 0) EndParagraph();
        _cursor = indent;
        IsEmptyParagraph = true;
    }

    /// <summary>Ends the paragraph: its last line keeps its natural spacing.</summary>
    public void EndParagraph()
    {
        if (_current.Count > 0) BreakLine(false);
        IsEmptyParagraph = true;
    }

    public void AddProse(string prose)
    {
        foreach (var unit in _language.Units(prose)) Add(unit);
    }

    /// <summary>Adds a lyric's words; returns how many lines of type it is set on.</summary>
    public int AddLyric(IReadOnlyList<LyricWord> words, IReadOnlyList<bool> glue, int row)
    {
        // Glued syllables make one unit, never broken at a line's end.
        int? first = null;
        var units = BookWall.Units(words, glue, row, _language);
        for (var index = 0; index < units.Count; index++)
        {
            // The first word follows the lead with a space, or close up to a quotation it opens.
            AddUnit(units[index].Pieces, index == 0 ? _language.Spaced() : units[index].Spaced, false);
            first ??= _lines.Count;
        }
        return _lines.Count - (first ?? _lines.Count) + 1;
    }

    /// <summary>Sets a unit of the wall (<see cref="BookWall.Unit"/>).</summary>
    public void Add(BookWall.Unit unit) => AddUnit(unit.Pieces, unit.Spaced, unit.Hangs);

    /// <summary>Ends the line being set, justified or not.</summary>
    public void Finish(bool justify)
    {
        if (_current.Count > 0) BreakLine(justify);
    }

    /// <summary>Glues punctuation to the end of what was set last (a lyric's full stop).</summary>
    public void Attach(string text) => AddUnit([new BookWall.Piece(text, null)], false, true);

    private void AddUnit(IReadOnlyList<BookWall.Piece> unit, bool spaced, bool hangs)
    {
        var widths = new double[unit.Count];
        var total = 0.0;
        for (var i = 0; i < unit.Count; i++)
        {
            widths[i] = _measure.Width(unit[i].Text, unit[i].Lyric);
            total += widths[i];
        }
        var gap = _current.Count == 0 || !spaced ? 0 : _measure.Space;
        if (_current.Count > 0 && !hangs && _cursor + gap + total > _column + 0.001)
        {
            // An opening quotation goes down with what it opens.
            BookPage.Part? carried = null;
            if (_current.Count > 1 && _current[^1] is var lastPart && (!lastPart.Spaced || !_language.Spaced())
                && BookText.Elements(lastPart.Text).All(BookLanguages.Opening.Contains))
            {
                carried = lastPart;
                _current.RemoveAt(_current.Count - 1);
            }
            BreakLine(true);
            if (carried is { } part)
            {
                _current.Add(part with { X = 0, Spaced = false });
                _cursor = part.Width;
            }
        }
        var spaceBefore = _current.Count > 0 && spaced;
        for (var index = 0; index < unit.Count; index++)
        {
            // A unit wider than the column is broken between its parts.
            if (index > 0 && _current.Count > 0 && _cursor + widths[index] > _column + 0.001) BreakLine(true);
            var x = _cursor + (spaceBefore ? _measure.Space : 0);
            _current.Add(new BookPage.Part(unit[index].Text, x, widths[index], spaceBefore, unit[index].Lyric));
            _cursor = x + widths[index];
            spaceBefore = false;
        }
        IsEmptyParagraph = false;
    }

    private void BreakLine(bool justify)
    {
        var parts = _current.ToArray();
        // Unspaced scripts spread a line between every unit of it.
        var everywhere = !_language.Spaced();
        var gaps = everywhere ? parts.Length - 1 : parts.Count(part => part.Spaced);
        if (justify && gaps > 0 && parts.Length > 0)
        {
            var end = parts[^1].MaxX;
            var extra = Math.Max(0, _column - end) / gaps;
            var shift = 0.0;
            for (var index = 0; index < parts.Length; index++)
            {
                if (everywhere ? index > 0 : parts[index].Spaced) shift += extra;
                parts[index] = parts[index] with { X = parts[index].X + shift };
            }
        }
        _lines.Add(new BookPage.Line(parts, _baseline));
        _baseline += _leading;
        _current = [];
        _cursor = 0;
    }
}
