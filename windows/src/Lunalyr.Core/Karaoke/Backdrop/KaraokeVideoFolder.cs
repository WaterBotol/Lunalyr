// Karaoke mode's "My Videos" background, the folder side, ported from the Mac's KaraokeVideoFolder (KaraokeVideoLoop.swift,
// ccc0e20; Lunalyr's own lines): the owner's own folder of clips, played one after another in a shuffled order, round and
// round, always muted (the song comes from the music app). Nothing is shipped or fetched: the owner supplies the files.
// Which files play and in what order is pure, so tests exercise it without a player; the player is the render layer
// (Lunalyr.Render's KaraokeVideosLayer).

namespace Lunalyr.Core.Karaoke.Backdrop;

public static class KaraokeVideoFolder
{
    /// <summary>The file types played (the Mac's: the ones AVFoundation plays everywhere; Media Foundation plays them too), lowercased.</summary>
    public static IReadOnlySet<string> Extensions { get; } = new HashSet<string>(StringComparer.Ordinal) { "mp4", "mov", "m4v" };

    /// <summary>
    /// The videos directly in <paramref name="folder"/> (not in folders inside it), hidden files skipped, sorted by name as
    /// the Mac's Finder (and Windows' Explorer) sort them: numbers by value, letters without case. Empty when the folder is
    /// missing or unreadable.
    /// </summary>
    public static IReadOnlyList<string> Videos(string? folder)
    {
        if (string.IsNullOrWhiteSpace(folder)) return [];
        try
        {
            var found = new List<string>();
            foreach (var path in Directory.EnumerateFiles(folder))
            {
                var name = Path.GetFileName(path);
                if (name.StartsWith('.')) continue;
                var extension = Path.GetExtension(name).TrimStart('.').ToLowerInvariant();
                if (!Extensions.Contains(extension)) continue;
                var attributes = File.GetAttributes(path);
                if ((attributes & (FileAttributes.Hidden | FileAttributes.Directory)) != 0) continue;
                found.Add(path);
            }
            found.Sort((a, b) => NaturalCompare(Path.GetFileName(a), Path.GetFileName(b)));
            return found;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException
            or System.Security.SecurityException)
        {
            return [];
        }
    }

    /// <summary>Whether <paramref name="folder"/> has anything to play. When it has not, the background shows the scene instead.</summary>
    public static bool IsUsable(string? folder) => Videos(folder).Count > 0;

    /// <summary>
    /// One pass through <paramref name="videos"/> in a shuffled order. With more than one, the pass never starts with
    /// <paramref name="last"/> (the video just played), so the seam between passes never repeats a clip.
    /// </summary>
    public static IReadOnlyList<string> Order(IReadOnlyList<string> videos, string? last, Random random)
    {
        var pass = videos.ToArray();
        random.Shuffle(pass);
        if (pass.Length > 1 && last is not null && pass[0] == last)
        {
            var other = random.Next(1, pass.Length);
            (pass[0], pass[other]) = (pass[other], pass[0]);
        }
        return pass;
    }

    /// <summary>Names compared as Finder's "localizedStandardCompare": runs of digits by value, the rest without case.</summary>
    public static int NaturalCompare(string a, string b)
    {
        int i = 0, j = 0;
        while (i < a.Length && j < b.Length)
        {
            if (char.IsAsciiDigit(a[i]) && char.IsAsciiDigit(b[j]))
            {
                int si = i, sj = j;
                while (i < a.Length && char.IsAsciiDigit(a[i])) i++;
                while (j < b.Length && char.IsAsciiDigit(b[j])) j++;
                var x = a[si..i].TrimStart('0');
                var y = b[sj..j].TrimStart('0');
                if (x.Length != y.Length) return x.Length.CompareTo(y.Length);
                var digits = string.CompareOrdinal(x, y);
                if (digits != 0) return digits;
                continue;
            }
            var c = string.Compare(a, i, b, j, 1, StringComparison.OrdinalIgnoreCase);
            if (c != 0) return c;
            i++;
            j++;
        }
        var rest = (a.Length - i).CompareTo(b.Length - j);
        return rest != 0 ? rest : string.CompareOrdinal(a, b);
    }
}
