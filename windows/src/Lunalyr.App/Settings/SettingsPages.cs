using Lunalyr.Core.NowPlaying;
using Lunalyr.Shell;
using Lunalyr.Shell.Guide;
using Lunalyr.Shell.LyricTools;
using Lunalyr.Shell.Settings;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using static Lunalyr.App.Settings.SettingsGroups;
using static Lunalyr.App.Settings.SettingsKit;

namespace Lunalyr.App.Settings;

/// <summary>
/// General (the Mac's GeneralPage, Lunalyr's own lines): Music players, On screen (with the desktop player and the tray
/// line), and App: starting at login, updates, the theme, and under More options the Guide, the welcome again and About.
/// The Mac's Shortcuts section is not on Windows (no global shortcuts).
/// </summary>
internal static class GeneralPage
{
    public static StackPanel Build(SettingsContext ctx, string version, Func<string?> themeOverride, Func<AppController?> controller,
                                   Func<IReadOnlyList<MediaSourceApp>> sharing, Lunalyr.App.Hosting.PackagingHooks? packaging = null,
                                   MirroringHooks? mirroring = null, Action? showAbout = null)
    {
        var page = Page();
        if (packaging?.SettingsProblem is { } problem)
            page.Children.Add(new InfoBar { Severity = InfoBarSeverity.Warning, IsClosable = true, IsOpen = true,
                Title = "Your settings file couldn’t be read", Message = problem });

        // ---- Music players: which player is followed (the Mac's custom.player; a chosen player's session is the only one read) ----
        Section(page, "Music players");
        var player = Row(SettingsRows.General.Player, PlayerChoiceCombo.Build(ctx, sharing), "");
        // What is followed now, as Windows reads it, in the tooltip (the Mac's caption is the rule above it).
        ctx.OnRefresh(s =>
        {
            var status = controller()?.Status;
            ToolTipService.SetToolTip(player, MusicPlayersCopy.PlayerDescription(status?.Player, status?.Title, s.Player, s.AirPlayReceiver));
        });
        page.Children.Add(player);
        // Receive AirPlay (Windows only): Lunalyr's own receiver, switched by the controller off the UI thread. A short
        // note under it says why it isn't receiving (a port in use, or off for this run).
        page.Children.Add(Row(SettingsRows.General.ReceiveAirPlay,
            Toggle(ctx, s => s.AirPlayReceiver, (s, v) => s.WithAirPlayReceiver(v)), ""));
        var airPlayNote = Caption("");
        airPlayNote.Visibility = Visibility.Collapsed;
        AutomationProperties.SetLiveSetting(airPlayNote, AutomationLiveSetting.Polite);
        ctx.OnRefresh(s =>
        {
            var note = s.AirPlayReceiver ? MusicPlayersCopy.ReceiveAirPlayNote(controller()?.AirPlayProblem) : null;
            airPlayNote.Text = note ?? "";
            airPlayNote.Visibility = note is null ? Visibility.Collapsed : Visibility.Visible;
        });
        page.Children.Add(Indented(airPlayNote));
        var readsOnly = Note(SettingsRows.General.ReadsOnly);
        ToolTipService.SetToolTip(readsOnly, "Lunalyr reads the song and its position, and controls playback only when you use its own buttons.");
        page.Children.Add(readsOnly);

        // ---- On screen: Hide lyrics, Karaoke, Pause wallpaper, the tray line; mirroring, the line's length and the desktop player under More options ----
        Section(page, "On screen");
        LyricsOnScreenSection.Add(page, ctx, mirroring);
        // The Mac's "Pause wallpaper" (the tray's Pause, here too).
        page.Children.Add(Row(SettingsRows.General.PauseWallpaper,
            Toggle(ctx, s => s.WallpaperPaused, (s, v) => s with { WallpaperPaused = v }),
            help: "Freezes every desktop wallpaper, lyrics included, until you resume it or Lunalyr next starts. The preview here keeps moving, so changes can still be judged."));
        ExtrasSections.AddTrayLyric(page, ctx);
        // The desktop player (the Mac's DesktopInteractionRows, under On screen's More options).
        var hover = Row(SettingsRows.General.PlayerOnHover,
            Toggle(ctx, s => s.ShowControlsOnHover, (s, v) => s with { ShowControlsOnHover = v }), "");
        ctx.OnRefresh(s => hover.Description = DesktopPlayerCopy.HoverCaption(s.ShowControlsOnHover));
        page.Children.Add(hover);
        // Windows only: it governs every animation, not a layout.
        page.Children.Add(Row(SettingsRows.General.FollowAnimationEffects,
            Toggle(ctx, s => s.MotionFollowsWindows, (s, v) => s with { MotionFollowsWindows = v, MotionNoticeShown = true }), ""));

        // ---- App ----
        Section(page, "App");
        PackagingRows.AddStartup(page, ctx, packaging);
        PackagingRows.AddUpdates(page, ctx, version, packaging);
        // Windows' App theme, where the Mac has Window style.
        var theme = Row(SettingsRows.General.AppTheme,
            Combo(ctx, SettingsCopy.AppThemes, s => s.AppTheme, (s, v) => s with { AppTheme = v }, width: 200), "");
        ctx.OnRefresh(_ => theme.Description = themeOverride() is { } forced
            ? $"How Lunalyr’s own windows look. This run shows them {forced} (--theme); your choice applies next time."
            : "How Lunalyr’s own windows look.");
        page.Children.Add(theme);
        // More options: the Lunalyr Guide (the Mac's "Every feature, explained", Test Build 203), the welcome again and About.
        var guide = Button(SettingsRows.General.Guide.Button!, () => App.GuideNavigation.Open());
        ToolTipService.SetToolTip(guide, GuideCopy.SettingsHelp);
        page.Children.Add(Row(SettingsRows.General.Guide, guide));
        // The first-run welcome again (docs/APP-SHELL.md, "Onboarding"): the same steps; finishing just closes.
        var welcome = Button(SettingsRows.General.Welcome.Button!, () => App.CurrentHost?.ShowWelcomeAgain());
        ToolTipService.SetToolTip(welcome, "Go through Lunalyr’s welcome again");
        page.Children.Add(Row(SettingsRows.General.Welcome, welcome, ""));
        // About (the Mac's About sheet): version, credits, licences and diagnostics, shown in this window.
        var about = Button(AboutTitle, () => showAbout?.Invoke());
        ToolTipService.SetToolTip(about, "What Lunalyr is built on, its project page and what stays on this PC");
        page.Children.Add(Row(SettingsRows.General.About, about, ""));
        return page;
    }

