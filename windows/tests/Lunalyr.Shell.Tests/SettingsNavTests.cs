using Lunalyr.Shell.Guide;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests;

/// <summary>
/// The Settings window's sidebar and pages against the Mac's (SettingsPage.swift and the page files at
/// port/mac-tb203): three groups, nine pages in the Mac's order with its names, every link into Settings landing on one
/// of them, and each page's sections and rows in the Mac's order. The pages themselves are WinUI and can't be built in
/// this host, so the order check reads each page's builder: its rows are added in the order they appear there.
/// </summary>
public sealed class SettingsNavTests
{
    // Ported from SettingsPage.swift: SettingsPage.Group (look, words, app) and their pages, titles and raw values.
    [Fact]
    public void SidebarHasTheMacsGroupsAndPagesInOrder()
    {
        Assert.Equal(["Look", "Words", "App"], SettingsNav.Groups.Select(g => g.Title));
        Assert.Equal(["Wallpaper", "Text", "Animation", "Animated covers"], SettingsNav.Groups[0].Pages.Select(p => p.Title));
        Assert.Equal(["Timing & sources", "Romanisation & translation"], SettingsNav.Groups[1].Pages.Select(p => p.Title));
        Assert.Equal(["General", "Discord & sharing", "Performance"], SettingsNav.Groups[2].Pages.Select(p => p.Title));
        Assert.Equal(["wallpaper", "typography", "animation", "covers", "lyrics", "readings", "general", "share", "performance"],
            SettingsNav.Pages.Select(p => p.Key));
        Assert.Equal(["photo.artframe", "textformat", "sparkles", "square.stack.fill", "clock.fill", "character.book.closed.fill",
            "gearshape.fill", "square.and.arrow.up.fill", "leaf.fill"], SettingsNav.Pages.Select(p => p.Symbol));
        // The Mac's default for custom.settingsPage.
        Assert.Same(SettingsNav.Wallpaper, SettingsNav.Default);
    }

    [Fact]
    public void EveryPageHasItsOwnIconAndAutomationId()
    {
        Assert.All(SettingsNav.Pages, p => Assert.True(p.Glyph.Length == 1 && p.Glyph[0] is >= '' and <= '', p.Title));
        Assert.Equal(SettingsNav.Pages.Count, SettingsNav.Pages.Select(p => p.Glyph).Distinct().Count());
        Assert.Equal(SettingsNav.Pages.Count, SettingsNav.Pages.Select(p => p.AutomationId).Distinct().Count());
        Assert.All(SettingsNav.Pages, p => Assert.Matches("^[A-Za-z]+$", p.AutomationId));
    }

    [Fact]
    public void EveryPageIsFoundByItsTitleAndAutomationId()
    {
        foreach (var page in SettingsNav.Pages)
        {
            Assert.Same(page, SettingsNav.Resolve(page.Title));
            Assert.Same(page, SettingsNav.Resolve(page.AutomationId));
            Assert.Same(page, SettingsNav.Resolve(page.Title.ToUpperInvariant()));
        }
    }

    // Ported from SettingsPage.swift: init?(rawValue:) (players, extras and about open General).
    [Theory]
    [InlineData("typography", "Text")]
    [InlineData("animation", "Animation")]
    [InlineData("covers", "Animated covers")]
    [InlineData("readings", "Romanisation & translation")]
    [InlineData("share", "Discord & sharing")]
    [InlineData("performance", "Performance")]
    [InlineData("players", "General")]
    [InlineData("extras", "General")]
    public void MacStoredNamesOpenTheirPages(string stored, string page) => Assert.Equal(page, SettingsNav.Resolve(stored)?.Title);

