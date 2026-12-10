// Text's "Editing", "Displays" and floating rows (Size and place, Readability), ported from the Mac's
// FloatingLyricsSection.swift (LyricSurfaceSection, DisplayLyricsSection, FloatingLyricsSection, FloatingLocationPicker;
// Lunalyr's own lines): which style the page edits, what each display shows, and the floating windows' own size,
// shade and place.

using Lunalyr.Core.Floating;
using Lunalyr.Platform.Desktop;
using Lunalyr.Shell.Settings;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Media;
using static Lunalyr.App.Settings.SettingsKit;

namespace Lunalyr.App.Settings;

/// <summary>What the floating section needs from the app: the displays, and edit position (not a setting).</summary>
internal sealed record FloatingHooks(Func<IReadOnlyList<DisplayChoice>> Displays, Func<bool> Editing, Action<bool> SetEditing);

internal static class FloatingLyricsSection
{
    /// <summary>The Place row's tag, so `--settings-page floating` can bring it into view.</summary>
    public const string SectionTag = "floating-lyrics";

    /// <summary>"Editing": the Desktop style or the Floating style; the style controls below edit the chosen one (the Mac's 4f9b1454).</summary>
    public static void AddSurface(StackPanel page, SettingsContext ctx, FloatingHooks? hooks = null)
    {
        // Only a monitor showing both kinds of lyrics has two styles to choose between (the monitor bar's rule); with no
        // display known the switch always shows.
        bool ShowsBoth(AppSettings s)
        {
            if (hooks?.Displays() is not { Count: > 0 } displays) return true;
            return s.DisplayChoice(s.EditingSlot(displays[0].Key).Display) == DisplayLyrics.Both;
        }
        // The row is its own heading.
        var choice = new RadioButtons { MaxColumns = 2 };
        foreach (var surface in LyricsSurfaces.All) choice.Items.Add(new RadioButton { Content = surface.Title(), Tag = surface.Raw() });
        ctx.OnRefresh(s => choice.SelectedIndex = s.IsFloating ? 1 : 0);
        choice.SelectionChanged += (_, _) =>
        {
            if (choice.SelectedItem is RadioButton { Tag: string raw } && LyricsSurfaces.Parse(raw) is { } surface)
                ctx.Update(s => s.WithLyricsSurface(surface));
        };
        ToolTipService.SetToolTip(choice, FloatingCopy.SurfaceHelp);
        AutomationProperties.SetHelpText(choice, FloatingCopy.SurfaceHelp);
        var card = Row(SettingsRows.Text.Editing, choice, "\uE7F4");
        ctx.OnRefresh(s => card.Description = FloatingCopy.SurfaceCaption(s.Surface));
        page.Children.Add(card.ShowWhen(ctx, ShowsBoth));
    }

