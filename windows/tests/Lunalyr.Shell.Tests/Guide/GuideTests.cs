using System.Text.RegularExpressions;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics.Ranking;
using Lunalyr.Shell.Guide;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests.Guide;

/// <summary>
/// The in-app guide (the Mac's GuideTests.swift, Test Build 203): every page reachable, every picture bundled or a named
/// placeholder, every "Settings › …" path it prints real, search, and that it only ever opens because the person asked.
/// Not ported: testClosingTheGuideKeepsTheDockWhileAnotherWindowIsUp (Windows has no Dock or activation policy to
/// return to).
/// </summary>
public sealed partial class GuideTests
{
    // Ported from GuideTests.swift: testEveryPageIsInASectionAndTheNextLinksWalkTheWholeBook
    [Fact]
    public void EveryPageIsInASectionAndTheNextLinksWalkTheWholeBook()
    {
        Assert.Equal(GuideTopics.All, GuideSections.All.SelectMany(s => s.Topics())); // the sidebar lists every page once, in book order
        var walked = new List<GuideTopic>();
        for (GuideTopic? topic = GuideTopics.All[0]; topic is { } current; topic = current.Next()) walked.Add(current);
        Assert.Equal(GuideTopics.All, walked);
        foreach (var topic in GuideTopics.All)
        {
            var page = topic.Page();
            Assert.Equal(topic, page.Topic);
            Assert.False(string.IsNullOrEmpty(page.Lede), topic.ToString());
            Assert.NotEmpty(page.Blocks);
            Assert.False(string.IsNullOrEmpty(topic.ShortTitle()), topic.ToString());
        }
    }

    // Ported from GuideTests.swift: testTheGuideCoversEveryFeature (Windows' features: the Mac's Text messages,
    // shortcuts, permissions and tccutil have no Windows page)
    [Fact]
    public void TheGuideCoversEveryFeature()
    {
        var text = AllText();
        foreach (var feature in new[] { "karaoke", "romaji", "pinyin", "revised romanization", "floating", "discord", "opening",
                                        "music video", "desktop player", "lyric card", "lrclib", "spotify", "airplay", "tray",
                                        "animation effects", "narrator", "update", "uninstall", "smartscreen", "typing dots" })
            Assert.True(text.Contains(feature, StringComparison.Ordinal), $"the guide mentions {feature}");
        foreach (var layout in SettingsCopy.Layouts)
            Assert.True(text.Contains(GuideSearch.Fold(layout.Title), StringComparison.Ordinal), layout.Title);
        foreach (var look in KaraokeLooks.Offered)
            Assert.True(text.Contains(GuideSearch.Fold(look.Title()), StringComparison.Ordinal), look.Title());
        foreach (var source in LyricSourceInfo.All)
            Assert.True(text.Contains(GuideSearch.Fold(source.Title()), StringComparison.Ordinal), source.Title());
    }

    /// <summary>Not on the Mac: no page speaks of macOS, its menu bar, its settings or its keys.</summary>
    [Fact]
    public void NoPageSpeaksOfTheMac()
    {
        var text = AllText();
        foreach (var term in new[] { "macos", "menu bar", "menu-bar", "system settings", "finder", "dock", "applications folder",
                                     "spotlight", "siri", "shortcuts app", "terminal", "tccutil", "xattr", "⌘", "⌃", "⌥", "⇧",
                                     "learn tunes", "automation" })
            Assert.False(text.Contains(term, StringComparison.Ordinal), term);
    }

    // Ported from GuideTests.swift: testCountsAreReadFromTheApp
    [Fact]
    public void CountsAreReadFromTheApp()
    {
        var layouts = SettingsCopy.Layouts.Count(l => l.Value != AppSettings.AllLayoutsKey);
        Assert.StartsWith($"{layouts} ", GuideTopic.Layouts.Page().Lede, StringComparison.Ordinal);
        Assert.StartsWith($"{LyricSourceInfo.All.Count} ", GuideTopic.Sources.Page().Lede, StringComparison.Ordinal);
        var text = AllText();
        foreach (var typed in new[] { "ten layouts", "eleven layouts", "fourteen layouts", "four looks", "five looks", "sixteen" })
            Assert.False(text.Contains(typed, StringComparison.Ordinal), typed);
    }