    // Windows' names before its pages followed the Mac: links and --settings-page values made then still land.
    [Theory]
    [InlineData("Lyrics", "Text")]
    [InlineData("lyric-style", "Text")]
    [InlineData("Lyrics & timing", "Timing & sources")]
    [InlineData("timing", "Timing & sources")]
    [InlineData("sources", "Timing & sources")]
    [InlineData("Readings & translations", "Romanisation & translation")]
    [InlineData("Sharing", "Discord & sharing")]
    [InlineData("discord", "Discord & sharing")]
    [InlineData("lyric-card", "Discord & sharing")]
    [InlineData("music-players", "General")]
    [InlineData("animated-covers", "Animated covers")]
    public void OlderWindowsNamesStillLand(string old, string page) => Assert.Equal(page, SettingsNav.Resolve(old)?.Title);

    [Fact]
    public void AboutAndFloatingAreNotPages()
    {
        Assert.True(SettingsNav.IsAbout("About"));
        Assert.True(SettingsNav.IsAbout("about-lunalyr"));
        Assert.Null(SettingsNav.Resolve("About"));
        Assert.True(SettingsNav.IsFloating("floating"));
        Assert.True(SettingsNav.IsFloating("Floating lyrics"));
        Assert.Null(SettingsNav.Resolve("nonsense"));
        Assert.Null(SettingsNav.Resolve(""));
        Assert.Null(SettingsNav.Resolve(null));
    }

    // Every "Open in Settings" in the Guide goes to a page (or to the floating lyrics' rows on Text).
    [Fact]
    public void EveryGuideLinkOpensAPage()
    {
        var links = GuideTopics.All.SelectMany(t => t.Page().Blocks).OfType<GuideBlock.Place>()
            .Select(p => p.Link).Where(l => l?.Kind == GuideLinkKind.Settings).Select(l => l!.Page!).ToList();
        Assert.True(links.Count > 10, $"{links.Count} links");
        Assert.All(links, page => Assert.True(SettingsNav.Resolve(page) is not null || SettingsNav.IsFloating(page), page));
        // A link names the page the path it shows starts with.
        foreach (var place in GuideTopics.All.SelectMany(t => t.Page().Blocks).OfType<GuideBlock.Place>())
        {
            if (place.Link is not { Kind: GuideLinkKind.Settings, Page: { } page } || SettingsNav.IsFloating(page)) continue;
            Assert.StartsWith("Settings › " + SettingsNav.Resolve(page)!.Title, place.Path, StringComparison.Ordinal);
        }
    }

