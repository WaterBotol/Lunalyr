using System.Runtime.CompilerServices;
using Lunalyr.Shell.Settings;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;

namespace Lunalyr.App.Settings;

/// <summary>
/// Every section stays open and shows the settings most people change; the rest of a section sit in one closed "More
/// options" expander at its end, as on the Mac (MoreOptions.swift: "Fewer options" while open; it opens closed each time
/// the page is built). Pages mark those rows with <see cref="Advanced{T}"/> as they are built; once a page is built, each
/// top-level section heading (<see cref="SettingsKit.Section"/>), its rows up to the next heading and that expander are
/// gathered into one panel, which hides while its heading is hidden or none of its rows shows. (Windows' reorganisation
/// of 15 Nov 2026 named these expanders "Advanced …"; they follow the Mac's name since Dec 2026.)
/// </summary>
internal static class SettingsGroups
{
    private static readonly ConditionalWeakTable<UIElement, object> Marked = new();
    private static readonly object Mark = new();

    /// <summary>Puts <paramref name="row"/> in its section's Advanced expander.</summary>
    public static T Advanced<T>(T row) where T : UIElement
    {
        Marked.AddOrUpdate(row, Mark);
        return row;
    }

    /// <summary>Puts every row added to <paramref name="panel"/> since <paramref name="start"/> in the Advanced expander.</summary>
    public static void AdvancedFrom(Panel panel, int start)
    {
        for (var i = start; i < panel.Children.Count; i++) Advanced(panel.Children[i]);
    }

    public static bool IsAdvanced(UIElement row) => Marked.TryGetValue(row, out _);

    public static UIElement Fold(UIElement built)
    {
        if (built is not StackPanel page || !Equals(page.Tag, SettingsKit.PageRoot)) return built;
        FoldPanel(page, depth: 0);
        return built;
    }

    /// <summary>
    /// Gathers <paramref name="panel"/>'s sections, and those of the panels inside it that are shown for one choice (the
    /// Wallpaper page's per-type sections, the floating lyrics), a couple of levels down.
    /// </summary>
    private static void FoldPanel(StackPanel panel, int depth)
    {
        if (depth < 3)
            foreach (var nested in panel.Children.OfType<StackPanel>().ToList())
                if (!IsAdvanced(nested)) FoldPanel(nested, depth + 1);
        var children = panel.Children.ToList();
        if (!children.Any(IsHeading) && !children.Any(IsAdvanced)) return;
        panel.Children.Clear();
        var loose = new Section(null);
        Section current = loose;
        var sections = new List<Section>();
        foreach (var child in children)
        {
            if (child is TextBlock { Tag: var tag } column && ReferenceEquals(tag, SettingsKit.ColumnTag))
            {
                // A column title stands between sections, belonging to none.
                current = new Section(null) { Column = column };
                sections.Add(current);
                continue;
            }
            if (child is TextBlock heading && IsHeading(heading))
            {
                current = new Section(heading);
                sections.Add(current);
                continue;
            }
            (IsAdvanced(child) ? current.Extra : current.Rows).Add(child);
        }
        // What comes before the first heading (the preview, Show lyrics, the wallpaper type) stays loose and open.
        foreach (var row in loose.Rows) panel.Children.Add(row);
        if (loose.Extra.Count > 0) panel.Children.Add(Extras(loose.Extra));
        foreach (var section in sections)
            if (section.Column is { } column) panel.Children.Add(column);
            else panel.Children.Add(Gather(section));
    }

    private sealed class Section(TextBlock? heading)
    {
        public TextBlock? Heading { get; } = heading;
        public TextBlock? Column { get; init; }
        public List<UIElement> Rows { get; } = [];
        public List<UIElement> Extra { get; } = [];
    }

    private static bool IsHeading(UIElement element) =>
        element is TextBlock text && AutomationProperties.GetHeadingLevel(text) == AutomationHeadingLevel.Level2;

