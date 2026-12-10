// The Settings window's sidebar, as the Mac has it (SettingsPage.swift, Lunalyr's own lines; its Verso-attributed lines
// are blank lines and declarations): three groups, Look, Words and App, and nine pages, each with the Mac's name and an
// icon from Segoe Fluent Icons for the Mac's SF Symbol. Every link into Settings (the Guide, the tray, the welcome,
// --settings-page) names a page through Resolve, which also reads the Mac's stored names and the names Windows' pages
// had before (Lyrics, Lyrics & timing, Readings & translations, Sharing, About).

namespace Lunalyr.Shell.Settings;

/// <summary>A sidebar group: its heading and its pages, in order.</summary>
public sealed record SettingsNavGroup(string Title, IReadOnlyList<SettingsNavPage> Pages);

/// <summary>
/// A page of the Settings window: its title (the sidebar row and the page heading), the Mac's raw value
/// (<c>custom.settingsPage</c>), a Segoe Fluent Icons glyph for the Mac's SF Symbol, and an automation id.
/// </summary>
public sealed record SettingsNavPage(string Title, string Key, string Glyph, string Symbol, string AutomationId);

public static class SettingsNav
{
    public static readonly SettingsNavPage Wallpaper = new("Wallpaper", "wallpaper", "", "photo.artframe", "Wallpaper");
    public static readonly SettingsNavPage Text = new("Text", "typography", "", "textformat", "Text");
    public static readonly SettingsNavPage Animation = new("Animation", "animation", "", "sparkles", "Animation");
    public static readonly SettingsNavPage Covers = new("Animated covers", "covers", "", "square.stack.fill", "AnimatedCovers");
    public static readonly SettingsNavPage Timing = new("Timing & sources", "lyrics", "", "clock.fill", "TimingSources");
    public static readonly SettingsNavPage Readings = new("Romanisation & translation", "readings", "", "character.book.closed.fill", "RomanisationTranslation");
    public static readonly SettingsNavPage General = new("General", "general", "", "gearshape.fill", "General");
    public static readonly SettingsNavPage Share = new("Discord & sharing", "share", "", "square.and.arrow.up.fill", "DiscordSharing");
    public static readonly SettingsNavPage Performance = new("Performance", "performance", "", "leaf.fill", "Performance");

    /// <summary>The sidebar's three groups, in the Mac's order.</summary>
    public static readonly IReadOnlyList<SettingsNavGroup> Groups =
    [
        new("Look", [Wallpaper, Text, Animation, Covers]),
        new("Words", [Timing, Readings]),
        new("App", [General, Share, Performance]),
    ];

    /// <summary>Every page, in sidebar order.</summary>
    public static readonly IReadOnlyList<SettingsNavPage> Pages = [.. Groups.SelectMany(g => g.Pages)];

    /// <summary>The page Settings opens on when nothing asks for one (the Mac's default for <c>custom.settingsPage</c>).</summary>
    public static SettingsNavPage Default => Wallpaper;

    /// <summary>"About": not a page, as on the Mac; General's About Lunalyr… shows it.</summary>
    public const string About = "About";

    /// <summary>A link to the floating lyrics' rows: Text, in the Floating style.</summary>
    public const string Floating = "floating";

    /// <summary>
    /// Other names a link may use: the Mac's raw values for pages folded into others, Windows' page names before the
    /// pages followed the Mac (Dec 2026), and short names (<c>--settings-page lyric-style</c>).
    /// </summary>
    private static readonly Dictionary<string, SettingsNavPage> Aliases = new()
    {
        // The Mac's pages folded into General.
        ["players"] = General, ["musicplayers"] = General, ["player"] = General, ["extras"] = General,
        ["menubarandshortcuts"] = General, ["onscreen"] = General, ["app"] = General,
        // Windows' pages before Dec 2026.
        ["lyrics"] = Text, ["lyricstyle"] = Text, ["style"] = Text, ["typeface"] = Text, ["colour"] = Text,
        ["wordmotion"] = Animation, ["entrances"] = Animation, ["wordentrances"] = Animation,
        ["animatedcovers"] = Covers,
        ["lyricstiming"] = Timing, ["timing"] = Timing, ["sources"] = Timing, ["lyricsources"] = Timing, ["timingandsources"] = Timing,
        ["readingstranslations"] = Readings, ["romanisation"] = Readings, ["romanization"] = Readings, ["translations"] = Readings,
        ["translation"] = Readings, ["romanisationandtranslation"] = Readings,
        ["sharing"] = Share, ["discord"] = Share, ["lyriccard"] = Share, ["discordandsharing"] = Share,
    };

    /// <summary>
    /// The page <paramref name="name"/> means: a title ("Timing &amp; sources"), the Mac's raw value ("lyrics" is Windows'
    /// old Lyrics page, so Timing &amp; sources is reached by its title or "timing"), or an older name. Null for About and
    /// floating (the window handles those) and for a name nothing matches.
    /// </summary>
    public static SettingsNavPage? Resolve(string? name)
    {
        var wanted = Normalise(name ?? "");
        if (wanted.Length == 0) return null;
        foreach (var page in Pages)
            if (Normalise(page.Title) == wanted || Normalise(page.AutomationId) == wanted) return page;
        if (Aliases.TryGetValue(wanted, out var alias)) return alias;
        foreach (var page in Pages)
            if (page.Key == wanted) return page;
        return null;
    }

    /// <summary>
    /// Whether the shared live preview shows above <paramref name="page"/>: on every page, as the Mac's SettingsView
    /// (showsStage is true for each of them); not before a page is chosen, nor for About.
    /// </summary>
    public static bool ShowsPreview(string? page) => page is { Length: > 0 } && !IsAbout(page);

    /// <summary>Whether <paramref name="name"/> asks for About (General's About Lunalyr…).</summary>
    public static bool IsAbout(string? name) => Normalise(name ?? "") is "about" or "aboutlunalyr";

    /// <summary>Whether <paramref name="name"/> asks for the floating lyrics' rows.</summary>
    public static bool IsFloating(string? name) => Normalise(name ?? "").Contains(Floating, StringComparison.Ordinal);

    /// <summary>Lower-case letters only: "Timing &amp; sources", "timing-sources" and "TimingSources" agree.</summary>
    public static string Normalise(string text) => new([.. text.ToLowerInvariant().Where(char.IsLetter)]);
}
