// Book's ink and highlighters (the Mac's BookLayout.swift: BookInk, BookHighlight and BookLook): Lunalyr's own code (git
// blame -w -M -C finds no line from the Verso import), ported as it is. Each word of a lyric is inked into its gap in the
// prose just ahead of being sung, a letter at a time, each word in its own way; as it is sung a highlighter swipes over
// it, a pastel of the wallpaper's colours. Pure functions of the page and the time.
// A duet's singers come in by line as BookVoice, mapped from each line's LyricLine.Part (BookHighlight.VoicesOf).

using Lunalyr.Core.Colour;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions.Book;

/// <summary>
/// The lyric is not on the page until its line comes: each word is inked into its gap in the prose just ahead of being
/// sung, a letter at a time, in a quick wave along the line. The pencilled translation and readings are written in the
/// same way.
/// </summary>
public static class BookInk
{
    /// <summary>How long a word takes to soak in, in seconds.</summary>
    public const double Soak = 0.7;

    /// <summary>
    /// 0...1: how far a word of the lyric has inked in at <paramref name="time"/>. The line starts a little before it is
    /// sung, a word after the word before; a word is always fully in by the time it is sung.
    /// </summary>
    public static double Progress(BookPage.Lyric lyric, BookPage.Place place, double time)
    {
        var from = Math.Min(lyric.Start - Soak - 0.05, place.Start - 0.4 + 0.07 * lyric.Index);
        return Math.Min(1, Math.Max(0, (time - from) / Soak));
    }

    /// <summary>Where a word's ink comes in from. Each word of a sung line takes its own (<see cref="FadeOf"/>), no two
    /// side by side the same.</summary>
    public enum Fade { FromLeft, FromRight, FromMiddle, FromEnds, Scattered, FromTop, FromBottom }

    /// <summary>Whether it comes in across the word's height, not letter by letter.</summary>
    public static bool Vertical(this Fade fade) => fade is Fade.FromTop or Fade.FromBottom;

    public static Fade FadeOf(int row, int index)
    {
        // Three steps on round seven: never the same as the word before.
        var all = Enum.GetValues<Fade>();
        return all[(Math.Abs(row) * 5 + index * 3) % all.Length];
    }

    /// <summary>
    /// 0...1: how far letter <paramref name="index"/> of <paramref name="count"/> has come in when its word is
    /// <paramref name="progress"/> of the way in: one after another in the order its fade gives, each fading up over a few
    /// letters' time. Across the height, every letter at once (the word's mask does the rest).
    /// </summary>
    public static double Letter(int index, int count, double progress, Fade fade = Fade.FromLeft)
    {
        if (fade.Vertical()) return Smooth(progress / 0.12);
        if (count <= 1) return Smooth(progress);
        // Each letter's own fade, as a share of the word's.
        var share = Math.Max(0.22, Math.Min(0.6, 2.4 / count));
        var along = (double)index / (count - 1);
        double order;
        switch (fade)
        {
            case Fade.FromRight: order = 1 - along; break;
            case Fade.FromMiddle: order = Math.Abs(along - 0.5) * 2; break;
            case Fade.FromEnds: order = 1 - Math.Abs(along - 0.5) * 2; break;
            case Fade.Scattered:
            {
                // A fixed shuffle of the letters.
                var ranks = Enumerable.Range(0, count).OrderBy(k => (k * 7919 + 13) % 101).ThenBy(k => k).ToList();
                var rank = ranks.IndexOf(index);
                order = (double)(rank < 0 ? index : rank) / (count - 1);
                break;
            }
            default: order = along; break;
        }
        return Smooth((progress - order * (1 - share)) / share);
    }

    /// <summary>How far down (from the top) or up (from the bottom) a word coming in across its height shows, as the stops
    /// of its mask.</summary>
    public static (double Solid, double Clear) Sweep(double progress)
    {
        const double soft = 0.35;
        var edge = progress * (1 + soft) - soft;
        return (Math.Max(0, edge), Math.Min(1, Math.Max(0, edge + soft)));
    }

