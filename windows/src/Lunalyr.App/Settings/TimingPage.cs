using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Ranking;
using Lunalyr.Shell;
using Lunalyr.Shell.Settings;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using static Lunalyr.App.Settings.SettingsKit;

namespace Lunalyr.App.Settings;

/// <summary>
/// Timing &amp; sources (the Mac's TimingPage): this song's Lyric timing (its offset, where its lyrics came from and Tap to
/// sync) and Find lyrics; then, for every song, Sources (the rarer ones under More options) and Advanced timing. The
/// Mac's two columns ("This song", "Every song") are one column here, and its Lyrics section (From, Timing, Back to
/// automatic) is part of Lyric timing.
/// </summary>
internal static class TimingPage
{
    public static StackPanel Build(SettingsContext ctx, Func<AppController?> controller, Func<Task<string?>> chooseFolder, TimingTools tools)
    {
        var page = Page();

        // ---- This song (the Mac's ThemedSplitForm: "This song", then "Every song") ----
        ColumnTitle(page, SettingsRows.Timing.ThisSong);
        Section(page, "Lyric timing");
        var song = Card("Nothing playing", "Play a song to adjust its timing.", "");
        ctx.OnRefresh(_ =>
        {
            var status = controller()?.Status;
            if (status?.Title is { } title)
            {
                song.Title = status.Artist is { Length: > 0 } artist ? $"{title} — {artist}" : title;
                song.Description = status.LyricSource ?? status.Status;
            }
            else
            {
                song.Title = "Nothing playing";
                song.Description = "Play a song to adjust its timing.";
            }
        });
        page.Children.Add(song);
        LyricToolsRows.AddTapToSync(page, ctx, controller, tools);

        var offset = new Slider { StepFrequency = 0.05, SmallChange = 0.05, LargeChange = 0.5, Width = 220, IsThumbToolTipEnabled = false };
        var reset = new Button { Content = new FontIcon { Glyph = "", FontSize = 14 } };
        AutomationProperties.SetName(reset, "Reset song offset");
        ToolTipService.SetToolTip(reset, "Back to the lyrics’ own timing");
        var offsetRow = SliderRow(offset, SettingsCopy.FormatOffset, SettingsCopy.SpokenOffset, "Later", "Earlier", () =>
        {
            ctx.OnRefresh(_ =>
            {
                var current = controller()?.SongOffset;
                var value = current ?? 0;
                var (min, max) = SettingsCopy.SongOffsetRange(value);
                offset.Minimum = min;
                offset.Maximum = max;
                offset.Value = value;
                offset.IsEnabled = current is not null;
                reset.IsEnabled = current is not null && value != 0;
            });
            offset.ValueChanged += (_, e) =>
            {
                if (ctx.Loading) return;
                controller()?.SetSongOffset(Math.Round(e.NewValue / 0.05) * 0.05);
                reset.IsEnabled = e.NewValue != 0;
            };
        });
        reset.Click += (_, _) =>
        {
            controller()?.SetSongOffset(0);
            ctx.Refresh();
        };
        var offsetControls = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        offsetControls.Children.Add(offsetRow);
        offsetControls.Children.Add(reset);
        page.Children.Add(Row(SettingsRows.Timing.SongOffset, offsetControls, "\uE916",
            help: "Saved for this recording and the lyric source showing. Positive offsets bring lyrics in earlier."));
        AutomationProperties.SetName(offset, "Song offset");
        // Lyrics: mixed timing, a better match on its way, and a saved choice with the way back.
        LyricToolsRows.AddThisSong(page, ctx, controller);

        // ---- Find lyrics ----
        LyricToolsRows.AddFindLyrics(page, ctx, controller, tools);

        // ---- Every song: Sources (which services are asked, in what order, how the match is chosen) ----
        ColumnTitle(page, SettingsRows.Timing.EverySong);
        Section(page, "Sources");
        var mode = Row(SettingsRows.Timing.ChooseBy,
            Combo(ctx, SettingsCopy.MatchModes, s => s.LyricMatchMode, (s, v) => s with { LyricMatchMode = v }, width: 200), "\uE8CB");
        ctx.OnRefresh(s => mode.Description = SettingsCopy.MatchModes.FirstOrDefault(c => c.Value == s.LyricMatchMode)?.Detail ?? "");
        page.Children.Add(mode);
        var ranking = Note(SettingsRows.Timing.Ranking);
        ToolTipService.SetToolTip(ranking, LyricSourceSnapshot.RankingText);
        page.Children.Add(ranking);
        page.Children.Add(SourceList(ctx));
        page.Children.Add(BareButton(SettingsRows.Timing.Restore, () => ctx.Update(SettingsCopy.RestoreRecommendedOrder), "Restore recommended source order",
            "Put the sources back in the order Lunalyr recommends. Online services receive song metadata. Apple Music’s lyrics on this PC stay on this PC. New sources are available to enable here; existing choices are preserved."));
        // More options: other names, what shows without lyrics, the local folder.
        page.Children.Add(Row(SettingsRows.Timing.Aliases,
            Toggle(ctx, s => s.ArtistAliases, (s, v) => s with { ArtistAliases = v }), "\uE8D4", help: SettingsCopy.ArtistAliasesCaption));
        LyricToolsRows.AddWithoutSyncedLyrics(page, ctx);
        var folderCard = Row(SettingsRows.Timing.Folder, FolderButtons(ctx, chooseFolder), "\uE8B7");
        ctx.OnRefresh(s => folderCard.Description = string.IsNullOrEmpty(s.LyrimuseFolder) ? "None chosen" : s.LyrimuseFolder);
        page.Children.Add(folderCard);

        // ---- Advanced timing: everything under More options ----
        Section(page, "Advanced timing");
        page.Children.Add(Row(SettingsRows.Timing.GlobalOffset,
            Slider(ctx, -3, 3, 0.05, SettingsCopy.FormatOffset, s => s.LyricOffset, (s, v) => s with { LyricOffset = Math.Round(v / 0.05) * 0.05 },
                "Later", "Earlier", SettingsCopy.SpokenOffset), "\uE823"));
        // Back from Animation (Dec 2026), where Windows had moved it: the Mac keeps it here.
        var pauses = Row(SettingsRows.Timing.Pauses,
            Toggle(ctx, s => s.RepairQQGaps, (s, v) => s with { RepairQQGaps = v }), "\uE769");
        ctx.OnRefresh(s => ToolTipService.SetToolTip(pauses, SettingsCopy.PauseCaption(s.ShowInterludes)));
        page.Children.Add(pauses);
        return page;
    }

