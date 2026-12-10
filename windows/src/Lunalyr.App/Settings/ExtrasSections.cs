// Settings › General's tray lyric and Discord status rows (milestone 7), ported from the Mac's Menu bar section
// (ExtrasInspector) and Discord section (ShareInspector) in Sources/Settings/LyricExtrasInspector.swift, Lunalyr's own
// lines. Wording: Lunalyr.Shell.Settings.ExtrasCopy.

using Lunalyr.Core.Extras;
using Lunalyr.Shell.Settings;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using static Lunalyr.App.Settings.SettingsKit;

namespace Lunalyr.App.Settings;

/// <summary>What the Discord rows need from the app: the connection, when it changes, and why it is off this run.</summary>
internal sealed record DiscordHooks(Func<DiscordConnectionStatus> DiscordStatus, Action<Action> SubscribeDiscord, Action<Action> UnsubscribeDiscord,
    Func<string?> DiscordOffReason);

internal static class ExtrasSections
{
    /// <summary>"Lyric by the tray" and its longest line (the Mac's "Show the current line in the menu bar").</summary>
    public static void AddTrayLyric(StackPanel page, SettingsContext ctx)
    {
        page.Children.Add(Row(SettingsRows.General.TrayLyric,
            Toggle(ctx, s => s.TrayLyric, (s, v) => s with { TrayLyric = v }), "", help: ExtrasCopy.TrayCaption));
        page.Children.Add(Row(SettingsRows.General.LongestLine,
            Slider(ctx, TrayLyricTicker.LengthMin, TrayLyricTicker.LengthMax, 1, ExtrasCopy.Characters,
                s => s.TrayLyricLength, (s, v) => s with { TrayLyricLength = Math.Round(v) }, minimumLabel: "Short", maximumLabel: "Long"),
            help: ExtrasCopy.TrayFollows)
            .ShowWhen(ctx, s => s.TrayLyric));
    }

    /// <summary>Discord status: the switch, then (while it is on) the connection and what is shared.</summary>
    public static void AddDiscord(StackPanel page, SettingsContext ctx, DiscordHooks? hooks)
    {
        var offReason = hooks?.DiscordOffReason();
        var toggle = Toggle(ctx, s => s.DiscordPresence, (s, v) => s with { DiscordPresence = v });
        var main = Row(SettingsRows.Share.Discord, toggle, "\uE8F2",
            notYet: offReason is null ? null : ExtrasCopy.OffForRun(offReason));
        ToolTipService.SetToolTip(main, ExtrasCopy.DiscordMore);
        page.Children.Add(main);

        // While it is on: the connection and what the status shows; the rest under More options (the Mac's ShareInspector).
        if (hooks is not null && offReason is null)
        {
            var connection = Row(SettingsRows.Share.Connection, null, "");
            void ShowConnection()
            {
                var (text, connected) = ExtrasCopy.ConnectionRow(hooks.DiscordStatus());
                connection.Description = connected ? text : $"{text}. {ExtrasCopy.WaitingNote}";
            }
            ctx.OnRefresh(_ => ShowConnection());
            Action changed = ctx.QueueRefresh;
            hooks.SubscribeDiscord(changed);
            ctx.Detached += () => hooks.UnsubscribeDiscord(changed);
            page.Children.Add(connection.ShowWhen(ctx, s => s.DiscordPresence));
        }
        page.Children.Add(Row(SettingsRows.Share.StatusShows,
            Combo(ctx, ExtrasCopy.StatusTexts, s => s.DiscordStatusText, (s, v) => s with { DiscordStatusText = v }, width: 200), "")
            .ShowWhen(ctx, s => s.DiscordPresence));
        void More(SettingsRow row, FrameworkElement control, string? help = null) =>
            page.Children.Add(Row(row, control, "", help: help).ShowWhen(ctx, s => s.DiscordPresence));
        More(SettingsRows.Share.ShowLyric, Toggle(ctx, s => s.DiscordLyric, (s, v) => s with { DiscordLyric = v }));
        More(SettingsRows.Share.Cover, Toggle(ctx, s => s.DiscordCover, (s, v) => s with { DiscordCover = v }), ExtrasCopy.CoverMore);
        More(SettingsRows.Share.Progress, Toggle(ctx, s => s.DiscordProgress, (s, v) => s with { DiscordProgress = v }));
        More(SettingsRows.Share.SongButton, Toggle(ctx, s => s.DiscordShowsSongButton, (s, v) => s with { DiscordSongButton = v }), ExtrasCopy.SongButtonMore);
        More(SettingsRows.Share.GetButton, Toggle(ctx, s => s.DiscordButton, (s, v) => s with { DiscordButton = v }));
        More(SettingsRows.Share.Paused, Toggle(ctx, s => s.DiscordPaused, (s, v) => s with { DiscordPaused = v }));
        More(SettingsRows.Share.Lead,
            Slider(ctx, 0, DiscordPresence.LeadMax, 0.5, ExtrasCopy.Lead, s => s.DiscordLyricLead, (s, v) => s with { DiscordLyricLead = Math.Round(v * 2) / 2 },
                minimumLabel: "With the music", maximumLabel: "Earlier"));
    }
}
