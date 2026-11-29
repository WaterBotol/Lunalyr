// The tray flyout's wording, ported from the Mac's menu-bar panel (Sources/UI/MenuBar/*.swift,
// Sources/UI/Design/NowPlayingComponents.swift, QuickControls.swift, Sources/Extras/LunalyrExtras.swift). Those lines are
// Lunalyr's own (blame-checked against a99fd65), so the words are kept as they are; Windows-only lines say so.

using System.Globalization;

namespace Lunalyr.Shell.Flyout;

/// <summary>Every sentence and label the tray flyout shows or speaks.</summary>
public static class FlyoutText
{
    // ---- Now playing (TrackSummary, TransportControls) ----

    /// <summary>The title with nothing playing (TrackSummary).</summary>
    public const string NothingPlaying = "Nothing playing";

    /// <summary>
    /// The prompt under it. The Mac names its installed players ("Play a song in Music or Spotify"); Windows follows any
    /// player that shows in its media controls, so it names none.
    /// </summary>
    public const string IdlePrompt = "Play a song in any music app";

    /// <summary>The prompt with Player set to AirPlay (the Mac's idlePrompt "AirPlay a song to this Mac", TB179).</summary>
    public const string AirPlayIdlePrompt = "AirPlay a song to this PC";

    /// <summary>Windows only: the prompt with Player set to AirPlay while Receive AirPlay is off.</summary>
    public const string AirPlayOffPrompt = "Turn on Receive AirPlay in Settings";

    /// <summary>The line with nothing playing and Player set to AirPlay (the Mac's MenuBarNowPlaying, TB179).</summary>
    public const string FollowingAirPlay = "Following AirPlay";

    /// <summary>The idle prompt for a player choice: AirPlay's own (and, with the receiver off, how to turn it on).</summary>
    public static string IdlePromptFor(string? choice, bool receiverOn) =>
        Core.NowPlaying.PlayerChoice.Normalize(choice) != Core.NowPlaying.PlayerChoice.AirPlay ? IdlePrompt
        : receiverOn ? AirPlayIdlePrompt : AirPlayOffPrompt;

    /// <summary>The line above the title with nothing playing: "Following AirPlay" with AirPlay chosen, else none.</summary>
    public static string? IdleLine(string? choice) =>
        Core.NowPlaying.PlayerChoice.Normalize(choice) == Core.NowPlaying.PlayerChoice.AirPlay ? FollowingAirPlay : null;

    /// <summary>"YOASOBI · AirPlay": the artist, and where a song Lunalyr can't control comes from (MenuBarNowPlaying.withSource).</summary>
    public static string WithSource(string subtitle, string? source)
    {
        ArgumentNullException.ThrowIfNull(subtitle);
        if (source is null) return subtitle;
        return subtitle.Length == 0 ? source : $"{subtitle} · {source}";
    }

    /// <summary>Why the transport is off for a song from AirPlay or another app (TransportControls.systemHelp).</summary>
    public static string SystemHelp(string source) =>
        source == "AirPlay" ? Core.NowPlaying.PlayerCapabilities.AirPlayHelp : $"Control it in {source}";

    /// <summary>"Play music" / "Pause music": named for the music, as the wallpaper has a Pause of its own.</summary>
    public static string TransportTitle(bool playing) => playing ? "Pause music" : "Play music";

    public const string PreviousTrack = "Previous track";

    public const string NextTrack = "Next track";

    /// <summary>The transport group's name to Narrator.</summary>
    public const string MusicPlayback = "Music playback";

    /// <summary>How long a press shows its result before the player has confirmed it (TransportControls).</summary>
    public static readonly TimeSpan PendingTimeout = TimeSpan.FromSeconds(1.5);

    /// <summary>What the play/pause button shows: a press at once, then the player (TransportControls.shownPlaying).</summary>
    public static bool ShownPlaying(bool actual, bool? pending) => pending ?? actual;

    /// <summary>The artist, or what kind of thing is playing, or the idle prompt (TrackSummary.subtitle).</summary>
    public static string Subtitle(bool hasTrack, string? artist, bool isStream, string idlePrompt = IdlePrompt)
    {
        if (!hasTrack) return idlePrompt;
        if (!string.IsNullOrWhiteSpace(artist)) return artist;
        return isStream ? "Live stream" : "";
    }

    /// <summary>Windows only: the transport while <c>--no-playback</c> (or <c>--demo</c>) is set.</summary>
    public static string PlaybackOff(string reason) => $"Playback controls are off for this run ({reason}).";

    /// <summary>Windows only: a player that takes none of the three commands from other apps.</summary>
    public static string NoControls(string player) =>
        $"{(string.IsNullOrWhiteSpace(player) ? "This player" : player)} doesn't let other apps control its playback.";

    /// <summary>Windows only: a command the player was sent but didn't take.</summary>
    public static string CommandFailed(string? player) =>
        $"{(string.IsNullOrWhiteSpace(player) ? "The player" : player)} didn't respond to that.";

