// The tray flyout's Lyrics section: the Mac's menu-bar panel rows that replaced its Look tiles (Test Build 177, from the
// Mac's 29 Nov handoff notes; the Mac commit is not yet available). Windows' panel never had the Look tiles, so the section
// is added under the song's lyric timing. It reads what Settings › Lyrics & timing already knows (LyricToolsState) and
// words each match as that page does (LyricToolsText.SourceLine: "LRCLIB · Word-by-word").

using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Ranking;
using Lunalyr.Shell.LyricTools;

namespace Lunalyr.Shell.Flyout;

/// <summary>What a row of the Source menu is.</summary>
public enum LyricSourceItemKind
{
    /// <summary>A match found: picking it uses it for this recording.</summary>
    Candidate,

    /// <summary>A close match not used, with why: picking it uses it all the same.</summary>
    CloseMatch,

    /// <summary>"No other lyrics found yet" / "Still looking…" (disabled).</summary>
    Note,

    Separator,

    /// <summary>Forgets the saved choice and asks every source again.</summary>
    ReturnToAutomatic,

    /// <summary>Opens Settings › Lyrics &amp; timing.</summary>
    OpenSettings,
}

/// <summary>One row of the Source menu.</summary>
public sealed record LyricSourceItem(LyricSourceItemKind Kind, string Title = "")
{
    public string? ToolTip { get; init; }

    /// <summary>The lyrics showing (checked, and disabled: there is nothing to pick).</summary>
    public bool IsChecked { get; init; }

    public bool IsEnabled { get; init; } = true;

    /// <summary>The match a <see cref="LyricSourceItemKind.Candidate"/> or <see cref="LyricSourceItemKind.CloseMatch"/> uses.</summary>
    public LyricCandidate? Candidate { get; init; }
}

/// <summary>The flyout's Lyrics section: a status, the Source menu, and Search every source again.</summary>
public sealed record FlyoutLyricSources
{
    /// <summary>Nothing playing: the section is hidden.</summary>
    public static FlyoutLyricSources Hidden { get; } = new();

    /// <summary>Shown only while a song is playing.</summary>
    public bool Visible { get; init; }

    /// <summary>"Searching…", "Chosen for this song", "2 others found", or null.</summary>
    public string? Status { get; init; }

    /// <summary>The Source menu's value: "LRCLIB · Word-by-word", "Searching…" or "None found".</summary>
    public string Value { get; init; } = LyricToolsText.NoneFound;

    public IReadOnlyList<LyricSourceItem> Items { get; init; } = [];

    /// <summary>The Source row's help: pick another, or (with no other to pick) search again or look in Settings.</summary>
    public string SourceHelp { get; init; } = LyricToolsText.FlyoutSourceHelpNoOthers;

    /// <summary>A lookup or search is running.</summary>
    public bool IsSearching { get; init; }

    /// <summary>Search every source again can be pressed (a song with a known length, lookups on, nothing running).</summary>
    public bool SearchAgainEnabled { get; init; }

    /// <param name="hasTrack">A song is playing.</param>
    /// <param name="tools">The matches found and the saved choice (<see cref="AppController.LyricTools"/>).</param>
    /// <param name="showing">The lyrics showing as found, before presentation (<see cref="AppController.ShowingLyrics"/>).</param>
    /// <param name="lyric">The lyrics showing as presented (their source and timing).</param>
    /// <param name="status">The controller's status line (<see cref="StatusText"/>).</param>
    /// <param name="canSearch">A search may run: the song's recording is known and lookups are on for this run.</param>
    public static FlyoutLyricSources From(bool hasTrack, LyricToolsState tools, LyricResult? showing, LyricNow lyric, string? status, bool canSearch)
    {
        ArgumentNullException.ThrowIfNull(tools);
        ArgumentNullException.ThrowIfNull(lyric);
        if (!hasTrack) return Hidden;

        var searching = tools.IsSearching || tools.IsRefining || status == StatusText.LookingUp;
        // The match showing, when the lyrics on screen are one of them (a pin or an import may be none of them).
        var shown = showing is null ? null : tools.Candidates.FirstOrDefault(c => Equals(c.Result, showing));
        var others = tools.Candidates.Count(c => !ReferenceEquals(c, shown)) + tools.Rejected.Count;

        var value = shown is not null ? LyricToolsText.SourceLine(shown)
            : FlyoutText.Source(lyric) ?? (searching ? LyricToolsText.FlyoutSearching : LyricToolsText.NoneFound);
        var statusText = searching ? LyricToolsText.FlyoutSearching
            : tools.Pinned ? LyricToolsText.FlyoutChosen
            : others > 0 ? LyricToolsText.OthersFound(others)
            : null;

        var items = new List<LyricSourceItem>();
        foreach (var candidate in tools.Candidates)
        {
            var isShown = ReferenceEquals(candidate, shown);
            items.Add(new LyricSourceItem(LyricSourceItemKind.Candidate, LyricToolsText.SourceLine(candidate))
            {
                ToolTip = LyricToolsText.MatchToolTip(candidate),
                IsChecked = isShown,
                IsEnabled = !isShown,
                Candidate = candidate,
            });
        }

        if (tools.Rejected.Count > 0)
        {
            if (items.Count > 0) items.Add(new LyricSourceItem(LyricSourceItemKind.Separator));
            foreach (var miss in tools.Rejected)
            {
                items.Add(new LyricSourceItem(LyricSourceItemKind.CloseMatch, LyricToolsText.CloseMatchItem(miss))
                {
                    ToolTip = LyricToolsText.MatchToolTip(miss.Candidate),
                    Candidate = miss.Candidate,
                });
            }
        }

        // The note only when nothing at all was found (the Mac: no choices and no close matches).
        if (tools.Candidates.Count == 0 && tools.Rejected.Count == 0)
            items.Add(new LyricSourceItem(LyricSourceItemKind.Note, searching ? LyricToolsText.StillLooking : LyricToolsText.NoOtherLyricsYet) { IsEnabled = false });

        items.Add(new LyricSourceItem(LyricSourceItemKind.Separator));
        if (tools.Pinned) items.Add(new LyricSourceItem(LyricSourceItemKind.ReturnToAutomatic, LyricToolsText.ReturnToAutomatic));
        items.Add(new LyricSourceItem(LyricSourceItemKind.OpenSettings, LyricToolsText.FindLyricsInSettings));

        return new FlyoutLyricSources
        {
            Visible = true,
            Status = statusText,
            Value = value,
            Items = items,
            SourceHelp = others > 0 ? LyricToolsText.FlyoutSourceHelp : LyricToolsText.FlyoutSourceHelpNoOthers,
            IsSearching = searching,
            SearchAgainEnabled = canSearch && !searching,
        };
    }
}
