namespace Lunalyr.Shell.Settings;

/// <summary>What a Settings row is, as the Mac's pages draw it.</summary>
public enum SettingsRowKind
{
    /// <summary>A switch (the Mac's toggles and checkboxes).</summary>
    Toggle,
    Slider,
    /// <summary>A menu: the Mac's pop-ups and segmented choices (WinUI has no segmented control without the Community Toolkit).</summary>
    Menu,
    /// <summary>A grid of choices (wallpaper types, layouts, typefaces, the floating lyrics' place).</summary>
    Tiles,
    /// <summary>A button.</summary>
    Action,
    /// <summary>Text entry.</summary>
    Field,
    List,
    Colour,
    /// <summary>A read-only row.</summary>
    Info,
    /// <summary>A caption on its own; its label is its text.</summary>
    Note,
}

/// <summary>
/// One row of a Settings page: the page (its title), the section it sits in as titled ("-" above the first one), its
/// label, its kind, the caption under it (<see cref="Dynamic"/> when it changes with the state; null for none), whether
/// it is under the section's More options, and an action's button title when the label is something else. The pages
/// build their rows from these (SettingsKit.Row and Note), and SettingsRowsTests compares them with the Mac's.
/// </summary>
public sealed record SettingsRow(string Id, string Page, string Section, string Label, SettingsRowKind Kind,
                                 string? Caption = null, bool More = false, string? Button = null)
{
    /// <summary>A caption the page sets as the state changes.</summary>
    public const string Dynamic = "*";

    /// <summary>The caption to show when the row is built: none for a dynamic one, which the page fills in.</summary>
    public string? FixedCaption => Caption == Dynamic ? null : Caption;
}
