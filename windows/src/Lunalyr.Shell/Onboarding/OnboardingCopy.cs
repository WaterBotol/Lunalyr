// What the welcome says, kept apart from the window so tests can pin the promises in it. The Mac's OnboardingCopy at Test
// Build 203 (OnboardingFlow.swift, Lunalyr's own lines: 7cf6149's "Stage" words, 92d22c7's Sound step) in Windows' terms:
// no permission prompt for players, system audio or (for a desktop app) the microphone; the notification area and its tray
// panel instead of the menu bar; no global shortcuts (the owner removed them, 14 Nov 2026), no translating on the PC, no
// lyrics from Apple Music's own app (docs/APPLE-MUSIC-WINDOWS.md, docs/READINGS-WINDOWS.md), and no learning tunes while
// listening (the Mac's revision-3 Learn switch, left out with its sentence in the Sound step's detail).

using Lunalyr.Core.Compositions;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Shell.Cards;
using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Onboarding;

public static class OnboardingCopy
{
    /// <summary>The window's title (Alt+Tab, the taskbar and Narrator name it), as on the Mac.</summary>
    public const string WindowTitle = "Welcome to Lunalyr";

    /// <summary>The window's size in DIPs, the picture running under the see-through title bar: the Mac's 640 × 540, title bar included.</summary>
    public const double WindowWidth = 640, WindowHeight = 540;

    /// <summary>The glass logo opening, to Narrator: the whole window is one button that skips it.</summary>
    public const string SkipOpening = "Skip the opening";

    // ---- 1. Welcome ----

    /// <summary>The small line over the welcome's title, in the accent.</summary>
    public const string WelcomeKicker = "Lunalyr";

    public const string WelcomeHeadline = "Every word, right on time.";

    /// <summary>The Mac's line, with Windows' wallpaper types: a visualiser, or the music video.</summary>
    public const string Welcome =
        "Lyrics timed word by word on your desktop, over your wallpaper, a visualiser or the music video. With Sung sweep, each word fills with the cover’s colours as it’s sung.";

    // ---- 2. Your music ----

    public const string MusicHeadline = "Let it see what’s playing";

    /// <summary>
    /// Windows' counterpart of the Mac's <c>permissionNote</c>: which players Lunalyr follows, and that nothing is asked of
    /// Windows.
    /// </summary>
    public const string MusicNote =
        "Lunalyr follows any app that shares what it plays with Windows: Spotify, Apple Music, YouTube Music or SoundCloud in a browser, and more. Windows asks you nothing.";

    /// <summary>What Lunalyr does with what it reads (the Mac's <c>permissionPromise</c>): beside the title.</summary>
    public const string MusicPromise = "It only reads the song and its position, and controls playback only when you use its buttons.";

    public const string NoPlayers = "No player is sharing what it plays right now. Play a song in any music app and it shows here.";

    public const string StartingPlayers = "Looking for players…";

    public const string Follow = "Follow";

    /// <summary>Under the Follow menu (the Mac's followCaption).</summary>
    public const string FollowCaption = "Choosing one means Lunalyr never reads the others.";

    /// <summary>The Follow menu's tooltip (the Mac's followHelp).</summary>
    public const string FollowHelp = "Automatic follows whichever player is playing.";

    public const string OtherPlayersTitle = "Other players";

    /// <summary>Under the list (the Mac's <c>otherPlayers</c>): what else it follows. Windows needs nothing turned on.</summary>
    public const string OtherPlayers =
        "Browsers count too. A player shows in the list once it shares what it plays, in the media controls by the volume flyout.";

    public const string AirPlayTitle = "From iPhone or iPad";

    /// <summary>Songs AirPlayed to the PC (Settings › General's Receive AirPlay, off by default).</summary>
    public const string AirPlay = "Songs AirPlayed to this PC get lyrics too, once Receive AirPlay is on in Settings › General.";

