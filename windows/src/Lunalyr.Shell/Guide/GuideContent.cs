// The Lunalyr Guide's pages (the Mac's GuideContent.swift, Test Build 203; Lunalyr's own lines, blame-checked against
// a99fd65: none), with Windows' content. Every feature, page by page, in the app instead of the README. It never opens
// by itself: Settings › General's Lunalyr Guide…, the tray panel's Lunalyr Guide row and the welcome's last step open it
// (GuideNavigation).
//
// Pages are data: a picture, a lede and blocks. Wherever the app already knows the answer (the layouts, the lyric
// sources, the typefaces, the karaoke looks, the wallpaper types, the reading languages, the Discord status choices),
// the block or the words are read from the app, so the guide can't drift from it. Every fact is Windows': the Mac's
// pages about macOS (the menu bar, permissions, keyboard shortcuts, the Shortcuts app, Terminal commands) have no
// Windows page, and pages for what this build doesn't have yet (Text messages, Karaoke scoring and its controls) wait
// for those features.

using System.Globalization;
using System.Text;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Extras;
using Lunalyr.Core.Lyrics.Ranking;
using Lunalyr.Shell.Extras;
using Lunalyr.Shell.Onboarding;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Guide;

/// <summary>The guide's sections, as the sidebar groups them.</summary>
public enum GuideSection
{
    Start,
    Desktop,
    Karaoke,
    Around,
    Music,
    Help,
}

/// <summary>One page of the guide, in book order.</summary>
public enum GuideTopic
{
    Welcome,
    Install,
    Layouts,
    Words,
    OpeningTitles,
    Backgrounds,
    Readings,
    Karaoke,
    SingFromPhone,
    Tray,
    Floating,
    DesktopPlayer,
    LyricCards,
    Discord,
    Sources,
    Players,
    Accessibility,
    Privacy,
    Updating,
    Faq,
}

public static class GuideSections
{
    public static IReadOnlyList<GuideSection> All { get; } = Enum.GetValues<GuideSection>();

    public static string Title(this GuideSection section) => section switch
    {
        GuideSection.Start => "Start here",
        GuideSection.Desktop => "On your desktop",
        GuideSection.Karaoke => "Karaoke",
        GuideSection.Around => "Around your PC",
        GuideSection.Music => "Lyrics and players",
        _ => "Help",
    };

    /// <summary>The section's pages, in book order.</summary>
    public static IReadOnlyList<GuideTopic> Topics(this GuideSection section) =>
        [.. GuideTopics.All.Where(t => t.Section() == section)];
}

public static class GuideTopics
{
    public static IReadOnlyList<GuideTopic> All { get; } = Enum.GetValues<GuideTopic>();

    public static string Title(this GuideTopic topic) => topic switch
    {
        GuideTopic.Welcome => "Welcome to Lunalyr",
        GuideTopic.Install => "Install and first launch",
        GuideTopic.Layouts => "Layouts",
        GuideTopic.Words => "How the words move",
        GuideTopic.OpeningTitles => "Opening titles",
        GuideTopic.Backgrounds => "Backgrounds",
        GuideTopic.Readings => "Readings and translation",
        GuideTopic.Karaoke => "Karaoke mode",
        GuideTopic.SingFromPhone => "Sing from your iPhone",
        GuideTopic.Tray => "The tray panel",
        GuideTopic.Floating => "Floating lyrics",
        GuideTopic.DesktopPlayer => "The desktop player",
        GuideTopic.LyricCards => "Lyric cards",
        GuideTopic.Discord => "Discord status",
        GuideTopic.Sources => "Where lyrics come from",
        GuideTopic.Players => "Music apps",
        GuideTopic.Accessibility => "Accessibility",
        GuideTopic.Privacy => "Privacy",
        GuideTopic.Updating => "Updating and uninstalling",
        _ => "FAQ and troubleshooting",
    };

    /// <summary>The sidebar's shorter name, where the title is long.</summary>
    public static string ShortTitle(this GuideTopic topic) => topic switch
    {
        GuideTopic.Welcome => "Welcome",
        _ => topic.Title(),
    };

    public static GuideSection Section(this GuideTopic topic) => topic switch
    {
        GuideTopic.Welcome or GuideTopic.Install => GuideSection.Start,
        GuideTopic.Layouts or GuideTopic.Words or GuideTopic.OpeningTitles or GuideTopic.Backgrounds or GuideTopic.Readings => GuideSection.Desktop,
        GuideTopic.Karaoke or GuideTopic.SingFromPhone => GuideSection.Karaoke,
        GuideTopic.Tray or GuideTopic.Floating or GuideTopic.DesktopPlayer or GuideTopic.LyricCards or GuideTopic.Discord => GuideSection.Around,
        GuideTopic.Sources or GuideTopic.Players => GuideSection.Music,
        _ => GuideSection.Help,
    };

