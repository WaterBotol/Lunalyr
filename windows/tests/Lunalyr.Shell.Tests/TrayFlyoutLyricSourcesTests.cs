using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Ranking;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Shell.Flyout;
using Lunalyr.Shell.LyricTools;

namespace Lunalyr.Shell.Tests;

/// <summary>
/// The tray flyout's Lyrics section (the Mac's menu-bar Lyrics rows, Test Build 177), from plain values. Written from the
/// Mac's 29 Nov handoff notes, then checked against the Mac's commit 09c518e and its MenuBarPanelTests.
/// </summary>
public sealed class TrayFlyoutLyricSourcesTests
{
    private static LyricResult.Synced LineSynced(string source, string text) =>
        new([new LyricLine { Start = 10, End = 14, Text = text }, new LyricLine { Start = 15, End = 19, Text = text + " again" }],
            new LyricProvenance("Line-synced", source));

    private static readonly LyricCandidate Lrclib = new(LyricSourceId.Lrclib, LineSynced("LRCLIB", "From LRCLIB"), "Midnight Rain", "Taylor Swift", 174, 0.9);
    private static readonly LyricCandidate NetEase = new(LyricSourceId.NetEase, LineSynced("NetEase", "From NetEase"), "Midnight Rain", "Taylor Swift", null, 0.7);
    private static readonly LyricCandidate Kugou = new(LyricSourceId.Kugou, LineSynced("Kugou", "From Kugou"), "Midnight Rain (Live)", "Taylor Swift", 260, 0.4);
    private static readonly LyricRejection CloseMiss = new(Kugou, "a live recording");

    private static LyricNow Now(LyricResult? shown) => LyricNow.At(shown, 12, false, false);

    private static FlyoutLyricSources Section(LyricToolsState tools, LyricResult? showing, string status = StatusText.Showing, bool canSearch = true,
        bool hasTrack = true) => FlyoutLyricSources.From(hasTrack, tools, showing, Now(showing), status, canSearch);

    [Fact]
    public void OnlyWhileASongPlays()
    {
        var hidden = Section(LyricToolsState.Empty, null, hasTrack: false);
        Assert.False(hidden.Visible);
        Assert.Same(FlyoutLyricSources.Hidden, hidden);
        Assert.True(Section(LyricToolsState.Empty, null).Visible);

        // Through the flyout's state: hidden with nothing playing, shown with a song.
        Assert.False(TrayFlyoutState.From(new FlyoutInputs()).LyricSources.Visible);
        var playing = new AppStatus { Title = "Midnight Rain", Artist = "Taylor Swift", Status = StatusText.Showing, Playback = PlaybackStatus.Playing };
        var state = TrayFlyoutState.From(new FlyoutInputs
        {
            Status = playing,
            LyricTools = new LyricToolsState { Candidates = [Lrclib, NetEase] },
            ShowingLyrics = Lrclib.Result,
            Lyric = Now(Lrclib.Result),
            CanSearchLyrics = true,
        });
        Assert.True(state.LyricSources.Visible);
        Assert.Equal("LRCLIB · Line-synced", state.LyricSources.Value);
        Assert.Equal("1 other found", state.LyricSources.Status);
        Assert.True(state.LyricSources.SearchAgainEnabled);
    }

    [Fact]
    public void TheStatusSaysSearchingThenChosenThenHowManyOthers()
    {
        var found = new LyricToolsState { Candidates = [Lrclib, NetEase], Rejected = [CloseMiss] };
        Assert.Equal("Searching…", Section(found, Lrclib.Result, StatusText.LookingUp).Status);
        Assert.Equal("Searching…", Section(found with { IsSearching = true }, Lrclib.Result).Status);
        Assert.Equal("Searching…", Section(found with { IsRefining = true }, Lrclib.Result).Status);
        Assert.Equal("Chosen for this song", Section(found with { Pinned = true }, Lrclib.Result).Status);
        Assert.Equal("2 others found", Section(found, Lrclib.Result).Status); // NetEase and the close match
        Assert.Equal("1 other found", Section(found with { Rejected = [] }, Lrclib.Result).Status);
        Assert.Null(Section(new LyricToolsState { Candidates = [Lrclib] }, Lrclib.Result).Status);
        Assert.Null(Section(LyricToolsState.Empty, null, StatusText.NoLyrics).Status);
        Assert.Equal("1 other found", LyricToolsText.OthersFound(1));
        Assert.Equal("12 others found", LyricToolsText.OthersFound(12));
    }

