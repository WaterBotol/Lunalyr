using System.Globalization;
using System.Text;

namespace Lunalyr.Core.Karaoke.Tunes;

/// <summary>Why a file isn't read as a chart.</summary>
public enum KaraokeChartFailure
{
    NotAChart,
    NoTiming,
    ChangesSpeed,
    NoNotes,
}

/// <summary>A file that isn't a chart Lunalyr can read.</summary>
public sealed class KaraokeChartException(KaraokeChartFailure failure) : Exception(KaraokeUltraStar.Describe(failure))
{
    public KaraokeChartFailure Failure { get; } = failure;
}

/// <summary>
/// Reads UltraStar .txt charts: <c>#TAG:value</c> lines, then notes as <c>: startBeat length pitch syllable</c> (pitch
/// 0 is C4), phrase breaks as <c>- beat</c>, and <c>E</c>. https://usdx.eu/format. Ported from the Mac's
/// KaraokeUltraStar (KaraokeTune.swift, 2388a67).
/// </summary>
public static class KaraokeUltraStar
{
    /// <summary>The largest file read: charts are tens of kilobytes.</summary>
    public const int MaximumBytes = 2_000_000;

    /// <summary>The longest beat count taken as real.</summary>
    private const double MaximumBeat = 10_000_000.0;

    public static string Describe(KaraokeChartFailure failure) => failure switch
    {
        KaraokeChartFailure.NotAChart => "isn’t an UltraStar chart",
        KaraokeChartFailure.NoTiming => "has no tempo (#BPM)",
        KaraokeChartFailure.ChangesSpeed => "changes tempo part-way, which Lunalyr can’t read",
        _ => "has no notes",
    };

    public static KaraokeTune Chart(ReadOnlySpan<byte> data) => Chart(Text(data));

    private static readonly UTF8Encoding StrictUtf8 = new(encoderShouldEmitUTF8Identifier: false, throwOnInvalidBytes: true);

    /// <summary>UTF-8 (with or without a mark) or UTF-16 with one, else the encoding old Windows charts are in (Windows-1252).</summary>
    public static string Text(ReadOnlySpan<byte> data)
    {
        if (data.StartsWith((ReadOnlySpan<byte>)[0xFF, 0xFE]))
        {
            return Encoding.Unicode.GetString(data[2..]);
        }
        if (data.StartsWith((ReadOnlySpan<byte>)[0xFE, 0xFF]))
        {
            return Encoding.BigEndianUnicode.GetString(data[2..]);
        }
        try
        {
            var utf8 = StrictUtf8.GetString(data);
            return utf8.StartsWith('﻿') ? utf8[1..] : utf8;
        }
        catch (DecoderFallbackException)
        {
            return Windows1252(data);
        }
    }

    /// <summary>Windows-1252: Latin-1 but for 0x80–0x9F (the five bytes it leaves undefined decode as their C1 controls).</summary>
    private static string Windows1252(ReadOnlySpan<byte> data)
    {
        ReadOnlySpan<ushort> high =
        [
            0x20AC, 0x0081, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021,
            0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0x008D, 0x017D, 0x008F,
            0x0090, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014,
            0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0x009D, 0x017E, 0x0178,
        ];
        var builder = new StringBuilder(data.Length);
        foreach (var b in data)
        {
            builder.Append(b is >= 0x80 and <= 0x9F ? (char)high[b - 0x80] : (char)b);
        }
        return builder.ToString();
    }

    private static readonly char[] Newlines = [(char)0x0A, (char)0x0B, (char)0x0C, (char)0x0D, (char)0x85, (char)0x2028, (char)0x2029];

