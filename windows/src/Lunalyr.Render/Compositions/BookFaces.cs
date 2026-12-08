// The Book layout's faces through DirectWrite (Windows' own; the Mac measures with Core Text in BookMetrics and
// BookMeasure): each language's book face, the first of BookLanguages.Faces installed (the bundled faces first, when
// there are some, then the system's serifs), measured in ems and drawn by name.

using Lunalyr.Core.Compositions.Book;
using Vortice.DirectWrite;

namespace Lunalyr.Render.Compositions;

/// <summary>Each language's book face, resolved once and measured with DirectWrite.</summary>
internal sealed class BookFaces(IDWriteFactory dwrite) : IBookTypefaces, IDisposable
{
    /// <summary>The size strings are measured at (a width is divided by it).</summary>
    private const float Size = 100;

    private readonly Dictionary<BookLanguage, Face> _faces = [];
    private readonly Lock _lock = new();
    private IDWriteFontCollection? _fonts;
    private string? _pencil;

    public BookMeasure Measure(BookLanguage language) => Of(language).Measure;

    /// <summary>The family <paramref name="language"/>'s book is drawn in.</summary>
    public string Family(BookLanguage language) => Of(language).Family;

    /// <summary>The pencil's family (Segoe Print, or the book's own serif when it is missing).</summary>
    public string Pencil
    {
        get
        {
            lock (_lock)
                return _pencil ??= Installed(BookReading.Face) ? BookReading.Face : Resolve(BookLanguage.English.Faces());
        }
    }

    /// <summary>A pencilled string's width in ems of the type (the Mac's <c>BookReading.width</c>).</summary>
    public double PencilWidth(string text)
    {
        var family = Pencil;
        using var format = dwrite.CreateTextFormat(family, null, FontWeight.Normal, FontStyle.Normal, FontStretch.Normal, Size, "en-us");
        using var layout = dwrite.CreateTextLayout(text, format, 100_000, Size * 4);
        return layout.Metrics.WidthIncludingTrailingWhitespace / Size * BookReading.Size;
    }

    private Face Of(BookLanguage language)
    {
        lock (_lock)
        {
            if (_faces.TryGetValue(language, out var known)) return known;
            var family = Resolve(language.Faces());
            var face = new Face(dwrite, family, language.Locale(), Ascent(family));
            _faces[language] = face;
            return face;
        }
    }

    /// <summary>The first of <paramref name="families"/> installed; the last when none is (DirectWrite then falls back
    /// by script).</summary>
    private string Resolve(IReadOnlyList<string> families)
    {
        foreach (var family in families)
            if (Installed(family)) return family;
        return families[^1];
    }

    private bool Installed(string family)
    {
        try
        {
            _fonts ??= dwrite.GetSystemFontCollection(false);
            return _fonts.FindFamilyName(family, out _);
        }
        catch (SharpGen.Runtime.SharpGenException)
        {
            return false;
        }
    }

    /// <summary>The family's ascent in ems (its regular cut's), or a book serif's when it can't be read.</summary>
    private double Ascent(string family)
    {
        try
        {
            _fonts ??= dwrite.GetSystemFontCollection(false);
            if (_fonts.FindFamilyName(family, out var index))
            {
                using var fontFamily = _fonts.GetFontFamily(index);
                using var font = fontFamily.GetFirstMatchingFont(FontWeight.Normal, FontStretch.Normal, FontStyle.Normal);
                var metrics = font.Metrics;
                if (metrics.DesignUnitsPerEm > 0) return (double)metrics.Ascent / metrics.DesignUnitsPerEm;
            }
        }
        catch (SharpGen.Runtime.SharpGenException)
        {
            // Unreadable: a book serif's.
        }
        return 0.9;
    }

    public void Dispose()
    {
        lock (_lock)
        {
            foreach (var face in _faces.Values) face.Dispose();
            _faces.Clear();
            _fonts?.Dispose();
            _fonts = null;
        }
    }

    /// <summary>One language's face: its measure, and its upright and italic formats at the measuring size.</summary>
    private sealed class Face : IBookFace, IDisposable
    {
        private readonly IDWriteFactory _dwrite;
        private readonly IDWriteTextFormat _upright;
        private readonly IDWriteTextFormat _italic;

        public Face(IDWriteFactory dwrite, string family, string locale, double ascent)
        {
            _dwrite = dwrite;
            Family = family;
            Ascent = ascent;
            _upright = dwrite.CreateTextFormat(family, null, FontWeight.Normal, FontStyle.Normal, FontStretch.Normal, Size, locale);
            _italic = dwrite.CreateTextFormat(family, null, FontWeight.Normal, FontStyle.Italic, FontStretch.Normal, Size, locale);
            Measure = new BookMeasure(this);
        }

        public string Family { get; }
        public double Ascent { get; }
        public BookMeasure Measure { get; }

        public double Width(string text, bool italic)
        {
            if (text.Length == 0) return 0;
            using var layout = _dwrite.CreateTextLayout(text, italic ? _italic : _upright, 100_000, Size * 4);
            return layout.Metrics.WidthIncludingTrailingWhitespace / Size;
        }

        public void Dispose()
        {
            _upright.Dispose();
            _italic.Dispose();
        }
    }
}