    // Ported from GuideTests.swift: testEveryPictureIsBundledAndTheGuidesOwnStillsStaySmall (a still not captured yet
    // is a named placeholder: the list of them is computed here and must match GuideStills.Placeholders)
    [Fact]
    public void EveryPictureIsBundledAndTheGuidesOwnStillsStaySmall()
    {
        var bytes = 0L;
        var missing = new List<string>();
        foreach (var name in GuideStills.All)
        {
            var path = AppFile(GuideStills.File(name));
            if (!File.Exists(path))
            {
                missing.Add(name);
                continue;
            }
            bytes += new FileInfo(path).Length;
            Assert.True(JpegWidth(path) is > 0 and <= GuideStills.MaxWidth, $"{name}: {JpegWidth(path)} pixels wide");
        }
        Assert.True(bytes <= GuideStills.MaxBytes, $"the guide's stills: {bytes} bytes");
        Assert.Equal(GuideStills.Placeholders, missing);
        foreach (var topic in GuideTopics.All)
        {
            var page = topic.Page();
            var pictures = new List<GuidePicture>();
            if (page.Hero is { } hero) pictures.Add(hero);
            foreach (var block in page.Blocks)
            {
                if (block is GuideBlock.Picture picture) pictures.Add(picture.Value);
                if (block is GuideBlock.Beside beside) pictures.Add(beside.Value);
            }
            foreach (var picture in pictures)
            {
                switch (picture.Kind)
                {
                    case GuidePictureKind.Still:
                        Assert.Contains(picture.Name!, GuideStills.All);
                        break;
                    case GuidePictureKind.Layout:
                        Assert.Contains(picture.Name!, SettingsCopy.Layouts.Select(l => l.Value));
                        break;
                    default:
                        Assert.True(File.Exists(AppFile(picture.File!)), $"{topic}: {picture.File}");
                        break;
                }
            }
        }
    }

    // Ported from GuideTests.swift: testEverySettingsPathIsReal (Windows' Settings has no catalogue: a page is one of
    // SettingsNav's pages, and every later part a section or setting title the settings pages are built with)
    [Fact]
    public void EverySettingsPathIsReal()
    {
        var paths = new List<string>();
        foreach (var topic in GuideTopics.All)
        {
            foreach (var words in topic.Page().Blocks.SelectMany(Words))
            {
                var rest = words;
                for (var at = rest.IndexOf("Settings › ", StringComparison.Ordinal); at >= 0; at = rest.IndexOf("Settings › ", StringComparison.Ordinal))
                {
                    // Not Windows Settings: that is Windows' own.
                    var windows = rest[..at].EndsWith("Windows ", StringComparison.Ordinal);
                    rest = rest[(at + "Settings › ".Length)..];
                    if (!windows) paths.Add(rest);
                }
            }
        }
        Assert.True(paths.Count > 15, $"{paths.Count} paths");
        var (pages, names) = SettingsNames();
        foreach (var path in paths) Assert.True(IsReal(path, pages, names), "Settings › " + path);
        // The check itself turns down what isn't there.
        Assert.False(IsReal("Look › Text › Layout", pages, names));
        Assert.False(IsReal("General › Menu bar", pages, names));
        // Windows' pages before they followed the Mac (Dec 2026) are gone.
        Assert.False(IsReal("Lyrics › Layout", pages, names));
        Assert.False(IsReal("Sharing › Discord", pages, names));
    }

    /// <summary>Walks "Lyrics › Floating lyrics" against the pages and the titles. The last part may run on into a sentence.</summary>
    private static bool IsReal(string path, IReadOnlyList<string> pages, IReadOnlySet<string> names)
    {
        var parts = path.Split(" › ");
        var page = pages.Where(p => parts[0].StartsWith(p, StringComparison.Ordinal)).MaxBy(p => p.Length);
        if (page is null) return false;
        if (parts[0] != page) return parts.Length == 1; // the sentence goes on after the page's name
        foreach (var part in parts.Skip(1))
        {
            if (names.Contains(part)) continue;
            // The sentence goes on after the last name ("Music response) so Lunalyr…").
            return names.Any(n => part.StartsWith(n, StringComparison.Ordinal) && !char.IsLetterOrDigit(part[n.Length]));
        }
        return true;
    }

    /// <summary>The Settings window's pages (SettingsNav, which builds its sidebar) and every string the settings pages are built from.</summary>
    private static (IReadOnlyList<string> Pages, IReadOnlySet<string> Names) SettingsNames()
    {
        var pages = SettingsNav.Pages.Select(p => p.Title).ToList();
        var names = new HashSet<string>(StringComparer.Ordinal) { GuideCopy.SettingsTitle };
        var sources = Directory.GetFiles(AppFile("Settings"), "*.cs")
            .Concat(Directory.GetFiles(Path.Combine(RepoRoot(), "src", "Lunalyr.Shell", "Settings"), "*.cs"));
        foreach (var file in sources)
            foreach (Match literal in LiteralPattern().Matches(File.ReadAllText(file)))
                names.Add(Regex.Unescape(literal.Groups[1].Value));
        return (pages, names);
    }