    /// <summary>The page after this one, or null for the last.</summary>
    public static GuideTopic? Next(this GuideTopic topic)
    {
        var index = topic - GuideTopic.Welcome;
        return index + 1 < All.Count ? All[index + 1] : null;
    }

    public static GuidePage Page(this GuideTopic topic) => GuideBook.Page(topic);
}

// ---- What a page is made of ----

public enum GuidePictureKind
{
    /// <summary>A still bundled in Assets\Guide (<see cref="GuideStills"/>).</summary>
    Still,
    /// <summary>One of the welcome's recordings, as its poster (the guide never plays them).</summary>
    Poster,
    /// <summary>A layout's tile, drawn by the wallpaper's own layers as the welcome's are.</summary>
    Layout,
    AppIcon,
    Discord,
}

/// <summary>A picture of Lunalyr itself: a still, a recording's poster, a layout's tile, the app's icon or the Discord status recording. Never drawn mock-ups.</summary>
public sealed record GuidePicture(GuidePictureKind Kind, string? Name = null, OnboardingClip Clip = OnboardingClip.Welcome)
{
    public static GuidePicture Still(string name) => new(GuidePictureKind.Still, name);
    public static GuidePicture Poster(OnboardingClip clip) => new(GuidePictureKind.Poster, Clip: clip);
    public static GuidePicture Layout(string id) => new(GuidePictureKind.Layout, id);
    public static GuidePicture AppIcon { get; } = new(GuidePictureKind.AppIcon);
    public static GuidePicture Discord { get; } = new(GuidePictureKind.Discord);

    /// <summary>The file the app ships for it, relative to Lunalyr.exe, or null for a tile drawn in the app.</summary>
    public string? File => Kind switch
    {
        GuidePictureKind.Still => GuideStills.File(Name!),
        GuidePictureKind.Poster => Clip.PosterPath(),
        GuidePictureKind.AppIcon => OnboardingAssets.Icon,
        GuidePictureKind.Discord => OnboardingAssets.DiscordStatus,
        _ => null,
    };
}

/// <summary>
/// The stills the guide adds (Assets\Guide), each a render or capture of the app with test data, at most 960 pixels
/// wide and 1 MB together. Those not made yet are <see cref="Placeholders"/>: their pages show without the picture.
/// </summary>
public static class GuideStills
{
    public static readonly string Folder = Path.Combine("Assets", "Guide");

    public static IReadOnlyList<string> All { get; } =
        ["GuideWords", "GuideBackgrounds", "GuideKaraokeStage", "GuideTrayFlyout", "GuideTrayKaraoke", "GuidePlayer", "GuideLyricCard"];

    /// <summary>The stills still to be captured from the running app (the window leaves their place out until then).</summary>
    public static IReadOnlyList<string> Placeholders { get; } =
        ["GuideBackgrounds", "GuideTrayFlyout", "GuideTrayKaraoke", "GuidePlayer"];

    public const int MaxWidth = 960, MaxBytes = 1_000_000;

    public static string File(string name) => Path.Combine(Folder, name + ".jpg");
}

public enum GuideLinkKind
{
    /// <summary>A page of Settings, by its title or short name (<see cref="GuideLink.Page"/>).</summary>
    Settings,
    /// <summary>The latest release on GitHub.</summary>
    Releases,
}

/// <summary>Where a setting lives, and where the guide can take the person (only ever from their click).</summary>
public sealed record GuideLink(GuideLinkKind Kind, string? Page = null)
{
    public static GuideLink Settings(string page) => new(GuideLinkKind.Settings, page);
    public static GuideLink Releases { get; } = new(GuideLinkKind.Releases);

    /// <summary>The app's own address for its releases (the Discord status's Get Lunalyr button).</summary>
    public static Uri ReleasesUrl { get; } = new(DiscordPresence.GetLunalyrUrl);

    public string Title => Kind == GuideLinkKind.Settings ? "Open in Settings" : "Open the releases page";
}

/// <summary>A short title and its text.</summary>
public sealed record GuideNote(string Title, string Text);

/// <summary>A question and its answer, folded until opened.</summary>
public sealed record GuideQuestion(string Question, IReadOnlyList<GuideBlock> Answer);

/// <summary>One part of a page.</summary>
public abstract record GuideBlock
{
    /// <summary>The words this block shows, for search.</summary>
    public abstract IEnumerable<string> Words { get; }

    /// <summary>A paragraph.</summary>
    public sealed record Text(string Value) : GuideBlock
    {
        public override IEnumerable<string> Words => [Value];
    }