    // Each page's rows in the Mac's order (port/mac-tb203 page files). Only rows Windows has are listed: the Mac's
    // Shortcuts, Listen along, Text messages, Window style, menu-bar rows, Font variety and Google Fonts are not here.
    public static TheoryData<string, string, string, string[]> PageInventories() => new()
    {
        {
            "Text", "Settings/LyricStylePage.cs", "public static StackPanel BuildText(",
            [
                "\"Layout\"", "\"Change layout every song\"", "FloatingLyricsSection.AddDisplays",
                "Section(page, \"Style\")", "\"Use remembered styles\"", "\"Layouts in the rotation\"",
                "Section(page, \"Size and place\")", "\"Lyric size\"", "FloatingLyricsSection.AddSizeAndPlace",
                "Section(page, \"Typeface\")", "\"Typeface\"", "\"Installed family\"",
                "Section(page, \"Colour\")", "\"Colour\"", "\"Highlight colour\"", "\"Colour strength\"", "\"Colour speed\"",
                "\"Your colours\"", "\"Make the colours pastel\"", "\"Your highlight colour\"",
                "Section(page, \"Readability\")", "\"Automatic text backing\"", "\"Text backing\"", "FloatingLyricsSection.AddReadability",
                "Section(page, \"Shown with the lyrics\")", "\"Song title\"", "\"Show the album cover\"", "\"Use my own title colours\"",
                "\"Title, artist and album colours\"", "\"Show the song title card\"", "\"Reset title position\"",
                "\"Show credits in the background\"", "\"Backing vocals in the background\"", "\"Title strength\"",
                "\"Backing vocals animate like\"",
            ]
        },
        {
            "Animation", "Settings/LyricStylePage.cs", "public static StackPanel BuildAnimation(",
            [
                "Section(page, \"Word entrances\")", "Animation.Entrance", "Animation.Mixed", "Animation.Reveal", "Animation.Preview",
                "Animation.PreviewLead", "Animation.Repeats", "Animation.EchoNote", "Animation.Spread", "Animation.Links",
                "Section(page, \"Instrumental breaks\")", "Animation.Dots",
                "Section(page, \"Word symbols and actions\")", "Animation.Symbols", "Animation.Actions", "Animation.Strength", "Animation.SymbolList", "Animation.ActionList",
            ]
        },
        {
            "Animated covers", "Settings/CoversPage.cs", "internal static class CoversPage",
            [
                "Covers.BannerTitle", "Covers.Use", "Covers.Placement", "Section(section, \"Framing\")", "Covers.Exclude", "Covers.Softening", "Covers.Excluded",
            ]
        },
        {
            "Timing & sources", "Settings/TimingPage.cs", "public static StackPanel Build(",
            [
                "Timing.ThisSong", "Section(page, \"Lyric timing\")", "LyricToolsRows.AddTapToSync", "Timing.SongOffset", "LyricToolsRows.AddThisSong",
                "LyricToolsRows.AddFindLyrics", "Timing.EverySong", "Section(page, \"Sources\")", "Timing.ChooseBy", "Timing.Ranking", "Timing.Restore",
                "Timing.Aliases", "LyricToolsRows.AddWithoutSyncedLyrics", "Timing.Folder", "Section(page, \"Advanced timing\")", "Timing.GlobalOffset", "Timing.Pauses",
            ]
        },
        {
            "Romanisation & translation", "Settings/SettingsPages.cs", "internal static class ReadingsPage",
            [
                "Section(page, \"Romanisation\")", "Readings.StyleNote", "Readings.Display", "Readings.Language", "Readings.TimingNote",
                "Readings.CantoneseNote", "Readings.Tones", "Readings.Saved", "Readings.Import", "Readings.GuidesNote", "Readings.KanaNote",
                "Section(page, \"Translation\")", "Readings.Show", "Readings.Placement", "Readings.SourceNote",
            ]
        },
        {
            "General", "Settings/SettingsPages.cs", "internal static class GeneralPage",
            [
                "Section(page, \"Music players\")", "SettingsRows.General.Player", "SettingsRows.General.ReceiveAirPlay",
                "SettingsRows.General.ReadsOnly",
                "Section(page, \"On screen\")", "LyricsOnScreenSection.Add", "SettingsRows.General.PauseWallpaper",
                "ExtrasSections.AddTrayLyric", "SettingsRows.General.PlayerOnHover",
                "Section(page, \"App\")", "PackagingRows.AddStartup", "PackagingRows.AddUpdates", "SettingsRows.General.AppTheme",
                "SettingsRows.General.Guide", "SettingsRows.General.Welcome", "SettingsRows.General.About",
            ]
        },
        {
            "Discord & sharing", "Settings/SettingsPages.cs", "internal static class SharingPage",
            ["Section(page, \"Discord\")", "Section(page, \"Lyric card\")"]
        },
        {
            "Performance", "Settings/SettingsPages.cs", "internal static class PerformancePage",
            [
                "Section(page, \"Power\")", "Performance.FrameRate", "Performance.OnBattery", "Performance.Lighter", "Performance.PauseCovered",
                "Section(page, \"Troubleshooting\")", "Performance.Diagnostics", "Performance.SimplerDrawing",
            ]
        },
    };

