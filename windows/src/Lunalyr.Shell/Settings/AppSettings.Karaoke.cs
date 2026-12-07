// Karaoke mode's own settings, ported from the Mac's KaraokeOptions.Keys (KaraokeOptions.swift, KaraokeLyricOptions.swift,
// KaraokeRanking.swift; Test Builds 180–191, Lunalyr's own lines): every key without "custom.", named Karaoke… as
// KaraokePlayerBefore is. Defaults are the Mac's. Values are the Mac's raw strings (KaraokeChoices); NormalizedKaraoke
// repairs anything unknown. Windows never had the Mac's single "custom.karaoke.microphone", so there is nothing to
// migrate from it.

using System.Text.Json.Serialization;
using Lunalyr.Core.Compositions;

namespace Lunalyr.Shell.Settings;

public sealed partial record AppSettings
{
    /// <summary>Karaoke's layout: "stage", "neon", "band", "scroll" or "textMessages" (Mac <c>custom.karaoke.look</c>).</summary>
    public string KaraokeLook { get; init; } = "stage";

    /// <summary>Where the song's title goes: "introThenCorner", "introOnly", "cornerOnly" or "off" (Mac <c>custom.karaoke.title</c>).</summary>
    public string KaraokeTitle { get; init; } = "introThenCorner";

    /// <summary>Which top corner the small title sits in: "topLeading" or "topTrailing" (Mac <c>custom.karaoke.titleCorner</c>).</summary>
    public string KaraokeTitleCorner { get; init; } = "topLeading";

    /// <summary>What plays behind the lyrics: "musicVideo", "dramas", "scene", "myVideos" or "wallpaper" (Mac <c>custom.karaoke.background</c>).</summary>
    public string KaraokeBackground { get; init; } = "musicVideo";

    /// <summary>The scene drawn when there is no video: "city", "rain", "sea", "aurora" or "highway" (Mac <c>custom.karaoke.scene</c>).</summary>
    public string KaraokeScene { get; init; } = "city";

    /// <summary>The folder of the user's own videos for My Videos, or null (Mac <c>custom.karaoke.videoFolder</c>).</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? KaraokeVideoFolder { get; init; }

    /// <summary>The display Karaoke covers in full screen (its display key), or null for none (Mac <c>custom.karaoke.screen</c>).</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? KaraokeScreen { get; init; }

    /// <summary>Full screen was turned off on purpose: no display is covered by itself until Karaoke is next turned on (Mac <c>custom.karaoke.screenDeclined</c>).</summary>
    public bool KaraokeScreenDeclined { get; init; }

    /// <summary>Karaoke scoring, off by default (Mac <c>custom.karaoke.scoring</c>).</summary>
    public bool KaraokeScoring { get; init; }

    /// <summary>Karaoke set in the lyric font instead of its own (Mac <c>custom.karaoke.lyricFont</c>).</summary>
    public bool KaraokeLyricFont { get; init; }

    /// <summary>The microphones scoring listens to and Hear mics plays, in Mic order (Mac <c>custom.karaoke.microphones</c>).</summary>
    public IReadOnlyList<KaraokeMicPickSetting> KaraokeMicrophones { get; init; } = [];

    /// <summary>The top scores of the last 30 days, best first (Mac <c>custom.karaoke.ranking</c>).</summary>
    public IReadOnlyList<KaraokeRankingSetting> KaraokeRanking { get; init; } = [];

    /// <summary>Hear mics through this PC, off by default (Mac <c>custom.karaoke.hearMics</c>).</summary>
    public bool KaraokeHearMics { get; init; }

    /// <summary>Each pick's volume, echo, reverb and preset, by pick id; a pick with none is fresh (Mac <c>custom.karaoke.micEffects</c>).</summary>
    public IReadOnlyDictionary<string, KaraokeMicEffectsSetting> KaraokeMicEffects { get; init; } = new Dictionary<string, KaraokeMicEffectsSetting>();

    /// <summary>The Cheer pad's sound volume, 0–1: Off (0) until set (Mac <c>custom.karaoke.cheerVolume</c>).</summary>
    public double KaraokeCheerVolume { get; init; }

    /// <summary>Cheer when a score is 90 or more, off by default (Mac <c>custom.karaoke.cheerAuto</c>).</summary>
    public bool KaraokeCheerAuto { get; init; }