    // ---- The lyric line (LyricQuoteView, MenuBarLyricQuote) ----

    public const string CurrentLyric = "Current lyric";

    /// <summary>What shows between lines and without lyrics (LyricQuoteView.placeholder).</summary>
    public static string Placeholder(LyricNow now, bool hasTrack)
    {
        ArgumentNullException.ThrowIfNull(now);
        if (!hasTrack) return "Lyrics appear here while a song plays.";
        if (now.IsLoading) return "Looking for lyrics…";
        if (now.NotFound) return "No synced lyrics for this song.";
        return now.Source is null ? "Waiting for lyrics…" : "♪";
    }

    /// <summary>"LRCLIB · Word-by-word", once lyrics are showing (MenuBarLyricQuote.source).</summary>
    public static string? Source(LyricNow now)
    {
        ArgumentNullException.ThrowIfNull(now);
        if (now.Source is null) return null;
        return now.Precision is null ? now.Source : $"{now.Source} · {now.Precision}";
    }

    /// <summary>What Narrator reads as the lyric's value (MenuBarLyricQuote.spoken).</summary>
    public static string Spoken(LyricContent content, string placeholder)
    {
        ArgumentNullException.ThrowIfNull(content);
        return content switch
        {
            LyricContent.Line line => line.Text,
            LyricContent.Between between => $"Between lines. Next: {between.Next}",
            _ => placeholder,
        };
    }

    // ---- Lyric timing (MenuBarLyricTiming, TimingNudge) ----

    public const string LyricTiming = "Lyric timing";

    public const string Earlier = "Earlier";

    public const string Later = "Later";

    public const string LyricsEarlier = "Lyrics earlier";

    public const string LyricsLater = "Lyrics later";

    public const string EarlierHelp = "Show lyrics a tenth of a second earlier for this song";

    public const string LaterHelp = "Show lyrics a tenth of a second later for this song";

    public const string ResetSongOffset = "Reset song offset";

    public const string ResetHelp = "Back to the lyrics’ own timing";

    public const string TimingGroup = "Lyric timing for this song";

    /// <summary>"+0.25 s", "−0.30 s" (a real minus sign), "0.00 s" (TimingNudge.format).</summary>
    public static string FormatOffset(double seconds) =>
        seconds == 0 ? "0.00 s" : seconds.ToString("+0.00;−0.00", CultureInfo.InvariantCulture) + " s";

    /// <summary>
    /// An offset typed by hand (the owner, 15 Nov 2026: "+X / −X"): seconds with an optional sign ("+0.35", "−1.2",
    /// "-0.4"), a unit ("s", "sec", "ms"), a comma as the decimal point; positive is earlier, as Earlier is. Null when it
    /// isn't one, or is past the ±30 s a song may be moved.
    /// </summary>
    public static double? ParseOffset(string? text)
    {
        if (string.IsNullOrWhiteSpace(text)) return null;
        var s = text.Trim().Replace('−', '-').Replace('–', '-').Replace(',', '.').Replace(" ", "", StringComparison.Ordinal).ToLowerInvariant();
        var scale = 1.0;
        if (s.EndsWith("ms", StringComparison.Ordinal)) { scale = 0.001; s = s[..^2]; }
        else if (s.EndsWith("sec", StringComparison.Ordinal)) s = s[..^3];
        else if (s.EndsWith('s')) s = s[..^1];
        if (!double.TryParse(s, NumberStyles.AllowLeadingSign | NumberStyles.AllowDecimalPoint, CultureInfo.InvariantCulture, out var value))
            return null;
        value *= scale;
        if (!double.IsFinite(value)) return null;
        // Rounded first, then held to ±30 s: past it is refused, never clamped (as the Mac's a9657d0).
        value = Math.Round(value * 100, MidpointRounding.AwayFromZero) / 100;
        return Math.Abs(value) > Core.Lyrics.Timing.SongOffsets.Limit ? null : value;
    }

    /// <summary>"Lyrics 0.25 seconds earlier", "No offset" (TimingNudge.spoken).</summary>
    public static string SpokenOffset(double seconds) =>
        seconds == 0
            ? "No offset"
            : string.Create(CultureInfo.InvariantCulture, $"Lyrics {Math.Abs(seconds):0.00} seconds {(seconds > 0 ? "earlier" : "later")}");

    /// <summary>The note a nudge leaves (LunalyrExtras.nudgeSync): "Lyrics 0.1 s earlier · +0.30 s for this song’s lyric source".</summary>
    public static string NudgeNote(double delta, double saved) =>
        string.Create(CultureInfo.InvariantCulture,
            $"Lyrics {Math.Abs(delta):0.0#} s {(delta > 0 ? "earlier" : "later")} · {saved.ToString("+0.00;-0.00;+0.00", CultureInfo.InvariantCulture)} s for this song’s lyric source");

    /// <summary>The note a reset leaves (LunalyrModels.resetSongOffset).</summary>
    public const string ResetNote = "Lyrics back to their own timing for this song";