    [Theory]
    [MemberData(nameof(PageInventories))]
    public void PageRowsFollowTheMacsOrder(string page, string file, string start, string[] rows)
    {
        Assert.NotNull(SettingsNav.Resolve(page));
        var text = File.ReadAllText(AppFile(file));
        var at = text.IndexOf(start, StringComparison.Ordinal);
        Assert.True(at >= 0, $"{page}: {start}");
        foreach (var row in rows)
        {
            var next = text.IndexOf(row, at, StringComparison.Ordinal);
            Assert.True(next >= 0, $"{page}: {row} isn't after the row before it");
            at = next + row.Length;
        }
    }

    // Rows that moved off a page stay off it: text backing and the animated covers left Wallpaper, the long-pauses switch
    // left Animation for Timing & sources, Lyric style's All-in-one page is gone.
    [Fact]
    public void MovedRowsLeftTheirOldPages()
    {
        var wallpaper = File.ReadAllText(AppFile("Settings/WallpaperPage.cs"));
        Assert.DoesNotContain("\"Automatic text backing\"", wallpaper, StringComparison.Ordinal);
        Assert.DoesNotContain("CoversRows", wallpaper, StringComparison.Ordinal);
        Assert.DoesNotContain("Section(page, \"Readability\")", wallpaper, StringComparison.Ordinal);
        var style = File.ReadAllText(AppFile("Settings/LyricStylePage.cs"));
        var animation = style[style.IndexOf("public static StackPanel BuildAnimation(", StringComparison.Ordinal)..];
        Assert.DoesNotContain("RepairQQGaps", animation[..animation.IndexOf("private readonly record struct PlayingSong", StringComparison.Ordinal)], StringComparison.Ordinal);
        Assert.DoesNotContain("\"Lyrics\"", File.ReadAllText(AppFile("SettingsWindow.xaml.cs")), StringComparison.Ordinal);
    }

    // The sidebar is built from SettingsNav: the XAML lists no pages of its own.
    [Fact]
    public void SidebarIsBuiltFromTheModel()
    {
        var xaml = File.ReadAllText(AppFile("SettingsWindow.xaml"));
        Assert.DoesNotContain("<NavigationViewItem ", xaml, StringComparison.Ordinal);
        var window = File.ReadAllText(AppFile("SettingsWindow.xaml.cs"));
        Assert.Contains("SettingsNav.Groups", window, StringComparison.Ordinal);
        Assert.Contains("NavigationViewItemHeader", window, StringComparison.Ordinal);
        foreach (var page in SettingsNav.Pages) Assert.Contains($"\"{page.Key}\" =>", window, StringComparison.Ordinal);
    }

    // The Mac's More options: a section's rarer rows sit in one closed expander under that name, not Windows' old
    // "Advanced …".
    [Fact]
    public void RarerRowsSitUnderMoreOptions()
    {
        var groups = File.ReadAllText(AppFile("Settings/SettingsGroups.cs"));
        Assert.Contains("MoreOptions = \"More options\"", groups, StringComparison.Ordinal);
        Assert.Contains("FewerOptions = \"Fewer options\"", groups, StringComparison.Ordinal);
        Assert.DoesNotContain("\"Advanced \" +", groups, StringComparison.Ordinal);
    }

    private static string AppFile(string relative) => Path.Combine(RepoRoot(), "src", "Lunalyr.App", relative);

    private static string RepoRoot()
    {
        for (var dir = new DirectoryInfo(AppContext.BaseDirectory); dir is not null; dir = dir.Parent)
            if (File.Exists(Path.Combine(dir.FullName, "Lunalyr.slnx"))) return dir.FullName;
        throw new DirectoryNotFoundException("The repo's root (Lunalyr.slnx) wasn't found above the test's folder.");
    }

    [Fact]
    public void ThePreviewShowsOnEveryPageAsOnTheMac()
    {
        foreach (var page in SettingsNav.Pages) Assert.True(SettingsNav.ShowsPreview(page.Title), page.Title);
        Assert.False(SettingsNav.ShowsPreview(null));
        Assert.False(SettingsNav.ShowsPreview(SettingsNav.About));
    }
}