    /// <summary>A small upper-case heading over what follows.</summary>
    public sealed record Label(string Value) : GuideBlock
    {
        public override IEnumerable<string> Words => [Value];
    }

    /// <summary>Facts in two columns.</summary>
    public sealed record Notes(IReadOnlyList<GuideNote> Items) : GuideBlock
    {
        public override IEnumerable<string> Words => Items.SelectMany(n => new[] { n.Title, n.Text });
    }

    /// <summary>A picture across the page (width over height), with a caption under it.</summary>
    public sealed record Picture(GuidePicture Value, double Aspect, string? Caption) : GuideBlock
    {
        public override IEnumerable<string> Words => Caption is null ? [] : [Caption];
    }

    /// <summary>A tall picture (a panel, a window) beside its notes, at this size in DIPs.</summary>
    public sealed record Beside(GuidePicture Value, double Width, double Height, IReadOnlyList<GuideNote> Items) : GuideBlock
    {
        public override IEnumerable<string> Words => Items.SelectMany(n => new[] { n.Title, n.Text });
    }

    /// <summary>Numbered steps.</summary>
    public sealed record Steps(IReadOnlyList<string> Items) : GuideBlock
    {
        public override IEnumerable<string> Words => Items;
    }

    /// <summary>A path or command, selectable, with Copy.</summary>
    public sealed record Code(string Value) : GuideBlock
    {
        public override IEnumerable<string> Words => [Value];
    }

    /// <summary>"Settings › Text › Layout", with a button that goes there.</summary>
    public sealed record Place(string Path, GuideLink? Link) : GuideBlock
    {
        public override IEnumerable<string> Words => [Path];
    }

    /// <summary>Names in a row of soft chips.</summary>
    public sealed record Chips(IReadOnlyList<string> Names) : GuideBlock
    {
        public override IEnumerable<string> Words => Names;
    }

    /// <summary>A tip on the grouped fill.</summary>
    public sealed record Tip(string Value) : GuideBlock
    {
        public override IEnumerable<string> Words => [Value];
    }

    // Read from the app:

    /// <summary>Every lyric layout as a tile with its name and what it does.</summary>
    public sealed record Layouts : GuideBlock
    {
        public override IEnumerable<string> Words => GuideBook.LayoutChoices.SelectMany(c => new[] { c.Title, c.Detail ?? "" }).Append("Custom Mix");
    }

    /// <summary>The typefaces the welcome offers, set in their own faces.</summary>
    public sealed record Typefaces : GuideBlock
    {
        public override IEnumerable<string> Words => OnboardingTypefaces.Candidates.Select(f => f.Name).Concat(["typeface", "font"]);
    }

    /// <summary>Karaoke's looks, each named and described.</summary>
    public sealed record KaraokeLooks : GuideBlock
    {
        public override IEnumerable<string> Words => GuideBook.KaraokeLookNotes.SelectMany(n => new[] { n.Title, n.Text });
    }

    /// <summary>The lyric sources in their recommended order, with their timing.</summary>
    public sealed record Sources : GuideBlock
    {
        public override IEnumerable<string> Words => LyricSourceSnapshot.RecommendedOrder.Select(s => s.Title());
    }

    /// <summary>Questions, folded.</summary>
    public sealed record Faq(IReadOnlyList<GuideQuestion> Questions) : GuideBlock
    {
        public override IEnumerable<string> Words => Questions.SelectMany(q => q.Answer.SelectMany(a => a.Words).Prepend(q.Question));
    }
}

/// <summary>One page: edge to edge at the top (null for a page that starts with its title), a lede and its blocks.</summary>
public sealed record GuidePage(GuideTopic Topic, GuidePicture? Hero, string Lede, IReadOnlyList<GuideBlock> Blocks)
{
    /// <summary>Every word on the page, lower-cased and without accents, for the sidebar's search.</summary>
    public string SearchText => GuideSearch.Fold(string.Join(' ',
        new[] { Topic.Title(), Topic.Section().Title(), Lede }.Concat(Blocks.SelectMany(b => b.Words))));
}

/// <summary>The sidebar's search: the pages whose words contain every word typed, in book order.</summary>
public static class GuideSearch
{
    public static IReadOnlyList<GuideTopic> Matches(string? query)
    {
        var words = Fold(query ?? "").Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        if (words.Length == 0) return GuideTopics.All;
        return [.. GuideTopics.All.Where(topic =>
        {
            var text = topic.Page().SearchText;
            return words.All(w => text.Contains(w, StringComparison.Ordinal));
        })];
    }

