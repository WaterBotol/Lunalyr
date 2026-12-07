// The tray panel's karaoke rows while Karaoke is on (the Mac's MenuBarKaraokeRows, MenuBarKaraoke.swift, Test Builds
// 180–191: 23fe510, b9f8b37, 8235b70, 063c541): Layout ›, Font ›, Readings ›, Title ›, Background ›, Full screen ›,
// Scoring, Microphones ›, Karaoke Controls…; How to Sing Along… is the panel's own row under them. Each row's value and
// submenu come from the settings (and, for Full screen and Microphones, from the parts that own them); a choice is a
// change to the settings, worked out here so the tray only draws.

using Lunalyr.Core.Compositions;
using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Flyout;

/// <summary>What a karaoke row is.</summary>
public enum KaraokeRowKind
{
    /// <summary>A name, its value, and a submenu (the Mac's <c>MenuPanelSubmenuRow</c>).</summary>
    Submenu,
    /// <summary>A switch (the Mac's <c>QuickToggle</c>).</summary>
    Toggle,
    /// <summary>A grey note under the row before it (the Mac's <c>MenuPanelCaption</c>).</summary>
    Caption,
    /// <summary>A row that opens something (the Mac's <c>MenuPanelRow</c>).</summary>
    Action,
}

/// <summary>One karaoke row.</summary>
public sealed record KaraokeRow(string Id, KaraokeRowKind Kind, string Title, string Value = "", string? Help = null, bool IsOn = false)
{
    /// <summary>A submenu's items (read again as it opens).</summary>
    public IReadOnlyList<KaraokeMenuItem> Items { get; init; } = [];
}

/// <summary>What the rows read besides the settings: the parts that own Full screen, Microphones and Karaoke Controls.</summary>
public sealed record KaraokePanelSources
{
    /// <summary>Full screen's displays and what is covered, or null: the row isn't shown.</summary>
    public IKaraokeFullScreen? Screen { get; init; }

    /// <summary>The Microphones row's source, or null: the row isn't shown.</summary>
    public IKaraokeMicrophones? Microphones { get; init; }

    /// <summary>Whether this build has the Karaoke Controls window.</summary>
    public bool HasControls { get; init; }

    /// <summary>Whether a folder of videos can be played (My Videos picks one first when not).</summary>
    public Func<string?, bool> FolderUsable { get; init; } = KaraokePanel.FolderExists;
}

/// <summary>What choosing a karaoke item does: new settings, a folder to pick first, or something the tray hands on.</summary>
public sealed record KaraokeChoice(AppSettings? Settings, bool PickFolder = false);

/// <summary>The karaoke rows and their choices.</summary>
public static class KaraokePanel
{
    public const string LayoutRow = "layout", FontRow = "font", ReadingsRow = "readings", TitleRow = "title",
        BackgroundRow = "background", FullScreenRow = "fullScreen", FullScreenCaption = "fullScreenCaption", ScoringRow = "scoring",
        MicrophonesRow = "microphones", ScoringCaption = "scoringCaption", PrivacyCaption = "privacy", ControlsRow = "controls";

    /// <summary>Background's "Choose Video Folder…" item, and Full screen's "Off".</summary>
    public const string FolderItem = "folder", OffItem = "off";

    public const string LayoutHelp = "How the karaoke lyrics are set";
    public const string FontRounded = "Karaoke (Rounded)", FontLyric = "My Lyric Font";
    public const string FontRoundedHelp = "M PLUS Rounded 1c, for Latin and Japanese alike";
    public const string ReadingsHelp = "Romanisation and translation under each karaoke line";
    public const string TitleHelp = "Where the song’s title goes: a card through the intro, then small in a corner";
    public const string BackgroundHelp = "What plays behind the karaoke lyrics";
    public const string FullScreenHelp = "Covers a display, taskbar too, with the karaoke screen";
    public const string FullScreenNote = "Covers the whole screen, taskbar too. Click it and press Esc, or turn it off here.";
    public const string ScoringHelp =
        "Scores your singing from the microphone: on the lines, on time, steady and expressive (there is no melody to check the notes against)";
    public const string MicrophonesHelp =
        "Pick each microphone to score or hear; use mics alone, such as a mixer's AUX send into a USB interface";

    /// <summary>Under the Microphones row: when the mics listen, and that nothing is kept (the Mac's, for this PC).</summary>
    public const string PrivacyLine = "Listens only while Scoring or Hear mics is on. Nothing is recorded or leaves this PC.";

    public const string ControlsTitle = "Karaoke Controls…";
    public const string ControlsHelp = "Names, levels and effects for each mic, the karaoke settings and the top scores, in a window";

    /// <summary>Whether <paramref name="folder"/> names a folder that is there.</summary>
    public static bool FolderExists(string? folder) => !string.IsNullOrWhiteSpace(folder) && Directory.Exists(folder);