    /// <summary>Readings › as picked ("off", "romanisation", "translation", "both"); null follows Settings › Lyrics (Mac <c>custom.karaoke.readings</c>).</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? KaraokeReadings { get; init; }

    /// <summary>Where duet parts come from: "fromLyrics", "alternateLines" or "off" (Mac <c>custom.karaoke.duetParts</c>).</summary>
    public string KaraokeDuetParts { get; init; } = "fromLyrics";

    /// <summary>The duet part's colour; null is coral (Mac <c>custom.karaoke.duetColour</c>).</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public KaraokeRgbSetting? KaraokeDuetColour { get; init; }

    /// <summary>Voice-lit lyrics while Scoring listens, on unless turned off (Mac <c>custom.karaoke.voiceLit</c>).</summary>
    public bool KaraokeVoiceLit { get; init; } = true;

    /// <summary>The Karaoke Controls window's frame (x, y, width, height in pixels), or null (Mac <c>custom.karaokeControlsWindow</c>).</summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public IReadOnlyList<double>? KaraokeControlsWindow { get; init; }

    // ---- Typed views ----

    [JsonIgnore] public KaraokeLook KaraokeLookChoice => KaraokeChoices.ParseLook(KaraokeLook) ?? Core.Compositions.KaraokeLook.Stage;
    [JsonIgnore] public KaraokeTitleMode KaraokeTitleChoice => KaraokeChoices.ParseTitleMode(KaraokeTitle) ?? KaraokeTitleMode.IntroThenCorner;
    [JsonIgnore] public KaraokeTitleCorner KaraokeCornerChoice => KaraokeChoices.ParseCorner(KaraokeTitleCorner) ?? Core.Compositions.KaraokeTitleCorner.TopLeading;
    [JsonIgnore] public KaraokeBackground KaraokeBackgroundChoice => KaraokeChoices.ParseBackground(KaraokeBackground) ?? Core.Compositions.KaraokeBackground.MusicVideo;
    [JsonIgnore] public KaraokeScene KaraokeSceneChoice => KaraokeChoices.ParseScene(KaraokeScene) ?? Core.Compositions.KaraokeScene.City;
    [JsonIgnore] public KaraokeDuetParts KaraokeDuetPartsChoice => KaraokeChoices.ParseDuetParts(KaraokeDuetParts) ?? Core.Compositions.KaraokeDuetParts.FromLyrics;

    /// <summary>Readings › in force: the one picked, else Romanisation when Settings › Lyrics shows readings, else Off.</summary>
    [JsonIgnore]
    public KaraokeReadingsMode KaraokeReadingsInForce =>
        KaraokeChoices.Effective(KaraokeChoices.ParseReadingsMode(KaraokeReadings),
            Core.Lyrics.Readings.RomanizationOptions.ParseDisplay(RomanizationDisplay) is not Core.Lyrics.Readings.RomanizationDisplay.Off);

    /// <summary>The duet colour in force (coral when none is picked).</summary>
    [JsonIgnore]
    public KaraokeRgb KaraokeDuetColourInForce => KaraokeDuetColour is { } c ? new KaraokeRgb(c.Red, c.Green, c.Blue).Clamped() : KaraokeRgb.Coral;

    /// <summary>Karaoke's choices as the scene carries them.</summary>
    public KaraokeSceneOptions KaraokeSceneOptions() => new()
    {
        Look = KaraokeLookChoice,
        Title = KaraokeTitleChoice,
        Corner = KaraokeCornerChoice,
        UsesLyricFont = KaraokeLyricFont,
        Readings = KaraokeReadingsInForce,
        DuetParts = KaraokeDuetPartsChoice,
        DuetColour = KaraokeDuetColourInForce,
        VoiceLit = KaraokeVoiceLit,
        Scoring = KaraokeScoring,
    };