    [Fact]
    public void ShowingLyricsThatAreNoneOfTheMatchesLeaveThemAllAsOthers()
    {
        // A saved choice or an imported file: every match is another choice.
        var imported = LineSynced(LyricToolsText.ImportedSource, "Mine");
        var section = Section(new LyricToolsState { Candidates = [Lrclib, NetEase], Pinned = false }, imported);
        Assert.Equal("2 others found", section.Status);
        Assert.Equal("Imported lyrics · Line-synced", section.Value);
        Assert.DoesNotContain(section.Items, item => item.IsChecked);
    }

    [Fact]
    public void TheSourceValueNamesTheLyricsShowing()
    {
        Assert.Equal("LRCLIB · Line-synced", Section(new LyricToolsState { Candidates = [Lrclib] }, Lrclib.Result).Value);
        Assert.Equal("NetEase Cloud Music · Line-synced", Section(new LyricToolsState { Candidates = [Lrclib, NetEase] }, NetEase.Result).Value);
        Assert.Equal("Searching…", Section(LyricToolsState.Empty, null, StatusText.LookingUp).Value);
        Assert.Equal("None found", Section(LyricToolsState.Empty, null, StatusText.NoLyrics).Value);
    }

    [Fact]
    public void TheMenuListsTheMatchesTheCloseOnesAndTheWayOut()
    {
        var section = Section(new LyricToolsState { Candidates = [Lrclib, NetEase], Rejected = [CloseMiss], Pinned = true }, NetEase.Result);
        Assert.Equal(
        [
            (LyricSourceItemKind.Candidate, "LRCLIB · Line-synced", false, true),
            (LyricSourceItemKind.Candidate, "NetEase Cloud Music · Line-synced", true, false),
            (LyricSourceItemKind.Separator, "", false, true),
            (LyricSourceItemKind.CloseMatch, "Kugou Music · Line-synced — a live recording", false, true),
            (LyricSourceItemKind.Separator, "", false, true),
            (LyricSourceItemKind.ReturnToAutomatic, "Return to automatic", false, true),
            (LyricSourceItemKind.OpenSettings, "Find lyrics in Settings…", false, true),
        ], section.Items.Select(i => (i.Kind, i.Title, i.IsChecked, i.IsEnabled)));
        Assert.Equal("Midnight Rain · Taylor Swift · 2:54", section.Items[0].ToolTip);
        Assert.Equal("Midnight Rain · Taylor Swift", section.Items[1].ToolTip); // no length reported
        Assert.Same(Lrclib, section.Items[0].Candidate);
        Assert.Same(Kugou, section.Items[3].Candidate);
        Assert.Equal("Midnight Rain (Live) · Taylor Swift · 4:20", section.Items[3].ToolTip);
        Assert.Equal("Pick other lyrics found for this song", section.SourceHelp);
    }

    [Fact]
    public void WithNoOtherChoiceTheMenuSaysSo()
    {
        var alone = Section(new LyricToolsState { Candidates = [Lrclib] }, Lrclib.Result);
        Assert.Equal(
        [
            (LyricSourceItemKind.Candidate, "LRCLIB · Line-synced", false),
            (LyricSourceItemKind.Separator, "", true),
            (LyricSourceItemKind.OpenSettings, "Find lyrics in Settings…", true),
        ], alone.Items.Select(i => (i.Kind, i.Title, i.IsEnabled)));

        // The note only when nothing at all was found (the Mac: no choices and no close matches).
        var none = Section(LyricToolsState.Empty, null, StatusText.NoLyrics);
        Assert.Equal("No other lyrics found yet", none.Items[0].Title);
        Assert.False(none.Items[0].IsEnabled);
        Assert.Equal("Search again, or find lyrics in Settings", none.SourceHelp);
        Assert.Equal("Search again, or find lyrics in Settings", alone.SourceHelp);

        var looking = Section(LyricToolsState.Empty, null, StatusText.LookingUp);
        Assert.Equal([LyricSourceItemKind.Note, LyricSourceItemKind.Separator, LyricSourceItemKind.OpenSettings], looking.Items.Select(i => i.Kind));
        Assert.Equal("Still looking…", looking.Items[0].Title);
        Assert.DoesNotContain(looking.Items, i => i.Kind == LyricSourceItemKind.ReturnToAutomatic); // nothing pinned
    }