    public static KaraokeTune Chart(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        var tags = new Dictionary<string, string>(StringComparer.Ordinal);
        var notes = new List<KaraokeTuneNote>();
        var phrases = new List<double>();
        var syllables = new List<double>();
        double beatSeconds = 0, gap = 0, offset = 0;
        bool relative = false, started = false, newPhrase = true;
        double Seconds(double beat) => gap + beat * beatSeconds;
        foreach (var raw in text.Split(Newlines))
        {
            var line = raw.TrimStart(' ', '\t');
            if (line.Length == 0)
            {
                continue;
            }
            var kind = line[0];
            if (kind == '#')
            {
                var colon = line.IndexOf(':', StringComparison.Ordinal);
                if (started || colon < 0)
                {
                    continue;
                }
                var name = line[1..colon].Trim(' ', '\t').ToUpperInvariant();
                tags[name] = line[(colon + 1)..].Trim(' ', '\t');
                continue;
            }
            if (!started)
            {
                if (!":*FRG-PB".Contains(kind, StringComparison.Ordinal))
                {
                    continue;
                }
                if (!tags.ContainsKey("TITLE") && !tags.ContainsKey("BPM"))
                {
                    throw new KaraokeChartException(KaraokeChartFailure.NotAChart);
                }
                if (Number(tags.GetValueOrDefault("BPM")) is not { } bpm || bpm <= 0 || bpm >= 100_000)
                {
                    throw new KaraokeChartException(KaraokeChartFailure.NoTiming);
                }
                // The chart's BPM counts quarters of its beats.
                beatSeconds = 60 / (bpm * 4);
                gap = (Number(tags.GetValueOrDefault("GAP")) ?? 0) / 1000;
                relative = tags.GetValueOrDefault("RELATIVE")?.ToUpperInvariant() == "YES";
                started = true;
            }
            var parts = Split(line.AsSpan(1));
            switch (kind)
            {
                case ':' or '*' or 'F' or 'R' or 'G':
                    if (parts.Count < 3 || Parse(parts[0]) is not { } start || Parse(parts[1]) is not { } length
                        || Parse(parts[2]) is not { } pitch
                        || !(Math.Abs(start) < MaximumBeat && length >= 0 && length < MaximumBeat && Math.Abs(pitch) < 100))
                    {
                        continue;
                    }
                    var from = Seconds(start + offset);
                    var to = Seconds(start + offset + length);
                    if (newPhrase)
                    {
                        phrases.Add(from);
                        newPhrase = false;
                    }
                    // "~" holds the syllable before it on another note.
                    if (!(parts.Count > 3 && parts[3].Trim(' ', '\t') == "~"))
                    {
                        syllables.Add(from);
                    }
                    if (kind is ':' or '*' && to > from)
                    {
                        notes.Add(new KaraokeTuneNote(from, to, 60 + pitch));
                    }
                    break;
                case '-':
                    newPhrase = true;
                    if (relative && (parts.Count > 1 ? Parse(parts[1]) : parts.Count > 0 ? Parse(parts[0]) : null) is { } shift
                        && Math.Abs(shift) < MaximumBeat)
                    {
                        offset += shift;
                    }
                    break;
                case 'P':
                    // A duet's other singer, from the top.
                    offset = 0;
                    newPhrase = true;
                    break;
                case 'B':
                    throw new KaraokeChartException(KaraokeChartFailure.ChangesSpeed);
            }
            if (kind == 'E')
            {
                break;
            }
        }
        if (!started)
        {
            throw new KaraokeChartException(KaraokeChartFailure.NotAChart);
        }
        if (notes.Count == 0)
        {
            throw new KaraokeChartException(KaraokeChartFailure.NoNotes);
        }
        return new KaraokeTune
        {
            Source = KaraokeTuneSource.Chart,
            Title = tags.GetValueOrDefault("TITLE") ?? "",
            Artist = tags.GetValueOrDefault("ARTIST") ?? "",
            Duration = null,
            Notes = [.. notes.OrderBy(n => n.Start)],
            Phrases = [.. phrases.Order()],
            Syllables = [.. syllables.Order()],
        };
    }

    /// <summary>
    /// Splits on spaces into at most three words and the rest, skipping empty words, as Swift's
    /// <c>split(separator: " ", maxSplits: 3)</c> does: the rest begins right after the space that ended the third.
    /// </summary>
    private static List<string> Split(ReadOnlySpan<char> text)
    {
        var parts = new List<string>(4);
        var at = 0;
        while (at < text.Length)
        {
            if (text[at] == ' ')
            {
                at++;
                continue;
            }
            if (parts.Count == 3)
            {
                break;
            }
            var end = at;
            while (end < text.Length && text[end] != ' ')
            {
                end++;
            }
            parts.Add(text[at..end].ToString());
            at = end + 1;
            if (parts.Count == 3)
            {
                break;
            }
        }
        if (parts.Count == 3 && at < text.Length)
        {
            parts.Add(text[at..].ToString());
        }
        return parts;
    }

    private static double? Parse(string text) =>
        double.TryParse(text, NumberStyles.Float, CultureInfo.InvariantCulture, out var value) ? value : null;

    /// <summary>Tags write decimals with a point or a comma.</summary>
    private static double? Number(string? text) =>
        text is not null && Parse(text.Replace(',', '.')) is { } value && double.IsFinite(value) ? value : null;
}
