// The welcome's look, "Stage" (the Mac's OnboardingStage.swift, 7cf6149; Lunalyr's own lines apart from SwiftUI's
// reduce-motion declaration, a99fd65, not translated), in WinUI. Dark and cinematic, whatever Windows' theme: the picture
// is the window. Each step opens on a recording or picture of Lunalyr, edge to edge under the see-through title bar, and
// its words sit below on near black, never over a lyric. One warm peach accent marks progress, the chosen thing and
// Continue.
//
//   window      640 x 540 DIPs (the Mac's points); the picture from the very top
//   page        40 from the sides, 22 under the picture (44 with none)
//   foot        Back and Continue: 10 above a 34-high row, 22 below
//   progress    7 segments 22 x 3, 4 apart, centred 13 from the top
//   type        titles Segoe UI Variable Display semibold 24 (Welcome 26, Look 20) in place of SF Pro Expanded, which
//               Windows doesn't have; kicker 10.5 tracked 2; text 13, small 12, captions 11.5
//   colours     ground #09090B, ink white, ink2 white 62% (78% with high contrast), hairlines white 12%, grouped rows
//               white 6%, accent #FFB89E (Continue's text is black on it)
//
// Pictures are never darkened: no scrim, no fade, no text on them.

using Lunalyr.Shell.Onboarding;
using Microsoft.UI;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.UI;
using static Lunalyr.App.Settings.SettingsKit;

namespace Lunalyr.App.Onboarding;

internal static class Onstage
{
    // ---- Colours ----

    public static readonly Color Ground = Color.FromArgb(255, 0x09, 0x09, 0x0B);
    public static readonly Color Accent = Color.FromArgb(255, 0xFF, 0xB8, 0x9E);
    public static readonly Color Ink = Colors.White;

    /// <summary>Secondary text: white at 62%, or 78% under a high-contrast theme.</summary>
    public static Color Ink2 => White(HighContrast ? 0.78 : 0.62);

    /// <summary>Hairlines: white at 12% (40% under high contrast).</summary>
    public static Color Rule => White(HighContrast ? 0.4 : 0.12);

    /// <summary>Behind grouped rows (the Sound and music steps' lists).</summary>
    public static readonly Color GroupFill = White(0.06);

    /// <summary>Behind a tile's own picture (Custom Mix, the typefaces, "+9").</summary>
    public static readonly Color TileFill = White(0.07);

    /// <summary>The progress segments still to come.</summary>
    public static readonly Color Unlit = White(0.18);

    public static readonly Color Success = Color.FromArgb(255, 0x6C, 0xCB, 0x5F);
    public static readonly Color Warning = Color.FromArgb(255, 0xFC, 0xE1, 0x00);

    public static Color White(double alpha) => Color.FromArgb((byte)Math.Round(alpha * 255), 255, 255, 255);

    /// <summary>Windows' high-contrast setting, read once per window.</summary>
    public static bool HighContrast { get; private set; }

    public static void ReadHighContrast()
    {
        try
        {
            HighContrast = new Windows.UI.ViewManagement.AccessibilitySettings().HighContrast;
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            HighContrast = false;
        }
    }

    // ---- Measurements ----

    public const double Side = 40, PageTop = 22, BareTop = 44, SegmentWidth = 22, SegmentHeight = 3, SegmentGap = 4, ProgressTop = 13;

    /// <summary>The foot's padding: 10 above the buttons' 34-high row, 22 below.</summary>
    public const double FootTop = 10, FootBottom = 22, FootRow = 34;

    /// <summary>
    /// Each step's picture, from the window's top; 0: none. The Mac's, except Karaoke: Test Build 203's 214 made room for
    /// the Learn tunes switch, which Windows leaves out, so it keeps the 280 the Mac had before it.
    /// </summary>
    public static double Picture(OnboardingStep step) => step switch
    {
        OnboardingStep.Welcome => 340,
        OnboardingStep.Sound => 112,
        OnboardingStep.Lyrics => 170,
        OnboardingStep.Karaoke => 280,
        _ => 0,
    };

    // ---- Motion (the Mac's LunalyrDesign.Motion) ----

    /// <summary>Page changes, the progress lighting: 0.28 s.</summary>
    public static readonly TimeSpan Standard = TimeSpan.FromSeconds(0.28);