    private static double Smooth(double x)
    {
        var t = double.IsNaN(x) ? 0 : Math.Min(1, Math.Max(0, x));
        return t * t * (3 - 2 * t);
    }
}

/// <summary>Who sings a duet's line (the Mac's <c>LyricsFetcher.Line.Part</c>).</summary>
public enum BookVoice { Main, Duet, Both }

/// <summary>The highlighter's swipe over a sung line, as a pure function of time.</summary>
public static class BookHighlight
{
    /// <summary>How far a stroke runs past the first and last letters, in ems.</summary>
    public const double Overhang = 0.14;
    /// <summary>A pause between words long enough that the pen lifts: the next stroke starts again a little back over the
    /// last, and the ink doubles where they overlap.</summary>
    public const double Lift = 0.45;
    public const double Restart = 0.16;

    /// <summary>How much of a word is swiped at <paramref name="time"/>: as Sung sweep fills a word, at an even pace from
    /// its start to its end.</summary>
    public static double Progress(double time, double start, double end) =>
        Math.Min(Math.Max((time - start) / Math.Max(end - start, 0.001), 0), 1);

    /// <summary>One pass of the pen along one line of type.</summary>
    /// <param name="From">Where it starts, in ems.</param>
    /// <param name="To">Where the pen is now.</param>
    /// <param name="Finished">Whether the pen has reached its end.</param>
    /// <param name="Seed">Seeds its uneven edges, so they never change from frame to frame.</param>
    public readonly record struct Stroke(int Row, int Line, double Baseline, double From, double To, bool Finished, long Seed,
                                         double Opacity = 1);

    /// <summary>How the strokes show.</summary>
    public enum Mode
    {
        /// <summary>Each line keeps its stroke, as a reader's highlighter would.</summary>
        Line,
        /// <summary>Only the word being sung, fading as the next begins (the verse as a paragraph).</summary>
        Word,
    }

    /// <summary>The strokes for <paramref name="row"/> at <paramref name="time"/>.</summary>
    public static List<Stroke> Strokes(BookPage page, int row, double time, Mode mode = Mode.Line)
    {
        var strokes = new List<Stroke>();
        if (page.PlaceOf(row) is not { } place || time < place.Start) return strokes;
        foreach (var number in place.Lines)
        {
            var line = page.Lines[number];
            // The lead's words: backing vocals are not swiped, and the pen lifts over them.
            var indices = new List<int>();
            for (var i = 0; i < line.Parts.Count; i++)
                if (line.Parts[i].Lyric is { } lyric && lyric.Row == row && !lyric.Backing) indices.Add(i);
            var parts = indices.Select(i => line.Parts[i]).ToList();
            if (parts.Count == 0) continue;
            if (mode == Mode.Word)
            {
                strokes.AddRange(WordStrokes(parts, row, number, line.Baseline, page, time));
                continue;
            }
            var from = parts[0].X - Overhang;
            var head = from;
            var segment = 0;
            for (var k = 0; k < parts.Count; k++)
            {
                var part = parts[k];
                if (part.Lyric is not { } lyric) continue;
                var p = Progress(time, lyric.Start, lyric.End);
                if (k > 0 && parts[k - 1].Lyric is { } before && (lyric.Start - before.End > Lift || indices[k] - indices[k - 1] > 1) && p > 0)
                {
                    // The pen lifted: finish the stroke so far and start again, back over the end of the first however
                    // wide the space.
                    var end = parts[k - 1].MaxX + Overhang * 0.5;
                    strokes.Add(new Stroke(row, number, line.Baseline, from, end, true, Seed(row, number, segment)));
                    segment++;
                    var skipped = indices[k] - indices[k - 1] > 1;
                    // Back over the end of the last stroke, unless it lifted over backing vocals, which stay clear.
                    from = part.X - Restart - (part.Spaced ? page.Space * 0.5 : 0);
                    if (!skipped) from = Math.Min(from, end - 0.12);
                    head = from;
                }
                if (!(p > 0)) break;
                var segStart = k == 0 || head > parts[k - 1].MaxX + 0.001 ? Math.Max(head, part.X - Overhang) : parts[k - 1].MaxX;
                var segEnd = part.MaxX + (k == parts.Count - 1 ? Overhang : 0);
                head = segStart + p * (segEnd - segStart);
                if (p < 1) break;
            }
            if (head > from + 0.001)
            {
                var done = parts[^1].Lyric is { } lastLyric && time >= lastLyric.End;
                strokes.Add(new Stroke(row, number, line.Baseline, from, head, done, Seed(row, number, segment)));
            }
        }
        return strokes;
    }

