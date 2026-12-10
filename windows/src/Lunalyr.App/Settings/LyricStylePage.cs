using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Shell;
using Lunalyr.Shell.Settings;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using static Lunalyr.App.Settings.SettingsGroups;
using static Lunalyr.App.Settings.SettingsKit;

namespace Lunalyr.App.Settings;

/// <summary>Settings › Text (the Mac's LyricStylePage).</summary>
internal static class TextPage
{
    public static StackPanel Build(SettingsContext ctx, FloatingHooks floating, Func<AppController?> controller) =>
        LyricStylePage.BuildText(ctx, floating, controller);
}

/// <summary>Settings › Animation (the Mac's AnimationPage).</summary>
internal static class AnimationPage
{
    public static StackPanel Build(SettingsContext ctx, Func<bool> reduceMotion, FloatingHooks floating) =>
        LyricStylePage.BuildAnimation(ctx, reduceMotion, floating);
}

/// <summary>
/// The lyric style's two pages, Text and Animation (the Mac split Lyric style into them): where lyrics show, the layout
/// and Custom Mix's rotation, remembered styles, size, typeface and mixed fonts, text and highlight colours, readability,
/// the song title, credits and backing vocals; word entrances, the reveal and the next-word preview, Echo's and the
/// constellations' own sliders, instrumental breaks, and word symbols and actions.
/// </summary>
internal static class LyricStylePage
{
    private const string Automatic = AppSettings.AllLayoutsKey;