    /// <summary>Lower case without accents ("rōmaji" finds "romaji").</summary>
    public static string Fold(string text)
    {
        var builder = new StringBuilder(text.Length);
        foreach (var c in text.Normalize(NormalizationForm.FormD))
            if (CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark) builder.Append(char.ToLowerInvariant(c));
        return builder.ToString().Normalize(NormalizationForm.FormC);
    }
}

/// <summary>Opening the guide: only ever because the person asked (the Mac's <c>LunalyrNavigation.openGuide</c>).</summary>
public sealed class GuideNavigation(Action<GuideTopic?> presentGuide)
{
    /// <summary>Opens the guide, at <paramref name="topic"/> when one is given; an open guide comes forward and turns to that page.</summary>
    public void Open(GuideTopic? topic = null) => presentGuide(topic);
}

/// <summary>Settings › General's row for the guide (the Mac's GeneralPage "Every feature, explained").</summary>
public static class GuideCopy
{
    public const string WindowTitle = "Lunalyr Guide";
    public const string SettingsTitle = "Lunalyr Guide";
    public const string SettingsCaption = "Every feature, explained.";
    public const string SettingsButton = "Lunalyr Guide…";
    public const string SettingsHelp = "Open the guide: layouts, Karaoke, readings, floating lyrics and help";
    public const string Search = "Search the guide";
    public const string Pages = "Guide pages";
    public static string NoMatch(string query) => $"No page mentions “{query}”.";
}

// ---- The pages ----

public static class GuideBook
{
    public static GuidePage Page(GuideTopic topic) => topic switch
    {
        GuideTopic.Welcome => Welcome(),
        GuideTopic.Install => Install(),
        GuideTopic.Layouts => Layouts(),
        GuideTopic.Words => Words(),
        GuideTopic.OpeningTitles => OpeningTitles(),
        GuideTopic.Backgrounds => Backgrounds(),
        GuideTopic.Readings => Readings(),
        GuideTopic.Karaoke => Karaoke(),
        GuideTopic.SingFromPhone => SingFromPhone(),
        GuideTopic.Tray => Tray(),
        GuideTopic.Floating => Floating(),
        GuideTopic.DesktopPlayer => DesktopPlayer(),
        GuideTopic.LyricCards => LyricCards(),
        GuideTopic.Discord => Discord(),
        GuideTopic.Sources => Sources(),
        GuideTopic.Players => Players(),
        GuideTopic.Accessibility => Accessibility(),
        GuideTopic.Privacy => Privacy(),
        GuideTopic.Updating => Updating(),
        _ => Faq(),
    };

    /// <summary>Every layout Settings offers, without Custom Mix.</summary>
    public static IReadOnlyList<SettingsChoice> LayoutChoices => [.. SettingsCopy.Layouts.Where(l => l.Value != AppSettings.AllLayoutsKey)];

    /// <summary>The karaoke looks this build offers, each with what it is.</summary>
    public static IReadOnlyList<GuideNote> KaraokeLookNotes =>
        [.. Core.Compositions.KaraokeLooks.Offered.Select(look => new GuideNote(look.Title(), KaraokeLookDetail(look)))];

    public static string KaraokeLookDetail(KaraokeLook look) => look switch
    {
        KaraokeLook.Neon => "White tube letters that glow pink as they’re sung.",
        KaraokeLook.Band => "Gold, on a dark band along the foot, the next line under it.",
        KaraokeLook.Scroll => "Rolling lines, the one being sung large on the left.",
        KaraokeLook.TextMessages => "The chat thread, each bubble swept as it’s sung.",
        _ => "Two staggered lines in karaoke blue, with a 3-2-1 countdown into each verse.",
    };

    private static GuideBlock.Place Settings(string path, string? page) =>
        new("Settings › " + path, page is null ? null : GuideLink.Settings(page));

    // ---- Start here ----

    private static GuidePage Welcome() => new(GuideTopic.Welcome, GuidePicture.Poster(OnboardingClip.Welcome),
        "Play a song and Lunalyr puts its lyrics on your desktop, lighting each word as it is sung. Turn on Karaoke and the same PC runs a sing-along on your TV.",
        [
            new GuideBlock.Notes([
                new("It lives in the tray", "Look for the crescent by the clock (Windows may keep it behind the ^ arrow). Click it for the tray panel; right-click it for Settings, Pause wallpaper and Quit."),
                new("It draws under your icons", "The lyrics are your wallpaper, so there’s no window to move out of the way."),
                new("It follows what you play", "Any player that shares what it plays with Windows, and AirPlay from an iPhone or iPad once Receive AirPlay is on."),
                new("No music account", "Lunalyr only reads what your players share with Windows and never asks for a music account."),
            ]),
            new GuideBlock.Label("Using this guide"),
            new GuideBlock.Text("Pick a page on the left or search for a word. The guide never opens by itself: open it again from Settings › General › Lunalyr Guide."),
            new GuideBlock.Tip("Want the short tour instead? Settings › General › Show Welcome Again… walks you through the basics in a few steps."),
        ]);