    /// <summary>A control answering a click (a tab's rule, a tile's ring, a part's content): 0.16 s.</summary>
    public static readonly TimeSpan Quick = TimeSpan.FromSeconds(0.16);

    /// <summary>What replaces movement with animation effects off: a brief cross-fade.</summary>
    public static readonly TimeSpan Reduced = TimeSpan.FromSeconds(0.18);

    // ---- Type ----

    public static readonly FontFamily Display = new("Segoe UI Variable Display");

    public const double Body = 13, Small = 12, Caption = 11.5, Tab = 12.5, Kicker = 10.5;

    /// <summary>A brush for a colour (each element its own, so a fade or colour change on one leaves the others alone).</summary>
    public static SolidColorBrush Brush(Color colour) => new(colour);

    /// <summary>A page's title: the display face, semibold, a heading Narrator lands on.</summary>
    public static TextBlock Headline(string text, double size = 24)
    {
        var title = new TextBlock
        {
            Text = text, FontFamily = Display, FontWeight = FontWeights.SemiBold, FontSize = size, Foreground = Brush(Ink),
            TextWrapping = TextWrapping.Wrap,
        };
        AutomationProperties.SetHeadingLevel(title, AutomationHeadingLevel.Level1);
        return title;
    }

    /// <summary>A paragraph in ink2.</summary>
    public static TextBlock Paragraph(string text, double size = Body) => new()
    {
        Text = text, FontSize = size, Foreground = Brush(Ink2), TextWrapping = TextWrapping.Wrap, LineHeight = size + 5,
        LineStackingStrategy = LineStackingStrategy.BlockLineHeight,
    };

    /// <summary>A short title over a block: 13 semibold, white.</summary>
    public static TextBlock RowTitle(string text) => new()
    {
        Text = text, FontSize = Body, FontWeight = FontWeights.SemiBold, Foreground = Brush(Ink), TextWrapping = TextWrapping.Wrap,
    };

    /// <summary>A small upper-case label over a block (tracked 1.6), a heading to Narrator.</summary>
    public static TextBlock Label(string text)
    {
        var label = new TextBlock
        {
            Text = text.ToUpperInvariant(), FontFamily = Display, FontSize = Kicker, FontWeight = FontWeights.SemiBold,
            CharacterSpacing = Tracking(1.6, Kicker), Foreground = Brush(Ink2),
        };
        AutomationProperties.SetName(label, text);
        AutomationProperties.SetHeadingLevel(label, AutomationHeadingLevel.Level2);
        return label;
    }

    /// <summary>A tracking in points as WinUI's CharacterSpacing (thousandths of an em).</summary>
    public static int Tracking(double points, double size) => (int)Math.Round(points / size * 1000);

    /// <summary>A title and its paragraph under it: the head of most pages.</summary>
    public static StackPanel Head(string title, string text, out TextBlock heading)
    {
        var head = new StackPanel { Spacing = 8 };
        heading = Headline(title);
        head.Children.Add(heading);
        head.Children.Add(Paragraph(text));
        return head;
    }

    /// <summary>A short title and its text: a fact on a page, no control.</summary>
    public static StackPanel Note(string title, string text)
    {
        var note = new StackPanel { Spacing = 3 };
        note.Children.Add(RowTitle(title));
        note.Children.Add(Paragraph(text, Small));
        return note;
    }

    /// <summary>Rows on a soft grouped fill (the Mac's OnstageGroup): radius 10, padding 14 × 12.</summary>
    public static Border Group(UIElement content) => new()
    {
        Background = Brush(GroupFill), CornerRadius = new CornerRadius(10), Padding = new Thickness(14, 12, 14, 12), Child = content,
        BorderBrush = Brush(HighContrast ? Rule : Colors.Transparent), BorderThickness = new Thickness(HighContrast ? 1 : 0),
    };

    /// <summary>A hairline between grouped rows, 10 above and below.</summary>
    public static Border Divider() => new() { Height = 1, Background = Brush(Rule), Margin = new Thickness(0, 10, 0, 10) };