    /// <summary>The verse as a paragraph: a stroke on the word being sung, which fades once the next word starts.</summary>
    private static List<Stroke> WordStrokes(List<BookPage.Part> parts, int row, int line, double baseline, BookPage page, double time)
    {
        var strokes = new List<Stroke>();
        var all = page.Lines.SelectMany(l => l.Parts).Where(p => p.Lyric is not null).Select(p => p.Lyric!.Value)
                      .OrderBy(l => l.Start).ThenBy(l => l.Row).ThenBy(l => l.Index).ToList();
        foreach (var part in parts)
        {
            if (part.Lyric is not { } lyric || time < lyric.Start) continue;
            var nextIndex = all.FindIndex(l => l.Start > lyric.Start + 0.0001);
            var next = nextIndex >= 0 ? all[nextIndex].Start : lyric.End + 0.6;
            var release = Math.Max(lyric.End, next);
            var fade = 1 - Easing.Smoothstep((time - release) / 0.15);
            if (!(fade > 0.001)) continue;
            var p = Progress(time, lyric.Start, lyric.End);
            var from = part.X - Overhang;
            var to = from + p * (part.Width + 2 * Overhang);
            strokes.Add(new Stroke(row, line, baseline, from, to, p >= 1, Seed(row, line, lyric.Index), fade));
        }
        return strokes;
    }

    public static long Seed(int row, int line, int segment) => unchecked(row * 7919L + line * 131L + segment);

    /// <summary>The classic highlighter yellow, softened.</summary>
    public static OkLab Yellow { get; } = OkLab.FromLch(0.94, 0.135, 1.78);

    /// <summary>A reader's set of highlighters, softened: yellow, orange, pink, green, blue and lavender.</summary>
    public static IReadOnlyList<OkLab> Palette { get; } = new[]
    {
        Yellow,
        OkLab.FromLch(0.87, 0.12, 0.95),
        OkLab.FromLch(0.85, 0.1, 6.05),
        OkLab.FromLch(0.9, 0.12, 2.45),
        OkLab.FromLch(0.87, 0.085, 3.85),
        OkLab.FromLch(0.85, 0.085, 5.15),
    }.Select(Perceptual.Clipped).ToArray();

    /// <summary>How a line is marked: its colour, and how the pen went over it.</summary>
    public enum Kind
    {
        /// <summary>Over the whole height of the type.</summary>
        Band,
        /// <summary>Over the lower half, as a quick swipe catches it.</summary>
        Low,
        /// <summary>A pen line under the words.</summary>
        Underline,
    }

    /// <summary>How a line is marked.</summary>
    /// <param name="Colour">Which of the page's highlighters (<see cref="BookLook.Pastels"/>), by slot.</param>
    /// <param name="Double">Gone over twice, a little apart.</param>
    /// <param name="Voice">In a duet, who sings the line: each singer keeps a highlighter of their own, and a line they
    /// sing together is gone over in both.</param>
    public readonly record struct Mark(int Colour, Kind Kind = Kind.Band, bool Double = false, BookVoice? Voice = null);

    /// <summary>
    /// A duet's singers, by line of the song: only when the source names two (some lines <see cref="BookVoice.Duet"/>),
    /// else none. <paramref name="parts"/>: each line's part as its source names it (null: the main singer).
    /// </summary>
    public static Dictionary<int, BookVoice> Voices(IReadOnlyList<BookVoice?> parts)
    {
        var voices = new Dictionary<int, BookVoice>();
        if (!parts.Any(part => part == BookVoice.Duet)) return voices;
        for (var row = 0; row < parts.Count; row++) voices[row] = parts[row] ?? BookVoice.Main;
        return voices;
    }

