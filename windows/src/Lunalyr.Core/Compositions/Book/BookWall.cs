// Book's wall (the Mac's BookLayout.swift: BookWall and BookWallCache): Lunalyr's own code (git blame -w -M -C finds no
// line from the Verso import), ported as it is. Windows departure: the rows set so far are kept by the face's measure
// (BookMeasure) rather than one cache for the whole app.

using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Compositions.Book;

/// <summary>
/// Book as an endless wall of text: rows of type that run on for ever either way, each row one unbroken run of prose cut
/// into lines of the measure ("chunks") laid end to end, so a line reads on across the frame whichever way the camera
/// goes. Each sung line is set into a row of its own, partway along, and each next one is in another area of the wall:
/// the camera jumps from area to area. Only the lines with a lyric in them are kept on the page; the rest are set as they
/// come into view, the same every time.
/// </summary>
public sealed class BookWall : IEquatable<BookWall>
{
    /// <summary>A unit of type: a word, or syllables glued into one, never broken.</summary>
    /// <param name="Hangs">Set even past the measure rather than starting a line (a full stop or closing quotation after
    /// a lyric hangs in the margin).</param>
    public sealed record Unit(IReadOnlyList<Piece> Pieces, bool Spaced, bool Hangs = false)
    {
        public bool Equals(Unit? other) =>
            other is not null && Spaced == other.Spaced && Hangs == other.Hangs && Pieces.SequenceEqual(other.Pieces);

        public override int GetHashCode() => HashCode.Combine(Spaced, Hangs, Pieces.Count);
    }

    public readonly record struct Piece(string Text, BookPage.Lyric? Lyric);

    /// <summary>How a row's prose runs either side of where it is anchored.</summary>
    /// <param name="Anchor">The chunk whose left edge the row is anchored at.</param>
    /// <param name="Skip">The row's first sentence starts this many words in at the anchor (its head ends the chunk before).</param>
    /// <param name="Extra">A whole sentence more before the lead and the lyric.</param>
    /// <param name="Lyric">The lyric's units, and its closing.</param>
    public sealed record Row(int Anchor, long Seed, int Skip, bool Extra, string? Lead, IReadOnlyList<Unit> Lyric)
    {
        public bool Equals(Row? other) =>
            other is not null && Anchor == other.Anchor && Seed == other.Seed && Skip == other.Skip && Extra == other.Extra
            && Lead == other.Lead && Lyric.SequenceEqual(other.Lyric);

        public override int GetHashCode() => HashCode.Combine(Anchor, Seed, Skip, Extra, Lead);
    }

    /// <summary>A line of type on the wall: its chunk across, its row down.</summary>
    public readonly record struct Cell(int X, int Y);

    private readonly BookMeasure _measure;

    public BookWall(long seed, BookMetrics metrics, double pitch, BookMeasure measure)
    {
        Seed = seed;
        Metrics = metrics;
        Pitch = pitch;
        _measure = measure;
    }

    public long Seed { get; }
    public BookMetrics Metrics { get; }
    /// <summary>One chunk's left edge to the next's: the measure and a space.</summary>
    public double Pitch { get; }
    /// <summary>The rows with a lyric in them.</summary>
    public Dictionary<int, Row> Rows { get; } = [];
    /// <summary>The lines kept on the page: the ones a lyric is on.</summary>
    public HashSet<Cell> Kept { get; } = [];
    /// <summary>Lines left blank, around the song's credits (<see cref="BookPage.Colophon"/>).</summary>
    public HashSet<Cell> Cleared { get; } = [];

    public double Baseline(int row) => row * Metrics.Leading;
    public double Left(int chunk) => chunk * Pitch;

    /// <summary>
    /// From one lyric's row to the next's, several screens away: two chunks across and up to thirty rows up or down,
    /// three across and up to twenty, or forty to seventy rows straight up or down.
    /// </summary>
    public static IReadOnlyList<(int X, int Y)> Jumps { get; } = MakeJumps();