    /// <summary>"Displays": a menu per connected display, listed by name, saying what it shows (the Mac's DisplayLyricsSection).</summary>
    public static void AddDisplays(StackPanel page, SettingsContext ctx, FloatingHooks hooks)
    {
        var section = Page();
        section.Margin = new Thickness(0, 18, 0, 0);
        Section(section, FloatingCopy.DisplaysTitle);
        var rows = new StackPanel { Spacing = 4 };
        section.Children.Add(rows);
        section.Children.Add(Caption(FloatingCopy.DisplaysCaption + " " + FloatingCopy.DisplaysMore));
        List<(string Key, string Name)> shown = [];
        List<(string Key, ComboBox Menu)> menus = [];
        var filling = false;
        ctx.OnRefresh(s =>
        {
            var known = FloatingCopy.Named([.. hooks.Displays().Select(d => (d.Key, d.Name))]);
            filling = true;
            try
            {
                // Rebuilt only when the displays themselves change: a menu cleared while it was still closing over the
                // item just picked failed with "Element not found" (14 Nov).
                if (!known.SequenceEqual(shown))
                {
                    shown = known;
                    rows.Children.Clear();
                    menus.Clear();
                    var main = known.Count > 0 ? known[0].Key : null;
                    foreach (var (key, name) in known)
                    {
                        var menu = new ComboBox { MinWidth = 220 };
                        foreach (var choice in DisplayLyricsChoices.All) menu.Items.Add(new ComboBoxItem { Content = choice.Title(), Tag = choice.Raw() });
                        var help = FloatingCopy.DisplayHelp(name);
                        ToolTipService.SetToolTip(menu, help);
                        AutomationProperties.SetHelpText(menu, help);
                        var title = known.Count > 1 ? name : FloatingCopy.ThisDisplay;
                        AutomationProperties.SetName(menu, title);
                        menu.SelectionChanged += (_, _) =>
                        {
                            if (filling || menu.SelectedItem is not ComboBoxItem { Tag: string raw } || DisplayLyricsChoices.Parse(raw) is not { } picked) return;
                            if (ctx.Current.DisplayChoice(key) != picked) ctx.Update(c => c.WithDisplayShows(key, picked, main));
                        };
                        rows.Children.Add(Row(SettingsRows.Text.ThisDisplay, menu, null, title: title));
                        menus.Add((key, menu));
                    }
                }
                foreach (var (key, menu) in menus)
                {
                    var index = DisplayLyricsChoices.All.ToList().IndexOf(s.DisplayChoice(key));
                    if (menu.SelectedIndex != index) menu.SelectedIndex = index;
                }
            }
            finally
            {
                filling = false;
            }
            // With one display the monitor bar's Shows is the same menu (seen live, 19 Nov 2026): the list is for two or more.
            section.Visibility = shown.Count > 1 ? Visibility.Visible : Visibility.Collapsed;
        });
        page.Children.Add(section);
    }

    /// <summary>
    /// Text › Size and place while the Floating style shows (the Mac's FloatingSizeAndPlace): Place, then the exact text
    /// size, Edit position and Reset size under More options. The Mac's Small / Medium / Large buttons set the same value
    /// as Text size and were cut in Windows' Settings reorganisation (15 Nov 2026).
    /// </summary>
    public static void AddSizeAndPlace(StackPanel page, SettingsContext ctx, FloatingHooks hooks)
    {
        // Place: the little screen with its taskbar. Tagged, so `--settings-page floating` can bring it into view.
        var place = Row(SettingsRows.Text.Place, LocationPicker(ctx), "\uE81E", stacked: true);
        place.Tag = SectionTag;
        ctx.OnRefresh(s => place.Description = s.Placement.Title());
        page.Children.Add(place.ShowWhen(ctx, s => s.IsFloating));

        page.Children.Add(Row(SettingsRows.Text.TextSize, Slider(ctx, AppSettings.FloatingTextSizeMin, AppSettings.FloatingTextSizeMax, 1,
            FloatingCopy.Points, s => s.FloatingTextSize, (s, v) => s.WithFloatingTextSize(Math.Round(v)))).ShowWhen(ctx, s => s.IsFloating));

        // Edit position and Reset size.
        // Edit position… and Reset size as buttons of their own, as on the Mac.
        var editRow = BareButton(SettingsRows.Text.EditPosition, () => hooks.SetEditing(!hooks.Editing()));
        var edit = ButtonOf(editRow);
        var resetRow = BareButton(SettingsRows.Text.ResetSize, () => ctx.Update(s => s.WithFloatingFramesReset()));
        var reset = ButtonOf(resetRow);
        AutomationProperties.SetHelpText(reset, FloatingCopy.ResetHelp);
        ToolTipService.SetToolTip(reset, FloatingCopy.ResetHelp);
        ctx.OnRefresh(_ =>
        {
            var editing = hooks.Editing();
            edit.Content = editing ? FloatingCopy.Done : SettingsRows.Text.EditPosition.Label;
            AutomationProperties.SetName(edit, editing ? "Done placing the floating lyrics" : "Edit position");
            var help = editing ? FloatingCopy.DoneHelp : FloatingCopy.EditHelp;
            AutomationProperties.SetHelpText(edit, help);
            ToolTipService.SetToolTip(edit, help);
        });
        ToolTipService.SetToolTip(editRow, FloatingCopy.LockedCaption + " " + FloatingCopy.PauseNote);
        page.Children.Add(editRow.ShowWhen(ctx, s => s.IsFloating));
        page.Children.Add(resetRow.ShowWhen(ctx, s => s.IsFloating));
    }