    /// <summary>A duet's singers, by line of the song, from each line's <see cref="LyricLine.Part"/> (as <see cref="Voices"/>).</summary>
    public static Dictionary<int, BookVoice> VoicesOf(IReadOnlyList<LyricLine> song)
    {
        ArgumentNullException.ThrowIfNull(song);
        return Voices([.. song.Select(line => VoiceOf(line.Part))]);
    }

    /// <summary>A line's part as Book's voice (null when the source names no singer).</summary>
    public static BookVoice? VoiceOf(LyricPart? part) => part switch
    {
        LyricPart.Main => BookVoice.Main,
        LyricPart.Duet => BookVoice.Duet,
        LyricPart.Both => BookVoice.Both,
        _ => null,
    };

    /// <summary>The two highlighters a duet's singers take: the pair of the page's pastels furthest apart in colour, so the
    /// voices are told apart at a glance.</summary>
    public static (int First, int Second) Duet(IReadOnlyList<OkLab> pastels)
    {
        if (pastels.Count <= 1) return (0, 0);
        var best = (First: 0, Second: 1);
        var far = -1.0;
        for (var a = 0; a < pastels.Count; a++)
            for (var b = a + 1; b < pastels.Count; b++)
            {
                var (p, q) = (pastels[a], pastels[b]);
                var distance = p.Chroma * p.Chroma + q.Chroma * q.Chroma - 2 * p.Chroma * q.Chroma * Math.Cos(p.Hue - q.Hue)
                    + 4 * (p.L - q.L) * (p.L - q.L);
                if (distance > far) { far = distance; best = (a, b); }
            }
        return best;
    }

    /// <summary>The colour a mark is drawn in: the highlighter's own, or for a pen underline a darker ink of the same family.</summary>
    public static OkLab Ink(OkLab colour, Kind kind) =>
        kind == Kind.Underline ? Perceptual.Clipped(OkLab.FromLch(0.52, Math.Min(0.14, colour.Chroma * 1.3), colour.Hue)) : colour;

    /// <summary>
    /// Each sung line's mark: a highlighter from the set, the same for a line each time it comes back (a chorus keeps its
    /// colour), never the same as the line before; mostly a band, now and then a low swipe, a pen underline, or a band
    /// gone over twice.
    /// </summary>
    public static Dictionary<int, Mark> Marks(BookPage page, long seed, IReadOnlyDictionary<int, BookVoice> voices)
    {
        var marks = new Dictionary<int, Mark>();
        int? last = null;
        foreach (var place in page.Places)
        {
            // A duet: the colour says who sings, so every line is a band.
            if (voices.TryGetValue(place.Row, out var voice))
            {
                marks[place.Row] = new Mark(0, Kind.Band, voice == BookVoice.Both, voice);
                continue;
            }
            var text = string.Join(" ", place.Lines.SelectMany(n => page.Lines[n].Parts.Where(p => p.Lyric?.Row == place.Row).Select(p => p.Text)))
                .ToLowerInvariant();
            // FNV-1a: the same in every run.
            var hash = 0xcbf2_9ce4_8422_2325UL;
            foreach (var rune in text.EnumerateRunes()) hash = unchecked((hash ^ (ulong)rune.Value) * 0x100_0000_01b3UL);
            var random = new BookRandom(unchecked((long)hash + seed));
            var colour = random.Int(Slots);
            if (colour == last) colour = (colour + 1 + random.Int(Slots - 1)) % Slots;
            last = colour;
            var roll = random.Unit();
            var kind = roll < 0.62 ? Kind.Band : roll < 0.84 ? Kind.Low : Kind.Underline;
            marks[place.Row] = new Mark(colour, kind, kind == Kind.Band && random.Unit() < 0.25);
        }
        return marks;
    }