    private static List<(int X, int Y)> MakeJumps()
    {
        var jumps = new List<(int X, int Y)>();
        for (var y = -30; y <= 30; y += 3) { jumps.Add((2, y)); jumps.Add((-2, y)); }
        for (var y = -20; y <= 20; y += 4) { jumps.Add((3, y)); jumps.Add((-3, y)); }
        for (var y = 40; y <= 70; y += 6) { jumps.Add((0, y)); jumps.Add((0, -y)); }
        return jumps;
    }

    /// <summary>How far, in ems, one lyric is from the last: two to five screens.</summary>
    public const double DistanceLow = 55, DistanceHigh = 140;
    public static bool InDistance(double distance) => distance >= DistanceLow && distance <= DistanceHigh;
    /// <summary>Past this many chunks from the middle, jumps head back (the filler rows are set out from chunk 0).</summary>
    public const int Reach = 4;
    /// <summary>A line starting this soon (seconds) after the last starts is set just under it (the wall's page), the
    /// two together less than <see cref="Together"/> ems across.</summary>
    public const double Follow = 2.2;
    public const double Together = 21.0;

    /// <summary>The lines of type in a rectangle of the wall, in ems.</summary>
    public List<Cell> Cells(RectD rect)
    {
        var x0 = (int)Math.Floor(rect.X / Pitch);
        var x1 = (int)Math.Floor((rect.X + rect.Width) / Pitch);
        var y0 = (int)Math.Floor((rect.Y - BookPage.InkBottom) / Metrics.Leading);
        var y1 = (int)Math.Ceiling((rect.Y + rect.Height + BookPage.InkTop) / Metrics.Leading);
        if (x1 - x0 >= 40 || y1 - y0 >= 400) return [];
        var cells = new List<Cell>((y1 - y0 + 1) * (x1 - x0 + 1));
        for (var y = y0; y <= y1; y++)
            for (var x = x0; x <= x1; x++) cells.Add(new Cell(x, y));
        return cells;
    }

    /// <summary>A row: its lyric's, or prose anchored at chunk 0 partway into a sentence.</summary>
    public Row RowAt(int number)
    {
        if (Rows.TryGetValue(number, out var row)) return row;
        var random = new BookRandom(unchecked(Seed * 31 + number * 7_368_787L));
        var seed = random.Seed();
        return new Row(0, seed, random.Int(9), false, null, []);
    }

    /// <summary>The line of type at a place on the wall.</summary>
    public BookPage.Line Line(Cell cell)
    {
        var spec = RowAt(cell.Y);
        var k = cell.X - spec.Anchor;
        var key = $"{Seed}:{cell.Y}:{Metrics.Language}:{Metrics.Face}:{Metrics.Column}";
        var metrics = Metrics;
        var measure = _measure;
        var line = measure.WallLine(key, k, (right, left) => Set(spec, metrics, measure, right, left));
        return line with { X = Left(cell.X), Baseline = Baseline(cell.Y) };
    }

    /// <summary>
    /// A sung line as units of type: glued syllables make one unit. Where words are not spaced (Japanese, Chinese) each
    /// is a unit of its own, set close up to the one before unless the lyric had a space there, and free to break
    /// between them.
    /// </summary>
    public static List<Unit> Units(IReadOnlyList<LyricWord> words, IReadOnlyList<bool> glue, int row,
                                   BookLanguage language = BookLanguage.English)
    {
        var units = new List<Unit>();
        var backing = Backing(words);
        for (var index = 0; index < words.Count; index++)
        {
            var word = words[index];
            var piece = new Piece(BookText.TrimSpaces(word.Text), new BookPage.Lyric(row, index, word.Start, word.End, backing[index]));
            var glued = index > 0 && index < glue.Count && glue[index];
            if (!language.Spaced()) units.Add(new Unit([piece], index > 0 && !glued));
            else if (glued && units.Count > 0) units[^1] = units[^1] with { Pieces = [.. units[^1].Pieces, piece] };
            else units.Add(new Unit([piece], true));
        }
        return units;
    }