    /// <summary>
    /// Text (the Mac's LyricStylePage, Lunalyr's own lines): on the picture, the monitor, the style being edited, the
    /// layout and Change layout every song; then Displays, Style, Size and place, Typeface, Colour, Readability and
    /// Shown with the lyrics, in the Mac's order.
    /// </summary>
    public static StackPanel BuildText(SettingsContext ctx, FloatingHooks floating, Func<AppController?> controller)
    {
        // The song playing, for remembered styles: its query (once its length is known) and artist.
        PlayingSong Playing() => new(controller()?.CurrentQuery, controller()?.Status.Artist);

        var page = Page();

        // ---- The picture (the Mac's canvas): the monitor, Editing, the layout and Change layout every song ----
        MonitorBar.Add(page, ctx, floating);
        FloatingLyricsSection.AddSurface(page, ctx, floating);
        // The layout picker (the Mac's tiles on the canvas; its Calm/Bold/Playful groups are a later task).
        var layoutCard = Row(SettingsRows.Text.Layout, Combo(ctx, SettingsCopy.Layouts, s => s.LyricComposition, (s, v) => s with { LyricComposition = v }),
            "\uE8A1");
        AutomationProperties.SetName(layoutCard, "Layout");
        page.Children.Add(layoutCard);
        page.Children.Add(Row(SettingsRows.Text.RotateLayouts, Toggle(ctx, s => s.RotateLayouts, (s, v) => s with { RotateLayouts = v }),
            "\uE8B1",
            help: "Custom Mix takes the next layout for each new song.")
            .ShowWhen(ctx, s => s.LyricComposition == Automatic));

        // ---- Displays ----
        FloatingLyricsSection.AddDisplays(page, ctx, floating);

        // ---- Style: what the layout does, a style remembered for this song, and remembered styles ----
        Section(page, "Style");
        // Under Custom Mix, which layout the song playing took (the Mac's 68bac63: "Custom Mix · Hinge"), before what it does.
        var layoutNote = Caption("");
        void ShowLayout(AppSettings s)
        {
            var detail = SettingsCopy.Layouts.FirstOrDefault(c => c.Value == s.LyricComposition)?.Detail ?? "";
            // The layout drawn (a remembered one wins over Custom Mix's pick), as the Mac's lyric layer reports it.
            var showing = s.LyricComposition == Automatic && controller()?.Status.Title is not null ? controller()?.ShownComposition : null;
            layoutNote.Text = showing is null ? detail : $"Now {SettingsCopy.ShowingLayoutTitle(Automatic, showing)}. {detail}";
        }
        ctx.OnRefresh(ShowLayout);
        if (controller() is { } playingController)
        {
            void Changed(object? sender, EventArgs e) => layoutNote.DispatcherQueue?.TryEnqueue(() => ShowLayout(ctx.Current));
            playingController.StatusChanged += Changed;
            ctx.Detached += () => playingController.StatusChanged -= Changed;
        }
        page.Children.Add(layoutNote);
        page.Children.Add(RememberedNote(ctx, Playing, StyleAspect.Layout));
        page.Children.Add(Row(SettingsRows.Text.UseRemembered, Toggle(ctx, s => s.StyleMemoryEnabled, (s, v) => s with { StyleMemoryEnabled = v }),
            "\uE734",
            help: "A layout and colour kept for a song or artist wins while it plays."));
        AddMemory(page, ctx, Playing);
        // More options: the rotation's counts.
        page.Children.Add(Advanced(Expander(SettingsRows.Text.Rotation.Label,
                "Songs in a row per layout. 0 leaves one out.", "", RotationList(ctx))
            .ShowWhen(ctx, s => s.LyricComposition == Automatic && s.RotateLayouts)));

        // ---- Size and place: Lyric size on the desktop; the floating windows' size and place ----
        Section(page, "Size and place");
        page.Children.Add(Row(SettingsRows.Text.LyricSize, Slider(ctx, 0.7, 1.5, 0.01, SettingsCopy.Percent, s => s.LyricScale, (s, v) => s with { LyricScale = Math.Round(v, 2) }),
            "\uE8E9")
            .ShowWhen(ctx, s => !s.IsFloating));
        FloatingLyricsSection.AddSizeAndPlace(page, ctx, floating);

        // ---- Typeface ----
        Section(page, "Typeface");
        var typeface = Row(SettingsRows.Text.Typeface, Combo(ctx, SettingsCopy.FontChoices, s => s.FontChoice, (s, v) => s with { FontChoice = v }),
            "\uE8D2");
        ctx.OnRefresh(s =>
        {
            var detail = SettingsCopy.FontChoices.FirstOrDefault(c => c.Value == s.FontChoice)?.Detail ?? "";
            typeface.Description = s.RandomizeLyricFonts ? $"{detail} {LyricStyleCopy.RandomisedTypeface}".Trim() : detail;
        });
        page.Children.Add(typeface);
        // The Mac's InstalledFontPicker (7fa2f68): a searchable list of the families on this PC, each in its own face.
        page.Children.Add(Indented(Row(SettingsRows.Text.InstalledFamily, InstalledFontPicker.Build(ctx, InstalledFontLibrary.Shared),
            null,
            stacked: true))
            .ShowWhen(ctx, s => s.FontChoice == "installed"));
        // Windows' rows for what the Mac's one Font variety menu writes (that menu is a later task).
        page.Children.Add(Row(SettingsRows.Text.Randomise, Toggle(ctx, s => s.RandomizeLyricFonts, (s, v) => s with { RandomizeLyricFonts = v }),
            "\uE8D3",
            help: LyricStyleCopy.Randomise));
        var editorial = Row(SettingsRows.Text.Editorial, Toggle(ctx, s => s.EditorialTypography, (s, v) => s with { EditorialTypography = v }),
            "\uE8D2",
            help: LyricStyleCopy.EditorialTypography);
        ctx.OnRefresh(s => editorial.Description = LyricStyleCopy.EditorialNote(SettingsCopy.Kind(s.LyricComposition)) is { } note
            ? $"{LyricStyleCopy.EditorialTypography} {note}" : LyricStyleCopy.EditorialTypography);
        page.Children.Add(editorial);
        page.Children.Add(Indented(Row(SettingsRows.Text.EditorialAmount, Slider(ctx, 0, 1, 0.01, SettingsCopy.Percent, s => s.EditorialAmount, (s, v) => s with { EditorialAmount = Math.Round(v, 2) }),
            null))
            .ShowWhen(ctx, s => s.EditorialTypography));

        // ---- Colour: the colour and its note, the highlight colour; strength, speed, your colours and pastel in More options ----
        Section(page, "Colour");
        var colour = Row(SettingsRows.Text.Colour, Combo(ctx, LyricStyleCopy.ColourChoices, s => s.ColourMode.RawValue(), (s, v) => s with { LyricColourMode = v }),
            "\uE790");
        ctx.OnRefresh(s => colour.Description = LyricStyleCopy.ColourDetail(s.ColourMode));
        page.Children.Add(colour);
        page.Children.Add(RememberedNote(ctx, Playing, StyleAspect.Colour));
        var highlight = Row(SettingsRows.Text.Highlight, Combo(ctx, SettingsCopy.HighlightModes, s => s.LyricHighlightMode, (s, v) => s with { LyricHighlightMode = v }),
            "\uE7E6");
        ctx.OnRefresh(s => highlight.Description = (SettingsCopy.HighlightModes.FirstOrDefault(c => c.Value == s.LyricHighlightMode)?.Detail ?? "")
            + " For Cutout labels, tiles and Cascade’s held words.");
        page.Children.Add(highlight);
        page.Children.Add(Advanced(Row(SettingsRows.Text.ColourStrength, Slider(ctx, LyricColourOptions.StrengthMin, LyricColourOptions.StrengthMax, 0.01, SettingsCopy.Percent,
                s => s.LyricColourStrength, (s, v) => s with { LyricColourStrength = Math.Round(v, 2) }, "Neutral", "Vivid"),
            "\uE793",
            help: LyricStyleCopy.ColourBacking)));
        page.Children.Add(Advanced(Row(SettingsRows.Text.ColourSpeed, Slider(ctx, LyricColourOptions.SpeedMin, LyricColourOptions.SpeedMax, 0.01, SettingsCopy.Percent,
                    s => s.LyricColourSpeed, (s, v) => s with { LyricColourSpeed = Math.Round(v, 2) }, "Slow", "Lively"),
            "\uE8B1")
            .ShowWhen(ctx, s => s.ColourMode.Drifts())));
        page.Children.Add(Advanced(Row(SettingsRows.Text.YourColours, CustomColours(ctx),
            null)
            .ShowWhen(ctx, s => s.ColourMode == LyricColourMode.CustomGradient)));
        // Every colour mode (the owner, 10 Dec 2026; the Mac shows it for the custom gradient only).
        var pastel = Row(SettingsRows.Text.Pastel, Toggle(ctx, s => s.LyricColourPastel, (s, v) => s with { LyricColourPastel = v }),
            "",
            help: LyricStyleCopy.Pastel);
        ctx.OnRefresh(s => pastel.Description = LyricStyleCopy.PastelDetail(s.ColourMode));
        page.Children.Add(Advanced(pastel));
        page.Children.Add(Note(SettingsRows.Text.PastelNote));
        page.Children.Add(Advanced(Row(SettingsRows.Text.YourHighlight, HighlightPicker(ctx),
            null,
            help: "Text on a tile always keeps 4.5:1 contrast.")
            .ShowWhen(ctx, s => s.LyricHighlightMode == "custom")));
        page.Children.Add(Note(SettingsRows.Text.HighlightNote).ShowWhen(ctx, s => s.LyricHighlightMode == "custom"));

        // ---- Readability: automatic text backing; the backing's strength and the floating windows' shade in More options ----
        Section(page, "Readability");
        var backing = Row(SettingsRows.Text.AutomaticBacking, Toggle(ctx, s => s.TextBackingAutomatic, (s, v) => s with { TextBackingAutomatic = v }),
            "\uE7B3");
        ctx.OnRefresh(s => backing.Description = SettingsCopy.BackingCaption(s.BackgroundMode == "desktop", s.TextBackingAutomatic));
        page.Children.Add(backing);
        page.Children.Add(Advanced(Row(SettingsRows.Text.TextBacking, Slider(ctx, 0, 1, 0.01, SettingsCopy.PercentOrNone, s => s.TextBacking, (s, v) => s with { TextBacking = v }),
            null)
            .ShowWhen(ctx, s => !s.TextBackingAutomatic)));
        FloatingLyricsSection.AddReadability(page, ctx);

        // ---- Shown with the lyrics: the song title, credits and backing vocals ----
        Section(page, "Shown with the lyrics");
        // The Mac's 20ceaec: the song title's two switches (at the start, and d849c49's kept for the whole song) as one
        // choice. Off leaves "whole song" as it was, so the menu's own refresh never changes what it read.
        page.Children.Add(Row(SettingsRows.Text.SongTitle, Combo(ctx, LyricStyleCopy.SongTitleChoices, s => s.SongTitle.Value(), (s, v) => s.WithSongTitle(SongTitleShowings.Parse(v))),
            "\uE8C1",
            help: LyricStyleCopy.SongTitle));
        page.Children.Add(Indented(Row(SettingsRows.Text.AlbumCover, Toggle(ctx, s => s.OpeningTitleCover, (s, v) => s with { OpeningTitleCover = v }).EnableWhen(ctx, s => s.OpeningTitle),
            null)));
        // The Mac's 43ce914: the title card is white with a white glow, or each line in a colour of your own, glowing in
        // it. Kept app-wide, like the card's place. Under the album cover, as on the Mac.
        page.Children.Add(Indented(Row(SettingsRows.Text.OwnTitleColours, Toggle(ctx, s => s.OpeningTitleCustomColours, (s, v) => s with { OpeningTitleCustomColours = v }).EnableWhen(ctx, s => s.OpeningTitle),
            null,
            help: LyricStyleCopy.TitleColours)));
        page.Children.Add(Indented(Row(SettingsRows.Text.TitleColours, TitleColourWells(ctx),
            null)
            .ShowWhen(ctx, s => s.OpeningTitle && s.OpeningTitleCustomColours)));
        // The Mac's b11a1ab3: the floating lyrics' title floats in a small window of its own beside them.
        page.Children.Add(Indented(Row(SettingsRows.Text.TitleCard, Toggle(ctx, s => s.FloatingTitleCard, (s, v) => s with { FloatingTitleCard = v }).EnableWhen(ctx, s => s.OpeningTitle),
            null,
            help: LyricStyleCopy.TitleCard)
            .ShowWhen(ctx, s => controller()?.FloatsAnywhere(s) ?? s.IsFloating)));
        // The Mac's 3276613 and dece022: the title is dragged on the picture above; this puts it back, on the surface shown.
        var resetTitle = Button("Reset title position", () => ctx.Update(s => s.IsFloating
            ? s.WithTitleFramesReset()
            : s.WithTitlePlacementReset()));
        var resetTitleCard = Indented(Row(SettingsRows.Text.ResetTitle, resetTitle,
            null));
        ctx.OnRefresh(s =>
        {
            var help = s.IsFloating ? LyricStyleCopy.ResetTitleFloating : LyricStyleCopy.ResetTitleDesktop;
            resetTitleCard.Description = help;
            AutomationProperties.SetHelpText(resetTitle, help);
            resetTitle.IsEnabled = s.OpeningTitle && (s.IsFloating ? s.TitleIsPlacedByHand : !s.TitleAtShippedPlace);
        });
        page.Children.Add(resetTitleCard);
        page.Children.Add(Row(SettingsRows.Text.Credits, Toggle(ctx, s => s.CreditsLayer, (s, v) => s with { CreditsLayer = v }),
            "\uE77B",
            help: "Lines like “Produced by: …” appear one at a time behind the lyrics."));
        page.Children.Add(Row(SettingsRows.Text.BackingVocals, Toggle(ctx, s => s.BackingVocalsLayer, (s, v) => s with { BackingVocalsLayer = v }),
            "\uE720",
            help: LyricStyleCopy.BackingVocals));
        // More options: how strong the kept title stays (the Mac's e30fbb2, only while it is kept for the whole song) and
        // how backing vocals move.
        page.Children.Add(Advanced(Row(SettingsRows.Text.TitleStrength, Slider(ctx, Core.Compositions.OpeningTitle.StrengthMin, Core.Compositions.OpeningTitle.StrengthMax, 0.01, SettingsCopy.Percent,
                    s => s.OpeningTitleStrength, (s, v) => s with { OpeningTitleStrength = Math.Round(v, 2) }),
            "\uE706",
            help: LyricStyleCopy.TitleStrength)
            .ShowWhen(ctx, s => s.OpeningTitle && s.OpeningTitleAlways)));
        page.Children.Add(Advanced(Row(SettingsRows.Text.BackingStyle, Combo(ctx, LyricStyleCopy.BackingChoices, s => s.BackingVocalStyle, (s, v) => s with { BackingVocalStyle = v }),
            null)
            .ShowWhen(ctx, s => s.BackingVocalsLayer)));
        return page;
    }