    /// <summary>The App section's button that opens About (the Mac's <c>GeneralPage.aboutTitle</c>).</summary>
    public const string AboutTitle = "About Lunalyr…";
}

/// <summary>Discord &amp; sharing (the Mac's ShareInspector): Discord, then the lyric card. Listen along is not on Windows.</summary>
internal static class SharingPage
{
    public static StackPanel Build(SettingsContext ctx, DiscordHooks? discord = null)
    {
        var page = Page();
        Section(page, "Discord");
        ExtrasSections.AddDiscord(page, ctx, discord);
        // The Mac's Listen along is not on Windows.
        Section(page, "Lyric card");
        LyricCardRows.Add(page, ctx);
        return page;
    }
}

/// <summary>Romanisation &amp; translation (the Mac's ReadingsPage): Romanisation (Display and Language; tone marks, saved readings and importing under More options), and Translation.</summary>
internal static class ReadingsPage
{
    public static StackPanel Build(SettingsContext ctx, Func<AppController?>? controller = null, Func<Task<string?>>? chooseReadingFile = null)
    {
        var page = Page();
        Section(page, "Romanisation");
        // Display belongs to a lyric style (LyricStyleProfiles): which one, and that the rest applies to both (the Mac's
        // ReadingsPage.styleNote).
        var styleNote = Note(SettingsRows.Readings.StyleNote, "");
        ctx.OnRefresh(s => styleNote.Text = SettingsRows.Readings.StyleNoteText(s.IsFloating));
        page.Children.Add(styleNote);
        page.Children.Add(Row(SettingsRows.Readings.Display,
            Combo(ctx, SettingsCopy.ReadingDisplays, s => s.RomanizationDisplay, (s, v) => s with { RomanizationDisplay = v }, width: 200),
            "\uE8D2", help: "Pronunciation in Latin letters, under the lyrics or instead of them."));
        page.Children.Add(Row(SettingsRows.Readings.Language,
            Combo(ctx, SettingsCopy.ReadingLanguages, s => s.RomanizationLanguage, (s, v) => s with { RomanizationLanguage = v }), "\uF2B7"));
        var timingNote = Note(SettingsRows.Readings.TimingNote);
        ToolTipService.SetToolTip(timingNote, "Readings follow the original timing. Local transliteration can miss names and unusual pronunciations.");
        page.Children.Add(timingNote);
        var cantonese = Note(SettingsRows.Readings.CantoneseNote);
        ToolTipService.SetToolTip(cantonese, "Lunalyr can’t generate Jyutping on this PC. Lyrics written in Cantonese show only readings from the lyric source or an imported reading LRC, never Mandarin pinyin. Cantonese songs in standard written Chinese look like Mandarin, so choose Cantonese for them. Language applies to every song: set it back to Detect automatically afterwards, or later Mandarin songs get no pinyin.");
        page.Children.Add(cantonese);
        // More options: tone marks, saved readings and importing them.
        var advancedStart = page.Children.Count;
        page.Children.Add(Row(SettingsRows.Readings.Tones, Toggle(ctx, s => s.RomanizationTones, (s, v) => s with { RomanizationTones = v }), "\uE8E9",
            help: "Off, readings drop every accent: tone marks (nǚ nu), long vowels (Kyō Kyo) and the rest."));
        page.Children.Add(Row(SettingsRows.Readings.Saved, Toggle(ctx, s => s.RomanizationSaved, (s, v) => s with { RomanizationSaved = v }), "\uE8F1",
            help: "Use readings that came with the lyrics before Lunalyr’s own."));
        // The Mac's Import Readings from LRC…: readings matched to the lines showing by time, then saved with the recording.
        var importRow = BareButton(SettingsRows.Readings.Import, () => { }, help: "Use readings from an LRC file for the lyrics showing");
        var import = ButtonOf(importRow);
        page.Children.Add(importRow);
        var needsLyrics = Caption(LyricToolsText.ReadingsNeedLyrics);
        page.Children.Add(needsLyrics);
        var warning = new InfoBar { Severity = InfoBarSeverity.Warning, IsClosable = false, IsOpen = false };
        var note = Caption("");
        note.Visibility = Visibility.Collapsed;
        AutomationProperties.SetLiveSetting(note, Microsoft.UI.Xaml.Automation.Peers.AutomationLiveSetting.Polite);
        AutomationProperties.SetLiveSetting(warning, Microsoft.UI.Xaml.Automation.Peers.AutomationLiveSetting.Assertive);
        page.Children.Add(warning);
        page.Children.Add(note);
        import.Click += async (_, _) =>
        {
            if (chooseReadingFile is null || await chooseReadingFile() is not { Length: > 0 } path) return;
            if (controller?.Invoke() is not { } c) return;
            var result = c.ImportReadingsFile(path);
            warning.Message = result.Failed ? result.Message : "";
            warning.IsOpen = result.Failed;
            note.Text = result.Failed ? "" : result.Message;
            note.Visibility = result.Failed ? Visibility.Collapsed : Visibility.Visible;
            ctx.QueueRefresh();
        };
        ctx.OnRefresh(_ =>
        {
            var showing = controller?.Invoke()?.HasSyncedLyrics == true;
            import.IsEnabled = showing && chooseReadingFile is not null;
            needsLyrics.Visibility = showing ? Visibility.Collapsed : Visibility.Visible;
        });
        var guides = Note(SettingsRows.Readings.GuidesNote);
        ToolTipService.SetToolTip(guides, "Saved readings are pronunciation guides. Translations are set under Translation below.");
        page.Children.Add(guides);
        var kana = Note(SettingsRows.Readings.KanaNote);
        ToolTipService.SetToolTip(kana, "Japanese readings are matched to the lyric’s kana, however they’re spaced. A reading written for other words isn’t shown; Lunalyr’s own reading is used for that line.");
        page.Children.Add(kana);
        AdvancedFrom(page, advancedStart);

        Section(page, "Translation");
        // The Mac's TranslationSection: translations that came with the lyrics. Windows has no on-device translator, so the
        // Mac's controls for translating on the Mac have no counterpart (docs/READINGS-WINDOWS.md).
        page.Children.Add(Row(SettingsRows.Readings.Show,
            Toggle(ctx, s => s.ShowTranslations, (s, v) => s with { ShowTranslations = v }), "\uE8C1", help: TranslationsCopy.Description));
        // Where they sit (the Mac's 5783d638): part of the lyric style, so each style and monitor keeps its own.
        var placements = Core.Compositions.TranslationPlacements.All
            .Select(p => new SettingsChoice(Core.Compositions.TranslationPlacements.Raw(p), Core.Compositions.TranslationPlacements.Title(p))).ToList();
        var placement = Combo(ctx, placements, s => s.TranslationPlacement, (s, v) => s with { TranslationPlacement = v });
        ToolTipService.SetToolTip(placement, TranslationsCopy.PlacementHelp);
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetHelpText(placement, TranslationsCopy.PlacementHelp);
        page.Children.Add(Indented(Row(SettingsRows.Readings.Placement, placement, glyph: null)).ShowWhen(ctx, s => s.ShowTranslations));
        var fromSource = Note(SettingsRows.Readings.SourceNote);
        ToolTipService.SetToolTip(fromSource, "A line’s own translation from the lyric source, such as a bilingual LRC file. Lyrics are never sent anywhere to be translated.");
        page.Children.Add(fromSource);
        return page;
    }
}

