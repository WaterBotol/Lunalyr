using System.Text.RegularExpressions;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests;

/// <summary>
/// Settings, row by row, against the Mac's: every (page, section, label, kind, More options or not, caption, button) of
/// the Mac's pages at port/mac-tb203, checked in as Fixtures/Settings/mac-settings-rows.tsv, compared with
/// <see cref="SettingsRows"/>, which the Windows pages build their rows from. Each deliberate difference is listed below
/// with its reason; an entry that no longer matches anything fails, so the lists stay true.
/// </summary>
public sealed partial class SettingsRowsTests
{
    private sealed record MacRow(string Page, string Section, string Label, string Kind, bool More, string? Caption, string? Button)
    {
        public string Key => $"{Page}|{Section}|{Label}";
    }

    private static string Key(SettingsRow row) => $"{row.Page}|{row.Section}|{row.Label}";

    // ---- Deliberate departures ----

    /// <summary>The Mac's rows Windows doesn't have, and why.</summary>
    private static readonly Dictionary<string, string> MacOnly = new()
    {
        // Windows cut the Floating style's Small / Medium / Large buttons (15 Nov 2026): Text size sets the same value.
        ["Text|Size and place|Size"] = "Floating size presets: Windows has Text size, which sets the same value.",
        // Features not yet ported (the owner's list).
        ["Text|Typeface|Font variety"] = "Font variety is not ported yet: Windows has its three settings as rows (Randomise, Mix in a second typeface, How much).",
        ["Text|Typeface|Google Fonts family"] = "Google Fonts is not ported.",
        ["Text|Typeface|Any family"] = "Google Fonts is not ported.",
        ["Animation|Text messages|Picture cards"] = "The Text messages layout and its section are not ported.",
        ["General|Shortcuts|Use global shortcuts"] = "Shortcuts are not ported.",
        ["General|Shortcuts|Keys"] = "Shortcuts are not ported.",
        ["General|Shortcuts|Global shortcuts"] = "Shortcuts are not ported.",
        ["General|App|Window style"] = "Window style is not ported yet; Windows has App theme in its place.",
        ["Discord & sharing|Listen along|Let friends listen along"] = "Listen along is not ported.",
        ["Discord & sharing|Listen along|Relay"] = "Listen along is not ported.",
        // macOS-only rows.
        ["Text|Readability|Shade under the menu bar"] = "macOS's menu bar; Windows has none.",
        ["General|On screen|Hide the menu bar when no windows are open"] = "macOS's menu bar; Windows has none.",
        ["Performance|Power|Follow macOS Low Power Mode"] = "Windows has Lighter wallpaper (Low power visuals and Follow energy saver as one menu) in its place.",
        ["Romanisation & translation|Translation|Translate lyrics on this Mac"] = "Apple Translation; Windows has no on-device translator.",
        ["Romanisation & translation|Translation|Translate into"] = "Apple Translation; Windows has no on-device translator.",
        // Not named by the owner: open questions in the report.
        ["General|Music players|Follow web players in browsers"] = "Open question: Windows follows every media session Windows shares, browsers included, so there is no switch.",
        ["General|Music players|Follow AirPlay and other apps"] = "Open question: Windows follows every media session Windows shares; Receive AirPlay is its own receiver.",
        ["General|Music players|Player access"] = "Open question: macOS Automation permissions; Windows needs none.",
        ["General|Music players|Look ahead in the queue"] = "Open question: Windows can't read a player's queue.",
        ["Wallpaper|Visualiser|Wavefield preset"] = "Open question: the Wavefield web scenes are not on Windows.",
        ["Wallpaper|Visualiser|Projection"] = "Open question: the Wavefield web scenes are not on Windows.",
        ["Wallpaper|Visualiser|Heavy scenes on main display only"] = "Open question: the heavy web scenes are not on Windows.",
        ["Wallpaper|Music video|Show the video on"] = "Open question: a YouTube video plays on the main display only on Windows.",
        ["Wallpaper|Music response|Capture method"] = "Open question: Windows has one capture method (WASAPI loopback).",
        ["Performance|Troubleshooting|System audio for the visualisers: its levels, fixes and a report for bug reports."] =
            "Open question: Windows' audio levels and setup stay with Music response on Wallpaper.",
        ["Performance|Troubleshooting|Audio diagnostics"] = "Open question: Windows' audio levels and setup stay with Music response on Wallpaper.",
        ["Wallpaper|Monitor|Copy to All Monitors…"] = "The Mac's monitor bar sits on its picture; Windows has no picture canvas, so Copy to All Monitors… and Same on every monitor share the Every monitor row.",
        ["Wallpaper|Monitor|Same on every monitor"] = "As Copy to All Monitors….",
        ["Timing & sources|Find lyrics|Song title"] = "Windows' Find lyrics form is one row (Search for other lyrics) holding the title, artist, Search and Use playing song.",
        ["Timing & sources|Find lyrics|Artist"] = "As Song title.",
        ["Timing & sources|Find lyrics|Search"] = "As Song title.",
        ["Timing & sources|Find lyrics|Use playing song"] = "As Song title.",
    };

