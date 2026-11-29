// What the lyric tools say: Settings › Timing (This song, Find lyrics, Without synced lyrics), the Tap to sync panel and
// the tray flyout's Tap to sync row. Ported from the Mac's TimingPage.swift, LyricTapSyncPanel.swift and
// MenuBarNowPlaying.swift (Lunalyr's own lines, checked with git blame). Worded afresh where the Mac's words sit on lines
// that trace back to the squashed Verso import: the notes after choosing or importing lyrics (LyricsViewModel.select and
// importLyrics) and the "Say so briefly" choice (Settings.NoLyricsBehaviour). "Show title and artist" and "Show nothing"
// are taken from Lunalyr's own lines (LyricStageClockTests.swift).

using System.Globalization;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Ranking;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.LyricTools;

public static class LyricToolsText
{
    // ---- This song ----

    public const string PlayASong = "Play a song to adjust its timing or find lyrics.";

    public const string Timing = "Timing";

    public const string MixedTiming = "Mixed timing";

    public const string MixedTimingCaption =
        "Some lines animate word by word. The other lines appear all at once because they only have a line timestamp.";

    public const string Refining =
        "Showing the best match so far. Slower sources are still being checked; a better one replaces it between lines.";

    public const string UsingSavedChoice = "Using your saved choice";

    public const string ReturnToAutomatic = "Return to automatic";

    public const string ReturnToAutomaticName = "Return to automatic selection";

    public const string ReturnToAutomaticHelp = "Let Lunalyr choose this song’s lyrics again";

    // ---- Tap to sync (Timing page and the panel) ----

    public const string TapToSyncHelp = "Press any key each time a lyric line starts; Lunalyr sets this song’s timing from the taps";

    public const string UndoTapToSync = "Undo tap to sync";

    public const string UndoTapToSyncHelp = "Back to the timing from before the last tap to sync";

    /// <summary>The Timing page's button: start, or stop a session listening.</summary>
    public static string TapToSyncAction(bool listening) =>
        listening ? LyricTapSyncController.StopTitle : LyricTapSyncController.MenuTitle;

    public const string PanelTitle = "Tap to sync lyrics";

    /// <summary>The panel window's title (what Alt+Tab would show, were it listed, and what checks find it by).</summary>
    public const string PanelWindowTitle = "Lunalyr Tap to sync";

    public const string Stop = "Stop";

    public const string Undo = "Undo";

    public const string Done = "Done";

    /// <summary>Windows only: a button that taps, for a touch screen or a pointer.</summary>
    public const string Tap = "Tap";

    public const string TapHelp = "Press any key, or this button, as each lyric line starts";

    public const string StopHelp = "Stops without changing the timing (Esc)";

    public const string UndoHelp = "Back to the timing from before this tap to sync (Ctrl+Z)";

    public const string DoneHelp = "Closes this panel (Esc or Enter)";

    /// <summary>What Narrator says after each tap (the Mac's VoiceOver announcement).</summary>
    public static string TapAnnouncement(int count) =>
        count <= LyricTapSync.RequiredTaps
            ? string.Create(CultureInfo.InvariantCulture, $"Tap {count} of {LyricTapSync.RequiredTaps}")
            : string.Create(CultureInfo.InvariantCulture, $"Tap {count}");

    /// <summary>The note left after Undo (the Mac's LyricTapSyncController.undo).</summary>
    public static string Undone(double previous) => $"Tap to sync undone: lyrics back to {TimingNudge.Format(previous)}";

    // ---- Find lyrics ----

    public const string FindLyrics = "Find lyrics";

    public const string SongTitle = "Song title";

    public const string TitlePrompt = "Title";

    public const string Artist = "Artist";

    public const string ArtistPrompt = "Artist";

    public const string Search = "Search";

    public const string SearchHelp = "Ask every enabled source for these words";

    public const string UsePlayingSong = "Use playing song";

    public const string UsePlayingSongHelp = "Put the playing song’s title and artist back";