/// <summary>Performance (the Mac's PerformancePage): Power (frame rate and on battery; the rest under More options) and Troubleshooting.</summary>
internal static class PerformancePage
{
    /// <summary>
    /// "Lighter wallpaper": Low power visuals and Follow energy saver as one menu (the Settings reorganisation). Both keys
    /// stay; the menu writes only when it is changed, so the four stored combinations are never rewritten on opening.
    /// </summary>
    internal static readonly SettingsChoice[] LighterChoices =
    [
        new("never", "Never"), new("energySaver", "With energy saver"), new("always", "Always"),
    ];

    internal static string Lighter(AppSettings s) => s.LowPowerVisuals ? "always" : s.PauseOnBatterySaver ? "energySaver" : "never";

    internal static AppSettings WithLighter(AppSettings s, string value) => value switch
    {
        "always" => s with { LowPowerVisuals = true },
        "energySaver" => s with { LowPowerVisuals = false, PauseOnBatterySaver = true },
        _ => s with { LowPowerVisuals = false, PauseOnBatterySaver = false },
    };

    public static StackPanel Build(SettingsContext ctx, Func<AppController?>? controller = null)
    {
        var page = Page();
        Section(page, "Power");
        page.Children.Add(Row(SettingsRows.Performance.FrameRate,
            Combo(ctx, SettingsCopy.FrameRates, s => s.AnimationRate.ToString(System.Globalization.CultureInfo.InvariantCulture),
                (s, v) => s with { AnimationRate = int.Parse(v, System.Globalization.CultureInfo.InvariantCulture) }, width: 200),
            "\uEC4A", help: "How smoothly the wallpaper moves. Lower rates use less power."));
        // The Mac's "On battery" menu (custom.onBattery), with Windows' own wording.
        page.Children.Add(Row(SettingsRows.Performance.OnBattery,
            Combo(ctx, PowerCopy.OnBatteryChoices, s => s.OnBattery, (s, v) => s with { OnBattery = v }, width: 220), "\uE83F", help: PowerCopy.OnBatteryCaption));
        // Windows' stand-in for the Mac's "Follow macOS Low Power Mode": Low power visuals and Follow energy saver as one menu.
        page.Children.Add(Row(SettingsRows.Performance.Lighter, Combo(ctx, LighterChoices, Lighter, WithLighter, width: 220), "\uE83E"));
        // What power saving is doing now (the Mac's leaf captions): only while it changes something.
        var power = Caption("");
        page.Children.Add(power);
        void Follow(object? sender, EventArgs e) => ctx.QueueRefresh();
        if (controller?.Invoke() is { } app)
        {
            app.StatusChanged += Follow;
            ctx.Detached += () => app.StatusChanged -= Follow;
        }
        ctx.OnRefresh(s =>
        {
            power.Text = PowerCopy.InEffect(s, controller?.Invoke()?.Power) ?? "";
            power.Visibility = power.Text.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        });

        // More options: pausing covered wallpapers.
        var covered = Row(SettingsRows.Performance.PauseCovered,
            Toggle(ctx, s => s.PauseWhenCovered, (s, v) => s with { PauseWhenCovered = v }), "\uE7C4");
        ctx.OnRefresh(s => covered.Description = s.PauseWhenCovered
            ? "Goes by where windows are."
            : "");
        ToolTipService.SetToolTip(covered, "Pause fully covered wallpapers goes by where windows are: a wallpaper pauses while app windows cover its display. If one you can see through a window holds still, switch the pause off.");
        page.Children.Add(covered);
        // A game or full-screen app always pauses the wallpaper on its display; its fixed switch was cut (15 Nov 2026).

        // Tester feedback on 0.9.0: a log can be weeks away, a paste isn't.
        Section(page, "Troubleshooting");
        const string diagnosticsText =
            "Your graphics card, displays, HDR and refresh rate, what each display's wallpaper is doing and the last problems, ready to paste into a message. Nothing is sent anywhere.";
        Card? diagnostics = null;
        diagnostics = Row(SettingsRows.Performance.Diagnostics, Button(SettingsRows.Performance.Diagnostics.Button!, async () =>
        {
            if (App.CurrentHost is not { } host) return;
            // The result shows in the row itself (a caption under it left a gap while it was empty).
            diagnostics!.Description = "Collecting…";
            diagnostics.Description = await host.CopyDiagnosticsAsync()
                ? "Copied. Paste it into your message."
                : "Couldn't copy to the clipboard. " + diagnosticsText;
        }), "\uE8C8");
        diagnostics.Description = diagnosticsText;
        page.Children.Add(diagnostics);
        page.Children.Add(Row(SettingsRows.Performance.SimplerDrawing, Toggle(ctx, s => s.ReduceFlicker, (s, v) => s with { ReduceFlicker = v }), "\uE7F4"));
        return page;
    }
}
