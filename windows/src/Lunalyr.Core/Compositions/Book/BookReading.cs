// Book's readings (the Mac's BookLayout.swift: BookReading): Lunalyr's own code (git blame -w -M -C finds no line from
// the Verso import), ported as it is. Romanised readings of the lyrics, pencilled small under the words as a reader would
// write them into a book: each word's under that word, written in just before the line is sung.
// Windows departure: the pencil is Segoe Print, Windows' own handwriting, for the Mac's Noteworthy; its widths come from
// whoever draws it.

using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Compositions.Book;

public static class BookReading
{
    /// <summary>
    /// A sung line's readings as Book sets its words: one per word (empty where there is none, or where a phrase's reading
    /// sits on its first word), or one for the whole line when it cannot be split by word.
    /// </summary>
    public abstract record Line
    {
        private Line() { }

        public sealed record Words(IReadOnlyList<string> Texts) : Line
        {
            public bool Equals(Words? other) => other is not null && Texts.SequenceEqual(other.Texts);
            public override int GetHashCode() => Texts.Count;
        }

        public sealed record Whole(string Text) : Line;
    }

    /// <summary>The pencil (Windows' handwriting face), and its size against the type.</summary>
    public const string Face = "Segoe Print";
    public const double Size = 0.4;
    /// <summary>Its baseline under the lyric's, in ems: in the gap between the lines.</summary>
    public const double Drop = 0.58;

    /// <summary>The readings by line of the song, from the romaniser's (one per word of the line's words, or one spanning
    /// the line).</summary>
    public static Dictionary<int, Line> Lines(IReadOnlyList<LyricLine> song, IReadOnlyDictionary<int, IReadOnlyList<LyricWord>> romanized)
    {
        var output = new Dictionary<int, Line>();
        foreach (var (row, readings) in romanized)
        {
            if (row < 0 || row >= song.Count) continue;
            var texts = readings.Select(reading => reading.Text.Trim()).ToList();
            if (!texts.Any(text => text.Length > 0)) continue;
            var line = song[row];
            var book = BookPage.TimedWords(line).Select(word => word.Text).ToList();
            var kept = Enumerable.Range(0, line.Words.Count).Where(i => BookText.TrimSpaces(line.Words[i].Text).Length > 0).ToList();
            if (texts.Count == line.Words.Count && kept.Count == book.Count)
            {
                // A word that reads as itself (English in a Japanese line) gets none.
                var words = kept.Zip(book, (index, word) =>
                    string.Equals(texts[index], BookText.TrimSpaces(word), StringComparison.OrdinalIgnoreCase) ? "" : texts[index]).ToList();
                if (words.Any(word => word.Length > 0)) output[row] = new Line.Words(words);
            }
            else
            {
                output[row] = new Line.Whole(string.Join(" ", texts.Where(text => text.Length > 0)));
            }
        }
        return output;
    }

    /// <summary>A reading on the page: where its baseline starts, in ems, and when it is written in.</summary>
    public readonly record struct Note(string Text, double X, double Baseline, double Start);

    /// <summary>Where a line's readings go: each under the middle of its word, moved right where it would run into the one
    /// before. <paramref name="width"/>: a reading's width in ems of the type.</summary>
    public static List<Note> Notes(Line reading, int row, BookPage page, Func<string, double> width)
    {
        var notes = new List<Note>();
        if (page.PlaceOf(row) is not { } place) return notes;
        var parts = place.Lines.SelectMany(number => page.Lines[number].Parts.Where(part => part.Lyric?.Row == row)
                                                            .Select(part => (Line: page.Lines[number], Part: part))).ToList();
        if (parts.Count == 0) return notes;
        var first = parts[0];
        var gap = page.Space * 0.6;
        switch (reading)
        {
            case Line.Whole whole:
                notes.Add(new Note(whole.Text, first.Line.X + first.Part.X, first.Line.Baseline + Drop, place.Start));
                return notes;
            case Line.Words words:
            {
                var end = double.NegativeInfinity;
                var lastBaseline = double.NaN;
                foreach (var (line, part) in parts)
                {
                    if (part.Lyric is not { } lyric || lyric.Index < 0 || lyric.Index >= words.Texts.Count) continue;
                    // A word of glued syllables is read once, under its first.
                    var text = words.Texts[lyric.Index];
                    if (text.Length == 0) continue;
                    if (line.Baseline != lastBaseline) { end = double.NegativeInfinity; lastBaseline = line.Baseline; }
                    var wide = width(text);
                    var x = Math.Max(line.X + part.X + part.Width / 2 - wide / 2, end + gap);
                    notes.Add(new Note(text, x, line.Baseline + Drop, lyric.Start));
                    end = x + wide;
                }
                return notes;
            }
            default:
                return notes;
        }
    }
}
