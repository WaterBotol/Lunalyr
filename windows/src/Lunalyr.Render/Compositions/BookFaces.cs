// The Book layout's faces through DirectWrite (Windows' own; the Mac measures with Core Text in BookMetrics and
// BookMeasure): each language's book face, the first of BookLanguages.Faces present, measured in ems and drawn by name.
// The faces the owner chose for Latin and Japanese books, EB Garamond and Noto Serif JP (Google Fonts, SIL OFL 1.1), are
// bundled in Assets/Book/Fonts next to Lunalyr.exe and loaded from there as a private collection (never installed),
// ahead of the system's; Chinese and Korean books are set in the system's faces.

using Lunalyr.Core.Compositions.Book;
using Vortice.DirectWrite;

namespace Lunalyr.Render.Compositions;

/// <summary>Each language's book face, resolved once and measured with DirectWrite.</summary>
internal sealed class BookFaces : IBookTypefaces, IDisposable
{
    /// <summary>The bundled faces' files, unmodified from Google Fonts, their licences beside them.</summary>
    internal static readonly string[] BundledFiles = ["EBGaramond[wght].ttf", "EBGaramond-Italic[wght].ttf", "NotoSerifJP[wght].ttf"];

    /// <summary>The bundled faces' licences (SIL OFL 1.1), beside them.</summary>
    internal static readonly string[] BundledLicences = ["EBGaramond-OFL.txt", "NotoSerifJP-OFL.txt"];

    /// <summary>Where the bundled faces are: Assets/Book/Fonts next to Lunalyr.exe.</summary>
    internal static string DefaultFolder => Path.Combine(AppContext.BaseDirectory, "Assets", "Book", "Fonts");

    /// <summary>The size strings are measured at (a width is divided by it).</summary>
    private const float Size = 100;

    private readonly IDWriteFactory _dwrite;
    private readonly string _folder;
    private readonly Dictionary<BookLanguage, Face> _faces = [];
    private readonly Lock _lock = new();
    private IDWriteFontCollection? _fonts;
    private IDWriteFontCollection? _bundled;
    private bool _bundledLoaded;
    private string? _pencil;

    /// <param name="dwrite">The surface's DirectWrite factory.</param>
    /// <param name="folder">Where the bundled faces are (<see cref="DefaultFolder"/> when null).</param>
    public BookFaces(IDWriteFactory dwrite, string? folder = null)
    {
        _dwrite = dwrite;
        _folder = folder ?? DefaultFolder;
    }

    public BookMeasure Measure(BookLanguage language) => Of(language).Measure;

    /// <summary>The family <paramref name="language"/>'s book is drawn in.</summary>
    public string Family(BookLanguage language) => Of(language).Family;

    /// <summary>Whether <paramref name="family"/> is one of the bundled faces, loaded from the app's files.</summary>
    public bool IsBundled(string family)
    {
        lock (_lock)
            return Bundled() is { } bundled && Has(bundled, family);
    }

    /// <summary>The pencil's family (Segoe Print, or the book's own serif when it is missing).</summary>
    public string Pencil
    {
        get
        {
            lock (_lock)
                return _pencil ??= Installed(BookReading.Face) ? BookReading.Face : Resolve(BookLanguage.English.Faces());
        }
    }

    /// <summary>A format in <paramref name="family"/> (from the bundled faces when it is one of them) at
    /// <paramref name="size"/>, upright or italic. The caller disposes it.</summary>
    public IDWriteTextFormat Format(string family, FontStyle style, float size, string locale)
    {
        IDWriteFontCollection? collection;
        lock (_lock)
            collection = Bundled() is { } bundled && Has(bundled, family) ? bundled : null;
        return _dwrite.CreateTextFormat(family, collection, FontWeight.Normal, style, FontStretch.Normal, size, locale);
    }