    /// <summary>
    /// Animation (the Mac's AnimationPage, Lunalyr's own lines; its one Verso-attributed line is a declaration): Word
    /// entrances (with the layouts' own sliders under its More options), Instrumental breaks, and Word symbols and actions.
    /// </summary>
    public static StackPanel BuildAnimation(SettingsContext ctx, Func<bool> reduceMotion, FloatingHooks floating)
    {
        var page = Page();
        // The picture's monitor and Editing, as on Text: entrances belong to the style being edited.
        MonitorBar.Add(page, ctx, floating);
        FloatingLyricsSection.AddSurface(page, ctx, floating);

        // ---- Word entrances ----
        var entrances = Section(page, "Word entrances");
        // More options is named for what it holds (the Mac's AnimationPage.tuningTitle).
        TitleMoreOptions(entrances, ctx, s => SettingsRows.Animation.TuningTitle(s.PreviewsNextWordForControls(),
            s.LyricComposition is Automatic or "echo" or "constellation"));
        var entrance = new ComboBox { MinWidth = 260 };
        var entranceCard = Row(SettingsRows.Animation.Entrance, entrance, "\uE8B3");
        string[] shownFor = [""];
        ctx.OnRefresh(s =>
        {
            // The menu marks entrances the chosen layout leaves out, so it is rebuilt when the layout changes.
            if (shownFor[0] != s.LyricComposition)
            {
                shownFor[0] = s.LyricComposition;
                entrance.Items.Clear();
                foreach (var choice in SettingsCopy.Entrances(s.LyricComposition))
                    entrance.Items.Add(new ComboBoxItem { Content = choice.Title, Tag = choice.Value });
            }
            var current = s.EntranceForControls();
            entrance.SelectedIndex = AppSettings.WordArrivals.ToList().IndexOf(current);
            var parts = new List<string>();
            if (EntranceSupport.Note(WordArrivals.Parse(current), SettingsCopy.Kind(s.LyricComposition), s.MixEntrances()) is { } note) parts.Add(note);
            if (reduceMotion()) parts.Add(SettingsCopy.ReduceMotionEntrances);
            entranceCard.Description = string.Join(" ", parts);
            AutomationProperties.SetHelpText(entrance, entranceCard.Description);
        });
        entrance.SelectionChanged += (_, _) =>
        {
            if (entrance.SelectedItem is ComboBoxItem { Tag: string value }) ctx.Update(s => s.WithEntranceForControls(value));
        };
        page.Children.Add(entranceCard);
        page.Children.Add(Expander(SettingsRows.Animation.Mixed.Label, "Each word takes one of the entrances ticked here.", "", MixList(ctx), expanded: true)
            .ShowWhen(ctx, s => s.EntranceForControls() == "mix"));
        var revealToggle = new ToggleSwitch { OnContent = "On", OffContent = "Off", MinWidth = 0 };
        var reveal = Row(SettingsRows.Animation.Reveal, revealToggle, "\uE7B3", help: LyricStyleCopy.RevealSungWords);
        ctx.OnRefresh(s =>
        {
            revealToggle.IsOn = s.RevealsWordsForControls();
            var reason = LyricStyleCopy.RevealLockReason(s.RevealLockForControls());
            revealToggle.IsEnabled = reason is null;
            reveal.Description = reason ?? "";
            AutomationProperties.SetHelpText(revealToggle, reason is null ? LyricStyleCopy.RevealSungWords : $"{LyricStyleCopy.RevealSungWords} {reason}");
        });
        revealToggle.Toggled += (_, _) =>
        {
            if (revealToggle.IsEnabled) ctx.Update(s => s.WithRevealsWordsForControls(revealToggle.IsOn));
        };
        page.Children.Add(reveal);
        // The Mac's preview caption says where reveal and preview apply; the longer word is the tooltip.
        var preview = Row(SettingsRows.Animation.Preview,
            Toggle(ctx, s => s.PreviewsNextWordForControls(), (s, v) => s.WithPreviewsNextWordForControls(v)), "\uE890", help: LyricStyleCopy.NextWordPreview);
        ctx.OnRefresh(s => preview.Description = s.LyricComposition == Automatic
            ? "Reveal and preview apply to every layout Custom Mix picks; a layout you choose keeps its own."
            : "Reveal and preview apply to this layout only; each layout keeps its own.");
        page.Children.Add(preview);
        // More options (the Mac's "Preview and layout fine-tuning"): the preview's lead and the layouts' own sliders.
        page.Children.Add(Row(SettingsRows.Animation.PreviewLead,
                Slider(ctx, AppSettings.PreviewLeadMin, AppSettings.PreviewLeadMax, 0.05, LyricStyleCopy.Seconds,
                    s => s.NextWordPreviewLead, (s, v) => s with { NextWordPreviewLead = Math.Round(v / 0.05) * 0.05 },
                    spoken: LyricStyleCopy.SpokenPreviewLead), null, help: "How long before each word its faint preview appears.")
            .ShowWhen(ctx, s => s.PreviewsNextWordForControls()));
        var echo = Row(SettingsRows.Animation.Repeats,
            Slider(ctx, AppSettings.RepeatsMin, AppSettings.RepeatsMax, 0.01, SettingsCopy.Percent, s => s.EchoStrength,
                (s, v) => s with { EchoStrength = Math.Round(v, 2) }), "");
        AutomationProperties.SetName(echo, "Echo repeats");
        page.Children.Add(echo.ShowWhen(ctx, s => s.LyricComposition is Automatic or "echo"));
        page.Children.Add(Note(SettingsRows.Animation.EchoNote).ShowWhen(ctx, s => s.LyricComposition == Automatic));
        // Windows still offers Constellation (the Mac retired it into Scattered): its sliders sit with Echo's.
        page.Children.Add(Row(SettingsRows.Animation.Spread,
                Slider(ctx, AppSettings.SpreadMin, AppSettings.SpreadMax, 0.01, SettingsCopy.Percent, s => s.ConstellationSpread,
                    (s, v) => s with { ConstellationSpread = Math.Round(v, 2) }), "\uE9A6")
            .ShowWhen(ctx, s => s.LyricComposition is Automatic or "constellation"));
        page.Children.Add(Row(SettingsRows.Animation.Links,
                Slider(ctx, AppSettings.LinksMin, AppSettings.LinksMax, 0.01, SettingsCopy.Percent, s => s.ConstellationLinkOpacity,
                    (s, v) => s with { ConstellationLinkOpacity = Math.Round(v, 2) }), "\uE71B")
            .ShowWhen(ctx, s => s.LyricComposition is Automatic or "constellation"));

        // ---- Instrumental breaks ----
        Section(page, "Instrumental breaks");
        // The typing dots are the only break cue (the Mac's fbce9a6 and d41c2ee: the orbs, their style picker and preview
        // are gone).
        page.Children.Add(Row(SettingsRows.Animation.Dots, Toggle(ctx, s => s.ShowInterludes, (s, v) => s with { ShowInterludes = v }), ""));

        // ---- Word symbols and actions (the Mac's WordAccentsSection: ad5a6a6, cba108f) ----
        Section(page, "Word symbols and actions");
        page.Children.Add(Row(SettingsRows.Animation.Symbols, Toggle(ctx, s => s.WordSymbolsEnabled, (s, v) => s with { WordSymbolsEnabled = v }), "\uE76E",
            help: "When a listed word is sung, a small symbol appears beside it in the word’s colour. English lyrics only."));
        page.Children.Add(Row(SettingsRows.Animation.Actions, Toggle(ctx, s => s.ActionWordsEnabled, (s, v) => s with { ActionWordsEnabled = v }), "\uE768",
            help: "When a listed action word is sung, it moves once: spin whirls round, fall dips, burn glows like embers. A song's repeats of the same word move more gently every other time. With Animation effects off it only glows."));
        // The Mac's "Action word strength" (16 Nov 2026), under its switch and hidden while it is off.
        SettingsChoice[] actionStrengths =
            [.. Enum.GetValues<ActionWordStrength>().Select(strength => new SettingsChoice(strength.RawValue(), strength.Title()))];
        page.Children.Add(Indented(Row(SettingsRows.Animation.Strength,
                Combo(ctx, actionStrengths, s => ActionWordStrengths.Parse(s.ActionWordsStrength).RawValue(),
                    (s, v) => s with { ActionWordsStrength = v }, width: 180), "", help: "How big the action words' motions are. Wild is the boldest."))
            .ShowWhen(ctx, s => s.ActionWordsEnabled));
        // More options: the two lists.
        page.Children.Add(Advanced(SettingsKit.Expander(SettingsRows.Animation.SymbolList.Label, SettingsRows.Animation.SymbolList.Caption, "",
            WordListEditor.Build(ctx, "word symbol list", s => s.WordSymbolsWords, (s, v) => s with { WordSymbolsWords = v },
                WordAccents.DefaultSymbols, WordListEditor.SymbolChoices, "star",
                WordAccents.EnglishKey, value => value.Trim(), "Only English words (letters a–z and digits) can take a symbol."))
            .ShowWhen(ctx, s => s.WordSymbolsEnabled)));
        // A phrase of two or three words moves its last word, and comes before its words on their own (the Mac's 6679e45).
        page.Children.Add(Advanced(SettingsKit.Expander(SettingsRows.Animation.ActionList.Label, SettingsRows.Animation.ActionList.Caption, "",
            WordListEditor.Build(ctx, "action word list", s => s.ActionWordsWords, (s, v) => s with { ActionWordsWords = v },
                WordAccents.DefaultActions.Select(pair => new KeyValuePair<string, string>(pair.Key, pair.Value.Name())).ToList(),
                WordListEditor.ActionChoices, "spin",
                WordAccents.ActionKey, value => WordAccents.ParseAction(value)?.Name(),
                "Type a word, or a phrase of a few words, made of letters or digits."))
            .ShowWhen(ctx, s => s.ActionWordsEnabled)));
        return page;
    }