    /// <summary>The highlighter's colour: a pastel from the album's colour, or yellow when the cover has none to speak of.</summary>
    public static OkLab Colour(OkLab? album)
    {
        if (album is not { } colour || !(colour.Chroma > 0.035)) return Yellow;
        return Perceptual.Clipped(OkLab.FromLch(0.9, Math.Min(0.11, Math.Max(0.075, colour.Chroma)), colour.Hue));
    }

    /// <summary>How many highlighters a page has.</summary>
    public const int Slots = 6;

    /// <summary>
    /// The page's highlighters, as pastels of the wallpaper's colours: its most colourful hues, each softened to a
    /// highlighter, and where the cover has fewer than six, near neighbours of them (a little either side round the colour
    /// wheel). A grey cover gets the reader's set.
    /// </summary>
    /// <param name="wallpaper">The wallpaper's colours, gamma-encoded sRGB.</param>
    public static IReadOnlyList<OkLab> Pastels(IReadOnlyList<Double3> wallpaper)
    {
        var colours = wallpaper.Select(Perceptual.ToOkLab).Where(c => c.Chroma > 0.035)
                               .Select((c, i) => (c, i)).OrderByDescending(e => e.c.Chroma).ThenBy(e => e.i).Select(e => e.c).ToList();
        static double Apart(double a, double b)
        {
            var d = Math.Abs(a - b) % (2 * Math.PI);
            return Math.Min(d, 2 * Math.PI - d);
        }
        var hues = new List<(double Hue, double Chroma)>();
        foreach (var colour in colours)
        {
            if (!hues.All(h => Apart(h.Hue, colour.Hue) > 0.5)) continue;
            hues.Add((colour.Hue, colour.Chroma));
            if (hues.Count == Slots) break;
        }
        if (hues.Count == 0) return Palette;
        // Fill up with neighbours of the cover's own hues.
        var found = hues.ToList();
        var step = 1;
        while (hues.Count < Slots && step < 8)
        {
            foreach (var entry in found)
            {
                if (hues.Count >= Slots) break;
                foreach (var side in new[] { 1.0, -1.0 })
                {
                    if (hues.Count >= Slots) break;
                    var hue = entry.Hue + side * 0.55 * step;
                    if (hues.All(h => Apart(h.Hue, hue) > 0.4)) hues.Add((hue, entry.Chroma));
                }
            }
            step++;
        }
        while (hues.Count < Slots) hues.Add(hues[hues.Count % found.Count]);
        // Yellows and greens read lighter than blues and pinks at one lightness: lift those, so every pen looks equally bright.
        return hues.Select(entry =>
        {
            var warmth = (Math.Cos(entry.Hue - 1.6) + 1) / 2;
            return Perceptual.Clipped(OkLab.FromLch(0.85 + 0.06 * warmth, Math.Min(0.115, Math.Max(0.075, entry.Chroma * 0.9)), entry.Hue));
        }).ToArray();
    }
}

/// <summary>How the page looks.</summary>
public sealed record BookLook
{
    /// <summary>The page's highlighters (<see cref="BookHighlight.Pastels"/>): each line takes one by its mark's slot.</summary>
    public IReadOnlyList<OkLab> Pastels { get; init; } = BookHighlight.Palette;
    /// <summary>
    /// The depth of field, as a lens has it: the blur's radius grows with distance from the line in focus, by this many
    /// ems for each em away (further up the page), a little faster on the near side (<see cref="Near"/>), up to
    /// <see cref="Softest"/>. 0 keeps the whole page sharp.
    /// </summary>
    public double Softness { get; init; } = 0.03;
    public double Near { get; init; } = 1.3;
    public double Softest { get; init; } = 0.22;
    /// <summary>Around the line in focus, in ems, that stays perfectly sharp.</summary>
    public double FocusBand { get; init; } = 0.45;
    /// <summary>The page leans back from the camera, in degrees.</summary>
    public double Tilt { get; init; } = 12;
    /// <summary>How much the hand-held camera moves: 1 as it is, 0 held still.</summary>
    public double Shake { get; init; } = 1;
}
