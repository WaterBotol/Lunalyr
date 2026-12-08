// The Lunalyr Guide's window (the Mac's GuideWindow.swift and GuideView.swift, Test Build 203; Lunalyr's own lines,
// blame-checked against a99fd65: none), in Windows' controls: a NavigationView of the pages, grouped by section, with
// the search at its top, and the page on the right: its picture edge to edge, then its words, never over the picture.
// The pages are Shell's (Lunalyr.Shell.Guide); this draws them.
//
//   window    940 × 660, at least 820 × 560
//   sidebar   228 wide
//   page      44 from the sides, text at most 620 wide; a picture at most 430 high (the app's icon 220, Discord 150)
//
// Approximated: the Mac's guide is always dark (onboarding's "Stage": near-black, SF Pro Expanded titles, one peach
// accent). Windows' welcome follows the App theme on Mica, so the guide does too, in theme resources (contrast themes
// included) with Windows' accent colour for what can be pressed; the Mac's own type sizes, in Segoe UI Variable. The
// Mac's sidebar rows are NavigationView items and its folding questions Expanders. The welcome's recordings show as
// their posters: the guide plays no video. Never seen on screen: built and its pages tested, not run (the app wasn't
// launched for this port).

using Lunalyr.App.Hosting;
using Lunalyr.App.Onboarding;
using Lunalyr.Shell.Guide;
using Lunalyr.Shell.Onboarding;
using Lunalyr.Shell.Settings;
using Microsoft.UI.Text;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Foundation;
using static Lunalyr.App.Settings.SettingsKit;

namespace Lunalyr.App.Guide;

internal sealed partial class GuideWindow : Window
{
    private const double WidthDips = 940, HeightDips = 660, MinimumWidth = 820, MinimumHeight = 560;
    private const double Sidebar = 228, Side = 44, Measure = 620, HeroMax = 430, LayoutAspect = 1.6;
    private const string SampleLine = "Every summer goes too fast";

    private readonly AppHost _host;
    private readonly Action<string> _openSettings;
    private readonly Func<Uri, bool> _openUrl;
    private readonly Grid _root = new();
    private readonly NavigationView _nav = new();
    private readonly AutoSuggestBox _search = new();
    private readonly ScrollViewer _scroll = new() { HorizontalScrollMode = ScrollMode.Disabled, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
    private readonly HashSet<string> _openQuestions = new(StringComparer.Ordinal);
    private LayoutThumbnails? _thumbnails;
    private GuideTopic _topic = GuideTopic.Welcome;
    private bool _choosing;
    private bool _closed;

    internal GuideWindow(AppHost host, Action<string> openSettings, Func<Uri, bool> openUrl)
    {
        _host = host;
        _openSettings = openSettings;
        _openUrl = openUrl;
        Title = GuideCopy.WindowTitle;
        SystemBackdrop = new MicaBackdrop();
        Interop.AppIcon.Apply(AppWindow);
        var scale = Interop.Win32.GetDpiForSystem() / 96.0;
        int Scaled(double dips) => (int)Math.Round(dips * scale);
        var work = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Primary).WorkArea;
        AppWindow.Resize(new Windows.Graphics.SizeInt32(Math.Min(Scaled(WidthDips), work.Width), Math.Min(Scaled(HeightDips), work.Height)));
        if (AppWindow.Presenter is OverlappedPresenter presenter)
        {
            presenter.PreferredMinimumWidth = Math.Min(Scaled(MinimumWidth), work.Width);
            presenter.PreferredMinimumHeight = Math.Min(Scaled(MinimumHeight), work.Height);
        }
        AppWindow.Move(new Windows.Graphics.PointInt32(work.X + Math.Max(0, (work.Width - AppWindow.Size.Width) / 2),
            work.Y + Math.Max(0, (work.Height - AppWindow.Size.Height) / 2)));

        _search.PlaceholderText = GuideCopy.Search;
        _search.QueryIcon = new SymbolIcon(Symbol.Find);
        AutomationProperties.SetName(_search, GuideCopy.Search);
        _search.TextChanged += (sender, e) =>
        {
            if (e.Reason == AutoSuggestionBoxTextChangeReason.UserInput) FillSidebar(sender.Text);
        };
        _search.QuerySubmitted += (_, e) =>
        {
            if (GuideSearch.Matches(e.QueryText) is { Count: > 0 } matches) Show(matches[0]);
        };
        _nav.PaneDisplayMode = NavigationViewPaneDisplayMode.Left;
        _nav.IsSettingsVisible = false;
        _nav.IsBackButtonVisible = NavigationViewBackButtonVisible.Collapsed;
        _nav.IsPaneToggleButtonVisible = false;
        _nav.OpenPaneLength = Sidebar;
        _nav.PaneTitle = GuideCopy.WindowTitle;
        _nav.AutoSuggestBox = _search;
        AutomationProperties.SetName(_nav, GuideCopy.Pages);
        _nav.SelectionChanged += (_, e) =>
        {
            if (_choosing || e.SelectedItem is not NavigationViewItem { Tag: string tag } || !Enum.TryParse<GuideTopic>(tag, out var topic)) return;
            Show(topic);
        };
        _nav.Content = _scroll;
        _root.Children.Add(_nav);
        Closed += (_, _) =>
        {
            _closed = true;
            _thumbnails?.Dispose();
            _thumbnails = null;
        };
        ApplyTheme();
        Content = _root;
        FillSidebar("");
        Show(GuideTopic.Welcome);
    }

