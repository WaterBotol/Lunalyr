// A book face for the tests: fixed advances shaped like a book serif's (about 66 characters to the 33-em measure), and
// one em for Han, kana and hangul. The Mac's tests measure with Iowan Old Style and Hiragino Mincho through Core Text;
// Windows measures with DirectWrite in the app, so the platform-free tests pin a table instead.

using Lunalyr.Core.Compositions.Book;

namespace Lunalyr.Core.Tests.Compositions.Book;

internal sealed class BookTestFace(double ascent) : IBookFace
{
    private static readonly Dictionary<char, double> Lower = new()
    {
        ['a'] = 0.50, ['b'] = 0.55, ['c'] = 0.45, ['d'] = 0.55, ['e'] = 0.48, ['f'] = 0.32, ['g'] = 0.50, ['h'] = 0.56,
        ['i'] = 0.28, ['j'] = 0.27, ['k'] = 0.52, ['l'] = 0.28, ['m'] = 0.84, ['n'] = 0.56, ['o'] = 0.53, ['p'] = 0.55,
        ['q'] = 0.55, ['r'] = 0.38, ['s'] = 0.42, ['t'] = 0.33, ['u'] = 0.56, ['v'] = 0.50, ['w'] = 0.74, ['x'] = 0.50,
        ['y'] = 0.50, ['z'] = 0.45,
    };

    public double Ascent => ascent;

    public double Width(string text, bool italic)
    {
        var width = 0.0;
        foreach (var rune in text.EnumerateRunes()) width += Advance(rune.Value);
        return italic ? width * 0.92 : width;
    }

    private static double Advance(int c)
    {
        if (c is >= 0x2E80 and <= 0x9FFF or >= 0xAC00 and <= 0xD7A3 or >= 0xF900 and <= 0xFAFF or >= 0xFF00 and <= 0xFF60
            or >= 0x3000 and <= 0x303F) return 1.0;
        if (c < 0x80)
        {
            var ch = (char)c;
            if (Lower.TryGetValue(ch, out var lower)) return lower;
            if (ch is 'I' or 'J') return 0.34;
            if (ch is 'M' or 'W') return 0.88;
            if (char.IsUpper(ch)) return 0.66;
            if (char.IsDigit(ch)) return 0.5;
            if (ch == ' ') return 0.25;
            if (ch is '(' or ')') return 0.32;
            if (ch is '&') return 0.7;
            return 0.26;
        }
        if (c is 0x2014) return 1.0;
        if (c is 0x2026) return 0.9;
        if (c is 0x2018 or 0x2019 or 0x201C or 0x201D) return 0.3;
        return 0.55;
    }
}

/// <summary>The test faces, one measure per language (as the app keeps one per face).</summary>
internal sealed class BookTestFaces : IBookTypefaces
{
    public static BookTestFaces Shared { get; } = new();

    private readonly Dictionary<BookLanguage, BookMeasure> _measures = [];
    private readonly Lock _lock = new();

    public BookMeasure Measure(BookLanguage language)
    {
        lock (_lock)
        {
            if (_measures.TryGetValue(language, out var known)) return known;
            var made = new BookMeasure(new BookTestFace(language.Spaced() && language != BookLanguage.Korean ? 0.9 : 0.88));
            _measures[language] = made;
            return made;
        }
    }

    /// <summary>The pencil's width in ems of the type (the Mac's <c>BookReading.width</c>).</summary>
    public static double PencilWidth(string text) => new BookTestFace(0.9).Width(text, false) * BookReading.Size;
}