    private static GuidePage Install() => new(GuideTopic.Install, GuidePicture.AppIcon,
        "Lunalyr installs for you alone, without administrator rights. Installing takes a minute; the first launch needs one extra click.",
        [
            new GuideBlock.Label("Install"),
            new GuideBlock.Steps([
                "Download Lunalyr-Windows.exe from the latest release on GitHub.",
                "Open it. Lunalyr isn’t signed yet, so Windows SmartScreen warns you once: click More info, then Run anyway.",
                "Lunalyr installs for this user and starts. It keeps an uninstaller beside itself, and Windows lists it under Installed apps.",
            ]),
            new GuideBlock.Place("github.com/WaterBotol/Lunalyr/releases", GuideLink.Releases),
            new GuideBlock.Label("Getting started"),
            new GuideBlock.Text("The first time, a short welcome walks you through your music players, a look and the tray."),
            Settings("General › Show Welcome Again…", "General"),
        ]);

    // ---- On your desktop ----

    private static GuidePage Layouts() => new(GuideTopic.Layouts, null,
        $"{LayoutChoices.Count} ways to set the words, from calm to playful. Every layout works with every background.",
        [
            new GuideBlock.Layouts(),
            new GuideBlock.Notes([
                new("Custom Mix", SettingsCopy.AutomaticLayoutDetail),
                new("Change layout every song", "Rotates through the layouts you tick under Layouts in the rotation."),
                new("Every monitor its own", "Each monitor keeps its own look: its layout and its wallpaper."),
                new("Remembered styles", "Keep a style for one song or one artist."),
            ]),
            Settings("Text › Layout", "Text"),
        ]);

    private static GuidePage Words() => new(GuideTopic.Words, GuidePicture.Still("GuideWords"),
        "Every word is timed. How it arrives, what colour it turns and how it moves are yours to choose.",
        [
            new GuideBlock.Notes([
                new(Core.Colour.LyricColourModes.Title(Core.Colour.LyricColourMode.SungSweep),
                    "The default colour: words wait in grey, then fill with two soft colours from the album cover and lift a little as they’re sung. Colours you pick are drawn exactly as picked."),
                new("Action words", "Words act out what they mean: moonlight shimmers, rush hurries, glitch stutters, free drifts loose. Paced to how long they’re sung."),
                new("Word symbols", "A small symbol beside words such as heart, rain or fire."),
                new("Instrumental breaks", "Three typing dots that move with the music fill the gap until the next line."),
            ]),
            Settings("Text › Colour", "Text"),
            Settings("Animation › Word entrances", "Animation"),
            new GuideBlock.Label("Typefaces"),
            new GuideBlock.Typefaces(),
            new GuideBlock.Text("Also any font installed on this PC, and Mix in a second typeface for a second, contrasting face."),
            Settings("Text › Typeface", "Text"),
        ]);

    private static GuidePage OpeningTitles() => new(GuideTopic.OpeningTitles, null,
        "A new song opens like a music video: its title, artist and cover, set on the wallpaper before the first line.",
        [
            new GuideBlock.Label("Song title"),
            new GuideBlock.Chips([.. SongTitleShowings.All.Select(s => s.Title())]),
            new GuideBlock.Notes([
                new(SongTitleShowing.AtStart.Title(), "The title and artist appear low on the left as the song begins, in the lyrics’ typeface, and leave before the first line is sung."),
                new(SongTitleShowing.WholeSong.Title(), "The title stays, quieter once the singing starts, so you always know what’s playing."),
                new("The album cover", "Shown beside the title unless you turn it off."),
                new("With floating lyrics", LyricStyleCopy.TitleCard),
            ]),
            new GuideBlock.Text("In Karaoke, the tray panel’s Title menu sets its own intro card and corner title."),
            Settings("Text › Shown with the lyrics", "Text"),
        ]);

    private static GuidePage Backgrounds() => new(GuideTopic.Backgrounds, GuidePicture.Still("GuideBackgrounds"),
        "Choose what sits behind the lyrics, separately for each monitor.",
        [
            new GuideBlock.Notes([.. SettingsCopy.WallpaperTypes.Where(t => t.Value != "auto").Select(t => new GuideNote(t.Title, t.Summary))]),
            new GuideBlock.Text("Custom Mix picks a background to suit each song."),
            new GuideBlock.Tip("Visualisers need System audio (Settings › Wallpaper › Music response) so Lunalyr can hear what this PC plays. It is analysed as it plays and never recorded."),
            Settings("Wallpaper", "Wallpaper"),
        ]);

