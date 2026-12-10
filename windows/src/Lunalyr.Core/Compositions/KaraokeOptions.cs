// Karaoke mode's own choices, ported from the Mac's KaraokeOptions.swift and KaraokeLyricOptions.swift (Test Builds
// 180–191, f7405ad, 23fe510, 063c541; Lunalyr's own lines): the layout, the title, the background, the scene, readings
// and duet parts, with the Mac's raw values (the settings keep them) and its menu titles. The settings themselves are in
// Lunalyr.Shell's AppSettings.Karaoke.cs; the renderer gets them through KaraokeSceneOptions.

namespace Lunalyr.Core.Compositions;

/// <summary>How the karaoke lyrics are set (Mac <c>KaraokeLook</c>).</summary>
public enum KaraokeLook
{
    /// <summary>Two rows in the lower third, staggered (karaoke rooms).</summary>
    Stage,
    /// <summary>Two centred rows of white outlined letters that light up with a glow.</summary>
    Neon,
    /// <summary>The line being sung centred on a dark band along the foot, the next one smaller under it.</summary>
    Band,
    /// <summary>The line being sung large on the left, the one before above and the next two below, rolling up.</summary>
    Scroll,
    /// <summary>The lyric layout Text messages as karaoke (drawn by that layout's karaoke look).</summary>
    TextMessages,
}

/// <summary>Where the song's title goes in Karaoke mode (Mac <c>KaraokeTitleMode</c>).</summary>
public enum KaraokeTitleMode
{
    IntroThenCorner,
    IntroOnly,
    CornerOnly,
    Off,
}

/// <summary>Which top corner the small title sits in (Mac <c>KaraokeOptions.Corner</c>).</summary>
public enum KaraokeTitleCorner
{
    TopLeading,
    TopTrailing,
}

/// <summary>What plays behind the karaoke lyrics (Mac <c>KaraokeBackground</c>).</summary>
public enum KaraokeBackground
{
    /// <summary>The song's music video; while it has none, the drama compilations; else the scene.</summary>
    MusicVideo,
    /// <summary>Always the drama compilations (the scene when none will play).</summary>
    Dramas,
    /// <summary>Always the scene.</summary>
    Scene,
    /// <summary>Videos from a folder the user picked, muted, one after another.</summary>
    MyVideos,
    /// <summary>Whatever wallpaper was chosen before.</summary>
    Wallpaper,
}

/// <summary>A scene drawn in code, for a song with no music video (Mac <c>KaraokeScene</c>).</summary>
public enum KaraokeScene
{
    City,
    Rain,
    Sea,
    Aurora,
    Highway,
}

/// <summary>What is set under each karaoke line (Mac <c>KaraokeReadingsMode</c>).</summary>
public enum KaraokeReadingsMode
{
    Off,
    Romanisation,
    Translation,
    Both,
}

/// <summary>Where a duet's parts come from (Mac <c>KaraokeDuetParts</c>).</summary>
public enum KaraokeDuetParts
{
    /// <summary>The lyrics' own singer marks (Apple's TTML, Lyrics+); lyrics without them are sung in one colour.</summary>
    FromLyrics,
    /// <summary>Lines take turns: the top row's lines are the main part, the bottom row's the duet part.</summary>
    AlternateLines,
    /// <summary>One colour throughout.</summary>
    Off,
}

/// <summary>A colour kept as sRGB components 0–1, drawn exactly as picked (Mac <c>KaraokeRGB</c>).</summary>
public readonly record struct KaraokeRgb(double Red, double Green, double Blue)
{
    /// <summary>Coral, round 2's part-2 colour: the default duet colour.</summary>
    public static KaraokeRgb Coral { get; } = new(1.0, 0.43, 0.36);

    /// <summary>Each component clamped to 0–1 (anything not a number is 0).</summary>
    public KaraokeRgb Clamped() => new(Unit(Red), Unit(Green), Unit(Blue));

    private static double Unit(double value) => double.IsFinite(value) ? Math.Clamp(value, 0, 1) : 0;
}