    /// <summary>The rows for <paramref name="settings"/>, top to bottom.</summary>
    public static IReadOnlyList<KaraokeRow> Rows(AppSettings settings, KaraokePanelSources sources)
    {
        ArgumentNullException.ThrowIfNull(settings);
        ArgumentNullException.ThrowIfNull(sources);
        var rows = new List<KaraokeRow>
        {
            new(LayoutRow, KaraokeRowKind.Submenu, "Layout", settings.KaraokeLookChoice.Title(), LayoutHelp) { Items = LayoutItems(settings) },
            new(FontRow, KaraokeRowKind.Submenu, "Font", settings.KaraokeLyricFont ? FontLyric : "Karaoke") { Items = FontItems(settings) },
            new(ReadingsRow, KaraokeRowKind.Submenu, "Readings", settings.KaraokeReadingsInForce.Title(), ReadingsHelp) { Items = ReadingsItems(settings) },
            new(TitleRow, KaraokeRowKind.Submenu, "Title", settings.KaraokeTitleChoice.Title(), TitleHelp) { Items = TitleItems(settings) },
            new(BackgroundRow, KaraokeRowKind.Submenu, "Background", BackgroundValue(settings), BackgroundHelp) { Items = BackgroundItems(settings) },
        };
        if (sources.Screen is { } screen)
        {
            var raised = screen.Raised;
            rows.Add(new(FullScreenRow, KaraokeRowKind.Submenu, "Full screen", raised?.Name ?? "Off", FullScreenHelp)
            {
                Items = FullScreenItems(settings, screen.Displays()),
            });
            if (raised is not null) rows.Add(new(FullScreenCaption, KaraokeRowKind.Caption, FullScreenNote));
        }
        // Scoring listens to the microphone, so it waits to be switched on.
        rows.Add(new(ScoringRow, KaraokeRowKind.Toggle, "Scoring", Help: ScoringHelp, IsOn: settings.KaraokeScoring));
        if ((settings.KaraokeScoring || settings.KaraokeHearMics) && sources.Microphones is { } mics)
        {
            rows.Add(new(MicrophonesRow, KaraokeRowKind.Submenu, "Microphones", mics.Value, MicrophonesHelp));
            if (settings.KaraokeScoring && mics.ScoringCaption is { Length: > 0 } caption) rows.Add(new(ScoringCaption, KaraokeRowKind.Caption, caption));
            rows.Add(new(PrivacyCaption, KaraokeRowKind.Caption, PrivacyLine));
        }
        if (sources.HasControls) rows.Add(new(ControlsRow, KaraokeRowKind.Action, ControlsTitle, Help: ControlsHelp));
        return rows;
    }

    /// <summary>Layout ›: the looks this build draws, the one picked checked.</summary>
    public static IReadOnlyList<KaraokeMenuItem> LayoutItems(AppSettings settings) =>
        [.. KaraokeLooks.Offered.Select(look => new KaraokeMenuItem(look.Raw(), look.Title(), settings.KaraokeLookChoice == look))];

    /// <summary>Font ›: karaoke's own rounded face, or the lyric font.</summary>
    public static IReadOnlyList<KaraokeMenuItem> FontItems(AppSettings settings) =>
    [
        new("karaoke", FontRounded, !settings.KaraokeLyricFont, Help: FontRoundedHelp),
        new("lyric", FontLyric, settings.KaraokeLyricFont),
    ];

    /// <summary>Readings ›: Off, Romanisation, Translation, Both, the choice in force checked; then the footnote.</summary>
    public static IReadOnlyList<KaraokeMenuItem> ReadingsItems(AppSettings settings)
    {
        var shown = settings.KaraokeReadingsInForce;
        return
        [
            .. KaraokeChoices.ReadingsModes.Select(mode => new KaraokeMenuItem(mode.Raw(), mode.Title(), shown == mode)),
            KaraokeMenuItem.Separator("readings"),
            KaraokeMenuItem.Header(KaraokeChoices.ReadingsFootnote, "readingsNote"),
        ];
    }

    /// <summary>Title ›: the modes, then the corners (only for a mode with a corner).</summary>
    public static IReadOnlyList<KaraokeMenuItem> TitleItems(AppSettings settings)
    {
        var mode = settings.KaraokeTitleChoice;
        return
        [
            .. KaraokeChoices.TitleModes.Select(m => new KaraokeMenuItem(m.Raw(), m.Title(), mode == m)),
            KaraokeMenuItem.Separator("corner"),
            .. KaraokeChoices.Corners.Select(c => new KaraokeMenuItem("corner." + c.Raw(), $"Corner: {c.Title()}",
                                                                       settings.KaraokeCornerChoice == c, mode.Corner())),
        ];
    }

    /// <summary>Background's value: Music Video, Dramas, the scene, the folder's name, or My Wallpaper.</summary>
    public static string BackgroundValue(AppSettings settings) => settings.KaraokeBackgroundChoice switch
    {
        KaraokeBackground.MusicVideo => "Music Video",
        KaraokeBackground.Dramas => "Dramas",
        KaraokeBackground.Scene => settings.KaraokeSceneChoice.Title(),
        KaraokeBackground.MyVideos => FolderName(settings.KaraokeVideoFolder) ?? "My Videos",
        _ => "My Wallpaper",
    };

