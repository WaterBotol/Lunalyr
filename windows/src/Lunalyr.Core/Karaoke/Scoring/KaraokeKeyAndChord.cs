// A key and a triad, as Key fit hears them in the song (the Mac's KaraokeKey and KaraokeChord, KaraokeHarmony.swift,
// 310ef90; Test Builds 180–191, Lunalyr's own lines).

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>A key: its tonic (pitch class, 0 = C) and mode.</summary>
public readonly record struct KaraokeKey(int Tonic, bool Minor)
{
    public static IReadOnlyList<string> Names { get; } = ["C", "C#", "D", "Eb", "E", "F", "F#", "G", "Ab", "A", "Bb", "B"];

    /// <summary>The 24 keys: the majors from C, then the minors from C.</summary>
    public static IReadOnlyList<KaraokeKey> All { get; } = [.. Enumerable.Range(0, 24).Select(i => new KaraokeKey(i % 12, i >= 12))];

    /// <summary>"A minor".</summary>
    public string Name => Names[Tonic] + (Minor ? " minor" : " major");

    /// <summary>The scale's pitch classes: major, or natural minor (the raised 7th comes in as a tone of the V chord).</summary>
    public IReadOnlySet<int> Scale
    {
        get
        {
            int[] steps = Minor ? [0, 2, 3, 5, 7, 8, 10] : [0, 2, 4, 5, 7, 9, 11];
            var scale = new HashSet<int>();
            foreach (var step in steps) scale.Add((step + Tonic) % 12);
            return scale;
        }
    }
}

/// <summary>A major or minor triad.</summary>
public readonly record struct KaraokeChord(int Root, bool Minor)
{
    /// <summary>The 24 triads: the majors from C, then the minors from C.</summary>
    public static IReadOnlyList<KaraokeChord> All { get; } = [.. Enumerable.Range(0, 24).Select(i => new KaraokeChord(i % 12, i >= 12))];

    /// <summary>"Am".</summary>
    public string Name => KaraokeKey.Names[Root] + (Minor ? "m" : "");

    /// <summary>Root, third and fifth.</summary>
    public IReadOnlySet<int> Tones => new HashSet<int> { Root, (Root + (Minor ? 3 : 4)) % 12, (Root + 7) % 12 };

    /// <summary>Whether <paramref name="pitchClass"/> is one of its tones (no allocation).</summary>
    public bool Contains(int pitchClass) =>
        pitchClass == Root || pitchClass == (Root + (Minor ? 3 : 4)) % 12 || pitchClass == (Root + 7) % 12;
}

/// <summary>A point of the song's own melody as heard, for the live strip (song seconds, fractional MIDI, confidence 0–1).</summary>
public readonly record struct KaraokeReferencePoint(double Time, double Midi, double Confidence);