/// <summary>The Mac's raw values and titles for the karaoke choices.</summary>
public static class KaraokeChoices
{
    public static IReadOnlyList<KaraokeLook> Looks { get; } = Enum.GetValues<KaraokeLook>();
    public static IReadOnlyList<KaraokeTitleMode> TitleModes { get; } = Enum.GetValues<KaraokeTitleMode>();
    public static IReadOnlyList<KaraokeTitleCorner> Corners { get; } = Enum.GetValues<KaraokeTitleCorner>();
    public static IReadOnlyList<KaraokeBackground> Backgrounds { get; } = Enum.GetValues<KaraokeBackground>();
    public static IReadOnlyList<KaraokeScene> Scenes { get; } = Enum.GetValues<KaraokeScene>();
    public static IReadOnlyList<KaraokeReadingsMode> ReadingsModes { get; } = Enum.GetValues<KaraokeReadingsMode>();
    public static IReadOnlyList<KaraokeDuetParts> DuetPartsChoices { get; } = Enum.GetValues<KaraokeDuetParts>();

    // ---- Raw values (the Mac's, as the settings keep them) ----

    public static string Raw(this KaraokeLook look) => look switch
    {
        KaraokeLook.Neon => "neon",
        KaraokeLook.Band => "band",
        KaraokeLook.Scroll => "scroll",
        KaraokeLook.TextMessages => "textMessages",
        _ => "stage",
    };

    public static string Raw(this KaraokeTitleMode mode) => mode switch
    {
        KaraokeTitleMode.IntroOnly => "introOnly",
        KaraokeTitleMode.CornerOnly => "cornerOnly",
        KaraokeTitleMode.Off => "off",
        _ => "introThenCorner",
    };

    public static string Raw(this KaraokeTitleCorner corner) => corner == KaraokeTitleCorner.TopTrailing ? "topTrailing" : "topLeading";

    public static string Raw(this KaraokeBackground background) => background switch
    {
        KaraokeBackground.Dramas => "dramas",
        KaraokeBackground.Scene => "scene",
        KaraokeBackground.MyVideos => "myVideos",
        KaraokeBackground.Wallpaper => "wallpaper",
        _ => "musicVideo",
    };

    public static string Raw(this KaraokeScene scene) => scene switch
    {
        KaraokeScene.Rain => "rain",
        KaraokeScene.Sea => "sea",
        KaraokeScene.Aurora => "aurora",
        KaraokeScene.Highway => "highway",
        _ => "city",
    };

    public static string Raw(this KaraokeReadingsMode mode) => mode switch
    {
        KaraokeReadingsMode.Romanisation => "romanisation",
        KaraokeReadingsMode.Translation => "translation",
        KaraokeReadingsMode.Both => "both",
        _ => "off",
    };

    public static string Raw(this KaraokeDuetParts parts) => parts switch
    {
        KaraokeDuetParts.AlternateLines => "alternateLines",
        KaraokeDuetParts.Off => "off",
        _ => "fromLyrics",
    };

    public static KaraokeLook? ParseLook(string? raw) => Parse(raw, Looks, Raw);
    public static KaraokeTitleMode? ParseTitleMode(string? raw) => Parse(raw, TitleModes, Raw);
    public static KaraokeTitleCorner? ParseCorner(string? raw) => Parse(raw, Corners, Raw);
    public static KaraokeBackground? ParseBackground(string? raw) => Parse(raw, Backgrounds, Raw);
    public static KaraokeScene? ParseScene(string? raw) => Parse(raw, Scenes, Raw);
    public static KaraokeReadingsMode? ParseReadingsMode(string? raw) => Parse(raw, ReadingsModes, Raw);
    public static KaraokeDuetParts? ParseDuetParts(string? raw) => Parse(raw, DuetPartsChoices, Raw);

    private static T? Parse<T>(string? raw, IReadOnlyList<T> all, Func<T, string> rawOf) where T : struct, Enum
    {
        if (raw is null) return null;
        foreach (var value in all)
            if (string.Equals(rawOf(value), raw, StringComparison.Ordinal)) return value;
        return null;
    }

    // ---- Titles (the Mac's menu words) ----

    public static string Title(this KaraokeLook look) => look switch
    {
        KaraokeLook.Neon => "Neon",
        KaraokeLook.Band => "Band",
        KaraokeLook.Scroll => "Scroll",
        KaraokeLook.TextMessages => "Text messages",
        _ => "Stage",
    };

    public static string Title(this KaraokeTitleMode mode) => mode switch
    {
        KaraokeTitleMode.IntroOnly => "Intro only",
        KaraokeTitleMode.CornerOnly => "Corner only",
        KaraokeTitleMode.Off => "Off",
        _ => "Intro, then corner",
    };