    private static string? FolderName(string? folder)
    {
        if (string.IsNullOrWhiteSpace(folder)) return null;
        var name = Path.GetFileName(folder.TrimEnd(Path.DirectorySeparatorChar, Path.AltDirectorySeparatorChar));
        return name.Length > 0 ? name : folder;
    }

    /// <summary>Background ›: what plays behind, the scenes, and Choose Video Folder….</summary>
    public static IReadOnlyList<KaraokeMenuItem> BackgroundItems(AppSettings settings)
    {
        var background = settings.KaraokeBackgroundChoice;
        return
        [
            new(KaraokeBackground.MusicVideo.Raw(), "Music Video, Else Dramas", background == KaraokeBackground.MusicVideo,
                Help: "The song’s music video; while it has none, K-drama clips from YouTube, muted; else the scene below"),
            new(KaraokeBackground.Dramas.Raw(), "Dramas", background == KaraokeBackground.Dramas,
                Help: "Random parts of long K-drama compilations, streamed muted from YouTube, a new cut every 20–30 seconds"),
            new(KaraokeBackground.Scene.Raw(), "Scene Only", background == KaraokeBackground.Scene),
            new(KaraokeBackground.MyVideos.Raw(), "My Videos", background == KaraokeBackground.MyVideos,
                Help: "Videos from a folder you choose, muted, one after another"),
            new(KaraokeBackground.Wallpaper.Raw(), "My Wallpaper", background == KaraokeBackground.Wallpaper,
                Help: "The wallpaper you chose, as without Karaoke"),
            KaraokeMenuItem.Separator("scenes"),
            .. KaraokeChoices.Scenes.Select(scene => new KaraokeMenuItem("scene." + scene.Raw(), scene.Title(), settings.KaraokeSceneChoice == scene)),
            KaraokeMenuItem.Separator(FolderItem + "Separator"),
            new(FolderItem, "Choose Video Folder…"),
        ];
    }

    /// <summary>Full screen ›: Off, then each display, the one saved checked.</summary>
    public static IReadOnlyList<KaraokeMenuItem> FullScreenItems(AppSettings settings, IReadOnlyList<KaraokeDisplay> displays) =>
    [
        new(OffItem, "Off", settings.KaraokeScreen is null),
        KaraokeMenuItem.Separator("displays"),
        .. displays.Select(display => new KaraokeMenuItem(display.Id, display.Name, settings.KaraokeScreen == display.Id)),
    ];

    /// <summary>
    /// <paramref name="item"/> of <paramref name="row"/> chosen: the settings it makes (null: nothing to change here), or
    /// a folder to pick first (My Videos with no usable folder, and Choose Video Folder…). Full screen, Microphones and
    /// Scoring's switch are carried out by the tray.
    /// </summary>
    public static KaraokeChoice Choose(AppSettings settings, string row, string item, KaraokePanelSources sources)
    {
        ArgumentNullException.ThrowIfNull(settings);
        ArgumentNullException.ThrowIfNull(sources);
        switch (row)
        {
            case LayoutRow when KaraokeChoices.ParseLook(item) is { } look:
                return new(settings with { KaraokeLook = look.Raw() });
            case FontRow:
                return new(settings with { KaraokeLyricFont = item == "lyric" });
            case ReadingsRow when KaraokeChoices.ParseReadingsMode(item) is { } mode:
                return new(settings with { KaraokeReadings = mode.Raw() });
            case TitleRow when item.StartsWith("corner.", StringComparison.Ordinal):
                return KaraokeChoices.ParseCorner(item["corner.".Length..]) is { } corner && settings.KaraokeTitleChoice.Corner()
                    ? new(settings with { KaraokeTitleCorner = corner.Raw() })
                    : new(null);
            case TitleRow when KaraokeChoices.ParseTitleMode(item) is { } title:
                return new(settings with { KaraokeTitle = title.Raw() });
            case BackgroundRow when item == FolderItem:
                return new(null, PickFolder: true);
            case BackgroundRow when item.StartsWith("scene.", StringComparison.Ordinal):
                return KaraokeChoices.ParseScene(item["scene.".Length..]) is { } scene ? new(settings with { KaraokeScene = scene.Raw() }) : new(null);
            case BackgroundRow when KaraokeChoices.ParseBackground(item) is { } background:
                if (background == KaraokeBackground.MyVideos && !sources.FolderUsable(settings.KaraokeVideoFolder)) return new(null, PickFolder: true);
                return new(settings with { KaraokeBackground = background.Raw() });
            case ScoringRow:
                return new(settings with { KaraokeScoring = !settings.KaraokeScoring });
            default:
                return new(null);
        }
    }

    /// <summary>A folder picked for My Videos: it is kept and played.</summary>
    public static AppSettings WithVideoFolder(AppSettings settings, string folder)
    {
        ArgumentNullException.ThrowIfNull(settings);
        return settings with { KaraokeVideoFolder = folder, KaraokeBackground = KaraokeBackground.MyVideos.Raw() };
    }
}