    /// <summary>A pencilled string's width in ems of the type (the Mac's <c>BookReading.width</c>).</summary>
    public double PencilWidth(string text)
    {
        using var format = Format(Pencil, FontStyle.Normal, Size, "en-us");
        using var layout = _dwrite.CreateTextLayout(text, format, 100_000, Size * 4);
        return layout.Metrics.WidthIncludingTrailingWhitespace / Size * BookReading.Size;
    }

    private Face Of(BookLanguage language)
    {
        lock (_lock)
        {
            if (_faces.TryGetValue(language, out var known)) return known;
            var family = Resolve(language.Faces());
            var collection = Bundled() is { } bundled && Has(bundled, family) ? bundled : null;
            var face = new Face(_dwrite, family, collection, language.Locale(), Ascent(family, collection));
            _faces[language] = face;
            return face;
        }
    }

    /// <summary>The first of <paramref name="families"/> bundled or installed; the last when none is (DirectWrite then
    /// falls back by script).</summary>
    private string Resolve(IReadOnlyList<string> families)
    {
        foreach (var family in families)
            if (Installed(family)) return family;
        return families[^1];
    }

    private bool Installed(string family)
    {
        if (Bundled() is { } bundled && Has(bundled, family)) return true;
        try
        {
            _fonts ??= _dwrite.GetSystemFontCollection(false);
            return Has(_fonts, family);
        }
        catch (SharpGen.Runtime.SharpGenException)
        {
            return false;
        }
    }

    private static bool Has(IDWriteFontCollection collection, string family) => collection.FindFamilyName(family, out _);

    /// <summary>The bundled faces as a private collection, loaded once; null when the files are missing or won't load.</summary>
    private IDWriteFontCollection? Bundled()
    {
        if (_bundledLoaded) return _bundled;
        _bundledLoaded = true;
        try
        {
            var files = BundledFiles.Select(name => Path.Combine(_folder, name)).Where(File.Exists).ToList();
            if (files.Count == 0) return null;
            using var factory = _dwrite.QueryInterfaceOrNull<IDWriteFactory5>();
            if (factory is null) return null;
            using var builder = factory.CreateFontSetBuilder();
            using var builder2 = builder.QueryInterfaceOrNull<IDWriteFontSetBuilder2>();
            if (builder2 is null) return null;
            foreach (var file in files) builder2.AddFontFile(file);
            using var set = builder2.CreateFontSet();
            _bundled = factory.CreateFontCollectionFromFontSet(set);
        }
        catch (Exception exception) when (exception is SharpGen.Runtime.SharpGenException or IOException or UnauthorizedAccessException)
        {
            _bundled = null;
        }
        return _bundled;
    }

    /// <summary>The family's ascent in ems (its regular cut's), or a book serif's when it can't be read.</summary>
    private double Ascent(string family, IDWriteFontCollection? collection)
    {
        try
        {
            _fonts ??= _dwrite.GetSystemFontCollection(false);
            var fonts = collection ?? _fonts;
            if (fonts.FindFamilyName(family, out var index))
            {
                using var fontFamily = fonts.GetFontFamily(index);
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
            _bundled?.Dispose();
            _bundled = null;
            _bundledLoaded = false;
        }
    }

    /// <summary>One language's face: its measure, and its upright and italic formats at the measuring size.</summary>
    private sealed class Face : IBookFace, IDisposable
    {
        private readonly IDWriteFactory _dwrite;
        private readonly IDWriteTextFormat _upright;
        private readonly IDWriteTextFormat _italic;

        public Face(IDWriteFactory dwrite, string family, IDWriteFontCollection? collection, string locale, double ascent)
        {
            _dwrite = dwrite;
            Family = family;
            Ascent = ascent;
            _upright = dwrite.CreateTextFormat(family, collection, FontWeight.Normal, FontStyle.Normal, FontStretch.Normal, Size, locale);
            _italic = dwrite.CreateTextFormat(family, collection, FontWeight.Normal, FontStyle.Italic, FontStretch.Normal, Size, locale);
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