    /// <summary>The karaoke settings with every choice a known one and every number in range.</summary>
    private AppSettings NormalizedKaraoke()
    {
        var defaults = new AppSettings();
        var picks = new List<KaraokeMicPickSetting>();
        var seen = new HashSet<string>(StringComparer.Ordinal);
        foreach (var pick in KaraokeMicrophones ?? [])
        {
            if (pick is null || string.IsNullOrEmpty(pick.Uid)) continue;
            if (seen.Add(pick.Id)) picks.Add(pick);
        }
        var effects = new Dictionary<string, KaraokeMicEffectsSetting>(StringComparer.Ordinal);
        foreach (var (id, value) in KaraokeMicEffects ?? new Dictionary<string, KaraokeMicEffectsSetting>())
            if (!string.IsNullOrEmpty(id) && value is not null) effects[id] = value.Normalized();
        return this with
        {
            KaraokeLook = KaraokeChoices.ParseLook(KaraokeLook) is null ? defaults.KaraokeLook : KaraokeLook,
            KaraokeTitle = KaraokeChoices.ParseTitleMode(KaraokeTitle) is null ? defaults.KaraokeTitle : KaraokeTitle,
            KaraokeTitleCorner = KaraokeChoices.ParseCorner(KaraokeTitleCorner) is null ? defaults.KaraokeTitleCorner : KaraokeTitleCorner,
            KaraokeBackground = KaraokeChoices.ParseBackground(KaraokeBackground) is null ? defaults.KaraokeBackground : KaraokeBackground,
            KaraokeScene = KaraokeChoices.ParseScene(KaraokeScene) is null ? defaults.KaraokeScene : KaraokeScene,
            KaraokeVideoFolder = string.IsNullOrWhiteSpace(KaraokeVideoFolder) ? null : KaraokeVideoFolder,
            KaraokeScreen = string.IsNullOrWhiteSpace(KaraokeScreen) ? null : KaraokeScreen,
            KaraokeMicrophones = picks,
            KaraokeRanking = [.. (KaraokeRanking ?? []).Where(e => e is not null)],
            KaraokeMicEffects = effects,
            KaraokeCheerVolume = double.IsFinite(KaraokeCheerVolume) ? Math.Clamp(KaraokeCheerVolume, 0, 1) : 0,
            KaraokeReadings = KaraokeChoices.ParseReadingsMode(KaraokeReadings) is null ? null : KaraokeReadings,
            KaraokeDuetParts = KaraokeChoices.ParseDuetParts(KaraokeDuetParts) is null ? defaults.KaraokeDuetParts : KaraokeDuetParts,
            KaraokeControlsWindow = KaraokeControlsWindow is { Count: 4 } frame && frame.All(double.IsFinite) ? KaraokeControlsWindow : null,
        };
    }
}

/// <summary>
/// One picked microphone as saved (the Mac's <c>KaraokeMicPick</c>, Codable): a capture endpoint, or one input channel
/// of it, with the name the user gave it.
/// </summary>
/// <param name="Uid">The endpoint's id.</param>
/// <param name="Channel">The 0-based input channel; null = the whole device mixed to mono.</param>
/// <param name="Name">The user's name for it ("Lead"); null or blank = "Mic N".</param>
/// <param name="Device">The device's name when it was picked, so a pick can still be named while unplugged.</param>
public sealed record KaraokeMicPickSetting(string Uid, int? Channel = null, string? Name = null, string? Device = null)
{
    /// <summary>Stable across renames: the device and channel only (Mac <c>KaraokeMicPick.id</c>).</summary>
    [JsonIgnore]
    public string Id => Channel is { } channel ? $"{Uid}#{channel}" : Uid;
}

/// <summary>One mic's Hear mics settings as saved (the Mac's <c>KaraokeMicEffects</c>): each 0–1, and a preset.</summary>
public sealed record KaraokeMicEffectsSetting(double Volume = 0, double Echo = 0, double Reverb = 0, string Preset = "none")
{
    /// <summary>Each value clamped to 0–1 (anything not a number is 0); a missing preset is "none".</summary>
    public KaraokeMicEffectsSetting Normalized() => new(Unit(Volume), Unit(Echo), Unit(Reverb), string.IsNullOrEmpty(Preset) ? "none" : Preset);

    private static double Unit(double value) => double.IsFinite(value) ? Math.Clamp(value, 0, 1) : 0;
}

/// <summary>One song's place in the ranking as saved (the Mac's <c>KaraokeRankingEntry</c>).</summary>
public sealed record KaraokeRankingSetting(string Id, int Score, string Title, string Artist, IReadOnlyList<string> Singers, DateTimeOffset Date);

/// <summary>A colour kept as sRGB components 0–1 (the Mac's <c>KaraokeRGB</c>, saved as JSON).</summary>
public sealed record KaraokeRgbSetting(double Red, double Green, double Blue);
