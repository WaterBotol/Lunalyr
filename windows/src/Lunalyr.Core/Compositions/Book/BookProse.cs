// Book (the Mac's BookLayout.swift, Test Builds 192–203): Lunalyr's own code (git blame -w -M -C finds no line from the
// Verso import), ported as it is. The lyrics as lines in an endless wall of print: a sharp close-up of type in a book
// face, ordinary prose written for Lunalyr running on in every direction, each lyric line set inside that prose and a
// highlighter swiping over its words as they are sung, while a hand-held camera whips across the wall from line to line.
// Everything here is a pure function of the song's lines (the page), and of the page and playback time (the camera and
// the strokes), so it is the same at any frame rate and after a seek. The page never reflows while a song plays.

namespace Lunalyr.Core.Compositions.Book;

/// <summary>
/// The prose the lyrics are set into. Written for Lunalyr; not taken from any book. Plain, quiet sentences, so the lyric
/// is what stands out.
/// </summary>
public static class BookProse
{
    /// <summary>Whole sentences that sit between lyrics.</summary>
    public static IReadOnlyList<string> Bridges { get; } =
    [
        "The kettle had gone quiet some time ago.",
        "Outside, a bus sighed at the corner and pulled away.",
        "Nobody had moved the chairs since the morning.",
        "The rain had thinned to almost nothing by then.",
        "We walked as far as the bridge and stopped there.",
        "There was a light on in the house across the road.",
        "I folded the map along its old creases.",
        "The station clock was four minutes fast, as it always was.",
        "Somewhere upstairs a window rattled in its frame.",
        "It was the kind of evening that forgets to end.",
        "The bakery on the corner had already pulled its shutters down.",
        "I counted the steps down to the water, then counted them again.",
        "The cat watched all of this from the top of the fridge.",
        "By the time the tea was cold, the street had emptied.",
        "A paper boat sat in the gutter, going nowhere.",
        "The last train was late, and nobody minded.",
        "We left the dishes for the morning.",
        "The radio found a station and lost it again.",
        "Snow had started on the hills, though not yet in town.",
        "The postcard was still on the shelf, face down.",
        "I opened the window to let the summer in.",
        "The ferry horn sounded twice across the harbour.",
        "Someone had left a book open on the bench.",
        "The streetlights came on one by one, as if unsure.",
        "I didn't answer straight away.",
        "For a while neither of us said anything.",
        "The corner café was warm and smelled of oranges.",
        "We sat on the steps until the stone went cold.",
        "Everything in the room was exactly where it had been.",
        "The garden gate swung open in the wind and closed again.",
        "Later, much later, I wrote it down.",
        "The car smelled of old maps and peppermints.",
        "Far off, a dog barked at nothing in particular.",
        "I kept the receipt, though I couldn't say why.",
        "The tide had gone out and left the boats leaning.",
        "The lamp on the desk hummed faintly.",
        "We took the long way round, past the allotments.",
        "There was still sand in the pockets of my coat.",
    ];

    /// <summary>
    /// Openings that run into a lyric, so a lyric that starts in lower case still reads as part of the sentence: a comma,
    /// a dash, or nothing, the way a novel runs speech or a remembered line into its sentence.
    /// </summary>
    public static IReadOnlyList<string> Leads { get; } =
    [
        "On the walk home it kept coming back,",
        "I remember thinking, at the time,",
        "We used to say it to each other,",
        "And then, as if it were nothing,",
        "It came to me on the stairs,",
        "Without looking up, I said,",
        "Half asleep, I heard myself say,",
        "The old song on the radio went,",
        "Somebody had written in the margin,",
        "I said it quietly, mostly to myself,",
        "Under the streetlight I said it again,",
        "The note on the fridge said only",
        "On the back of the envelope I had written",
        "The card on the table read",
        "In the end it was simple —",
        "Every so often she would say",
        "He wrote, in pencil,",
        "All the way to the coast I kept hearing",
        "Before I could stop myself I said",
        "The message, when it came, said only",
    ];

    /// <summary>Ends a lyric's sentence unless the lyric ends one itself.</summary>
    public static string? Closing(string lyric)
    {
        var trimmed = BookText.TrimSpaces(lyric);
        if (trimmed.Length == 0) return null;
        return ".,!?;:…”\"')".Contains(BookText.LastElement(trimmed), StringComparison.Ordinal) ? null : ".";
    }
}

/// <summary>A small seeded generator (SplitMix64), so a song's page is the same every time it plays.</summary>
public struct BookRandom
{
    private ulong _state;

    public BookRandom(long seed) => _state = unchecked((ulong)seed + 0x9E37_79B9_7F4A_7C15UL);

    public ulong Next()
    {
        unchecked
        {
            _state += 0x9E37_79B9_7F4A_7C15UL;
            var z = _state;
            z = (z ^ (z >> 30)) * 0xBF58_476D_1CE4_E5B9UL;
            z = (z ^ (z >> 27)) * 0x94D0_49BB_1331_11EBUL;
            return z ^ (z >> 31);
        }
    }

    /// <summary>0..<paramref name="bound"/> (0 when the bound is 1 or less).</summary>
    public int Int(int bound) => bound <= 1 ? 0 : (int)(Next() % (ulong)bound);

    /// <summary>0 up to 1.</summary>
    public double Unit() => (Next() >> 11) / (double)(1UL << 53);

    /// <summary>The Mac's <c>Int(next() &gt;&gt; 2)</c>: a seed for another generator.</summary>
    public long Seed() => (long)(Next() >> 2);

    /// <summary>A deck of 0..<paramref name="count"/> in a seeded order.</summary>
    public int[] Deck(int count)
    {
        var deck = new int[Math.Max(0, count)];
        for (var i = 0; i < deck.Length; i++) deck[i] = i;
        for (var i = count - 1; i > 0; i--)
        {
            var j = Int(i + 1);
            (deck[i], deck[j]) = (deck[j], deck[i]);
        }
        return deck;
    }
}

/// <summary>Text helpers that count as Swift does: by characters (grapheme clusters), trimming spaces only.</summary>
public static class BookText
{
    /// <summary>The Mac's <c>trimmingCharacters(in: .whitespaces)</c>: spaces and tabs, not line breaks.</summary>
    public static string TrimSpaces(string text) => text.Trim(' ', '\t', ' ', '　', ' ', ' ', ' ', ' ');

    /// <summary>Characters (grapheme clusters) in <paramref name="text"/>: Swift's <c>count</c>.</summary>
    public static int Count(string text) => text.Length == 0 ? 0 : new System.Globalization.StringInfo(text).LengthInTextElements;

    /// <summary>The characters of <paramref name="text"/>, in order.</summary>
    public static IEnumerable<string> Elements(string text)
    {
        var e = System.Globalization.StringInfo.GetTextElementEnumerator(text);
        while (e.MoveNext()) yield return e.GetTextElement();
    }

    /// <summary>The last character of <paramref name="text"/> ("" when empty).</summary>
    public static string LastElement(string text)
    {
        if (text.Length == 0) return "";
        var starts = System.Globalization.StringInfo.ParseCombiningCharacters(text);
        return text[starts[^1]..];
    }

    /// <summary>The first character of <paramref name="text"/> ("" when empty).</summary>
    public static string FirstElement(string text) =>
        text.Length == 0 ? "" : System.Globalization.StringInfo.GetNextTextElement(text);

    /// <summary><paramref name="text"/> without its last character.</summary>
    public static string DropLast(string text) => text[..^LastElement(text).Length];
}