    /// <summary>How a player sharing with Windows reads in the list.</summary>
    public static string PlayerStatus(PlaybackStatus status, bool followed)
    {
        var state = status switch
        {
            PlaybackStatus.Playing => "Playing",
            PlaybackStatus.Paused => "Paused",
            PlaybackStatus.Stopped => "Stopped",
            PlaybackStatus.Changing => "Changing songs",
            _ => "Open",
        };
        return followed ? $"{state} · Lunalyr follows this one now" : state;
    }

    /// <summary>A player sharing with Windows that the player chosen leaves alone (what it plays isn't read).</summary>
    public static string NotFollowed(string chosen) => $"Not followed: Lunalyr follows {chosen} only";

    /// <summary>"A", "A and B", "A, B and C".</summary>
    public static string List(IReadOnlyList<string> names)
    {
        ArgumentNullException.ThrowIfNull(names);
        if (names.Count <= 1) return names.Count == 1 ? names[0] : "";
        return string.Join(", ", names.Take(names.Count - 1)) + " and " + names[^1];
    }

    // ---- 3. Sound & microphone ----

    public const string SoundHeadline = "Let it hear the music";

    /// <summary>The Mac's line: Windows asks about neither, so it names them as things Lunalyr can hear.</summary>
    public const string Sound =
        "Two more things Lunalyr can hear, both for features you can leave off. Audio stays on this PC and is never recorded or uploaded.";

    public const string SystemAudioTitle = "System audio";

    public const string SystemAudioPurpose = "What this PC plays, for the visualisers and Karaoke’s Pitch score.";

    public const string MicrophoneTitle = "Microphone";

    public const string MicrophonePurpose = "For Karaoke: scoring your singing, and Hear mics.";

    /// <summary>
    /// The Mac's <c>soundDetail</c> before revision 3 added learning tunes (which Windows doesn't do): when each is
    /// heard.
    /// </summary>
    public const string SoundDetail =
        "Neither listens until you use it: system audio only for a visualiser wallpaper or Karaoke’s Pitch score, the microphone only while Karaoke scores or Hear mics is on.";

    /// <summary>The microphone's row's button, shown while Windows keeps it from desktop apps.</summary>
    public const string OpenPrivacySettings = "Open privacy settings";

    /// <summary>The button's tooltip.</summary>
    public const string OpenPrivacySettingsHelp = "Opens Windows Settings › Privacy & security › Microphone";

    // ---- 4. Look ----

    public const string LookHeadline = "Your look";

    /// <summary>Where all of it stays (the Mac's <c>lookLater</c>).</summary>
    public const string LookLater = "All of it stays in Settings.";

    public const string Importing = "Importing…";

    public const string ImportFailed = "Couldn’t import that file.";

    public const string ChooseAnother = "Choose another image or video…";

    /// <summary>What the chosen type draws (the Mac's look-step status): the imported file's name first, when there is one.</summary>
    public static string LookSummary(AppSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        var type = SettingsCopy.WallpaperTypeOf(settings.BackgroundMode);
        return type.Value == "custom" && settings.WallpaperName is { Length: > 0 } name ? $"{name}: {type.Summary}" : type.Summary;
    }

    /// <summary>The wallpaper tiles, to Narrator.</summary>
    public const string WallpaperGroup = "Wallpaper type";

    /// <summary>The layout tiles, to Narrator.</summary>
    public const string LayoutGroup = "Layout";

    /// <summary>
    /// Under the layouts: what the chosen one does (its name is on its tile), or Custom Mix's promise (the Mac's
    /// <c>layoutCaption</c>; Windows' Automatic is the Mac's Custom Mix).
    /// </summary>
    public static string LayoutCaption(string? layout) =>
        layout is null or AppSettings.AllLayoutsKey || SettingsCopy.Layouts.FirstOrDefault(l => l.Value == layout)?.Detail is not { Length: > 0 } detail
            ? "Custom Mix picks a layout to suit each song."
            : detail;

