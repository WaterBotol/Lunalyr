// The karaoke screen's rules, ported from the Mac's KaraokeScreen.swift (Test Builds 186 and 189, 23fe510, f60eaea;
// Lunalyr's own lines; its one a99fd65 line, a notification observer, is AppKit wiring and isn't translated). With
// Karaoke on, one display (the TV) is covered by the wallpaper, above the taskbar: the video and the lyrics fill the TV
// while the laptop is used as usual. Turning Karaoke or Full screen off puts it back under the desktop icons. The window
// that does it is Windows' own (Lunalyr.Platform's KaraokeScreenWindow, a topmost window over that display, since a
// wallpaper under Explorer's desktop can't rise above the taskbar); these are its choices, pure.

using Lunalyr.Core.Floating;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Karaoke;

public static class KaraokeScreen
{
    /// <summary>The display to cover: Karaoke on and a connected display chosen (its id), else null.</summary>
    public static string? Raised(bool karaoke, string? chosen, IReadOnlyList<KaraokeDisplay> displays)
    {
        if (!karaoke || chosen is null) return null;
        foreach (var display in displays)
            if (display.Id == chosen) return display.Id;
        return null;
    }

    /// <summary>
    /// Whether a display's wallpaper draws the lyrics: as its display's choice says (Desktop lyrics or Both); the Settings
    /// preview always does, to show the style being edited. So does the karaoke screen, whatever its display is set to:
    /// raised over everything, it covers that display's floating lyrics, and with Floating lyrics or None chosen there it
    /// showed the video or scene with no lyrics at all (the Mac's NowPlayingView.drawsLyrics, 0503cfc). Not yet followed
    /// on Windows, where the karaoke screen isn't raised (AppHost.KaraokeScreen).
    /// </summary>
    public static bool DrawsLyrics(bool settingsPreview, DisplayLyrics choice, bool karaokeScreen = false) =>
        settingsPreview || karaokeScreen || choice.OnDesktop();

    /// <summary>
    /// The display covered when Karaoke turns on: the one it was turned on from (the tray clicked, under the pointer), and
    /// only that one, so the other displays keep their taskbar. None if Full screen was turned off on purpose, or that
    /// display isn't connected.
    /// </summary>
    public static string? AutomaticChoice(string? turnedOnFrom, bool declined, IReadOnlyList<KaraokeDisplay> displays)
    {
        if (declined || turnedOnFrom is null || !displays.Any(d => d.Id == turnedOnFrom)) return null;
        return turnedOnFrom;
    }

    /// <summary>Full screen on <paramref name="displayId"/>, or off (null) on purpose.</summary>
    public static AppSettings Choose(AppSettings settings, string? displayId) =>
        settings with { KaraokeScreenDeclined = displayId is null, KaraokeScreen = displayId };

    /// <summary>
    /// Karaoke was turned on or off (a change, never what the settings say at launch). Off: "Off on purpose" holds only
    /// until Karaoke goes off, so the next time it is turned on its display is covered again. On: the display it was
    /// turned on from is chosen. Null when nothing changes.
    /// </summary>
    public static AppSettings? KaraokeTurned(AppSettings settings, string? turnedOnFrom, IReadOnlyList<KaraokeDisplay> displays)
    {
        if (!settings.Karaoke)
            return settings.KaraokeScreenDeclined ? settings with { KaraokeScreenDeclined = false } : null;
        if (AutomaticChoice(turnedOnFrom, settings.KaraokeScreenDeclined, displays) is not { } pick || pick == settings.KaraokeScreen)
            return null;
        return settings with { KaraokeScreen = pick };
    }
}