    public const string Searching = "Searching";

    public const string NeedsSong = "Searching and importing work on the song playing.";

    public const string ImportLyrics = "Import LRC or TTML…";

    public const string ImportHelp = "Use a lyrics file of your own for the playing song (up to 1 MB)";

    public const string ImportPickerTitle = "Import lyrics for the playing song";

    public const string UseForThisSong = "Use for this song";

    public static string UseForThisSongName(LyricCandidate candidate)
    {
        ArgumentNullException.ThrowIfNull(candidate);
        return $"Use {candidate.Source.Title()} for this song";
    }

    public const string CloseMatches = "Close matches not used";

    public const string Unconfirmed = "The service didn’t confirm which recording it matched";

    public const string SavedReadings = "Saved pronunciation readings";

    public static string NotUsed(string reason) => $"Not used: {reason}";

    public const string AsksEverySourceMore =
        "Apple Music’s own word-by-word lyrics were showing, so the other sources weren’t asked further. Search asks every source.";

    /// <summary>Artist and, when the service reported it, the matched recording's length (the Mac's CandidateCard.details).</summary>
    public static string Details(LyricCandidate candidate)
    {
        ArgumentNullException.ThrowIfNull(candidate);
        var parts = new List<string> { candidate.Artist.Length == 0 ? "No artist given" : candidate.Artist };
        if (candidate.Duration is double duration && duration > 0) parts.Add(LyricQuery.Clock(duration));
        return string.Join(" · ", parts);
    }

    /// <summary>The source and the timing it gives ("LRCLIB · Word-by-word").</summary>
    public static string SourceLine(LyricCandidate candidate)
    {
        ArgumentNullException.ThrowIfNull(candidate);
        return $"{candidate.Source.Title()} · {candidate.Provenance.Precision}";
    }

    /// <summary>The state a lookup gave a source, when it says more than the source line (the ranking's source-list label).</summary>
    public static string? SourceState(LyricCandidate candidate, IReadOnlyDictionary<LyricSourceId, string> states)
    {
        ArgumentNullException.ThrowIfNull(candidate);
        ArgumentNullException.ThrowIfNull(states);
        return states.TryGetValue(candidate.Source, out var state) && !string.IsNullOrWhiteSpace(state) ? state : null;
    }

    // ---- Notes after a choice (worded afresh: the Mac's are on Verso lines) ----

    public static string Chosen(bool saved) =>
        saved ? "Saved as your choice for this recording." : "Showing your choice, but it couldn’t be saved.";

    public static string Imported(bool saved) =>
        saved ? "Imported lyrics saved as your choice for this recording." : "Showing the imported lyrics, but they couldn’t be saved.";

    /// <summary>A file whose text has no LRC or TTML timing (the Mac's importLyrics, a Lunalyr line).</summary>
    public const string NoTimestamps = "This file has no usable LRC or TTML timestamps.";

    /// <summary>The source name imported lyrics are shown under.</summary>
    public const string ImportedSource = "Imported lyrics";

    // ---- Saved readings (Settings › Readings › Import readings from LRC; worded afresh: the Mac's are on Verso lines) ----

    /// <summary>Nothing to attach readings to (the Mac's ReadingsPage disabled reason, a Lunalyr line).</summary>
    public const string ReadingsNeedLyrics = "Readings can be imported once a song’s lyrics are showing.";

    /// <summary>No timestamp of the file fell on a lyric line: nothing changed.</summary>
    public const string NoReadingsMatched = "None of the file’s timestamps fall on this song’s lyric lines, so nothing changed.";

    /// <summary>Readings were added to <paramref name="count"/> lines and, when <paramref name="saved"/>, kept for the recording.</summary>
    public static string ReadingsAdded(int count, bool saved) =>
        $"Readings added to {count} {(count == 1 ? "line" : "lines")}." + (saved ? " Saved for this recording." : " They couldn’t be saved.");