    /// <summary>How many more layouts Settings has than the look step lists (the Mac's <c>moreLayouts</c>).</summary>
    public static string MoreLayouts(int count) => $"{count} more in Settings";

    /// <summary>The typeface tiles, to Narrator.</summary>
    public const string TypefaceGroup = "Typeface";

    /// <summary>Under the typefaces (the Mac's <c>typefaceCaption</c>).</summary>
    public const string Typeface = "The lyrics are set in it on the desktop and in the floating lyrics.";

    /// <summary>The line each tile sets in its face (the Mac's sample, two lines).</summary>
    public static IReadOnlyList<string> TypefaceSample { get; } = ["Static on", "the radio,"];

    public const string VideoWallpaper = "Play music videos as the wallpaper";

    /// <summary>The Mac's line, with Windows' video file chosen for a song in place of the Music library's videos.</summary>
    public const string VideoWallpaperCaption =
        "Muted, behind the lyrics. A video file you choose for a song comes first and needs nothing sent. Songs without one show the look you picked.";

    public const string Framing = "Framing";

    public const string SearchYouTube = "Search YouTube for videos";

    /// <summary>The same facts as Settings › Wallpaper › Music video's caption under Search YouTube for videos.</summary>
    public const string YouTubePrivacy =
        "Off by default. When on, the song’s title and artist are sent to YouTube to find its official video, which then streams from YouTube.";

    /// <summary>
    /// The settings after the Video part's "Play music videos as the wallpaper" switch (the Mac's
    /// <c>LookStep.videoWallpaper</c>): on chooses Music video, remembering the type it replaced; off returns to that type.
    /// Unchanged settings come back as the same instance.
    /// </summary>
    public static AppSettings WithVideoWallpaper(AppSettings settings, bool on)
    {
        ArgumentNullException.ThrowIfNull(settings);
        if (on) return settings.BackgroundMode == "musicVideo" ? settings : AppSettings.RememberMusicVideoFallback(settings, settings with { BackgroundMode = "musicVideo" });
        return settings.BackgroundMode == "musicVideo" ? settings with { BackgroundMode = settings.MusicVideoFallback } : settings;
    }

    // ---- 5. Lyrics ----

    public const string LyricsHeadline = "Read along";

    public const string Lyrics = "Synced for each song, with readings and translations under the line.";

    public const string SourcesTitle = "Where they come from";

    /// <summary>Where lyrics come from and what the services are sent (the Mac's words; Windows has no Apple Music lyrics of its own).</summary>
    public const string Sources =
        "From lyric services such as LRCLIB, which receive only the song’s title, artist, album and length.";

    public const string TimingTitle = "Early or late?";

    /// <summary>Nudging the timing: from the tray panel only (Windows has no global shortcuts).</summary>
    public const string Timing = "Nudge them from the tray panel. Each song keeps its timing.";

    public const string ReadingsTitle = "Readings";

    public const string Readings = "How Japanese, Korean and Chinese lyrics sound, under the line or in its place.";

    /// <summary>Under Show translations (the Mac's OnboardingCopy.translations).</summary>
    public const string Translations = TranslationsCopy.Onboarding;

    // ---- 6. Karaoke ----

    public const string KaraokeHeadline = "Karaoke night";

    /// <summary>The Mac's line, with the tray panel's Karaoke switch.</summary>
    public const string Karaoke =
        "Switch Karaoke on in the tray panel and the lyrics go full screen on your TV or second display. Pick your mics to be scored; Hear mics and the Cheer pad are in " + KaraokeControlsCopy.Title + ".";

    /// <summary>The looks with a recording here, in the step's tabs.</summary>
    public static IReadOnlyList<KaraokeLook> KaraokeRecorded { get; } = [KaraokeLook.Stage, KaraokeLook.Neon];