    /// <summary>One section, made once its rows are in it, following its heading's and rows' visibility from then on.</summary>
    private static StackPanel Gather(Section section)
    {
        var heading = section.Heading!;
        var panel = new StackPanel { Spacing = 4, HorizontalAlignment = HorizontalAlignment.Stretch };
        // A section that is all More options (the Mac's Advanced timing) keeps its heading over the expander.
        panel.Children.Add(heading);
        foreach (var row in section.Rows) panel.Children.Add(row);
        var extras = section.Extra.Count > 0 ? Extras(section.Extra, heading) : null;
        if (extras is not null) panel.Children.Add(extras);
        void Follow()
        {
            var anyRow = section.Rows.Any(Shown) || (extras?.Visibility == Visibility.Visible);
            panel.Visibility = heading.Visibility == Visibility.Visible && anyRow ? Visibility.Visible : Visibility.Collapsed;
        }
        // The heading and the rows keep their own ShowWhen bindings; the section follows them.
        heading.RegisterPropertyChangedCallback(UIElement.VisibilityProperty, (_, _) => Follow());
        foreach (var row in section.Rows) row.RegisterPropertyChangedCallback(UIElement.VisibilityProperty, (_, _) => Follow());
        extras?.RegisterPropertyChangedCallback(UIElement.VisibilityProperty, (_, _) => Follow());
        Follow();
        return panel;
    }

    /// <summary>The Mac's More options title, and its title while open.</summary>
    public const string MoreOptions = "More options";
    public const string FewerOptions = "Fewer options";

    /// <summary>Marks a More options expander, so Find a setting lists the rows in it, not the expander itself.</summary>
    public static readonly object MoreOptionsTag = new();

    private sealed class Titled(Func<string?> title)
    {
        public Func<string?> Title { get; } = title;
        public Action? Apply { get; set; }
    }

    private static readonly ConditionalWeakTable<TextBlock, Titled> Titles = new();

    /// <summary>
    /// Names the More options of the section under <paramref name="heading"/> for what it holds, in place of "More
    /// options" and "Fewer options" (the Mac's <c>MoreOptions(label)</c>: Word entrances' "Layout fine-tuning"); a null
    /// title means the plain names. Followed as the settings change.
    /// </summary>
    public static void TitleMoreOptions(TextBlock heading, SettingsContext ctx, Func<AppSettings, string?> title)
    {
        var titled = new Titled(() => title(ctx.Current));
        Titles.AddOrUpdate(heading, titled);
        ctx.OnRefresh(_ => titled.Apply?.Invoke());
    }

    /// <summary>A section's More options expander: closed, hidden while none of its rows shows.</summary>
    private static Expander Extras(List<UIElement> rows, TextBlock? heading = null)
    {
        var content = new StackPanel { Spacing = 4, HorizontalAlignment = HorizontalAlignment.Stretch };
        foreach (var row in rows) content.Children.Add(row);
        var expander = SettingsKit.Expander(MoreOptions, null, null, content, expanded: false);
        expander.Tag = MoreOptionsTag;
        var header = (Card)expander.Header;
        Titled? titled = heading is not null && Titles.TryGetValue(heading, out var found) ? found : null;
        void Name()
        {
            var label = titled?.Title();
            header.Title = label ?? (expander.IsExpanded ? FewerOptions : MoreOptions);
            AutomationProperties.SetName(expander, label ?? MoreOptions);
        }
        if (titled is not null) titled.Apply = Name;
        expander.Expanding += (_, _) => { header.Title = titled?.Title() ?? FewerOptions; };
        expander.Collapsed += (_, _) => Name();
        Name();
        void Follow()
        {
            var shown = rows.Where(Shown).Sum(Settings);
            expander.Visibility = rows.Any(Shown) ? Visibility.Visible : Visibility.Collapsed;
            AutomationProperties.SetHelpText(expander, shown == 1 ? "1 more setting" : $"{shown} more settings");
        }
        foreach (var row in rows) row.RegisterPropertyChangedCallback(UIElement.VisibilityProperty, (_, _) => Follow());
        Follow();
        return expander;
    }

    private static bool Shown(UIElement row) => row.Visibility == Visibility.Visible;

    /// <summary>How many settings a row holds: one for a card, an expander or a list in a card; a panel of rows (Discord's
    /// options) counts its own; a caption or a notice none.</summary>
    private static int Settings(UIElement row) => row switch
    {
        Card or Expander or Border or Grid => 1,
        StackPanel { Tag: var tag } when ReferenceEquals(tag, SettingsKit.BareTag) => 1,
        StackPanel { Orientation: Orientation.Vertical } panel => panel.Children.Where(Shown).Sum(Settings),
        StackPanel => 1,
        _ => 0,
    };
}