    private static GuidePage Readings() => new(GuideTopic.Readings, GuidePicture.Poster(OnboardingClip.Readings),
        "Lyrics in Japanese, Chinese or Korean can show how they’re read, and lyrics that come with a translation can show it.",
        [
            new GuideBlock.Chips([.. SettingsCopy.ReadingLanguages.Where(l => l.Value is not ("automatic" or "other")).Select(l => l.Title)]),
            new GuideBlock.Notes([
                new("Under the line or in place of it", "Show the reading under the original, syllable by syllable as it’s sung, or instead of it."),
                new("Tone marks and accents", "Keep them, or leave them out for a plainer reading."),
                new("Translations", "From the lyric source when it has one, under or over its line, or at the top or bottom of the screen."),
                new("Worked out on this PC", "Readings are worked out on this PC."),
            ]),
            Settings("Romanisation & translation", "Romanisation & translation"),
        ]);

    // ---- Karaoke ----

    private static GuidePage Karaoke() => new(GuideTopic.Karaoke, GuidePicture.Still("GuideKaraokeStage"),
        "Lunalyr turns into a karaoke machine for a TV or second display, with a countdown into every verse.",
        [
            new GuideBlock.Text("Switch on Karaoke in the tray panel or in Settings › General › Karaoke. While it’s on, the tray panel shows the karaoke settings, and Full screen puts the lyrics on the display you choose (a TV, say), covering its taskbar while you keep using this PC’s own screen. Click it and press Esc to leave full screen."),
            new GuideBlock.Label("The looks"),
            new GuideBlock.KaraokeLooks(),
            new GuideBlock.Beside(GuidePicture.Still("GuideTrayKaraoke"), 200, 374, [
                new("Readings", "Readings › adds romanisation, a translation, or both."),
                new("Backgrounds", $"The song’s music video; without one, drama clips, a drawn scene ({string.Join(", ", Enum.GetValues<KaraokeScene>().Select(s => s.Title()))}), a folder of your videos, or your wallpaper."),
                new("Title", "A card through the intro, then small in a corner, or either alone."),
                new("Font", "Karaoke’s own rounded face, or your lyric font."),
            ]),
        ]);

    private static GuidePage SingFromPhone() => new(GuideTopic.SingFromPhone, null,
        "Karaoke follows AirPlay, so anyone can sing along from Apple Music on their iPhone.",
        [
            new GuideBlock.Text(KaraokeGuideCopy.Lead),
            new GuideBlock.Steps([.. KaraokeGuideCopy.Steps.Select(s => $"{s.Title}. {s.Detail}")]),
            new GuideBlock.Tip($"{KaraokeGuideCopy.Reopen} in the tray panel, and beside Karaoke in Settings, walks you through it."),
            new GuideBlock.Notes([
                new(MusicPlayersCopy.ReceiveAirPlay, MusicPlayersCopy.ReceiveAirPlayDescription),
                new("Karaoke videos in a browser", KaraokeGuideCopy.Video),
            ]),
            Settings("General › Receive AirPlay", "General"),
        ]);

    // ---- Around your PC ----

    private static GuidePage Tray() => new(GuideTopic.Tray, null,
        "Click the crescent by the clock. Everything you change often is one click away.",
        [
            new GuideBlock.Beside(GuidePicture.Still("GuideTrayFlyout"), 200, 374, [
                new("The song and the line", "Controls, the line being sung and the next, and where the lyrics came from."),
                new("Lyric timing", "Earlier and Later move the lyrics a tenth of a second, remembered for that recording. Tap to sync… times them by hand."),
                new("Wallpaper", "Every wallpaper type as a tile, the layout, and Pause, Readings, Credits and Lyric card."),
                new("Search YouTube…", "Pick the music video for the song playing."),
                new("Settings… and Quit", "At its foot, also Ctrl+, and Ctrl+Q while it’s open."),
            ]),
            new GuideBlock.Tip($"Turn on {ExtrasCopy.TrayTitle} (Settings › General › {ExtrasCopy.TrayTitle}) to see the line being sung beside the clock."),
            new GuideBlock.Text("Right-click the crescent for Open Settings, Pause wallpaper and Quit Lunalyr."),
        ]);