    /// <summary>The rest of the looks, named: "Also Band, Scroll and Text messages, in the karaoke panel."</summary>
    public static string KaraokeOtherLooks =>
        "Also " + List([.. Enum.GetValues<KaraokeLook>().Where(look => !KaraokeRecorded.Contains(look)).Select(look => look.Title())]) + ", in the karaoke panel.";

    /// <summary>Sing over AirPlay (Settings › General's Receive AirPlay).</summary>
    public const string KaraokeAirPlay = "From iPhone or iPad? Turn on Sing in Apple Music and AirPlay the song to this PC.";

    // ---- 7. Extras & tray ----

    public const string ExtrasHeadline = "Encore";

    /// <summary>Where the app lives and the way back (the Mac's menu-bar note, as short).</summary>
    public const string TrayNote =
        "Lunalyr lives by the clock, with no taskbar button. If Windows tucks it under ^, open Lunalyr again to bring back Settings.";

    /// <summary>The left column's label.</summary>
    public const string ExtrasLabel = "Extras";

    /// <summary>The right column's label (the Mac's "Menu bar").</summary>
    public const string TrayLabel = "Tray";

    public const string PlayerTitle = "Desktop player";

    /// <summary>The desktop player's caption (the Mac's line without its search: Windows' player has none).</summary>
    public const string Player = "Appears when the pointer rests on an uncovered desktop.";

    public const string FloatingTitle = "Floating lyrics";

    /// <summary>Floating lyrics: Settings › Lyrics' surface (Windows' tray panel has no Floating switch).</summary>
    public const string Floating = "Lyrics over your apps, instead of on the desktop.";

    public const string CardsTitle = "Lyric cards";

    /// <summary>The tray panel's lyric card row, named as it reads there.</summary>
    public const string Cards = LyricCardCopy.OpenTitle + " in the tray panel makes a picture of the line to share.";

    public const string DiscordTitle = "Discord status";

    public const string DiscordOff = "Off";

    /// <summary>What the choice sends, and to whom: under the choices.</summary>
    public const string DiscordPrivacyShort = "Talks only to the Discord app on this PC.";

    /// <summary>
    /// What the choice sends, and to whom (DiscordPresenceService: a local pipe to the Discord app; the cover from Apple's
    /// public search; cleared when playback stops).
    /// </summary>
    public const string DiscordPrivacy =
        "Off by default. Talks only to the Discord app on this PC (covers come from Apple’s search) and clears when playback stops.";

    public const string TrayLineTitle = ExtrasCopy.TrayTitle;

    public const string LaunchAtLogin = "Launch at login";

    /// <summary>The last step's way into the guide, which never opens by itself.</summary>
    public const string GuideNote = "Every feature:";

    public const string GuideButton = "Lunalyr Guide";

    public const string GuideHint = "Opens the guide beside the welcome. It’s in Settings › General any time.";

    public const string DoneFirstRun = "Open Settings for the rest: lyric style, timing, readings and more.";

    public const string DoneAgain = "You can change all of this in Settings.";

    // ---- The footer ----

    public static string Label(OnboardingButton button) => button switch
    {
        OnboardingButton.Back => "Back",
        OnboardingButton.Continue => "Continue",
        OnboardingButton.Done => "Done",
        _ => "Open Settings",
    };

    /// <summary>A button's tooltip and Narrator help text.</summary>
    public static string Help(OnboardingButton button, OnboardingFlow flow)
    {
        ArgumentNullException.ThrowIfNull(flow);
        return button switch
        {
            OnboardingButton.Back => $"Back to {flow.Previous?.Title() ?? "the last step"} (Alt+Left)",
            OnboardingButton.Continue => $"On to {flow.Next?.Title() ?? "the end"} (Enter)",
            OnboardingButton.Done when flow.FirstRun => "Close and leave Lunalyr in the tray",
            OnboardingButton.Done => DoneAgain,
            _ => DoneFirstRun,
        };
    }

    /// <summary>What Narrator hears as a step appears.</summary>
    public static string Announcement(OnboardingStep step) => $"{step.Position()}, {step.Title()}";
}