    /// <summary>The reading file picker's title (the Mac's, a Lunalyr line).</summary>
    public const string ReadingPickerTitle = "Choose a reading LRC file";

    /// <summary>The largest lyric file imported (the Mac's InspectorImport).</summary>
    public const int ImportLimit = 1_000_000;

    // ---- Without synced lyrics ----

    public const string WithoutSyncedLyrics = "Without synced lyrics";

    public const string WhenNoneFound = "When none are found";

    /// <summary>"When none are found": the Mac's choices in its order, by the stored values.</summary>
    public static IReadOnlyList<SettingsChoice> NoLyricsChoices { get; } =
    [
        new("notice", "Show a short note", "A calm note on the wallpaper says so, then fades after a few seconds."),
        new("trackName", "Show title and artist", "The wallpaper shows the song’s title and artist in place of lyrics."),
        new("nothing", "Show nothing", "The wallpaper shows no words at all until a song with lyrics plays."),
    ];

    // ---- Tray flyout (the Mac's MenuBarLyricTiming) ----

    public const string FlyoutTapToSync = "Tap to sync…";

    public const string FlyoutStopTapToSync = "Stop tap to sync";

    public const string FlyoutUndoTapSync = "Undo tap sync";

    // ---- Tray flyout: Lyrics (the Mac's menu-bar panel rows that replaced its Look tiles, Test Build 177) ----

    public const string FlyoutLyrics = "Lyrics";

    /// <summary>The section's status, and the source's value, while a lookup runs.</summary>
    public const string FlyoutSearching = "Searching…";

    public const string FlyoutChosen = "Chosen for this song";

    /// <summary>"1 other found", "3 others found": choices not showing and close matches.</summary>
    public static string OthersFound(int count) =>
        count == 1 ? "1 other found" : string.Create(CultureInfo.InvariantCulture, $"{count} others found");

    public const string FlyoutSource = "Source";

    /// <summary>The Source row's help while other lyrics can be picked (the Mac's, 09c518e).</summary>
    public const string FlyoutSourceHelp = "Pick other lyrics found for this song";

    /// <summary>The Source row's help with nothing else to pick (the Mac's, 09c518e).</summary>
    public const string FlyoutSourceHelpNoOthers = "Search again, or find lyrics in Settings";

    public const string NoneFound = "None found";

    public const string NoOtherLyricsYet = "No other lyrics found yet";

    public const string StillLooking = "Still looking…";

    /// <summary>Opens Settings › Lyrics &amp; timing (the Mac's "Find Lyrics in Settings…", in Windows' sentence case).</summary>
    public const string FindLyricsInSettings = "Find lyrics in Settings…";

    public const string SearchEverySourceAgain = "Search every source again";

    public const string SearchEverySourceAgainHelp = "Ask every enabled source for this song’s lyrics again";

    /// <summary>
    /// A close match in the source menu, named like the other matches, with why it was not used: "Musixmatch ·
    /// Line-synced — a live version" (the Mac's MenuBarLyricSource.items, 09c518e).
    /// </summary>
    public static string CloseMatchItem(LyricRejection miss)
    {
        ArgumentNullException.ThrowIfNull(miss);
        var line = SourceLine(miss.Candidate);
        return string.IsNullOrEmpty(miss.Reason) ? line : $"{line} — {miss.Reason}";
    }

    /// <summary>
    /// A match's tooltip in the source menu: title · artist · length, leaving out what the source did not give (the Mac's
    /// LyricChoices.choice detail).
    /// </summary>
    public static string MatchToolTip(LyricCandidate candidate)
    {
        ArgumentNullException.ThrowIfNull(candidate);
        var parts = new List<string>(3);
        if (candidate.Title.Length > 0) parts.Add(candidate.Title);
        if (candidate.Artist.Length > 0) parts.Add(candidate.Artist);
        var detail = string.Join(" · ", parts);
        if (candidate.Duration is double duration && duration > 0) detail += " · " + LyricQuery.Clock(duration);
        return detail;
    }
}