    /// <summary>Windows' rows the Mac doesn't have, and why.</summary>
    private static readonly Dictionary<string, string> WindowsOnly = new()
    {
        ["General|Music players|Receive AirPlay"] = "Windows' own AirPlay receiver (the owner's list).",
        ["General|On screen|Follow Windows’ Animation effects"] = "Windows only (the owner's list): Windows' Animation effects govern every animation.",
        ["General|App|App theme"] = "Window style is not ported yet (the owner's list).",
        ["Performance|Power|Lighter wallpaper"] = "Windows' stand-in for Follow macOS Low Power Mode (the owner's list).",
        ["Performance|Troubleshooting|Simpler drawing (if it flickers)"] = "Windows only (the owner's list): a simpler renderer for drivers that flicker.",
        ["Animation|Word entrances|Constellation spread"] = "Constellation is still a Windows layout (the owner's list).",
        ["Animation|Word entrances|Constellation links"] = "Constellation is still a Windows layout (the owner's list).",
        ["Text|Typeface|Randomise lyric fonts"] = "Font variety is not ported yet: its settings as rows.",
        ["Text|Typeface|Mix in a second typeface"] = "Font variety is not ported yet: its settings as rows.",
        ["Text|Typeface|How much"] = "Font variety is not ported yet: its settings as rows.",
        ["Text|Style|Use remembered styles"] = "Remembered styles' one menu is not ported: its switch as a row.",
        ["Wallpaper|Monitor|Every monitor"] = "Copy to All Monitors… and Same on every monitor in one row (see the Mac's).",
        ["Timing & sources|Find lyrics|Search for other lyrics"] = "The Find lyrics form in one row (see the Mac's Song title).",
        // Not named by the owner: open questions in the report.
        ["Discord & sharing|Discord|Show the current lyric"] = "Open question: the Mac folds the lyric into Status shows' choices.",
        ["Performance|Troubleshooting|Copy diagnostics"] = "Open question: Windows' graphics and display report (tester feedback on 0.9.0).",
        ["Wallpaper|Music video|Search YouTube with"] = "Open question: Windows can search YouTube with your own API key.",
        ["Wallpaper|Music video|YouTube Data API key"] = "Open question: Windows can search YouTube with your own API key.",
        ["Wallpaper|Music video|Video file"] = "Open question: Windows plays a music video file from this PC (the Mac reads Music's library).",
        ["Wallpaper|Music response|Audio setup and diagnostics"] = "Open question: the Mac moved these to Performance › Troubleshooting.",
    };

    /// <summary>Rows Windows names differently: the Mac's key, Windows' label, and why.</summary>
    private static readonly Dictionary<string, (string Label, string Why)> Renamed = new()
    {
        ["General|On screen|Show the current line in the menu bar"] = (ExtrasCopy.TrayTitle, "The tray, where the Mac has the menu bar (the owner's list)."),
        ["General|App|Music access, a look and the menu bar"] = ("Music players, a look and the tray", "The tray (the owner's list)."),
        ["Romanisation & translation|Translation|From the lyric source, or translated on this Mac."] =
            ("From the lyric source.", "Windows has no on-device translator."),
        ["Wallpaper|Your wallpaper|Only lyrics are drawn over your desktop. Keep using your current macOS wallpaper or wallpaper app; Lunalyr leaves it in place."] =
            (SettingsCopy.YourWallpaper, "Windows, where the Mac says macOS (the owner's list: this PC)."),
    };

