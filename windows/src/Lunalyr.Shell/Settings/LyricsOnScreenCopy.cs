// Settings › General's Lyrics on screen, worded from the Mac's ExtrasInspector (LyricExtrasInspector.swift, Lunalyr's
// own lines; blame-checked against a99fd65: none), in Windows terms.

namespace Lunalyr.Shell.Settings;

public static class LyricsOnScreenCopy
{
    public const string HideLyrics = "Hide lyrics";

    /// <summary>The Mac's "Hide lyrics while a display is mirrored" (ExtrasInspector, Lyrics on screen).</summary>
    public const string HideWhileMirroring = "Hide lyrics while a display is mirrored";

    public const string HideLyricsDescription =
        "The wallpaper and the floating lyrics show none until you switch this off.";

    /// <summary>Karaoke mode (the Mac's Test Build 178: Settings › General › On screen, right after Hide lyrics).</summary>
    public const string Karaoke = "Karaoke";

    public const string KaraokeDescription = "Lyrics as karaoke rooms show them, over any wallpaper.";
}