    /// <summary>The note a nudge leaves with nothing playing (LunalyrExtras.nudgeSync).</summary>
    public const string NudgeNeedsSong = "Play a song to adjust its timing";

    public const string TapToSync = "Tap to sync…";

    public const string TapToSyncHelp = "Press any key each time a lyric line starts; Lunalyr sets this song’s timing from the taps";

    // ---- Search YouTube… (the Mac's music-video picker: a window, never the browser) ----

    public const string SearchYouTube = "Search YouTube…";

    public const string SearchYouTubeHelp = "Search YouTube for this song and pick the video to use";

    public const string SearchYouTubeNeedsSong = "Available while a song plays";

    // ---- Wallpaper (MenuBarWallpaperControls, QuickToggle, WallpaperModeGrid) ----

    public const string Wallpaper = "Wallpaper";

    public const string Options = "Options…";

    public const string OptionsHelp = "Opens Settings";

    public const string WallpaperOptions = "Wallpaper options…";

    public const string WallpaperType = "Wallpaper type";

    public const string Layout = "Layout";

    public const string Pause = "Pause";

    public const string Resume = "Resume";

    public const string PauseWallpaper = "Pause wallpaper";

    public const string ResumeWallpaper = "Resume wallpaper";

    public const string PauseHint = "Freezes the wallpaper, lyrics included. The music keeps playing.";

    public const string ResumeHint = "Lets the wallpaper move again";

    public const string WallpaperPausedState = "Wallpaper paused";

    /// <summary>Under the toggles while paused (MenuBarWallpaperControls.pausedNote).</summary>
    public const string PausedNote = "Paused: your desktop is frozen until you resume it.";

    /// <summary>Windows only: readings below the lyrics (romanizationDisplay "below"; off is "off").</summary>
    public const string Readings = "Readings";

    public const string ReadingsTitle = "Readings under the lyrics";

    public const string ReadingsHint = "Shows how to read Japanese, Chinese and Korean lyrics";

    /// <summary>Windows only: the song's production credits on the wallpaper (creditsLayer).</summary>
    public const string Credits = "Credits";

    public const string CreditsTitle = "Song credits on the wallpaper";

    public const string CreditsHint = "Shows who wrote and produced the song after its title";

    /// <summary>Karaoke mode (the Mac panel's switch row "Karaoke", Test Build 178): its label, name and state.</summary>
    public const string Karaoke = "Karaoke";

    public const string KaraokeTitle = "Karaoke mode";

    public const string KaraokeOnState = "Karaoke mode on";

    /// <summary>The switch's hint while karaoke is off, and while it is on (the Mac's MenuBarToggles, 39988e5).</summary>
    public const string KaraokeHint = "Shows the lyrics as karaoke: two lines at the foot, each word wiped as it is sung";

    public const string KaraokeOnHint = "Returns the lyrics to their layout";

    /// <summary>
    /// The hints while Karaoke switches Player to AirPlay (the Mac's MenuBarToggles, TB179; on Windows only while Receive
    /// AirPlay is on): off, and on.
    /// </summary>
    public const string KaraokeAirPlayHint = "Shows the lyrics as karaoke, two lines at the foot, and follows AirPlay";

    public const string KaraokeAirPlayOnHint = "Returns the lyrics to their layout and the player you had";

    /// <summary>The switch's tooltip while it is off and would switch Player to AirPlay (the Mac's help).</summary>
    public const string KaraokeAirPlayTooltip = "Player switches to AirPlay while Karaoke is on";

    /// <summary>The hint for Karaoke <paramref name="on"/>; <paramref name="followsAirPlay"/>: it switches Player to AirPlay.</summary>
    public static string KaraokeHintFor(bool on, bool followsAirPlay = false) => followsAirPlay
        ? on ? KaraokeAirPlayOnHint : KaraokeAirPlayHint
        : on ? KaraokeOnHint : KaraokeHint;

    /// <summary>The switch's tooltip: its name, or while off and following AirPlay, what it will do to Player.</summary>
    public static string KaraokeTooltipFor(bool on, bool followsAirPlay) => followsAirPlay && !on ? KaraokeAirPlayTooltip : KaraokeTitle;

    /// <summary>The panel's row while Karaoke is on, and Settings' button (the Mac's KaraokeGuideCopy.reopen).</summary>
    public const string HowToSingAlong = "How to Sing Along…";

    /// <summary>Its help (the Mac's).</summary>
    public const string HowToSingAlongHelp = "Shows how to sing over a song with its vocals turned down";

    /// <summary>The Mac's "Custom Mix" composition (<c>automatic</c>).</summary>
    public const string MatchTheMusic = "Custom Mix";

    // ---- Footer (MenuBarFooter) ----

    public const string Settings = "Settings…";

    public const string Quit = "Quit Lunalyr";

    /// <summary>The flyout's window title, also what Narrator calls it (distinct from "Lunalyr Settings").</summary>
    public const string WindowTitle = "Lunalyr panel";
}