    /// <summary>The sources, each with a check box and buttons to raise or lower it.</summary>
    private static Border SourceList(SettingsContext ctx)
    {
        var list = new StackPanel { Spacing = 2 };
        var card = new Border { Style = Resource<Style>("Card"), Padding = new Thickness(16, 8, 12, 8), Child = list };
        AutomationProperties.SetName(card, SettingsRows.Timing.SourceList.Label);
        string[] shown = [""];
        ctx.OnRefresh(s =>
        {
            var rows = SettingsCopy.Sources(s);
            var key = string.Join("|", rows.Select(r => r.Value + (r.Enabled ? "+" : "-")));
            if (key == shown[0]) return;
            // Keyboard focus stays on the moved source's button.
            var focused = list.XamlRoot is { } root ? Microsoft.UI.Xaml.Input.FocusManager.GetFocusedElement(root) as FrameworkElement : null;
            var focusTag = focused?.Tag as string;
            shown[0] = key;
            list.Children.Clear();
            FrameworkElement? refocus = null;
            foreach (var row in rows)
            {
                var grid = new Grid { ColumnSpacing = 8 };
                grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
                var texts = new StackPanel();
                texts.Children.Add(new TextBlock { Text = row.Title });
                texts.Children.Add(Caption(row.Timing));
                var box = new CheckBox { Content = texts, IsChecked = row.Enabled, Tag = "check:" + row.Value };
                AutomationProperties.SetName(box, row.Title);
                AutomationProperties.SetHelpText(box, row.Timing);
                var value = row.Value;
                box.Checked += (_, _) => ctx.Update(x => SettingsCopy.SetSourceEnabled(x, value, true));
                box.Unchecked += (_, _) => ctx.Update(x => SettingsCopy.SetSourceEnabled(x, value, false));
                grid.Children.Add(box);
                var up = Arrow("", $"Raise {row.Title} priority", !row.IsFirst, () => ctx.Update(x => SettingsCopy.MoveSource(x, value, -1)));
                up.Tag = "up:" + row.Value;
                var down = Arrow("", $"Lower {row.Title} priority", !row.IsLast, () => ctx.Update(x => SettingsCopy.MoveSource(x, value, 1)));
                down.Tag = "down:" + row.Value;
                Grid.SetColumn(up, 1);
                Grid.SetColumn(down, 2);
                grid.Children.Add(up);
                grid.Children.Add(down);
                foreach (var element in new FrameworkElement[] { box, up, down })
                    if (focusTag is not null && (string)element.Tag == focusTag) refocus = element;
                list.Children.Add(grid);
            }
            if (refocus is Control control)
            {
                // A button that can no longer move (now first or last) hands focus to the check box.
                if (!control.IsEnabled) control = (Control)((Grid)control.Parent).Children[0];
                control.Focus(FocusState.Keyboard);
            }
        });
        AutomationProperties.SetName(list, "Lyric sources in priority order");
        return card;

        static Button Arrow(string glyph, string name, bool enabled, Action click)
        {
            var button = new Button
            {
                Content = new FontIcon { Glyph = glyph, FontSize = 12 },
                IsEnabled = enabled,
                MinWidth = 36,
                VerticalAlignment = VerticalAlignment.Center,
            };
            AutomationProperties.SetName(button, name);
            ToolTipService.SetToolTip(button, name);
            button.Click += (_, _) => click();
            return button;
        }
    }

    private static StackPanel FolderButtons(SettingsContext ctx, Func<Task<string?>> chooseFolder)
    {
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        var choose = new Button { Content = "Choose…" };
        AutomationProperties.SetName(choose, "Choose Lyrics Folder");
        ToolTipService.SetToolTip(choose, "Choose the folder Lyrimuse exports lyrics to");
        choose.Click += async (_, _) =>
        {
            if (await chooseFolder() is not { Length: > 0 } folder) return;
            // Choosing a folder switches the local source on, as the Mac does.
            ctx.Update(s => SettingsCopy.SetSourceEnabled(s with { LyrimuseFolder = folder }, LyricSourceId.Lyrimuse.RawValue(), true));
        };
        var clear = new Button { Content = "Clear" };
        AutomationProperties.SetName(clear, "Clear Lyrics Folder");
        clear.Click += (_, _) => ctx.Update(s => s with { LyrimuseFolder = "" });
        ctx.OnRefresh(s => clear.IsEnabled = !string.IsNullOrEmpty(s.LyrimuseFolder));
        buttons.Children.Add(choose);
        buttons.Children.Add(clear);
        return buttons;
    }
}