    /// <summary>The song playing: its query once its length is known (what a style is remembered for), and its artist.</summary>
    private readonly record struct PlayingSong(Core.Lyrics.LyricQuery? Song, string? Artist);

    /// <summary>
    /// Under the Layout or Colour picker while a style remembered for the music playing overrides it: what it uses, with
    /// Update (the choice above, remembered there instead) and Forget (this part of the memory dropped). The Mac's
    /// RememberedStyleNote.
    /// </summary>
    private static Card RememberedNote(SettingsContext ctx, Func<PlayingSong> playing, StyleAspect aspect)
    {
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        var card = Indented(Card("Remembered", LyricStyleCopy.RememberedDetail, null, buttons));
        (RememberedStyle Style, StyleScope Scope, Core.Lyrics.LyricQuery Song)? shown = null;
        var update = Button("Update", () =>
        {
            if (shown is not { } active) return;
            ctx.Update(s =>
            {
                var style = aspect == StyleAspect.Layout ? active.Style with { Composition = s.LyricComposition }
                    : active.Style with { Colour = s.ColourMode.RawValue() };
                return StyleMemory.Remember(s, style, active.Song, active.Scope);
            });
        });
        var forget = Button("Forget", () =>
        {
            if (shown is { } active) ctx.Update(s => StyleMemory.ForgetPart(s, active.Song, active.Scope, active.Style, aspect));
        });
        buttons.Children.Add(update);
        buttons.Children.Add(forget);
        ctx.OnRefresh(s =>
        {
            var now = playing();
            shown = null;
            if (now.Song is { } song && StyleMemory.Remembered(s, song, now.Artist) is { } active
                && StyleMemory.RememberedName(aspect, active.Style) is { } name)
            {
                shown = (active.Style, active.Scope, song);
                card.Title = LyricStyleCopy.RememberedTitle(active.Scope, name);
                var scope = StyleMemory.ScopeName(active.Scope);
                AutomationProperties.SetName(update, $"Remember the choice above for this {scope} instead");
                AutomationProperties.SetName(forget, $"Use the choice above for this {scope} too");
            }
            card.Visibility = shown is null ? Visibility.Collapsed : Visibility.Visible;
        });
        return card;
    }

