// Duet parts from a source's singer marks. Ported from the Mac's Sources/Lyrics/LyricParts.swift (cd3d983, Lunalyr's
// own code, translated faithfully) and LyricsFetcher.Line.part.
//
// Apple's TTML marks each line's singer with `ttm:agent` ("v1", "v2"), declaring each agent in the head as a person or a
// group (the group is a line both or all sing). Lyrics+ relays the same marks as each entry's `element.singer`, with the
// agents' types in its metadata. These become LyricLine.Part: the first person is the main part, any other person the
// duet part, a group both. A song whose marks name one singer only has no parts.
//
// LyricPart and LyricLine.Part live in LyricLine.Part.cs, kept byte for byte as Karaoke's package (WP1) added it, so the
// two branches merge cleanly. Its header predates this file: the TTML and Lyrics+ parsers now set Part, and LyricLine's
// Equals and the saved lyrics carry it (null when the source names no singers or only one, and in older saved lyrics).

namespace Lunalyr.Core.Lyrics;

public static class LyricParts
{
    /// <summary>A declared agent: its id ("v1") and type ("person", "group", "character", "other"), when given.</summary>
    public readonly record struct Agent(string Id, string? Type);

    /// <summary>The part's saved name (the Mac's raw value): "main", "duet" or "both".</summary>
    public static string RawValue(this LyricPart part) => part switch
    {
        LyricPart.Main => "main",
        LyricPart.Duet => "duet",
        _ => "both",
    };

    /// <summary>A saved part name as a part; null for none or one this version doesn't know.</summary>
    public static LyricPart? FromRawValue(string? raw) => raw switch
    {
        "main" => LyricPart.Main,
        "duet" => LyricPart.Duet,
        "both" => LyricPart.Both,
        _ => null,
    };

    /// <summary>
    /// Each line's part, from its agent id (null for none) and the agents the source declared, in their order. Null
    /// throughout when the lines name fewer than two parts.
    /// </summary>
    public static IReadOnlyList<LyricPart?> Parts(IReadOnlyList<string?> agents, IReadOnlyList<Agent> declared)
    {
        var types = new Dictionary<string, string>(StringComparer.Ordinal);
        foreach (var agent in declared) types.TryAdd(agent.Id, agent.Type?.ToLowerInvariant() ?? "");
        var sung = new HashSet<string>(StringComparer.Ordinal);
        foreach (var id in agents) if (id is not null) sung.Add(id);
        bool IsGroup(string id)
        {
            if (types.TryGetValue(id, out var type) && type.Length > 0) return type == "group";
            // Undeclared: Apple numbers its group agent from 1000 ("v1000").
            if (!id.StartsWith('v') || !int.TryParse(id.AsSpan(1), System.Globalization.NumberStyles.None,
                    System.Globalization.CultureInfo.InvariantCulture, out var number)) return false;
            return number is >= 1000 and < 2000;
        }
        // People in their declared order, then any undeclared in the order they first sing.
        var people = declared.Select(agent => agent.Id).Where(id => sung.Contains(id) && !IsGroup(id)).ToList();
        foreach (var id in agents)
        {
            if (id is not null && !IsGroup(id) && !people.Contains(id)) people.Add(id);
        }
        var main = people.Count > 0 ? people[0] : null;
        var parts = agents.Select(id => id is null ? (LyricPart?)null : IsGroup(id) ? LyricPart.Both : id == main ? LyricPart.Main : LyricPart.Duet)
            .ToList();
        return parts.Where(part => part is not null).Distinct().Count() >= 2 ? parts : agents.Select(_ => (LyricPart?)null).ToList();
    }

    /// <summary>Whether any of <paramref name="lines"/> is marked as another part than the main one.</summary>
    public static bool HasParts(IEnumerable<LyricLine> lines) => lines.Any(line => line.Part is LyricPart.Duet or LyricPart.Both);

    /// <summary>
    /// Agent ids in their natural order, digits compared as numbers ("v2" before "v10" before "v1000"), as the Mac sorts
    /// the agents Lyrics+ lists (<c>localizedStandardCompare</c>).
    /// </summary>
    public static int NaturalCompare(string? a, string? b)
    {
        if (ReferenceEquals(a, b)) return 0;
        if (a is null) return -1;
        if (b is null) return 1;
        int i = 0, j = 0;
        while (i < a.Length && j < b.Length)
        {
            if (char.IsAsciiDigit(a[i]) && char.IsAsciiDigit(b[j]))
            {
                int startA = i, startB = j;
                while (i < a.Length && char.IsAsciiDigit(a[i])) i++;
                while (j < b.Length && char.IsAsciiDigit(b[j])) j++;
                var digitsA = a.AsSpan(startA, i - startA).TrimStart('0');
                var digitsB = b.AsSpan(startB, j - startB).TrimStart('0');
                if (digitsA.Length != digitsB.Length) return digitsA.Length.CompareTo(digitsB.Length);
                var byDigits = digitsA.SequenceCompareTo(digitsB);
                if (byDigits != 0) return Math.Sign(byDigits);
                continue;
            }
            var byChar = string.Compare(a, i, b, j, 1, StringComparison.OrdinalIgnoreCase);
            if (byChar != 0) return Math.Sign(byChar);
            i++;
            j++;
        }
        var remaining = (a.Length - i).CompareTo(b.Length - j);
        return remaining != 0 ? remaining : string.CompareOrdinal(a, b);
    }
}