    /// <summary>Rows whose kind, More options or caption differ on purpose: key (Windows' label), what, and why.</summary>
    private static readonly Dictionary<string, string> Differs = new()
    {
        ["Text|Picture|Layout|kind"] = "Layout-picker groups (tiles) are not ported: a menu (the owner's list).",
        ["Text|Typeface|Typeface|kind"] = "The typeface tiles are not ported with the layout picker: a menu.",
        ["Text|Style|Remembered styles|kind"] = "Remembered styles' one menu is not ported: Windows has the switch above and Forget All here.",
        ["Text|Typeface|Typeface|caption"] = "Font variety is not ported: the typeface's detail (and a randomised typeface's note) shows here.",
        ["Text|Colour|Make the colours pastel|caption"] = "Pastel for every colour mode (the owner's list), so the caption says what it does to the mode shown.",
        ["General|On screen|Karaoke|caption"] = "Player switches to AirPlay only while Receive AirPlay is on, so the caption says so only then.",
        ["General|App|Launch at login|caption"] = "Windows says when its own Startup switch or a policy holds it.",
        ["Wallpaper|Your wallpaper|" + SettingsCopy.YourWallpaper + "|caption"] = "Windows' desktop picture (this PC).",
    };

    // ---- The comparison ----

    [Fact]
    public void EveryRowIsUniqueAndBuiltByAPage()
    {
        var rows = SettingsRows.All;
        Assert.Equal(rows.Count, rows.Select(r => r.Id).Distinct().Count());
        Assert.Equal(rows.Count, rows.Select(Key).Distinct().Count());
        foreach (var row in rows) Assert.NotNull(SettingsNav.Resolve(row.Page));
        var source = string.Join("\n", Directory.EnumerateFiles(Path.Combine(RepoRoot(), "src", "Lunalyr.App"), "*.cs", SearchOption.AllDirectories)
            .Select(File.ReadAllText));
        var missing = rows.Where(r =>
        {
            var parts = r.Id.Split('.');
            var reference = "SettingsRows." + (parts.Length > 2 ? $"{parts[0]}.{parts[1]}" : r.Id);
            return !Regex.IsMatch(source, Regex.Escape(reference) + @"\b");
        }).Select(r => r.Id).ToList();
        Assert.True(missing.Count == 0, "Rows no page builds: " + string.Join(", ", missing));
    }

    [Fact]
    public void WindowsRowsMatchTheMacs()
    {
        var mac = MacRows();
        var windows = SettingsRows.All;
        var problems = new List<string>();
        var used = new HashSet<string>();
        var byKey = windows.GroupBy(r => Normalise(Key(r))!).ToDictionary(g => g.Key, g => g.First());
        var matched = new List<(MacRow Mac, SettingsRow Windows)>();

        foreach (var row in mac)
        {
            var key = row.Key;
            if (Renamed.TryGetValue(key, out var renamed))
            {
                used.Add("renamed:" + key);
                key = $"{row.Page}|{row.Section}|{renamed.Label}";
            }
            if (!byKey.TryGetValue(Normalise(key)!, out var win))
            {
                if (MacOnly.ContainsKey(row.Key)) used.Add("mac:" + row.Key);
                else problems.Add($"missing on Windows: {row.Key}");
                continue;
            }
            if (MacOnly.ContainsKey(row.Key)) problems.Add($"listed as Mac-only but Windows has it: {row.Key}");
            matched.Add((row, win));
            Compare(row, win, problems, used);
        }

        var macKeys = mac.Select(r => Normalise(Renamed.TryGetValue(r.Key, out var n) ? $"{r.Page}|{r.Section}|{n.Label}" : r.Key)!).ToHashSet();
        foreach (var row in windows)
        {
            if (macKeys.Contains(Normalise(Key(row))!)) continue;
            if (WindowsOnly.ContainsKey(Key(row))) used.Add("windows:" + Key(row));
            else problems.Add($"not on the Mac: {Key(row)}");
        }

        // The rows both have come in the Mac's order on each page.
        foreach (var page in matched.GroupBy(m => m.Mac.Page))
        {
            var order = windows.Select((r, i) => (r, i)).ToDictionary(p => p.r, p => p.i);
            var positions = page.Select(m => (m.Mac.Key, At: order[m.Windows])).ToList();
            for (var i = 1; i < positions.Count; i++)
                if (positions[i].At < positions[i - 1].At) problems.Add($"out of the Mac's order: {positions[i].Key} before {positions[i - 1].Key}");
        }

        foreach (var key in MacOnly.Keys) if (!used.Contains("mac:" + key)) problems.Add($"unused Mac-only entry: {key}");
        foreach (var key in WindowsOnly.Keys) if (!used.Contains("windows:" + key)) problems.Add($"unused Windows-only entry: {key}");
        foreach (var key in Renamed.Keys) if (!used.Contains("renamed:" + key)) problems.Add($"unused rename: {key}");
        foreach (var key in Differs.Keys) if (!used.Contains("differs:" + key)) problems.Add($"unused difference: {key}");
        Assert.True(problems.Count == 0, string.Join(Environment.NewLine, problems));
    }