    /// <summary>
    /// What is remembered for the song playing, or buttons to remember the choices above for it or its artist, and Forget
    /// all (the Mac's LyricStyleMemorySection).
    /// </summary>
    private static void AddMemory(StackPanel page, SettingsContext ctx, Func<PlayingSong> playing)
    {
        Core.Lyrics.LyricQuery? song = null;
        (RememberedStyle Style, StyleScope Scope)? active = null;

        // A style remembered for the song playing: what it uses, Update and Forget.
        var activeButtons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        var activeCard = Card("This song uses", LyricStyleCopy.MemoryInUse, null, activeButtons);
        activeButtons.Children.Add(Button("Update with the choices above", () =>
        {
            if (song is { } now && active is { } kept) ctx.Update(s => StyleMemory.Remember(s, StyleMemory.Chosen(s), now, kept.Scope));
        }));
        activeButtons.Children.Add(Button("Forget", () =>
        {
            if (song is { } now && active is { } kept) ctx.Update(s => StyleMemory.Forget(s, now, kept.Scope));
        }));
        page.Children.Add(activeCard);

        // Nothing remembered yet: remember the choices above for the song or its artist.
        var rememberButtons = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        var rememberCard = Card("Remember this style", LyricStyleCopy.MemorySaves, null, rememberButtons);
        rememberButtons.Children.Add(Button("For this song", () =>
        {
            if (song is { } now) ctx.Update(s => StyleMemory.Remember(s, StyleMemory.Chosen(s), now, StyleScope.Song));
        }, "Remember for this song"));
        var forArtist = Button("For the artist", () =>
        {
            if (song is { } now) ctx.Update(s => StyleMemory.Remember(s, StyleMemory.Chosen(s), now, StyleScope.Artist));
        });
        rememberButtons.Children.Add(forArtist);
        page.Children.Add(rememberCard);

        var nothing = Caption(LyricStyleCopy.MemoryNothingPlaying);
        nothing.Margin = new Thickness(1, 2, 0, 2);
        page.Children.Add(nothing);

        // Forget all, after a question.
        var confirm = new StackPanel { Spacing = 12, MaxWidth = 320 };
        var question = new TextBlock { TextWrapping = TextWrapping.Wrap };
        var flyout = new Flyout { Content = confirm };
        confirm.Children.Add(question);
        confirm.Children.Add(Button("Forget all", () =>
        {
            flyout.Hide();
            ctx.Update(StyleMemory.ForgetAll);
        }, "Forget every remembered style"));
        var forgetAll = new Button { Content = "Forget all", Flyout = flyout };
        AutomationProperties.SetName(forgetAll, "Forget every remembered style");
        var countCard = Row(SettingsRows.Text.Remembered, forgetAll,
            null);
        page.Children.Add(countCard);

        ctx.OnRefresh(s =>
        {
            var now = playing();
            song = now.Song;
            active = song is null ? null : StyleMemory.Remembered(s, song, now.Artist);
            activeCard.Visibility = active is null ? Visibility.Collapsed : Visibility.Visible;
            rememberCard.Visibility = song is not null && active is null ? Visibility.Visible : Visibility.Collapsed;
            nothing.Visibility = song is null ? Visibility.Visible : Visibility.Collapsed;
            if (active is { } kept)
            {
                activeCard.Title = $"This {StyleMemory.ScopeName(kept.Scope)} uses {StyleMemory.Describe(kept.Style)}";
                activeCard.Description = LyricStyleCopy.MemoryInUse;
            }
            var artist = song?.Artist ?? "";
            forArtist.Content = string.IsNullOrWhiteSpace(artist) ? "For the artist" : $"For {artist}";
            AutomationProperties.SetName(forArtist, string.IsNullOrWhiteSpace(artist) ? "Remember for the artist" : $"Remember for {artist}");
            forArtist.IsEnabled = !string.IsNullOrWhiteSpace(artist);
            rememberCard.Description = string.IsNullOrWhiteSpace(artist) && song is not null
                ? $"{LyricStyleCopy.MemorySaves} {LyricStyleCopy.MemoryNoArtist}" : LyricStyleCopy.MemorySaves;
            int songs = s.StyleMemorySongs?.Count ?? 0, artists = s.StyleMemoryArtists?.Count ?? 0;
            countCard.Visibility = songs + artists > 0 ? Visibility.Visible : Visibility.Collapsed;
            countCard.Description = StyleMemory.RememberedCount(songs, artists);
            question.Text = $"Forget every remembered style? {StyleMemory.RememberedCount(songs, artists)}. Those songs and artists then use the choices above.";
        });
    }