    public bool IsOpen => !_closed;

    /// <summary>
    /// Shows the window, turned to <paramref name="topic"/> when one is given, and brings it forward.
    /// <paramref name="quiet"/> (<c>--quiet-windows</c>): shown without being activated and under every other window.
    /// </summary>
    internal void Open(GuideTopic? topic, bool quiet)
    {
        if (topic is { } page) Show(page);
        if (quiet)
        {
            AppWindow.Show(activateWindow: false);
            Interop.Win32.SendToBottom(Microsoft.UI.Win32Interop.GetWindowFromWindowId(AppWindow.Id));
            return;
        }
        AppWindow.Show(activateWindow: true);
        Activate();
    }

    // ---- The sidebar ----

    /// <summary>The pages whose words hold every word typed, under their sections; the open page chosen.</summary>
    private void FillSidebar(string query)
    {
        var matches = GuideSearch.Matches(query);
        _choosing = true;
        _nav.MenuItems.Clear();
        if (matches.Count == 0) _nav.MenuItems.Add(new NavigationViewItemHeader { Content = GuideCopy.NoMatch(query.Trim()) });
        foreach (var section in GuideSections.All)
        {
            var topics = section.Topics().Where(matches.Contains).ToList();
            if (topics.Count == 0) continue;
            _nav.MenuItems.Add(new NavigationViewItemHeader { Content = section.Title() });
            foreach (var topic in topics)
            {
                var item = new NavigationViewItem { Content = topic.ShortTitle(), Tag = topic.ToString() };
                AutomationProperties.SetName(item, topic.Title());
                _nav.MenuItems.Add(item);
                if (topic == _topic) _nav.SelectedItem = item;
            }
        }
        _choosing = false;
    }

    private void Show(GuideTopic topic)
    {
        _topic = topic;
        _choosing = true;
        _nav.SelectedItem = _nav.MenuItems.OfType<NavigationViewItem>().FirstOrDefault(i => i.Tag as string == topic.ToString());
        _choosing = false;
        _scroll.Content = PageView(topic.Page());
        _scroll.ChangeView(null, 0, null, disableAnimation: true);
    }

    // ---- A page ----

    private StackPanel PageView(GuidePage page)
    {
        var view = new StackPanel();
        if (page.Hero is { } hero && Hero(hero) is { } picture) view.Children.Add(picture);
        var body = new StackPanel
        {
            Padding = new Thickness(Side, page.Hero is null ? 28 : 26, Side, 40),
            MaxWidth = Measure + 2 * Side,
            HorizontalAlignment = HorizontalAlignment.Left,
        };
        body.Children.Add(Kicker(page.Topic.Section().Title()));
        var title = new TextBlock
        {
            Text = page.Topic.Title(), Style = Resource<Style>("SettingsTitle"), FontSize = 28, FontWeight = FontWeights.SemiBold,
            Margin = new Thickness(0, 6, 0, 0),
        };
        AutomationProperties.SetHeadingLevel(title, AutomationHeadingLevel.Level1);
        body.Children.Add(title);
        body.Children.Add(Words(page.Lede, size: 14.5, top: 10));
        var blocks = new StackPanel { Spacing = 18, Margin = new Thickness(0, 24, 0, 0) };
        foreach (var block in page.Blocks)
            if (Block(block) is { } element) blocks.Children.Add(element);
        body.Children.Add(blocks);
        if (page.Topic.Next() is { } next) body.Children.Add(NextButton(next));
        view.Children.Add(body);
        return view;
    }