    private static void Compare(MacRow mac, SettingsRow win, List<string> problems, HashSet<string> used)
    {
        var key = Key(win);
        void Check(string what, bool same, string detail)
        {
            if (Differs.ContainsKey($"{key}|{what}"))
            {
                used.Add($"differs:{key}|{what}");
                if (same) problems.Add($"listed as differing but the same: {key} ({what})");
                return;
            }
            if (!same) problems.Add($"{key}: {what} {detail}");
        }
        var kind = mac.Kind == "segments" ? "menu" : mac.Kind;
        Check("kind", string.Equals(kind, win.Kind.ToString(), StringComparison.OrdinalIgnoreCase), $"is {win.Kind}, the Mac's {mac.Kind}");
        Check("more", mac.More == win.More, win.More ? "is under More options, not on the Mac" : "isn't under More options, as on the Mac");
        var captionSame = mac.Caption == SettingsRow.Dynamic ? win.Caption is not null : Same(mac.Caption, win.Caption);
        Check("caption", captionSame, $"is “{win.Caption}”, the Mac's “{mac.Caption}”");
        if (mac.Button is not null || win.Button is not null)
            Check("button", Same(mac.Button, win.Button), $"is “{win.Button}”, the Mac's “{mac.Button}”");
    }

    /// <summary>The same words: Windows' typographic apostrophe for the Mac's straight one in "I'm" counts as the same.</summary>
    private static bool Same(string? a, string? b) => Normalise(a) == Normalise(b);

    private static string? Normalise(string? text) => text?.Replace('’', '\'');

    [Fact]
    public void FixtureNamesTheMacRevision()
    {
        var text = File.ReadAllText(FixturePath());
        Assert.Contains("f0c7d9590f31437f72e78037e972e4830b12bff0", text, StringComparison.Ordinal);
        Assert.True(MacRows().Count > 150);
    }

    private static List<MacRow> MacRows() =>
    [
        .. File.ReadAllLines(FixturePath())
            .Where(line => line.Length > 0 && !line.StartsWith('#'))
            .Select(line =>
            {
                var f = line.Split('\t');
                string? At(int i) => i < f.Length && f[i].Length > 0 ? f[i] : null;
                return new MacRow(f[0], f[1], f[2], f[3], At(4) == "1", At(5), At(6));
            }),
    ];

    private static string FixturePath() => Path.Combine(RepoRoot(), "tests", "Lunalyr.Shell.Tests", "Fixtures", "Settings", "mac-settings-rows.tsv");

    private static string RepoRoot()
    {
        for (var dir = new DirectoryInfo(AppContext.BaseDirectory); dir is not null; dir = dir.Parent)
            if (File.Exists(Path.Combine(dir.FullName, "Lunalyr.slnx"))) return dir.FullName;
        throw new DirectoryNotFoundException("The repo's root (Lunalyr.slnx) wasn't found above the test's folder.");
    }
}