    /// <summary>
    /// A switch at the trailing edge with its name and caption; to Narrator, the switch named by its title with the caption
    /// as help text. Peach when on, as the Mac tints its switches.
    /// </summary>
    public static Grid SwitchRow(string title, string? caption, ToggleSwitch toggle)
    {
        var grid = new Grid { ColumnSpacing = 12 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var texts = new StackPanel { Spacing = 2, VerticalAlignment = VerticalAlignment.Center };
        texts.Children.Add(RowTitle(title));
        if (caption is not null) texts.Children.Add(Paragraph(caption, Caption));
        AutomationProperties.SetAccessibilityView(texts, AccessibilityView.Raw);
        grid.Children.Add(texts);
        Tint(toggle);
        toggle.VerticalAlignment = VerticalAlignment.Center;
        AutomationProperties.SetName(toggle, title);
        if (caption is not null) AutomationProperties.SetHelpText(toggle, caption);
        Grid.SetColumn(toggle, 1);
        grid.Children.Add(toggle);
        return grid;
    }

    /// <summary>
    /// A switch as small as WinUI's goes, with no On/Off words, filled peach when on. Its template keeps 6 empty pixels
    /// above and below the track; the margins give them back, so a row with no caption is as compact as the Mac's.
    /// </summary>
    public static void Tint(ToggleSwitch toggle)
    {
        toggle.Margin = new Thickness(0, -6, 0, -6);
        toggle.OnContent = null;
        toggle.OffContent = null;
        toggle.MinWidth = 0;
        toggle.Width = 44;
        var on = Brush(Accent);
        foreach (var key in new[] { "ToggleSwitchFillOn", "ToggleSwitchFillOnPointerOver", "ToggleSwitchFillOnPressed" }) toggle.Resources[key] = on;
        foreach (var key in new[] { "ToggleSwitchKnobFillOn", "ToggleSwitchKnobFillOnPointerOver", "ToggleSwitchKnobFillOnPressed" })
            toggle.Resources[key] = Brush(Colors.Black);
    }

    /// <summary>
    /// A row of words (the Mac's OnstageTabs): the chosen one white and semibold with a 2-high peach rule under it, the
    /// others in ink2; a hairline under the whole row when <paramref name="underline"/>. Choosing calls
    /// <paramref name="select"/>; <see cref="Tabs{T}.Select"/> moves the rule.
    /// </summary>
    public static Tabs<T> MakeTabs<T>(IReadOnlyList<T> items, Func<T, string> title, T selected, Action<T> select, bool underline = true,
                                      double spacing = 18, string? hint = null) => new(items, title, selected, select, underline, spacing, hint);

    internal sealed class Tabs<T>
    {
        private readonly List<(T Item, Button Button, TextBlock Word, Border Rule)> _tabs = [];

        public Tabs(IReadOnlyList<T> items, Func<T, string> title, T selected, Action<T> select, bool underline, double spacing, string? hint)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = spacing };
            foreach (var item in items)
            {
                var word = new TextBlock { Text = title(item), FontSize = Tab, TextWrapping = TextWrapping.NoWrap };
                var rule = new Border
                {
                    Height = 2, CornerRadius = new CornerRadius(1), Background = Brush(Accent), VerticalAlignment = VerticalAlignment.Bottom,
                    OpacityTransition = new ScalarTransition { Duration = Quick },
                };
                var content = new Grid { Padding = new Thickness(0, 0, 0, 5) };
                content.Children.Add(word);
                content.Children.Add(rule);
                rule.Margin = new Thickness(0, 0, 0, -5);
                var button = new Button { Style = Resource<Style>("OnstagePlain"), Content = content };
                AutomationProperties.SetName(button, title(item));
                ToolTipService.SetToolTip(button, hint ?? title(item));
                if (hint is not null) AutomationProperties.SetHelpText(button, hint);
                var chosen = item;
                button.Click += (_, _) => select(chosen);
                row.Children.Add(button);
                _tabs.Add((item, button, word, rule));
            }
            View = row;
            if (underline)
            {
                var grid = new Grid { Padding = new Thickness(0, 0, 0, 1) };
                grid.Children.Add(new Border { Height = 1, Background = Brush(Rule), VerticalAlignment = VerticalAlignment.Bottom });
                grid.Children.Add(row);
                View = grid;
            }
            Select(selected);
        }

        public FrameworkElement View { get; }

