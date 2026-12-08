// What the welcome's controls write, as pure functions over the settings, so that only using a control changes anything:
// each returns the same instance when the choice is already the one made (the Mac's 09aa341, "onboarding shown again
// changes no setting when you only continue"). The Discord choice is the Mac's DiscordStatusChoice (Sources/Extras/
// DiscordPresence.swift, Lunalyr's own lines: 2addbe6 and 6fac066, blame-checked against a99fd65), over Windows' two
// stored settings, discordStatusText and discordLyric.

using Lunalyr.Core.Extras;
using Lunalyr.Core.Floating;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Onboarding;

/// <summary>
/// Discord's one "Status shows" choice: the two stored settings it stands for, Status shows and Show the current lyric,
/// whose combinations overlapped (a lyric line without the lyric showed the artist). The stored keys keep their meaning.
/// </summary>
public enum DiscordStatusChoice
{
    Lyric,
    SongAndLyric,
    Song,
    Artist,
}

public static class DiscordStatusChoices
{
    public static IReadOnlyList<DiscordStatusChoice> All { get; } = Enum.GetValues<DiscordStatusChoice>();

    public static string Title(this DiscordStatusChoice choice) => choice switch
    {
        DiscordStatusChoice.Lyric => "Lyric line",
        DiscordStatusChoice.SongAndLyric => "Song and lyric",
        DiscordStatusChoice.Song => "Song",
        _ => "Artist",
    };

    /// <summary>What the two stored settings show together.</summary>
    public static DiscordStatusChoice From(DiscordStatusText text, bool showsLyric) => text switch
    {
        DiscordStatusText.Lyric => showsLyric ? DiscordStatusChoice.Lyric : DiscordStatusChoice.Artist,
        DiscordStatusText.Song => showsLyric ? DiscordStatusChoice.SongAndLyric : DiscordStatusChoice.Song,
        _ => DiscordStatusChoice.Artist,
    };

    /// <summary>The stored settings for this choice. Artist keeps the lyric setting as it was, as it never shows the lyric.</summary>
    public static (DiscordStatusText Text, bool ShowsLyric) Stored(this DiscordStatusChoice choice, bool keepingLyric) => choice switch
    {
        DiscordStatusChoice.Lyric => (DiscordStatusText.Lyric, true),
        DiscordStatusChoice.SongAndLyric => (DiscordStatusText.Song, true),
        DiscordStatusChoice.Song => (DiscordStatusText.Song, false),
        _ => (DiscordStatusText.Artist, keepingLyric),
    };
}

public static class OnboardingChoices
{
    /// <summary>Off, then Discord's choices: the extras step's tabs (null is Off).</summary>
    public static IReadOnlyList<DiscordStatusChoice?> DiscordChoices { get; } = [null, .. DiscordStatusChoices.All.Select(c => (DiscordStatusChoice?)c)];

    /// <summary>What Discord shows now: null while its status is off.</summary>
    public static DiscordStatusChoice? Discord(AppSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        if (!settings.DiscordPresence) return null;
        return DiscordStatusChoices.From(DiscordStatusTexts.Parse(settings.DiscordStatusText) ?? DiscordStatusText.Lyric, settings.DiscordLyric);
    }

    /// <summary>
    /// Off turns the status off; a choice turns it on showing that, writing the same two settings as Settings › Extras'
    /// Status shows. Choosing what is shown already changes nothing (a lyric line without the lyric reads as Artist, and
    /// stays stored as it was).
    /// </summary>
    public static AppSettings WithDiscord(AppSettings settings, DiscordStatusChoice? choice)
    {
        ArgumentNullException.ThrowIfNull(settings);
        if (Discord(settings) == choice) return settings;
        if (choice is not { } chosen) return settings with { DiscordPresence = false };
        var (text, showsLyric) = chosen.Stored(keepingLyric: settings.DiscordLyric);
        return settings with { DiscordStatusText = text.Raw(), DiscordLyric = showsLyric, DiscordPresence = true };
    }

    /// <summary>Floating lyrics on or off: the lyric surface, which swaps the lyric style with it (<see cref="AppSettings.WithLyricsSurface"/>).</summary>
    public static AppSettings WithFloating(AppSettings settings, bool on)
    {
        ArgumentNullException.ThrowIfNull(settings);
        return settings.IsFloating == on ? settings : settings.WithLyricsSurface(on ? LyricsSurface.Floating : LyricsSurface.Desktop);
    }

    /// <summary>A layout chosen (null or Custom Mix's key: Custom Mix).</summary>
    public static AppSettings WithLayout(AppSettings settings, string? layout)
    {
        ArgumentNullException.ThrowIfNull(settings);
        var stored = layout ?? AppSettings.AllLayoutsKey;
        return settings.LyricComposition == stored ? settings : settings with { LyricComposition = stored };
    }

    /// <summary>A typeface chosen: every lyric style takes it (<see cref="AppSettings.WithTypefaceEverywhere"/>), unless it is the one chosen already.</summary>
    public static AppSettings WithTypeface(AppSettings settings, OnboardingTypeface face, IReadOnlyList<OnboardingTypeface> offered)
    {
        ArgumentNullException.ThrowIfNull(settings);
        ArgumentNullException.ThrowIfNull(face);
        return OnboardingTypefaces.Chosen(settings, offered) == face ? settings : settings.WithTypefaceEverywhere(face.FontChoice, face.FontFamily);
    }
}