    private static GuidePage Floating() => new(GuideTopic.Floating, null,
        "Show the lyrics over your apps instead of on the desktop, for when your windows cover the wallpaper.",
        [
            new GuideBlock.Notes([
                new("Desktop, Floating or Both", "Choose per display under Displays: lyrics on the desktop, floating over your apps, both, or none."),
                new("Their own style", "Floating lyrics keep a style of their own; Editing picks which style the settings change."),
                new("Size and place", "Text size, a shade behind the words, a place on screen, and Edit position… to drag the lyrics where you want them."),
                new("The title card", LyricStyleCopy.TitleCard),
            ]),
            new GuideBlock.Text(FloatingCopy.LockedCaption + " They fade while the pointer is over them."),
            Settings("Text › Size and place", "floating"),
        ]);

    private static GuidePage DesktopPlayer() => new(GuideTopic.DesktopPlayer, GuidePicture.Still("GuidePlayer"),
        "A player on your desktop, under your windows, in the album’s colours.",
        [
            new GuideBlock.Notes([
                new("Rest the pointer", "On an uncovered part of the desktop to see what’s playing, with its controls."),
                new("The seek bar", "Drag it to move through the song; the lyrics follow."),
                new("Your Windows settings", "Animation effects, transparency effects and contrast themes change how it looks."),
            ]),
            Settings("General › Show player on hover", "General"),
        ]);

    private static GuidePage LyricCards() => new(GuideTopic.LyricCards, null,
        "Turn the line you’re hearing into a picture or a short clip in the song’s colours, ready to share.",
        [
            new GuideBlock.Beside(GuidePicture.Still("GuideLyricCard"), 240, 300, [
                new("Pick the lines", "The line being sung is chosen; click more lines, or Whole song."),
                new("Picture or clip", "Make a PNG, a GIF or a short MP4 that plays the lines as they were sung, then Save… or Copy."),
                new("Its look", "Follow the wallpaper’s layout or pick one; album colours or your own picture, GIF or video behind it."),
                new("Sound", "A clip can carry the song, a background video’s own sound, or audio files you add."),
            ]),
            Settings("Discord & sharing › Lyric card", "Discord & sharing"),
            new GuideBlock.Text("The tray panel’s Lyric card tile opens it too."),
        ]);

    private static GuidePage Discord() => new(GuideTopic.Discord, GuidePicture.Discord,
        "Show friends what you’re singing.",
        [
            new GuideBlock.Label("Discord status"),
            new GuideBlock.Chips([.. ExtrasCopy.StatusTexts.Select(t => t.Title)]),
            new GuideBlock.Text("Your Discord status shows the line being sung, the song or the artist. It needs the Discord desktop app, and it’s off until you turn it on."),
            new GuideBlock.Notes([
                new("Buttons", "Play this song and Get Lunalyr buttons on your profile, for your friends."),
                new("While paused", "Keep showing while paused, or clear the status when the music stops."),
                new(ExtrasCopy.LyricLead, ExtrasCopy.LyricLeadCaption),
            ]),
            Settings("Discord & sharing › Discord", "Discord & sharing"),
        ]);

    // ---- Lyrics and players ----

    private static GuidePage Sources() => new(GuideTopic.Sources, null,
        $"{LyricSourceInfo.All.Count} lyric services, asked together. The best-timed lyrics win.",
        [
            new GuideBlock.Text("Lunalyr asks the lyric services you have turned on and keeps the best-timed result: word-by-word timing beats line timing, whatever the source. Choose by decides between the rest."),
            new GuideBlock.Sources(),
            new GuideBlock.Notes([
                new("Search for other lyrics", "Ask every source again with your own title and artist, and pick another result for this song."),
                new("Your own files", "Import an LRC or TTML file; lyrics Lyrimuse saved are read too."),
                new("Reorder or turn off", "Move sources into your own order, or switch any off."),
            ]),
            Settings("Timing & sources › Sources", "Timing & sources"),
        ]);

    private static GuidePage Players() => new(GuideTopic.Players, null,
        "Lunalyr follows the apps you already use.",
        [
            new GuideBlock.Label("Apps and browsers"),
            new GuideBlock.Text("Any player that shares what it plays with Windows: music apps such as Spotify and Apple Music, other players, and web players in your browser alike."),
            new GuideBlock.Label("AirPlay"),
            new GuideBlock.Text(MusicPlayersCopy.ReceiveAirPlayDescription),
            new GuideBlock.Notes([
                new("Music player", "Follow whichever player is playing, or choose one."),
                new("Lyric timing per recording", "Nudges you make are remembered for that recording, in whichever player."),
                new("Reading, not controlling", "Lunalyr only reads the song and its position. It controls playback only when you use its own buttons."),
            ]),
            Settings("General › Player", "General"),
        ]);

    // ---- Help ----