        /// <summary>Lights <paramref name="selected"/> (Narrator hears it as the selected item).</summary>
        public void Select(T selected)
        {
            foreach (var (item, button, word, rule) in _tabs)
            {
                var chosen = EqualityComparer<T>.Default.Equals(item, selected);
                word.FontWeight = chosen ? FontWeights.SemiBold : FontWeights.Normal;
                word.Foreground = Brush(chosen ? Ink : Ink2);
                rule.Opacity = chosen ? 1 : 0;
                AutomationProperties.SetItemStatus(button, chosen ? "Selected" : "");
            }
        }
    }

    /// <summary>
    /// A picture to choose (the Mac's OnstageTile): the picture in a 6-rounded frame, its name under it (11, two lines at
    /// most), the chosen one ringed in peach (radius 9, 2 thick, 4 outside the picture) with its name semibold and white.
    /// </summary>
    internal sealed class Tile
    {
        private readonly Border _ring;
        private readonly TextBlock _name;

        public Tile(string title, double width, double height, UIElement picture, Action action, string? hint = null)
        {
            var frame = new Border
            {
                Width = width, Height = height, CornerRadius = new CornerRadius(6), Child = picture,
                BorderBrush = Brush(HighContrast ? Rule : Colors.Transparent), BorderThickness = new Thickness(HighContrast ? 1 : 0),
            };
            _ring = new Border
            {
                Width = width + 8, Height = height + 8, Margin = new Thickness(-4), CornerRadius = new CornerRadius(9),
                BorderBrush = Brush(Accent), BorderThickness = new Thickness(2), Opacity = 0,
                OpacityTransition = new ScalarTransition { Duration = Quick },
            };
            var pictureBox = new Grid { Width = width, Height = height };
            pictureBox.Children.Add(frame);
            pictureBox.Children.Add(_ring);
            _name = new TextBlock
            {
                Text = title, FontSize = 11, Width = width + 6, TextAlignment = TextAlignment.Center, TextWrapping = TextWrapping.Wrap, MaxLines = 2,
                TextTrimming = TextTrimming.CharacterEllipsis, HorizontalAlignment = HorizontalAlignment.Center,
            };
            var stack = new StackPanel { Spacing = 6 };
            stack.Children.Add(pictureBox);
            stack.Children.Add(_name);
            AutomationProperties.SetAccessibilityView(stack, AccessibilityView.Raw);
            Button = new Button { Style = Resource<Style>("OnstagePlain"), Content = stack, HorizontalContentAlignment = HorizontalAlignment.Center };
            AutomationProperties.SetName(Button, title);
            if (hint is not null) AutomationProperties.SetHelpText(Button, hint);
            ToolTipService.SetToolTip(Button, hint ?? title);
            Button.Click += (_, _) => action();
            Chosen = false;
        }

        public Button Button { get; }

        public bool Chosen
        {
            set
            {
                _ring.Opacity = value ? 1 : 0;
                _name.FontWeight = value ? FontWeights.SemiBold : FontWeights.Normal;
                _name.Foreground = Brush(value ? Ink : Ink2);
                AutomationProperties.SetItemStatus(Button, value ? "Selected" : "");
            }
        }
    }

    /// <summary>A plain fill with a glyph or a word in the middle: Custom Mix's tile, a wallpaper type's.</summary>
    public static Grid Filled(UIElement? middle)
    {
        var grid = new Grid { Background = Brush(TileFill) };
        if (middle is FrameworkElement element)
        {
            element.HorizontalAlignment = HorizontalAlignment.Center;
            element.VerticalAlignment = VerticalAlignment.Center;
            grid.Children.Add(element);
        }
        return grid;
    }

    /// <summary>A Segoe Fluent glyph in ink2.</summary>
    public static FontIcon Glyph(string glyph, double size, Color? colour = null)
    {
        var icon = new FontIcon { Glyph = glyph, FontSize = size, Foreground = Brush(colour ?? Ink2), FontFamily = new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets") };
        AutomationProperties.SetAccessibilityView(icon, AccessibilityView.Raw);
        return icon;
    }

    /// <summary>Hides an element from Narrator: the step's words say what a picture shows.</summary>
    public static T Hidden<T>(T element) where T : UIElement
    {
        AutomationProperties.SetAccessibilityView(element, AccessibilityView.Raw);
        return element;
    }

    /// <summary>Raises Narrator's announcement of a step from its title.</summary>
    public static void Announce(TextBlock? title, string text)
    {
        if (title is null) return;
        var peer = FrameworkElementAutomationPeer.FromElement(title) ?? FrameworkElementAutomationPeer.CreatePeerForElement(title);
        peer?.RaiseNotificationEvent(AutomationNotificationKind.ActionCompleted, AutomationNotificationProcessing.ImportantMostRecent, text, "LunalyrWelcomeStep");
    }
}
