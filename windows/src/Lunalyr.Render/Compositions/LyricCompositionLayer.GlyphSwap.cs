// Accented letters a pixel face lacks, written plainly (the Mac's LyricLayer.plainLetters over LyricGlyphSwap, f90d10d,
// Lunalyr's own lines): the stage's lyrics, readings, translations, plain lines and the song's title, artist and album.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Render.Scene;

namespace Lunalyr.Render.Compositions;

internal abstract partial class LyricCompositionLayer
{
    private LyricGlyphSwap? _swap;
    private SceneSnapshot? _swapSource;
    private SceneSnapshot? _swapped;
    private (LyricResult Source, LyricResult Swapped)? _swappedLyrics;
    private (IReadOnlyDictionary<int, string> Source, IReadOnlyDictionary<int, string> Swapped)? _swappedReadings;
    private (IReadOnlyDictionary<int, IReadOnlyList<LyricWord>> Source, IReadOnlyDictionary<int, IReadOnlyList<LyricWord>> Swapped)? _swappedWordReadings;

    /// <summary>
    /// <paramref name="scene"/> with each accented letter the lyric face lacks written as its plain form, worked out once
    /// per scene and face; the scene itself for a face with accents. The lyrics and readings
    /// keep their swapped objects while they stay the same, so a palette change does not set every line again.
    /// </summary>
    private SceneSnapshot PlainLetters(SceneSnapshot scene)
    {
        if (Kit?.GlyphSwap(scene.Style.FontFamily) is not { } swap) return scene;
        if (!ReferenceEquals(swap, _swap))
        {
            _swap = swap;
            _swapSource = _swapped = null;
            _swappedLyrics = null;
            _swappedReadings = null;
            _swappedWordReadings = null;
        }
        if (ReferenceEquals(scene, _swapSource) && _swapped is not null) return _swapped;
        _swapSource = scene;
        _swapped = scene with
        {
            Lyrics = scene.Lyrics is { } lyrics ? SwappedLyrics(swap, lyrics) : null,
            Readings = SwappedReadings(swap, scene.Readings),
            WordReadings = SwappedWordReadings(swap, scene.WordReadings),
            Title = scene.Title is { } title ? swap.Text(title) : null,
            Artist = scene.Artist is { } artist ? swap.Text(artist) : null,
            Album = scene.Album is { } album ? swap.Text(album) : null,
            TitleReading = scene.TitleReading is { } reading ? swap.Text(reading) : null,
        };
        return _swapped;
    }

    private LyricResult SwappedLyrics(LyricGlyphSwap swap, LyricResult lyrics)
    {
        if (_swappedLyrics is { } known && ReferenceEquals(known.Source, lyrics)) return known.Swapped;
        LyricResult swapped = lyrics switch
        {
            LyricResult.Synced synced => synced with { Lines = synced.Lines.Select(swap.Line).ToArray() },
            LyricResult.Plain plain => plain with { Lines = plain.Lines.Select(swap.Text).ToArray() },
            _ => lyrics,
        };
        _swappedLyrics = (lyrics, swapped);
        return swapped;
    }

    private IReadOnlyDictionary<int, string> SwappedReadings(LyricGlyphSwap swap, IReadOnlyDictionary<int, string> readings)
    {
        if (readings.Count == 0) return readings;
        if (_swappedReadings is { } known && ReferenceEquals(known.Source, readings)) return known.Swapped;
        var swapped = readings.ToDictionary(pair => pair.Key, pair => swap.Text(pair.Value));
        _swappedReadings = (readings, swapped);
        return swapped;
    }

    private IReadOnlyDictionary<int, IReadOnlyList<LyricWord>> SwappedWordReadings(
        LyricGlyphSwap swap, IReadOnlyDictionary<int, IReadOnlyList<LyricWord>> readings)
    {
        if (readings.Count == 0) return readings;
        if (_swappedWordReadings is { } known && ReferenceEquals(known.Source, readings)) return known.Swapped;
        var swapped = readings.ToDictionary(pair => pair.Key, pair => swap.Words(pair.Value));
        _swappedWordReadings = (readings, swapped);
        return swapped;
    }
}