    /// <summary>"NEXT  Layouts →" at a page's foot.</summary>
    private FrameworkElement NextButton(GuideTopic next)
    {
        var words = new StackPanel { Spacing = 3 };
        words.Children.Add(Kicker("Next", heading: false));
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8 };
        row.Children.Add(new TextBlock { Text = next.Title(), FontSize = 15, FontWeight = FontWeights.SemiBold });
        row.Children.Add(new FontIcon { Glyph = "", FontSize = 12 });
        words.Children.Add(row);
        var button = new HyperlinkButton { Content = words, Padding = new Thickness(0, 16, 0, 0), HorizontalAlignment = HorizontalAlignment.Stretch,
                                           HorizontalContentAlignment = HorizontalAlignment.Left };
        AutomationProperties.SetName(button, $"Next: {next.Title()}");
        button.Click += (_, _) => Show(next);
        var foot = new StackPanel { Margin = new Thickness(0, 36, 0, 0) };
        foot.Children.Add(new Border { Style = Resource<Style>("OnboardingDivider") });
        foot.Children.Add(button);
        return foot;
    }

    // ---- Pictures ----

    /// <summary>A page's picture, edge to edge; null when its file isn't there (a still not captured yet).</summary>
    private FrameworkElement? Hero(GuidePicture picture)
    {
        switch (picture.Kind)
        {
            case GuidePictureKind.AppIcon:
                if (Bitmap(picture.File!) is not { } icon) return null;
                var iconBox = new Grid { Height = 220, Padding = new Thickness(0, 20, 0, 0) };
                iconBox.Children.Add(new Image { Source = icon, Width = 136, Height = 136, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center });
                Hide(iconBox);
                return iconBox;
            case GuidePictureKind.Discord:
                var (card, _) = OnboardingArt.DiscordStatus(254, 82, animates: !_host.ReduceMotion);
                var discordBox = new Grid { Height = 150, Padding = new Thickness(0, 24, 0, 0) };
                card.HorizontalAlignment = HorizontalAlignment.Center;
                card.VerticalAlignment = VerticalAlignment.Center;
                discordBox.Children.Add(card);
                return discordBox;
            case GuidePictureKind.Layout:
                return Tile(picture.Name!, 0);
            default:
                if (Bitmap(picture.File!) is not { } bitmap) return null;
                var aspect = picture.Kind == GuidePictureKind.Poster ? OnboardingClips.Aspect : LayoutAspect;
                var box = new Border { Child = new Image { Source = bitmap, Stretch = Stretch.UniformToFill } };
                void Fit() => box.Height = box.ActualWidth > 0 ? Math.Min(HeroMax, Math.Round(box.ActualWidth / aspect)) : double.NaN;
                bitmap.ImageOpened += (_, _) =>
                {
                    if (bitmap.PixelHeight > 0) aspect = (double)bitmap.PixelWidth / bitmap.PixelHeight;
                    Fit();
                };
                box.SizeChanged += (_, e) =>
                {
                    if (e.PreviousSize.Width != e.NewSize.Width) Fit();
                };
                Hide(box);
                return box;
        }
    }

    /// <summary>A picture in a rounded frame filling its box, or null when its file isn't there.</summary>
    private Border? Picture(GuidePicture picture, double cornerRadius)
    {
        if (picture.Kind == GuidePictureKind.Layout) return Tile(picture.Name!, cornerRadius);
        if (picture.File is not { } file || Bitmap(file) is not { } bitmap) return null;
        var frame = new Border
        {
            Style = Resource<Style>("OnboardingPicture"), CornerRadius = new CornerRadius(cornerRadius),
            Child = new Image { Source = bitmap, Stretch = Stretch.UniformToFill },
        };
        Hide(frame);
        return frame;
    }

    /// <summary>A layout's tile, drawn by the wallpaper's own layers as the welcome's look step draws them.</summary>
    private Border Tile(string layout, double cornerRadius)
    {
        _thumbnails ??= new LayoutThumbnails(_host, DispatcherQueue);
        var frame = new Border
        {
            Style = Resource<Style>("OnboardingPicture"), CornerRadius = new CornerRadius(cornerRadius),
            Child = new Image { Source = _thumbnails.Bitmap(layout), Stretch = Stretch.UniformToFill },
        };
        frame.SizeChanged += (_, e) => frame.Height = Math.Round(e.NewSize.Width / LayoutAspect);
        Hide(frame);
        return frame;
    }

    private static BitmapImage? Bitmap(string file)
    {
        var path = Path.Combine(AppContext.BaseDirectory, file);
        if (!File.Exists(path)) return null;
        try
        {
            return new BitmapImage(new Uri(path));
        }
        catch (Exception ex) when (ex is UriFormatException or ArgumentException)
        {
            return null;
        }
    }

    // ---- Blocks ----

    private FrameworkElement? Block(GuideBlock block) => block switch
    {
        GuideBlock.Text text => Words(text.Value),
        GuideBlock.Label label => Kicker(label.Value, top: 6),
        GuideBlock.Notes notes => NoteGrid(notes.Items),
        GuideBlock.Picture picture => PictureBlock(picture),
        GuideBlock.Beside beside => BesideBlock(beside),
        GuideBlock.Steps steps => StepList(steps.Items),
        GuideBlock.Code code => CodeBlock(code.Value),
        GuideBlock.Place place => PlaceRow(place),
        GuideBlock.Chips chips => ChipRow(chips.Names),
        GuideBlock.Tip tip => TipBox(tip.Value),
        GuideBlock.Layouts => LayoutGrid(),
        GuideBlock.Typefaces => TypefaceList(),
        GuideBlock.KaraokeLooks => NoteGrid(GuideBook.KaraokeLookNotes),
        GuideBlock.Sources => SourceColumns(),
        GuideBlock.Faq faq => QuestionList(faq.Questions),
        _ => null,
    };

    /// <summary>A paragraph in the secondary ink.</summary>
    private static TextBlock Words(string text, double size = 13, double top = 0) => new()
    {
        Text = text, Style = Resource<Style>("SettingsValue"), FontSize = size, TextWrapping = TextWrapping.Wrap,
        VerticalAlignment = VerticalAlignment.Top, LineHeight = size + 6, Margin = new Thickness(0, top, 0, 0),
    };

    /// <summary>A small upper-case heading (onboarding's kicker).</summary>
    private static TextBlock Kicker(string text, double top = 0, bool heading = true)
    {
        var kicker = new TextBlock
        {
            Text = text.ToUpper(System.Globalization.CultureInfo.CurrentCulture), Style = Resource<Style>("SettingsCaption"),
            FontSize = 10.5, FontWeight = FontWeights.SemiBold, CharacterSpacing = 150, Margin = new Thickness(0, top, 0, 0),
        };
        if (heading) AutomationProperties.SetHeadingLevel(kicker, AutomationHeadingLevel.Level2);
        else AutomationProperties.SetAccessibilityView(kicker, AccessibilityView.Raw);
        return kicker;
    }

    /// <summary>A note: its title, and its text in the secondary ink.</summary>
    private static StackPanel Note(GuideNote note)
    {
        var panel = new StackPanel { Spacing = 3 };
        panel.Children.Add(new TextBlock { Text = note.Title, Style = Resource<Style>("SettingsTitle"), FontSize = 13, FontWeight = FontWeights.SemiBold });
        panel.Children.Add(new TextBlock { Text = note.Text, Style = Resource<Style>("SettingsCaption"), LineHeight = 17 });
        AutomationProperties.SetName(panel, $"{note.Title}. {note.Text}");
        return panel;
    }

    /// <summary>Facts in two columns.</summary>
    private static Grid NoteGrid(IReadOnlyList<GuideNote> notes)
    {
        var grid = new Grid { ColumnSpacing = 28, RowSpacing = 16 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        for (var i = 0; i < notes.Count; i++)
        {
            if (i % 2 == 0) grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
            var note = Note(notes[i]);
            Grid.SetRow(note, i / 2);
            Grid.SetColumn(note, i % 2);
            grid.Children.Add(note);
        }
        return grid;
    }

    private FrameworkElement PictureBlock(GuideBlock.Picture block)
    {
        var panel = new StackPanel { Spacing = 8 };
        if (Picture(block.Value, 8) is { } picture)
        {
            picture.SizeChanged += (_, e) => picture.Height = Math.Round(e.NewSize.Width / block.Aspect);
            panel.Children.Add(picture);
        }
        if (block.Caption is { } caption) panel.Children.Add(new TextBlock { Text = caption, Style = Resource<Style>("SettingsCaption") });
        return panel;
    }

    /// <summary>A tall picture beside its notes; the notes alone, in two columns, while the picture is still to come.</summary>
    private FrameworkElement BesideBlock(GuideBlock.Beside block)
    {
        if (Picture(block.Value, 10) is not { } picture) return NoteGrid(block.Items);
        picture.Width = block.Width;
        picture.Height = block.Height;
        picture.VerticalAlignment = VerticalAlignment.Top;
        var grid = new Grid { ColumnSpacing = 24 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        var notes = new StackPanel { Spacing = 14 };
        foreach (var note in block.Items) notes.Children.Add(Note(note));
        Grid.SetColumn(notes, 1);
        grid.Children.Add(picture);
        grid.Children.Add(notes);
        return grid;
    }

    /// <summary>Numbered steps, the numbers in the accent colour.</summary>
    private static StackPanel StepList(IReadOnlyList<string> steps)
    {
        var list = new StackPanel { Spacing = 10 };
        for (var i = 0; i < steps.Count; i++)
        {
            var row = new Grid { ColumnSpacing = 12 };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(16) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            row.Children.Add(new TextBlock
            {
                Text = (i + 1).ToString(System.Globalization.CultureInfo.CurrentCulture), FontSize = 13, FontWeight = FontWeights.SemiBold,
                Foreground = Resource<Brush>("AccentTextFillColorPrimaryBrush"), HorizontalAlignment = HorizontalAlignment.Right,
            });
            var text = new TextBlock { Text = steps[i], Style = Resource<Style>("SettingsTitle"), FontSize = 13 };
            Grid.SetColumn(text, 1);
            row.Children.Add(text);
            AutomationProperties.SetName(row, $"Step {i + 1}: {steps[i]}");
            list.Children.Add(row);
        }
        return list;
    }

    /// <summary>A path or command: selectable, monospaced, with Copy.</summary>
    private Border CodeBlock(string code)
    {
        var grid = new Grid { ColumnSpacing = 10 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.Children.Add(new TextBlock
        {
            Text = code, FontFamily = new FontFamily("Cascadia Mono, Consolas"), FontSize = 12, IsTextSelectionEnabled = true,
            TextWrapping = TextWrapping.Wrap, Style = Resource<Style>("SettingsTitle"), VerticalAlignment = VerticalAlignment.Center,
        });
        var copy = new Button { Content = "Copy", VerticalAlignment = VerticalAlignment.Top };
        ToolTipService.SetToolTip(copy, "Copy to paste into File Explorer");
        copy.Click += (_, _) =>
        {
            var data = new Windows.ApplicationModel.DataTransfer.DataPackage();
            data.SetText(code);
            try
            {
                Windows.ApplicationModel.DataTransfer.Clipboard.SetContent(data);
            }
            catch (Exception ex) when (ex is System.Runtime.InteropServices.COMException or UnauthorizedAccessException)
            {
                return; // the clipboard is busy: nothing to say "Copied" about
            }
            copy.Content = "Copied";
            var timer = DispatcherQueue.CreateTimer();
            timer.Interval = TimeSpan.FromSeconds(1.5);
            timer.IsRepeating = false;
            timer.Tick += (_, _) => copy.Content = "Copy";
            timer.Start();
        };
        Grid.SetColumn(copy, 1);
        grid.Children.Add(copy);
        return new Border { Style = Resource<Style>("SettingsPreviewFrame"), Padding = new Thickness(12, 10, 12, 10), Child = grid };
    }

    /// <summary>Where a setting is, and a link that goes there (only from the person's click).</summary>
    private Grid PlaceRow(GuideBlock.Place place)
    {
        var grid = new Grid { ColumnSpacing = 10 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        var arrow = new FontIcon { Glyph = "", FontSize = 11, Style = Resource<Style>("SettingsNoteIcon"), VerticalAlignment = VerticalAlignment.Center };
        AutomationProperties.SetAccessibilityView(arrow, AccessibilityView.Raw);
        grid.Children.Add(arrow);
        var path = new TextBlock
        {
            Text = place.Path, Style = Resource<Style>("SettingsTitle"), FontSize = 12.5, FontWeight = FontWeights.Medium,
            VerticalAlignment = VerticalAlignment.Center,
        };
        Grid.SetColumn(path, 1);
        grid.Children.Add(path);
        if (place.Link is { } link)
        {
            var button = new HyperlinkButton { Content = link.Title, FontSize = 12, FontWeight = FontWeights.SemiBold, Padding = new Thickness(4, 2, 4, 2) };
            AutomationProperties.SetName(button, $"{link.Title}: {place.Path}");
            button.Click += (_, _) => Follow(link);
            Grid.SetColumn(button, 2);
            grid.Children.Add(button);
        }
        return grid;
    }

    /// <summary>Only ever from a button the person clicked.</summary>
    private void Follow(GuideLink link)
    {
        if (link.Kind == GuideLinkKind.Settings && link.Page is { } page) _openSettings(page);
        else if (link.Kind == GuideLinkKind.Releases) _openUrl(GuideLink.ReleasesUrl);
    }

    /// <summary>Names in soft chips that wrap.</summary>
    private static GuideFlow ChipRow(IReadOnlyList<string> names)
    {
        var flow = new GuideFlow { Spacing = 8, LineSpacing = 8 };
        foreach (var name in names)
        {
            flow.Children.Add(new Border
            {
                Style = Resource<Style>("SettingsPreviewFrame"), CornerRadius = new CornerRadius(13), Height = 26, Padding = new Thickness(10, 0, 10, 0),
                Child = new TextBlock { Text = name, Style = Resource<Style>("SettingsTitle"), FontSize = 12, FontWeight = FontWeights.Medium,
                                        TextWrapping = TextWrapping.NoWrap, VerticalAlignment = VerticalAlignment.Center },
            });
        }
        AutomationProperties.SetName(flow, string.Join(", ", names));
        return flow;
    }

    /// <summary>A tip on the grouped fill, with a light bulb.</summary>
    private static Border TipBox(string tip)
    {
        var grid = new Grid { ColumnSpacing = 10 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        var bulb = new FontIcon { Glyph = "", FontSize = 14, Style = Resource<Style>("OnboardingAccentIcon"), VerticalAlignment = VerticalAlignment.Top };
        AutomationProperties.SetAccessibilityView(bulb, AccessibilityView.Raw);
        grid.Children.Add(bulb);
        var text = new TextBlock { Text = tip, Style = Resource<Style>("SettingsCaption"), LineHeight = 17 };
        Grid.SetColumn(text, 1);
        grid.Children.Add(text);
        return new Border { Style = Resource<Style>("SettingsPreviewFrame"), CornerRadius = new CornerRadius(10), Padding = new Thickness(14, 12, 14, 12), Child = grid };
    }

    // ---- Blocks read from the app ----

    /// <summary>Every layout's tile, as many to a row as fit, its name and what it does.</summary>
    private GuideFlow LayoutGrid()
    {
        var layouts = GuideBook.LayoutChoices;
        var grid = new GuideFlow { Spacing = 18, LineSpacing = 20, MinimumItemWidth = 176 };
        foreach (var layout in layouts)
        {
            var item = new StackPanel { Spacing = 7 };
            item.Children.Add(Tile(layout.Value, 7));
            item.Children.Add(new TextBlock { Text = layout.Title, Style = Resource<Style>("SettingsTitle"), FontSize = 13, FontWeight = FontWeights.SemiBold });
            item.Children.Add(new TextBlock { Text = layout.Detail ?? "", Style = Resource<Style>("SettingsCaption"), FontSize = 11.5 });
            AutomationProperties.SetName(item, $"{layout.Title}. {layout.Detail}");
            grid.Children.Add(item);
        }
        _thumbnails?.Show([.. layouts.Select(l => l.Value)], selected: null, animate: false);
        return grid;
    }

    /// <summary>The sample line in each typeface the welcome offers on this PC.</summary>
    private StackPanel TypefaceList()
    {
        IReadOnlyList<OnboardingTypeface> faces;
        try
        {
            faces = OnboardingTypefaces.Offered(InstalledFonts.Families());
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            _host.Log.App.Warn("Couldn't list the installed fonts for the guide; only the system face is shown.", ex);
            faces = OnboardingTypefaces.Offered([]);
        }
        var list = new StackPanel();
        foreach (var face in faces)
        {
            var row = new Grid { ColumnSpacing = 12, Padding = new Thickness(0, 8, 0, 8) };
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
            row.Children.Add(new TextBlock
            {
                Text = SampleLine, Style = Resource<Style>("SettingsTitle"), FontSize = 22, TextWrapping = TextWrapping.NoWrap,
                TextTrimming = TextTrimming.CharacterEllipsis,
                FontFamily = new FontFamily(face.FontFamily.Length > 0 ? face.FontFamily : "Segoe UI Variable Display"),
            });
            var name = new TextBlock { Text = face.Name, Style = Resource<Style>("SettingsCaption"), FontSize = 11.5, VerticalAlignment = VerticalAlignment.Center };
            Grid.SetColumn(name, 1);
            row.Children.Add(name);
            AutomationProperties.SetName(row, face.Name);
            list.Children.Add(row);
            list.Children.Add(new Border { Style = Resource<Style>("OnboardingDivider") });
        }
        return list;
    }

    /// <summary>The lyric sources in their recommended order, two columns, each with its timing.</summary>
    private static Grid SourceColumns()
    {
        var sources = Core.Lyrics.Ranking.LyricSourceSnapshot.RecommendedOrder;
        var half = (sources.Count + 1) / 2;
        var grid = new Grid { ColumnSpacing = 28 };
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
        for (var column = 0; column < 2; column++)
        {
            var list = new StackPanel();
            var first = column == 0 ? 0 : half;
            var last = column == 0 ? half : sources.Count;
            for (var i = first; i < last; i++)
            {
                var row = new Grid { ColumnSpacing = 10, Padding = new Thickness(0, 5, 0, 5) };
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(16) });
                row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(1, GridUnitType.Star) });
                row.Children.Add(new TextBlock
                {
                    Text = (i + 1).ToString(System.Globalization.CultureInfo.CurrentCulture), FontSize = 11, FontWeight = FontWeights.SemiBold,
                    Foreground = Resource<Brush>("AccentTextFillColorPrimaryBrush"), HorizontalAlignment = HorizontalAlignment.Right,
                });
                var words = new StackPanel { Spacing = 1 };
                var title = Core.Lyrics.Ranking.LyricSourceInfo.Title(sources[i]);
                var timing = Core.Lyrics.Ranking.LyricSourceInfo.TimingDescription(sources[i]);
                words.Children.Add(new TextBlock { Text = title, Style = Resource<Style>("SettingsTitle"), FontSize = 12.5, FontWeight = FontWeights.Medium });
                words.Children.Add(new TextBlock { Text = timing, Style = Resource<Style>("SettingsCaption"), FontSize = 11.5 });
                Grid.SetColumn(words, 1);
                row.Children.Add(words);
                AutomationProperties.SetName(row, $"{i + 1}. {title}, {timing}");
                list.Children.Add(row);
            }
            Grid.SetColumn(list, column);
            grid.Children.Add(list);
        }
        return grid;
    }

    /// <summary>Questions that open to their answers; the ones opened stay open while the window is up.</summary>
    private StackPanel QuestionList(IReadOnlyList<GuideQuestion> questions)
    {
        var list = new StackPanel { Spacing = 4 };
        foreach (var question in questions)
        {
            var answer = new StackPanel { Spacing = 10 };
            foreach (var block in question.Answer)
                if (Block(block) is { } element) answer.Children.Add(element);
            var expander = new Expander
            {
                Header = new TextBlock { Text = question.Question, Style = Resource<Style>("SettingsTitle"), FontSize = 13, FontWeight = FontWeights.SemiBold },
                Content = answer, IsExpanded = _openQuestions.Contains(question.Question),
                HorizontalAlignment = HorizontalAlignment.Stretch, HorizontalContentAlignment = HorizontalAlignment.Left,
            };
            AutomationProperties.SetName(expander, question.Question);
            expander.Expanding += (_, _) => _openQuestions.Add(question.Question);
            expander.Collapsed += (_, _) => _openQuestions.Remove(question.Question);
            list.Children.Add(expander);
        }
        return list;
    }

    private static void Hide(UIElement element) => AutomationProperties.SetAccessibilityView(element, AccessibilityView.Raw);

    private void ApplyTheme()
    {
        var theme = _host.ThemeOverride ?? _host.Settings.Current.AppTheme;
        _root.RequestedTheme = theme switch { "light" => ElementTheme.Light, "dark" => ElementTheme.Dark, _ => ElementTheme.Default };
        AppWindow.TitleBar.PreferredTheme = theme switch
        {
            "light" => TitleBarTheme.Light,
            "dark" => TitleBarTheme.Dark,
            _ => TitleBarTheme.UseDefaultAppMode,
        };
    }
}

