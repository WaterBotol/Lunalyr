// The welcome's drawn pictures, in XAML brushes and text. Narrator skips them: the step's words say what they show.
//
// - The Discord status recording (the Mac's DiscordStatusPicture.swift, Lunalyr's own lines): DiscordStatus.gif on
//   Discord's dark member list. The guide shows it too.
// - The tray panel (the Mac's OnboardingMenuPanel.jpg, a still of its menu-bar panel). Windows has no still of its tray
//   panel made from an offscreen render, and a window grab of the running app isn't one, so the extras step draws the
//   panel's shape instead: the song with its cover, the line being sung, and a few of its rows, named as the panel names
//   them. A picture of the real panel can replace it later (docs/APP-SHELL.md, "Onboarding").

using Lunalyr.Shell.Cards;
using Lunalyr.Shell.Flyout;
using Lunalyr.Shell.Onboarding;
using Microsoft.UI;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.UI;

namespace Lunalyr.App.Onboarding;

internal static class OnboardingArt
{
    private static Color Rgb(double r, double g, double b, double a = 1) =>
        Color.FromArgb((byte)Math.Round(a * 255), (byte)Math.Round(r * 255), (byte)Math.Round(g * 255), (byte)Math.Round(b * 255));

    /// <summary>Discord's dark member list, behind the status recording (the Mac's <c>discordBacking</c>).</summary>
    private static readonly Color DiscordBacking = Rgb(0.169, 0.176, 0.192);

    /// <summary>
    /// The Discord status as it looks in a member list (the Mac's <c>DiscordStatusPicture</c>): a recording of the real thing
    /// (<c>DiscordStatus.gif</c>, 254 × 44 pixels, the line changing as the song plays), shown at <paramref name="scale"/>
    /// times its 2x size (the welcome's 1.2, so its 11-point name and line read as 13; the guide's 1.5). Still on its
    /// first frame unless <paramref name="animates"/>.
    /// </summary>
    public static (Border View, BitmapImage? Recording) DiscordStatus(double width, double height, bool animates, double scale = 1.5, double cornerRadius = 6)
    {
        var image = new Image
        {
            Width = 127 * scale, Height = 22 * scale, Stretch = Stretch.Uniform, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
        };
        BitmapImage? recording;
        try
        {
            recording = new BitmapImage { AutoPlay = animates };
            recording.UriSource = new Uri(Path.Combine(AppContext.BaseDirectory, OnboardingAssets.DiscordStatus));
            image.Source = recording;
        }
        catch (Exception ex) when (ex is UriFormatException or ArgumentException)
        {
            recording = null;
        }
        var card = new Border
        {
            Style = Settings.SettingsKit.Resource<Style>("OnboardingPicture"),
            Width = width, Height = height, CornerRadius = new CornerRadius(cornerRadius), Background = new SolidColorBrush(DiscordBacking), Child = image,
        };
        Hide(card);
        return (card, recording);
    }

    /// <summary>The sample song's line (the Mac's <c>SampleLyric</c>), as the panel's line being sung.</summary>
    public const string SampleLine = "Static on the radio,";

    /// <summary>
    /// The tray panel in miniature, <paramref name="width"/> × <paramref name="height"/>: Windows' dark flyout, the song with
    /// its cover in the album's colours, the line being sung, and the rows for karaoke and the lyric card.
    /// </summary>
    public static Border TrayPanel(double width, double height)
    {
        var stack = new StackPanel { Spacing = 8 };

        var cover = new LinearGradientBrush { StartPoint = new(0, 0), EndPoint = new(1, 1) };
        cover.GradientStops.Add(new GradientStop { Color = Rgb(0.98, 0.62, 0.38), Offset = 0 });
        cover.GradientStops.Add(new GradientStop { Color = Rgb(0.85, 0.30, 0.48), Offset = 0.5 });
        cover.GradientStops.Add(new GradientStop { Color = Rgb(0.24, 0.16, 0.42), Offset = 1 });
        stack.Children.Add(new Border { Height = 62, CornerRadius = new CornerRadius(6), Background = cover });

        var song = new StackPanel();
        song.Children.Add(Text("Golden Hour Static", 10.5, FontWeights.SemiBold, 1));
        song.Children.Add(Text("Lunar Tides", 10, FontWeights.Normal, 0.62));
        stack.Children.Add(song);

        // The seek line, part played.
        var seek = new Grid { Height = 2 };
        seek.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(0.4, GridUnitType.Star) });
        seek.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(0.6, GridUnitType.Star) });
        var track = new Border { CornerRadius = new CornerRadius(1), Background = new SolidColorBrush(Rgb(1, 1, 1, 0.22)) };
        Grid.SetColumnSpan(track, 2);
        seek.Children.Add(track);
        seek.Children.Add(new Border { CornerRadius = new CornerRadius(1), Background = new SolidColorBrush(Colors.White) });
        stack.Children.Add(seek);

        var line = Text(SampleLine, 11, FontWeights.Bold, 1);
        line.Margin = new Thickness(0, 2, 0, 2);
        stack.Children.Add(line);

        stack.Children.Add(new Border { Height = 1, Background = new SolidColorBrush(Rgb(1, 1, 1, 0.1)) });
        foreach (var title in new[] { FlyoutText.KaraokeTitle, LyricCardCopy.TileTitle, "Settings" })
            stack.Children.Add(Text(title, 10, FontWeights.Normal, 0.86));

        var panel = new Border
        {
            Width = width, Height = height, Padding = new Thickness(10), Background = new SolidColorBrush(Rgb(0.125, 0.125, 0.14)), Child = stack,
        };
        Hide(panel);
        return panel;
    }

    private static TextBlock Text(string text, double size, Windows.UI.Text.FontWeight weight, double opacity)
    {
        var block = new TextBlock
        {
            Text = text, FontSize = size, FontWeight = weight, Foreground = new SolidColorBrush(Rgb(1, 1, 1, opacity)),
            TextTrimming = TextTrimming.CharacterEllipsis, MaxLines = 1,
        };
        Hide(block);
        return block;
    }

    /// <summary>Pictures are skipped by Narrator: the step's words say what they show.</summary>
    private static void Hide(UIElement element) => AutomationProperties.SetAccessibilityView(element, AccessibilityView.Raw);
}