    private static GuidePage Accessibility() => new(GuideTopic.Accessibility, null,
        "Lunalyr follows the accessibility settings you already have in Windows.",
        [
            new GuideBlock.Notes([
                new("Animation effects", "With Animation effects off in Windows, lyrics keep still and the music video shows a still, unless you turn off Follow Windows’ Animation effects."),
                new("Beat flashes", "Visualiser beat flashes always follow Windows: with Animation effects off they are off and brightness changes are limited."),
                new("Transparency and contrast", "The desktop player turns solid without transparency effects, and a contrast theme draws it in the theme’s own colours."),
                new("Narrator and the keyboard", "Settings, the welcome, the tray panel and this guide work with Narrator and keyboard navigation."),
                new("Lyric size", "Make the lyrics larger in Settings › Text › Lyric size."),
            ]),
            Settings("General › Follow Windows’ Animation effects", "General"),
            new GuideBlock.Place("Windows Settings › Accessibility › Visual effects", null),
        ]);

    private static GuidePage Privacy() => new(GuideTopic.Privacy, null,
        "What Lunalyr reads, what it sends, and what stays on this PC.",
        [
            new GuideBlock.Notes([
                new("No music account", "Lunalyr only reads what your players share with Windows and never asks for a music account."),
                new("To find lyrics", "The lyric services you switch on receive the song’s title, artist and length. To search under an artist’s other names, MusicBrainz receives the artist’s name."),
                new("Discord’s cover", "With the album cover on, Discord status looks the cover up by song and artist."),
                new("Sound stays on this PC", "System audio is analysed as it plays and never recorded."),
                new("Readings", "Readings are worked out on this PC."),
                new("Off until you turn them on", "Discord status and Receive AirPlay."),
                new("Playback", "Lunalyr controls playback only when you use its own buttons."),
            ]),
            new GuideBlock.Text("While Check for updates automatically is on, Lunalyr asks once a day whether a new version is out."),
        ]);

    private static GuidePage Updating() => new(GuideTopic.Updating, null,
        "Lunalyr updates itself when you say so, and keeps your settings when you remove it, in case you come back.",
        [
            new GuideBlock.Label("Updates"),
            new GuideBlock.Text("Once a day Lunalyr checks quietly for a new release, downloads it and checks it. Then the tray menu offers Restart to update; nothing installs until you choose."),
            Settings("General › Check for updates automatically", "General"),
            new GuideBlock.Label("Uninstall"),
            new GuideBlock.Text("Open Windows Settings › Apps › Installed apps, find Lunalyr and choose Uninstall. Your settings, saved lyrics and logs stay in Lunalyr’s data folder; delete it too to remove everything:"),
            new GuideBlock.Code(@"%LOCALAPPDATA%\Lunalyr"),
        ]);

    private static GuidePage Faq() => new(GuideTopic.Faq, null,
        "Answers to what people ask most. Click a question to open it.",
        [
            new GuideBlock.Faq([
                new("No lyrics appear", [
                    new GuideBlock.Text("Make sure a song is playing in a player that shares what it plays with Windows, and that Settings › General › Player follows it."),
                    new GuideBlock.Text("The tray panel shows where lyrics came from. If no source had them, turn on more in Settings › Timing & sources › Sources, or import an LRC or TTML file."),
                ]),
                new("The wrong lyrics, or lyrics early or late", [
                    new GuideBlock.Text("Search for other lyrics (Settings › Timing & sources) picks another result. For timing, use Earlier and Later in the tray panel, or Tap to sync…; it’s saved for that recording. A music video out of step has its own Earlier and Later there."),
                ]),
                new("The visualiser doesn’t hear the music", [
                    new GuideBlock.Text("Turn on System audio in Settings › Wallpaper › Music response, and look under Audio setup and diagnostics."),
                    new GuideBlock.Text("Reporting a bug? Include Copy diagnostics from Settings › Performance."),
                ]),
                new("I can’t find the tray icon", [
                    new GuideBlock.Text("Windows may keep it behind the ^ arrow by the clock. Opening Lunalyr again from the Start menu opens Settings."),
                ]),
                new("Windows protected your PC", [
                    new GuideBlock.Text("Lunalyr isn’t signed yet, so SmartScreen warns about the installer. Click More info, then Run anyway."),
                ]),
                new("Lunalyr uses a lot of CPU, GPU or battery", [
                    new GuideBlock.Text("In Settings › Performance, choose a lower Frame rate, set what happens On battery and keep Pause fully covered wallpapers on. Visualisers, music videos and GPU effects cost more than Line patterns, Colour only or Your wallpaper. Close Settings when you’re not using it: its live preview renders too."),
                ]),
                new("Is there a version for Mac?", [
                    new GuideBlock.Text("Yes: Lunalyr for Mac is on the same release page."),
                ]),
            ]),
        ]);
}