    public static string Title(this KaraokeTitleCorner corner) => corner == KaraokeTitleCorner.TopTrailing ? "Top Right" : "Top Left";

    public static string Title(this KaraokeScene scene) => scene switch
    {
        KaraokeScene.Rain => "Rain on Glass",
        KaraokeScene.Sea => "Sunset Sea",
        KaraokeScene.Aurora => "Aurora",
        KaraokeScene.Highway => "Highway",
        _ => "City at Night",
    };

    public static string Title(this KaraokeReadingsMode mode) => mode switch
    {
        KaraokeReadingsMode.Romanisation => "Romanisation",
        KaraokeReadingsMode.Translation => "Translation",
        KaraokeReadingsMode.Both => "Both",
        _ => "Off",
    };

    public static string Title(this KaraokeDuetParts parts) => parts switch
    {
        KaraokeDuetParts.AlternateLines => "Alternate Lines",
        KaraokeDuetParts.Off => "Off",
        _ => "From the Lyrics",
    };

    // ---- Behaviour ----

    /// <summary>The title card shows through the intro.</summary>
    public static bool Intro(this KaraokeTitleMode mode) => mode is KaraokeTitleMode.IntroThenCorner or KaraokeTitleMode.IntroOnly;

    /// <summary>The small title sits in a corner.</summary>
    public static bool Corner(this KaraokeTitleMode mode) => mode is KaraokeTitleMode.IntroThenCorner or KaraokeTitleMode.CornerOnly;

    /// <summary>The romanisation is set under the line, wiped with it.</summary>
    public static bool Romanises(this KaraokeReadingsMode mode) => mode is KaraokeReadingsMode.Romanisation or KaraokeReadingsMode.Both;

    /// <summary>The translation is set under that, smaller and never wiped.</summary>
    public static bool Translates(this KaraokeReadingsMode mode) => mode is KaraokeReadingsMode.Translation or KaraokeReadingsMode.Both;

    /// <summary>
    /// The choice in force: the one picked, or, with none picked, Romanisation when Settings › Lyrics shows readings,
    /// otherwise Off (Mac <c>KaraokeReadingsMode.effective</c>).
    /// </summary>
    public static KaraokeReadingsMode Effective(KaraokeReadingsMode? picked, bool settingsShowReadings) =>
        picked ?? (settingsShowReadings ? KaraokeReadingsMode.Romanisation : KaraokeReadingsMode.Off);

    /// <summary>
    /// The Readings menu's footnote: the romanisation's language is Settings'. The Mac's text names "Settings › Lyrics ›
    /// Language", a page it no longer has; Windows names the page Language is on (Romanisation &amp; translation).
    /// </summary>
    public const string ReadingsFootnote = "Romanisation uses Settings › Romanisation & translation › Language";
}

/// <summary>
/// Karaoke's choices as the renderer draws them, carried by every scene while Karaoke is on (the Mac's views read
/// <c>KaraokeOptions.shared</c>; Windows' layers never read settings). The background is the shell's business
/// (<c>AppController</c>'s karaoke background hook); scoring's live state arrives separately.
/// </summary>
public sealed record KaraokeSceneOptions
{
    public static KaraokeSceneOptions Default { get; } = new();

    public KaraokeLook Look { get; init; } = KaraokeLook.Stage;
    public KaraokeTitleMode Title { get; init; } = KaraokeTitleMode.IntroThenCorner;
    public KaraokeTitleCorner Corner { get; init; } = KaraokeTitleCorner.TopLeading;

    /// <summary>Set in the lyric font instead of karaoke's own (the panel's Font › My Lyric Font).</summary>
    public bool UsesLyricFont { get; init; }

    /// <summary>Readings › in force (already resolved against Settings › Lyrics).</summary>
    public KaraokeReadingsMode Readings { get; init; } = KaraokeReadingsMode.Off;

    public KaraokeDuetParts DuetParts { get; init; } = KaraokeDuetParts.FromLyrics;

    /// <summary>The duet part's sung colour, drawn exactly as picked.</summary>
    public KaraokeRgb DuetColour { get; init; } = KaraokeRgb.Coral;

    /// <summary>The word being sung lights with the singer's voice while Scoring listens.</summary>
    public bool VoiceLit { get; init; } = true;

    /// <summary>Scoring is switched on (the panel's Scoring).</summary>
    public bool Scoring { get; init; }
}