/// <summary>
/// Children in rows that wrap (the Mac's OnstageFlow and the layouts' adaptive grid): at their own widths, or, with
/// <see cref="MinimumItemWidth"/>, as many equal columns as fit at that width or more.
/// </summary>
internal sealed partial class GuideFlow : Panel
{
    public double Spacing { get; set; }
    public double LineSpacing { get; set; }
    public double MinimumItemWidth { get; set; }

    private int Columns(double width) =>
        MinimumItemWidth > 0 && !double.IsInfinity(width) ? Math.Max(1, (int)((width + Spacing) / (MinimumItemWidth + Spacing))) : 0;

    protected override Size MeasureOverride(Size availableSize)
    {
        var width = availableSize.Width;
        var columns = Columns(width);
        if (columns > 0)
        {
            var itemWidth = (width - Spacing * (columns - 1)) / columns;
            double height = 0, row = 0;
            for (var i = 0; i < Children.Count; i++)
            {
                Children[i].Measure(new Size(itemWidth, double.PositiveInfinity));
                row = Math.Max(row, Children[i].DesiredSize.Height);
                if (i % columns == columns - 1 || i == Children.Count - 1)
                {
                    height += row + (height > 0 ? LineSpacing : 0);
                    row = 0;
                }
            }
            return new Size(width, height);
        }
        double x = 0, y = 0, line = 0, widest = 0;
        foreach (var child in Children)
        {
            child.Measure(new Size(width, double.PositiveInfinity));
            var size = child.DesiredSize;
            if (x > 0 && x + size.Width > width)
            {
                y += line + LineSpacing;
                x = 0;
                line = 0;
            }
            x += size.Width + Spacing;
            widest = Math.Max(widest, x - Spacing);
            line = Math.Max(line, size.Height);
        }
        return new Size(double.IsInfinity(width) ? widest : width, y + line);
    }

    protected override Size ArrangeOverride(Size finalSize)
    {
        var width = finalSize.Width;
        var columns = Columns(width);
        if (columns > 0)
        {
            var itemWidth = (width - Spacing * (columns - 1)) / columns;
            double top = 0;
            for (var start = 0; start < Children.Count; start += columns)
            {
                var end = Math.Min(Children.Count, start + columns);
                double row = 0;
                for (var i = start; i < end; i++) row = Math.Max(row, Children[i].DesiredSize.Height);
                for (var i = start; i < end; i++) Children[i].Arrange(new Rect((i - start) * (itemWidth + Spacing), top, itemWidth, Children[i].DesiredSize.Height));
                top += row + LineSpacing;
            }
            return finalSize;
        }
        double x = 0, y = 0, line = 0;
        foreach (var child in Children)
        {
            var size = child.DesiredSize;
            if (x > 0 && x + size.Width > width)
            {
                y += line + LineSpacing;
                x = 0;
                line = 0;
            }
            child.Arrange(new Rect(x, y, size.Width, size.Height));
            x += size.Width + Spacing;
            line = Math.Max(line, size.Height);
        }
        return finalSize;
    }
}
