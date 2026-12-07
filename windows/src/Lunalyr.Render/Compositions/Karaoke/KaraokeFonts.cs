// Karaoke's own faces on Windows (Core's KaraokeType; the Mac's KaraokeType.font): the bundled M PLUS Rounded 1c, loaded
// from the app's Fonts folder as a private DirectWrite collection (never installed), with each East Asian script's face
// set on its own runs in the song's order. Without the bundled files, Segoe UI Variable Display stands in. "My Lyric
// Font" (the panel's Font ›) sets karaoke in the lyric family instead (TextKit).

using Lunalyr.Core.Compositions;
using Vortice.DirectWrite;

namespace Lunalyr.Render.Compositions.Karaoke;

/// <summary>Lays out karaoke text in its own faces. One per surface; not thread-safe.</summary>
internal sealed class KaraokeFonts : IDisposable
{
    /// <summary>The bundled font files, in the app's <c>Fonts</c> folder (SIL OFL 1.1, the licence beside them).</summary>
    internal static readonly string[] BundledFiles = ["MPLUSRounded1c-ExtraBold.ttf", "MPLUSRounded1c-Bold.ttf"];

    private readonly IDWriteFactory _dwrite;
    private readonly IDWriteFontCollection _system;
    private readonly IDWriteFontCollection? _bundled;
    private readonly Dictionary<(string Family, int Weight, float Size, string Locale), IDWriteTextFormat> _formats = [];

    public KaraokeFonts(IDWriteFactory dwrite, string? folder = null)
    {
        _dwrite = dwrite;
        _system = dwrite.GetSystemFontCollection(false);
        _bundled = LoadBundled(dwrite, folder ?? Path.Combine(AppContext.BaseDirectory, "Fonts"));
    }

    /// <summary>Whether the bundled rounded family loaded (otherwise its stand-in sets the text).</summary>
    public bool Bundled => _bundled is not null;

    private static IDWriteFontCollection? LoadBundled(IDWriteFactory dwrite, string folder)
    {
        try
        {
            var files = BundledFiles.Select(name => Path.Combine(folder, name)).Where(File.Exists).ToList();
            if (files.Count == 0) return null;
            using var factory = dwrite.QueryInterfaceOrNull<IDWriteFactory5>();
            if (factory is null) return null;
            using var builder = factory.CreateFontSetBuilder();
            using var builder2 = builder.QueryInterfaceOrNull<IDWriteFontSetBuilder2>();
            if (builder2 is null) return null;
            foreach (var file in files) builder2.AddFontFile(file);
            using var set = builder2.CreateFontSet();
            var collection = factory.CreateFontCollectionFromFontSet(set);
            return collection.FindFamilyName(KaraokeType.RoundedFamily, out _) ? collection : Dispose(collection);
        }
        catch (Exception ex) when (ex is SharpGen.Runtime.SharpGenException or IOException or UnauthorizedAccessException)
        {
            return null;
        }

        static IDWriteFontCollection? Dispose(IDWriteFontCollection collection)
        {
            collection.Dispose();
            return null;
        }
    }

    /// <summary>
    /// <paramref name="text"/> laid out on one line in <paramref name="role"/>'s face for a song in <paramref name="script"/>,
    /// at <paramref name="size"/>, with karaoke's tracking. The caller disposes it.
    /// </summary>
    public IDWriteTextLayout Layout(string text, KaraokeType.Role role, KaraokeType.Script script, float size, string locale, bool rightToLeft)
    {
        var face = KaraokeType.FaceFor(role, script, Bundled);
        var format = Format(face.Family, face.Weight, size, locale);
        var layout = _dwrite.CreateTextLayout(text, format, 100_000, 100_000);
        layout.ReadingDirection = rightToLeft ? ReadingDirection.RightToLeft : ReadingDirection.LeftToRight;
        CascadeRuns(layout, text, face);
        if (layout.QueryInterfaceOrNull<IDWriteTextLayout1>() is { } spaced)
        {
            using (spaced)
            {
                var tracking = (float)(size * KaraokeType.Tracking);
                spaced.SetCharacterSpacing(0, tracking, 0, new TextRange(0, (uint)text.Length));
            }
        }
        layout.MaxWidth = MathF.Ceiling(layout.Metrics.WidthIncludingTrailingWhitespace + 1);
        layout.MaxHeight = MathF.Ceiling(layout.Metrics.Height + 1);
        return layout;
    }

    /// <summary>
    /// The East Asian runs set in their face: Hangul in the cascade's Korean face, Han outside a Japanese song in its
    /// Chinese face (or the rounded face for a Japanese song, whose kana it sets too). The rest stays in the main face,
    /// with DirectWrite's own fallback for anything it lacks.
    /// </summary>
    private void CascadeRuns(IDWriteTextLayout layout, string text, KaraokeType.Face face)
    {
        var japanese = face.Cascade.FirstOrDefault(f => f is KaraokeType.RoundedFamily or KaraokeType.FallbackJapanese) ?? face.Family;
        var han = face.Cascade[0] is KaraokeType.SimplifiedChinese or KaraokeType.TraditionalChinese ? face.Cascade[0] : japanese;
        var i = 0;
        while (i < text.Length)
        {
            var family = FamilyFor(text, i, han, japanese, out var length);
            if (family is not null && family != face.Family)
            {
                var range = new TextRange((uint)i, (uint)length);
                layout.SetFontFamilyName(family, range);
                layout.SetFontCollection(family == KaraokeType.RoundedFamily && _bundled is not null ? _bundled : _system, range);
            }
            i += length;
        }
    }

    /// <summary>The family for the run starting at <paramref name="index"/> (null: the main face), and its length.</summary>
    private static string? FamilyFor(string text, int index, string han, string japanese, out int length)
    {
        string? Of(int i, out int step)
        {
            var rune = System.Text.Rune.GetRuneAt(text, i);
            step = rune.Utf16SequenceLength;
            var v = rune.Value;
            if (v is >= 0xAC00 and <= 0xD7AF or >= 0x1100 and <= 0x11FF or >= 0x3130 and <= 0x318F) return KaraokeType.Korean;
            if (v is >= 0x3040 and <= 0x30FF or >= 0x31F0 and <= 0x31FF or >= 0xFF66 and <= 0xFF9F) return japanese;
            if (v is >= 0x3400 and <= 0x9FFF or >= 0xF900 and <= 0xFAFF or >= 0x20000 and <= 0x323AF) return han;
            return null;
        }
        var family = Of(index, out var first);
        length = first;
        while (index + length < text.Length)
        {
            if (char.IsLowSurrogate(text[index + length])) { length++; continue; }
            if (Of(index + length, out var step) != family) break;
            length += step;
        }
        return family;
    }

    private IDWriteTextFormat Format(string family, int weight, float size, string locale)
    {
        size = MathF.Max(1, MathF.Round(size * 4) / 4);
        var key = (family, weight, size, locale);
        if (_formats.TryGetValue(key, out var found)) return found;
        if (_formats.Count > 64)
        {
            foreach (var format in _formats.Values) format.Dispose();
            _formats.Clear();
        }
        var collection = family == KaraokeType.RoundedFamily ? _bundled : null;
        var made = _dwrite.CreateTextFormat(family, collection, (FontWeight)weight, FontStyle.Normal, FontStretch.Normal, size, locale);
        made.WordWrapping = WordWrapping.NoWrap;
        _formats[key] = made;
        return made;
    }

    public void Dispose()
    {
        foreach (var format in _formats.Values) format.Dispose();
        _formats.Clear();
        _bundled?.Dispose();
        _system.Dispose();
    }
}