    /// <summary>
    /// The custom gradient's colours: a swatch per colour that opens Windows' colour picker, a remove button while there
    /// are more than two, and Add colour up to four.
    /// </summary>
    private static StackPanel CustomColours(SettingsContext ctx)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        var shown = "";
        ctx.OnRefresh(s =>
        {
            var colours = LyricColourOptions.Sanitised(s.LyricColourCustom ?? []);
            var key = string.Join(",", colours);
            if (key == shown) return;
            shown = key;
            row.Children.Clear();
            for (var i = 0; i < colours.Count; i++)
            {
                var index = i;
                var hex = colours[i];
                var swatch = new Border
                {
                    Width = 28, Height = 20, Style = Resource<Style>("SettingsSwatch"), Background = new SolidColorBrush(Parse(hex)),
                };
                var button = new Button { Content = swatch };
                AutomationProperties.SetName(button, $"Colour {index + 1}");
                AutomationProperties.SetItemStatus(button, hex);
                ToolTipService.SetToolTip(button, hex);
                var picker = new ColorPicker
                {
                    IsAlphaEnabled = false, IsMoreButtonVisible = false, IsColorSliderVisible = true, IsColorChannelTextInputVisible = true,
                    IsHexInputVisible = true, ColorSpectrumShape = ColorSpectrumShape.Ring, Color = Parse(hex),
                };
                AutomationProperties.SetName(picker, $"Colour {index + 1}");
                var flyout = new Flyout { Content = picker, Placement = Microsoft.UI.Xaml.Controls.Primitives.FlyoutPlacementMode.BottomEdgeAlignedRight };
                button.Flyout = flyout;
                // Saved when the picker closes, so dragging across the spectrum doesn't write a file per step.
                flyout.Closed += (_, _) =>
                {
                    var c = picker.Color;
                    ctx.Update(s => s.WithCustomColour(index, $"#{c.R:X2}{c.G:X2}{c.B:X2}"));
                };
                row.Children.Add(button);
                if (colours.Count > 2)
                {
                    var remove = new Button { Content = new FontIcon { Glyph = "", FontSize = 12 }, Padding = new Thickness(8, 6, 8, 6) };
                    AutomationProperties.SetName(remove, $"Remove colour {index + 1}");
                    ToolTipService.SetToolTip(remove, "Remove this colour");
                    remove.Click += (_, _) => ctx.Update(s => s.WithCustomColourRemoved(index));
                    row.Children.Add(remove);
                }
            }
            if (colours.Count < 4)
            {
                var add = Button("Add colour", () => ctx.Update(s => s.WithCustomColourAdded()));
                ToolTipService.SetToolTip(add, "Add another colour to the gradient");
                row.Children.Add(add);
            }
        });
        return row;
    }

    /// <summary>A number box per layout in the rotation (0–5 songs in a row).</summary>
    private static StackPanel RotationList(SettingsContext ctx)
    {
        var list = new StackPanel { Spacing = 6, Padding = new Thickness(40, 4, 0, 4) };
        foreach (var layout in LayoutRotation.Order)
        {
            var title = SettingsCopy.Kind(layout)?.Title() ?? layout;
            var count = new TextBlock
            {
                Style = Resource<Style>("SettingsCaption"),
                VerticalAlignment = VerticalAlignment.Center,
                MinWidth = 120,
            };
            var box = new NumberBox
            {
                Minimum = 0, Maximum = LayoutRotation.MaximumCount, SmallChange = 1, LargeChange = 1,
                SpinButtonPlacementMode = NumberBoxSpinButtonPlacementMode.Inline, Width = 130,
            };
            AutomationProperties.SetName(box, $"{title}: songs in a row");
            ctx.OnRefresh(s =>
            {
                // A layout missing from the saved counts shows what the rotation itself gives it (LayoutRotation.Count),
                // not a fixed 1: the Mac gives its opt-in layouts (Text messages, Road, Book) 0 until asked, which
                // LayoutRotation takes on when those layouts arrive.
                var n = new LayoutRotation(counts: s.RotateLayoutCounts).Count(layout);
                box.Value = n;
                count.Text = SettingsCopy.RotationCount(n);
            });
            box.ValueChanged += (_, e) =>
            {
                if (!double.IsFinite(e.NewValue)) return;
                var n = (int)Math.Clamp(Math.Round(e.NewValue), 0, LayoutRotation.MaximumCount);
                ctx.Update(s => s with
                {
                    RotateLayoutCounts = new Dictionary<string, int>(s.RotateLayoutCounts ?? new Dictionary<string, int>()) { [layout] = n },
                });
            };
            var row = new Grid { ColumnSpacing = 12 };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            var name = new TextBlock { Text = title, VerticalAlignment = VerticalAlignment.Center, Style = Resource<Style>("SettingsTitle") };
            row.Children.Add(name);
            Grid.SetColumn(count, 1);
            row.Children.Add(count);
            Grid.SetColumn(box, 2);
            row.Children.Add(box);
            list.Children.Add(row);
        }
        return list;
    }

    /// <summary>A check box per entrance a custom mix can hold.</summary>
    private static StackPanel MixList(SettingsContext ctx)
    {
        var list = new StackPanel { Spacing = 0, Padding = new Thickness(40, 0, 0, 4) };
        foreach (var choice in SettingsCopy.MixChoices)
        {
            var box = new CheckBox { Content = choice.Title };
            ctx.OnRefresh(s => box.IsChecked = (s.WordEntranceMix ?? []).Contains(choice.Value));
            box.Checked += (_, _) => ctx.Update(s => s.WithMixEntrance(choice.Value, true));
            box.Unchecked += (_, _) => ctx.Update(s => s.WithMixEntrance(choice.Value, false));
            list.Children.Add(box);
        }
        list.Children.Add(Caption("With none ticked, each layout uses its own entrance."));
        return list;
    }

    /// <summary>The title card's three colour wells, Title, Artist and Album, side by side (the Mac's titleColourWell).</summary>
    private static StackPanel TitleColourWells(SettingsContext ctx)
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 14 };
        row.Children.Add(TitleColourWell(ctx, "Title", s => s.OpeningTitleTitleColour, (s, v) => s with { OpeningTitleTitleColour = v }));
        row.Children.Add(TitleColourWell(ctx, "Artist", s => s.OpeningTitleArtistColour, (s, v) => s with { OpeningTitleArtistColour = v }));
        row.Children.Add(TitleColourWell(ctx, "Album", s => s.OpeningTitleAlbumColour, (s, v) => s with { OpeningTitleAlbumColour = v }));
        return row;
    }

    /// <summary>One line's colour: its label, then a swatch that opens Windows' colour picker (no opacity), kept as <c>#RRGGBB</c>.</summary>
    private static StackPanel TitleColourWell(SettingsContext ctx, string label, Func<AppSettings, string> get, Func<AppSettings, string, AppSettings> set)
    {
        var swatch = new Border { Width = 40, Height = 20, Style = Resource<Style>("SettingsSwatch") };
        var button = new Button { Content = swatch };
        var picker = new ColorPicker
        {
            IsAlphaEnabled = false, IsMoreButtonVisible = false, IsColorSliderVisible = true, IsColorChannelTextInputVisible = true,
            IsHexInputVisible = true, ColorSpectrumShape = ColorSpectrumShape.Ring,
        };
        AutomationProperties.SetName(button, $"{label} colour");
        AutomationProperties.SetName(picker, $"{label} colour");
        var flyout = new Flyout { Content = picker, Placement = Microsoft.UI.Xaml.Controls.Primitives.FlyoutPlacementMode.BottomEdgeAlignedLeft };
        button.Flyout = flyout;
        ctx.OnRefresh(s =>
        {
            var hex = get(s);
            var colour = Parse(hex);
            swatch.Background = new SolidColorBrush(colour);
            AutomationProperties.SetItemStatus(button, hex);
            ToolTipService.SetToolTip(button, hex);
            picker.Color = colour;
        });
        // Saved when the picker closes, so dragging across the spectrum doesn't write a file per step.
        flyout.Closed += (_, _) =>
        {
            var c = picker.Color;
            ctx.Update(s => set(s, $"#{c.R:X2}{c.G:X2}{c.B:X2}"));
        };
        var well = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        well.Children.Add(new TextBlock { Text = label, VerticalAlignment = VerticalAlignment.Center });
        well.Children.Add(button);
        return well;
    }

    /// <summary>A swatch button that opens Windows' colour picker for the custom highlight.</summary>
    private static Button HighlightPicker(SettingsContext ctx)
    {
        var swatch = new Border { Width = 40, Height = 20, Style = Resource<Style>("SettingsSwatch") };
        var label = new TextBlock { VerticalAlignment = VerticalAlignment.Center };
        var content = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10 };
        content.Children.Add(swatch);
        content.Children.Add(label);
        var button = new Button { Content = content };
        var picker = new ColorPicker
        {
            IsAlphaEnabled = false, IsMoreButtonVisible = false, IsColorSliderVisible = true, IsColorChannelTextInputVisible = true,
            IsHexInputVisible = true, ColorSpectrumShape = ColorSpectrumShape.Ring,
        };
        AutomationProperties.SetName(picker, "Your highlight colour");
        // Opens leftwards from the swatch at the row's right edge, so the picker stays inside the window.
        var flyout = new Flyout { Content = picker, Placement = Microsoft.UI.Xaml.Controls.Primitives.FlyoutPlacementMode.BottomEdgeAlignedRight };
        button.Flyout = flyout;
        ctx.OnRefresh(s =>
        {
            var colour = Parse(s.LyricHighlightCustom);
            swatch.Background = new SolidColorBrush(colour);
            label.Text = s.LyricHighlightCustom;
            AutomationProperties.SetItemStatus(button, s.LyricHighlightCustom);
            picker.Color = colour;
        });
        // Saved when the picker closes, so dragging across the spectrum doesn't write a file per step.
        flyout.Closed += (_, _) =>
        {
            var c = picker.Color;
            ctx.Update(s => s with { LyricHighlightCustom = $"#{c.R:X2}{c.G:X2}{c.B:X2}" });
        };
        return button;

    }

    private static Windows.UI.Color Parse(string hex)
    {
        var text = (hex ?? "").Trim().TrimStart('#');
        if (text.Length == 6 && uint.TryParse(text, System.Globalization.NumberStyles.HexNumber, null, out var rgb))
            return Windows.UI.Color.FromArgb(255, (byte)(rgb >> 16), (byte)(rgb >> 8), (byte)rgb);
        return Windows.UI.Color.FromArgb(255, 0xFF, 0x92, 0xA3);
    }
}