    /// <summary>Text › Readability's floating rows (the Mac's ReadabilitySection, under its More options): the shade and the fade.</summary>
    public static void AddReadability(StackPanel page, SettingsContext ctx)
    {
        page.Children.Add(Row(SettingsRows.Text.Shade, Slider(ctx, 0, 1, 0.01, SettingsCopy.Percent,
            s => s.FloatingBackdrop, (s, v) => s with { FloatingBackdrop = Math.Round(v, 2) }), help: FloatingCopy.ShadeCaption).ShowWhen(ctx, s => s.IsFloating));
        page.Children.Add(Row(SettingsRows.Text.Fade,
            Toggle(ctx, s => s.FloatingFadeUnderPointer, (s, v) => s with { FloatingFadeUnderPointer = v })).ShowWhen(ctx, s => s.IsFloating));
    }

    /// <summary>A small screen with its taskbar, and a spot for each preset: click one to put the lyrics there. Custom is the place set by dragging.</summary>
    private static FrameworkElement LocationPicker(SettingsContext ctx)
    {
        var screen = new Grid { Width = 196, Height = 124, HorizontalAlignment = HorizontalAlignment.Left };
        screen.Children.Add(new Border { Style = Resource<Style>("FloatingPickerScreen") });
        var taskbar = new Border { Style = Resource<Style>("FloatingPickerTaskbar"), VerticalAlignment = VerticalAlignment.Bottom };
        screen.Children.Add(taskbar);
        var grid = new Grid { Margin = new Thickness(8, 8, 8, 14), RowSpacing = 6, ColumnSpacing = 6 };
        for (var i = 0; i < 3; i++)
        {
            grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        }
        var spots = new List<(FloatingPlacement Placement, Button Button, Border Mark)>();
        foreach (var preset in FloatingPlacements.Presets)
        {
            var (column, row) = preset.Cell()!.Value;
            var mark = new Border { Style = Resource<Style>("FloatingPickerSpot") };
            var button = new Button
            {
                Content = mark, Padding = new Thickness(0), BorderThickness = new Thickness(0),
                Background = new SolidColorBrush(Colors.Transparent),
                HorizontalAlignment = HorizontalAlignment.Stretch, VerticalAlignment = VerticalAlignment.Stretch,
            };
            AutomationProperties.SetName(button, preset.Title());
            ToolTipService.SetToolTip(button, preset.Title());
            var chosen = preset;
            button.Click += (_, _) => ctx.Update(s => s.WithFloatingPlacement(chosen));
            Grid.SetRow(button, row);
            Grid.SetColumn(button, column);
            grid.Children.Add(button);
            spots.Add((preset, button, mark));
        }
        screen.Children.Add(grid);

        var custom = new ToggleButton { Content = "Custom", Padding = new Thickness(10, 3, 10, 3) };
        AutomationProperties.SetName(custom, FloatingPlacement.Custom.Title());
        ToolTipService.SetToolTip(custom, "The place and size you set with Edit position");
        custom.Click += (_, _) => ctx.Update(s => s.WithFloatingPlacement(FloatingPlacement.Custom));

        ctx.OnRefresh(s =>
        {
            foreach (var (placement, button, mark) in spots)
            {
                var selected = s.Placement == placement;
                mark.Style = Resource<Style>(selected ? "FloatingPickerSpotSelected" : "FloatingPickerSpot");
                AutomationProperties.SetItemStatus(button, selected ? "Selected" : "");
            }
            custom.IsChecked = s.Placement == FloatingPlacement.Custom;
        });

        var column2 = new StackPanel { Spacing = 6, HorizontalAlignment = HorizontalAlignment.Left };
        column2.Children.Add(screen);
        column2.Children.Add(custom);
        return column2;
    }
}
