using Lunalyr.Shell;
using Lunalyr.Shell.Settings;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using static Lunalyr.App.Settings.SettingsGroups;
using static Lunalyr.App.Settings.SettingsKit;

namespace Lunalyr.App.Settings;

/// <summary>
/// Animated covers (the Mac's CoversPage.swift, Lunalyr's own lines; its one Verso-attributed line is a declaration), a
/// page of its own again as on the Mac: Use animated covers and what they are doing for the playing song, Placement (on
/// the Mac's picture), then Framing: Exclude this album, with Softening and the albums left out under More options. Edit ›
/// Undo for "Allow" has no Windows counterpart.
/// </summary>
internal static class CoversPage
{
    public static StackPanel Build(SettingsContext ctx, Func<AppController?> controller, Func<bool> reduceMotion)
    {
        var page = Page();
        Add(page, ctx, controller, reduceMotion);
        return page;
    }

    private static void Add(StackPanel section, SettingsContext ctx, Func<AppController?> controller, Func<bool> reduceMotion)
    {
        // Above everything (the Mac's CoversPage): while covers are on but the wallpaper isn't Custom Mix, a banner with the
        // way there; otherwise what covers are doing now.
        var banner = new InfoBar
        {
            Severity = InfoBarSeverity.Informational, IsClosable = false, Title = SettingsRows.Covers.BannerTitle,
        };
        var useMix = Button(SettingsRows.Covers.BannerButton, () => ctx.Update(s => s with { BackgroundMode = "auto" }), "Use Custom Mix wallpaper");
        ToolTipService.SetToolTip(useMix, SettingsRows.Covers.BannerHelp);
        banner.ActionButton = useMix;
        section.Children.Add(banner);
        var status = Caption("");
        section.Children.Add(status);
        section.Children.Add(Row(SettingsRows.Covers.Use,
            Toggle(ctx, s => s.UseMotionArtwork, (s, v) => s with { UseMotionArtwork = v }), "", help: SettingsCopy.UseAnimatedCovers));
        var still = Caption(SettingsCopy.ReduceMotionCovers);
        section.Children.Add(still);
        var placement = Row(SettingsRows.Covers.Placement,
            Combo(ctx, SettingsCopy.Placements, s => s.MotionPlacement, (s, v) => s with { MotionPlacement = v }, width: 200), "");
        section.Children.Add(placement);

        // Framing: the album playing left out; Softening and the albums left out under More options.
        Section(section, "Framing");
        var excludeToggle = new ToggleSwitch { OnContent = "On", OffContent = "Off", MinWidth = 0 };
        var exclude = Row(SettingsRows.Covers.Exclude, excludeToggle, "");
        section.Children.Add(exclude);
        section.Children.Add(Row(SettingsRows.Covers.Softening,
            Slider(ctx, 0, AppSettings.MotionBlurMax, 0.5, v => v <= 0 ? "None" : SettingsCopy.Percent(v / AppSettings.MotionBlurMax),
                s => s.MotionBlur, (s, v) => s with { MotionBlur = v }), "", help: SettingsCopy.SofteningHelp));
        // Exclude this album shows only for a song whose cover is looked up: only then is there an album to exclude.
        (string? Artist, string? Album) looked = default;
        excludeToggle.Toggled += (_, _) =>
        {
            if (looked.Artist is null && looked.Album is null) return;
            var (artist, album) = looked;
            ctx.Update(s => s.WithMotionExcluded(excludeToggle.IsOn, artist, album));
        };

        var excludedTitle = Caption(SettingsRows.Covers.Excluded.Label);
        excludedTitle.Margin = new Thickness(1, 8, 0, 0);
        section.Children.Add(Advanced(excludedTitle));
        var excluded = new StackPanel { Spacing = 4 };
        section.Children.Add(Advanced(excluded));
        IReadOnlyList<string>? listed = null;

        ctx.OnRefresh(s =>
        {
            var app = controller();
            var motion = app?.MotionStatus ?? new MotionCoverStatus(MotionCoverState.Unavailable);
            status.Text = SettingsCopy.CoverStatus(motion, app?.MotionCoversOffReason ?? "Lunalyr is still starting");
            var away = s.UseMotionArtwork && s.BackgroundMode != "auto";
            banner.Message = SettingsRows.Covers.BannerMessage(SettingsCopy.WallpaperTypeOf(s.BackgroundMode).Title);
            banner.IsOpen = away;
            banner.Visibility = away ? Visibility.Visible : Visibility.Collapsed;
            status.Visibility = away ? Visibility.Collapsed : Visibility.Visible;
            still.Visibility = reduceMotion() && s.UseMotionArtwork ? Visibility.Visible : Visibility.Collapsed;
            placement.Description = SettingsCopy.Placements.FirstOrDefault(p => p.Value == s.MotionPlacement)?.Detail ?? "";

            // A song is looked up (so it has an album to exclude) unless it is left out before the lookup.
            var lookedUp = motion.State is MotionCoverState.LookingUp or MotionCoverState.NotFound or MotionCoverState.Unreachable
                or MotionCoverState.Available or MotionCoverState.Excluded;
            looked = lookedUp ? (motion.Artist, motion.Album) : default;
            exclude.Visibility = lookedUp ? Visibility.Visible : Visibility.Collapsed;
            if (lookedUp)
            {
                excludeToggle.IsOn = s.ExcludesMotion(motion.Artist, motion.Album);
                exclude.Description = string.Join(" · ", new[] { motion.Artist, motion.Album }.Where(t => !string.IsNullOrEmpty(t)));
            }

            var list = s.MotionExclusions ?? [];
            excludedTitle.Visibility = excluded.Visibility = list.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
            if (!ReferenceEquals(list, listed))
            {
                listed = list;
                excluded.Children.Clear();
                foreach (var key in list)
                {
                    var title = AppSettings.MotionExclusionTitle(key);
                    var allow = Button("Allow", () => ctx.Update(c => c with { MotionExclusions = [.. (c.MotionExclusions ?? []).Where(k => k != key)] }),
                        $"Allow {title}");
                    ToolTipService.SetToolTip(allow, $"Allow animated covers for {title} again");
                    excluded.Children.Add(Card(title, null, "", allow));
                }
            }
        });
    }
}
