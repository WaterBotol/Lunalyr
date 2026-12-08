using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Karaoke.Tunes;
using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Tests.Karaoke.Tunes;

/// <summary>The Mac tests' shared songs and helpers (KaraokeScoringTests.song, KaraokeTuneTests' Random, song and chart).</summary>
internal static class KaraokeTuneFixtures
{
    /// <summary>
    /// Eight word-timed lines: three short words then a held one (1.2 s), with a 6 s instrumental break after the
    /// fourth (the Mac's KaraokeScoringTests.song).
    /// </summary>
    public static readonly IReadOnlyList<LyricLine> Song = MakeSong();

    private static List<LyricLine> MakeSong()
    {
        var lines = new List<LyricLine>();
        var start = 2.0;
        for (var index = 0; index < 8; index++)
        {
            if (index == 4)
            {
                lines.Add(new LyricLine { Start = start, End = start + 6, Text = "", IsInstrumental = true });
                start += 6;
            }
            var words = new List<LyricWord>();
            var cursor = start;
            string[] texts = ["we", "sing", "the", "night"];
            for (var n = 0; n < texts.Length; n++)
            {
                var length = n == 3 ? 1.2 : 0.4;
                words.Add(new LyricWord(texts[n], cursor, cursor + length));
                cursor += length + 0.1;
            }
            lines.Add(new LyricLine { Start = start, End = cursor + 0.2, Text = "we sing the night", Words = words, WordTimed = true });
            start = cursor + 0.6;
        }
        return lines;
    }

    public struct Random(ulong state)
    {
        private ulong _state = state;

        public double Next(double low, double high)
        {
            unchecked
            {
                _state = _state * 6_364_136_223_846_793_005 + 1_442_695_040_888_963_407;
            }
            return low + (high - low) * (_state >> 33) / (double)(1UL << 31);
        }
    }

    /// <summary>A song of <paramref name="count"/> lines with irregular words, as lyrics.</summary>
    public static List<LyricLine> SongOf(ulong seed, int count = 30, bool wordTimed = true)
    {
        var random = new Random(seed);
        var time = random.Next(5, 20);
        var lines = new List<LyricLine>();
        for (var n = 0; n < count; n++)
        {
            var start = time;
            var words = new List<LyricWord>();
            var many = (int)random.Next(3, 9);
            for (var k = 0; k < many; k++)
            {
                var length = random.Next(0.15, 0.7);
                words.Add(new LyricWord("la", time, time + length));
                time += length + random.Next(0, 0.08);
            }
            var end = time;
            time += random.Next(0.2, 2.5);
            lines.Add(new LyricLine
            {
                Start = start, End = end, Text = string.Join(' ', words.Select(w => w.Text)), Words = words, WordTimed = wordTimed,
            });
        }
        return lines;
    }

    /// <summary>
    /// Someone's chart of <paramref name="lines"/>: <paramref name="late"/> s later, <paramref name="jitter"/> s off here
    /// and there, some words of two syllables, every <paramref name="joined"/>th phrase run on.
    /// </summary>
    public static KaraokeTune ChartOf(IReadOnlyList<LyricLine> lines, double late, double jitter, ulong seed = 5, int joined = 6)
    {
        var random = new Random(seed);
        var phrases = new List<double>();
        var syllables = new List<double>();
        var notes = new List<KaraokeTuneNote>();
        for (var n = 0; n < lines.Count; n++)
        {
            for (var k = 0; k < lines[n].Words.Count; k++)
            {
                var word = lines[n].Words[k];
                var start = word.Start + late + random.Next(-jitter, jitter);
                if (k == 0 && n % joined != joined - 1)
                {
                    phrases.Add(start);
                }
                syllables.Add(start);
                var middle = (start + word.End + late) / 2;
                if (random.Next(0, 1) < 0.35)
                {
                    syllables.Add(middle);
                }
                notes.Add(new KaraokeTuneNote(start, Math.Max(start + 0.05, word.End + late), 60 + k % 5));
            }
        }
        return new KaraokeTune
        {
            Source = KaraokeTuneSource.Chart, Title = "Song", Artist = "Singer", Duration = null, Notes = notes,
            Phrases = [.. phrases.Order()], Syllables = [.. syllables.Order()],
        };
    }

    /// <summary>Confident frames every 10 ms from <paramref name="from"/> to <paramref name="to"/>.</summary>
    public static List<KaraokeMelody.Frame> Frames(double from, double to, Func<double, double> midi)
    {
        var frames = new List<KaraokeMelody.Frame>();
        // Swift's stride(from:to:by:) counts its steps: from + k·0.01.
        for (var k = 0; from + k * 0.01 < to - 1e-9; k++)
        {
            var time = from + k * 0.01;
            frames.Add(new KaraokeMelody.Frame(time, midi(time), 1, true, -3));
        }
        return frames;
    }

    /// <summary>A temp folder that goes when disposed.</summary>
    public sealed class TempFolder : IDisposable
    {
        public string Path { get; } = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "KaraokeTuneTests-" + Guid.NewGuid().ToString("N"));

        public void Dispose()
        {
            try
            {
                Directory.Delete(Path, recursive: true);
            }
            catch (DirectoryNotFoundException)
            {
            }
        }
    }
}