    /// <summary>Which words of a line are backing vocals: from an opening bracket to its close. A line wholly in
    /// brackets is all backing.</summary>
    public static bool[] Backing(IReadOnlyList<LyricWord> words)
    {
        var inside = false;
        var backing = new bool[words.Count];
        for (var i = 0; i < words.Count; i++)
        {
            var text = words[i].Text;
            if (text.Contains('(') || text.Contains('（')) inside = true;
            backing[i] = inside;
            if (text.Contains(')') || text.Contains('）')) inside = false;
        }
        return backing;
    }

    public static List<Unit> Words(string text) =>
        text.Split(' ', StringSplitOptions.RemoveEmptyEntries).Select(word => new Unit([new Piece(word, null)], true)).ToList();

    /// <summary>
    /// A row set: <paramref name="right"/> lines from the anchor on, and <paramref name="left"/> lines before it, nearest
    /// first. Lines are justified to the measure, with x from their own left edge and no baseline (<see cref="Line"/>
    /// places them).
    /// </summary>
    public static (List<BookPage.Line> Right, List<BookPage.Line> Left) Set(Row row, BookMetrics metrics, BookMeasure measure,
                                                                            int right, int left)
    {
        var random = new BookRandom(row.Seed);
        var language = metrics.Language;
        var bridges = language.Bridges();
        var count = bridges.Count;
        var forward = random.Deck(count);
        var backward = random.Deck(count);
        var first = language.Units(bridges[forward[0]]);
        var skip = Math.Min(row.Skip, first.Count - 1);

        // On from the anchor: the first sentence's tail, the lead and lyric, and sentence after sentence.
        var setter = new BookTypesetter(measure, metrics.Column, metrics.Leading, 0, language);
        setter.BeginParagraph(0);
        for (var i = skip; i < first.Count; i++) setter.Add(first[i]);
        var next = 1;
        if (row.Extra) { setter.AddProse(bridges[forward[next % count]]); next++; }
        if (row.Lead is { } lead) setter.AddProse(lead);
        foreach (var unit in row.Lyric) setter.Add(unit);
        while (setter.Lines.Count < right) { setter.AddProse(bridges[forward[next % count]]); next++; }

        // Back from the anchor: the first sentence's head, and the sentences before it, each line filled from its
        // right-hand end.
        var queue = new List<Unit>(first.Take(skip).Reverse());
        var back = 0;
        var before = new List<BookPage.Line>();
        while (before.Count < left)
        {
            var take = new List<Unit>();
            var width = 0.0;
            while (true)
            {
                if (queue.Count == 0)
                {
                    queue = Enumerable.Reverse(language.Units(bridges[backward[back % count]])).ToList();
                    back++;
                }
                var unit = queue[0];
                var wide = unit.Pieces.Sum(piece => measure.Width(piece.Text, piece.Lyric)) + (take.Count == 0 || !unit.Spaced ? 0 : measure.Space);
                if (take.Count > 0 && width + wide > metrics.Column + 0.001) break;
                take.Add(unit);
                width += wide;
                queue.RemoveAt(0);
            }
            var line = new BookTypesetter(measure, metrics.Column, metrics.Leading, 0, language);
            line.BeginParagraph(0);
            for (var i = take.Count - 1; i >= 0; i--) line.Add(take[i]);
            line.Finish(true);
            before.AddRange(line.Lines);
        }
        return (setter.Lines.Take(right).ToList(), before);
    }

    public bool Equals(BookWall? other) =>
        other is not null && Seed == other.Seed && Metrics == other.Metrics && Pitch == other.Pitch
        && Kept.SetEquals(other.Kept) && Cleared.SetEquals(other.Cleared)
        && Rows.Count == other.Rows.Count && Rows.All(pair => other.Rows.TryGetValue(pair.Key, out var row) && row.Equals(pair.Value));

    public override bool Equals(object? obj) => Equals(obj as BookWall);

    public override int GetHashCode() => HashCode.Combine(Seed, Pitch, Rows.Count);
}