    [GeneratedRegex("\"((?:[^\"\\\\\\r\\n]|\\\\.)*)\"")]
    private static partial Regex LiteralPattern();

    private static IEnumerable<string> Words(GuideBlock block) => block.Words;

    // Ported from GuideTests.swift: testSearchFindsPagesByAnyWordOnThem ("Cheer Pad" is the Mac's scoring page, which
    // waits for scoring: a karaoke background stands in)
    [Fact]
    public void SearchFindsPagesByAnyWordOnThem()
    {
        Assert.Equal(GuideTopics.All, GuideSearch.Matches(""));
        Assert.Contains(GuideTopic.Readings, GuideSearch.Matches("romaji"));
        Assert.Contains(GuideTopic.Readings, GuideSearch.Matches("Rōmaji"));
        Assert.Contains(GuideTopic.Karaoke, GuideSearch.Matches("Sunset Sea"));
        Assert.DoesNotContain(GuideTopic.Layouts, GuideSearch.Matches("Sunset Sea"));
        Assert.Contains(GuideTopic.Layouts, GuideSearch.Matches(SettingsCopy.Layouts[^1].Title));
        Assert.Empty(GuideSearch.Matches("zzzz"));
    }

    // Ported from GuideTests.swift: testOpeningTheGuideGoesThroughNavigationAndNeverInTheTestHost (the window is the
    // app's; this test host can't make one at all)
    [Fact]
    public void OpeningTheGuideGoesThroughNavigation()
    {
        var asked = new List<GuideTopic?>();
        var navigation = new GuideNavigation(asked.Add);
        navigation.Open();
        navigation.Open(GuideTopic.Karaoke);
        Assert.Equal([null, GuideTopic.Karaoke], asked);
    }

    // Ported from GuideTests.swift: testSettingsCanFindTheGuide (Settings › General builds the row; its search finds
    // it by the card's title)
    [Fact]
    public void SettingsCanFindTheGuide()
    {
        var general = File.ReadAllText(AppFile(Path.Combine("Settings", "SettingsPages.cs")));
        var start = general.IndexOf("internal static class GeneralPage", StringComparison.Ordinal);
        var end = general.IndexOf("internal static class SharingPage", StringComparison.Ordinal);
        Assert.True(start >= 0 && end > start);
        var page = general[start..end];
        // The row and its button come from SettingsRows.General.Guide (the Mac's "Every feature, explained").
        Assert.Contains("Row(SettingsRows.General.Guide", page, StringComparison.Ordinal);
        Assert.Contains("Button(SettingsRows.General.Guide.Button!", page, StringComparison.Ordinal);
        Assert.Equal(GuideCopy.SettingsButton, Lunalyr.Shell.Settings.SettingsRows.General.Guide.Button);
        Assert.Equal("Lunalyr Guide…", GuideCopy.SettingsButton);
        Assert.Contains("Guide", GuideCopy.SettingsTitle, StringComparison.Ordinal);
    }

    private static string AllText() => string.Join(' ', GuideTopics.All.Select(t => t.Page().SearchText));

    /// <summary>A JPEG's width from its frame header, or 0.</summary>
    private static int JpegWidth(string path)
    {
        var data = File.ReadAllBytes(path);
        if (data.Length < 4 || data[0] != 0xFF || data[1] != 0xD8) return 0;
        var i = 2;
        while (i + 9 < data.Length)
        {
            if (data[i] != 0xFF) return 0;
            var marker = data[i + 1];
            var length = data[i + 2] << 8 | data[i + 3];
            if (marker is >= 0xC0 and <= 0xCF and not 0xC4 and not 0xC8 and not 0xCC) return data[i + 7] << 8 | data[i + 8];
            i += 2 + length;
        }
        return 0;
    }

    /// <summary>A file of the app's, read from the repo's copy (src\Lunalyr.App\…).</summary>
    private static string AppFile(string relative) => Path.Combine(RepoRoot(), "src", "Lunalyr.App", relative);

    private static string RepoRoot()
    {
        for (var dir = new DirectoryInfo(AppContext.BaseDirectory); dir is not null; dir = dir.Parent)
            if (File.Exists(Path.Combine(dir.FullName, "Lunalyr.slnx"))) return dir.FullName;
        throw new DirectoryNotFoundException("The repo's root (Lunalyr.slnx) wasn't found above the test's folder.");
    }
}