    // ---- The Mac's MenuBarPanelTests (09c518e), on the same three lyrics in Windows' timing words ----

    private static LyricResult.Synced Timed(string precision, string source) =>
        new([new LyricLine { Start = 10, End = 14, Text = "From " + source }], new LyricProvenance(precision, source));

    private static readonly LyricResult.Synced WordTimed = new(
        [new LyricLine { Start = 10, End = 14, Text = "Stay here tonight", Words = [new LyricWord("Stay", 10, 11), new LyricWord("here", 11, 12.5), new LyricWord("tonight", 12.5, 14)], WordTimed = true }],
        new LyricProvenance("Word-by-word", "LRCLIB"));

    private static readonly LyricCandidate FoundLrclib = new(LyricSourceId.Lrclib, WordTimed, "Song", "Artist", 214, 0.9);
    private static readonly LyricCandidate FoundNetEase = new(LyricSourceId.NetEase, Timed("Line-synced", "NetEase"), "Song", "Artist", 215, 0.7);
    private static readonly LyricCandidate FoundMusixmatch = new(LyricSourceId.Musixmatch, Timed("Line-synced", "Musixmatch"), "Song (Live)", "Artist", 250, 0.4);
    private static readonly LyricToolsState Found = new()
    {
        Candidates = [FoundLrclib, FoundNetEase],
        Rejected = [new LyricRejection(FoundMusixmatch, "a live version")],
    };

    // Ported from MenuBarPanelTests.swift: testTheLyricsRowNamesWhereTheLyricsCameFrom
    [Fact]
    public void TheLyricsRowNamesWhereTheLyricsCameFrom()
    {
        Assert.Equal("LRCLIB · Word-by-word", Section(Found, FoundLrclib.Result).Value);
        Assert.Equal("2 others found", Section(Found, FoundLrclib.Result).Status);
        Assert.Equal("1 other found", Section(Found with { Rejected = [] }, FoundLrclib.Result).Status);
        Assert.Equal("None found", Section(LyricToolsState.Empty, null, StatusText.NoLyrics).Value);
        Assert.Null(Section(LyricToolsState.Empty, null, StatusText.NoLyrics).Status);
        Assert.Equal("Searching…", Section(new LyricToolsState { IsSearching = true }, null).Status);
        Assert.Equal("Searching…", Section(new LyricToolsState { IsSearching = true }, null).Value);
        Assert.Equal("Chosen for this song", Section(Found with { Pinned = true }, FoundLrclib.Result).Status);
    }

    // Ported from MenuBarPanelTests.swift: testTheSourceMenuListsEveryLyricsFoundThenTheWaysOut
    [Fact]
    public void TheSourceMenuListsEveryLyricsFoundThenTheWaysOut()
    {
        var items = Section(Found, FoundLrclib.Result).Items;
        Assert.Equal(["LRCLIB · Word-by-word", "NetEase Cloud Music · Line-synced", "Musixmatch · Line-synced — a live version", "Find lyrics in Settings…"],
            items.Where(i => i.Kind != LyricSourceItemKind.Separator).Select(i => i.Title));
        Assert.True(items[0].IsChecked);
        Assert.False(items[0].IsEnabled); // the lyrics showing can't be picked again
        Assert.Equal("Song · Artist · 3:34", items[0].ToolTip);
        Assert.Contains("Return to automatic", Section(Found with { Pinned = true }, FoundLrclib.Result).Items.Select(i => i.Title));
        Assert.Equal("No other lyrics found yet", Section(LyricToolsState.Empty, null, StatusText.NoLyrics).Items[0].Title);
    }

    [Fact]
    public void SearchEverySourceAgainWaitsForTheSearchAndNeedsASong()
    {
        var found = new LyricToolsState { Candidates = [Lrclib] };
        Assert.True(Section(found, Lrclib.Result).SearchAgainEnabled);
        Assert.False(Section(found, Lrclib.Result, StatusText.LookingUp).SearchAgainEnabled);
        Assert.False(Section(found with { IsSearching = true }, Lrclib.Result).SearchAgainEnabled);
        Assert.False(Section(found, Lrclib.Result, canSearch: false).SearchAgainEnabled); // no length yet, or --no-network
    }
}
