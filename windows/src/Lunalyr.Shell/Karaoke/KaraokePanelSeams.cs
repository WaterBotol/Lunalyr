// What the tray panel's karaoke rows ask of the parts that own them (Mac Test Builds 180–191, MenuBarKaraoke.swift): the
// Microphones row (the Mac's KaraokeMicMenu, from scoring's device list) and the Full screen row (the Mac's
// KaraokeScreen). The tray draws the rows; these give their values and carry out a choice. Implemented by the scoring and
// full-screen parts and handed to the tray through AppHost (AppHost.Karaoke.cs); absent, the rows aren't shown.

namespace Lunalyr.Shell.Karaoke;

/// <summary>What a karaoke submenu item is.</summary>
public enum KaraokeMenuItemKind
{
    Item,
    Separator,
    /// <summary>Greyed-out text, as the Mac's menu headers and footnotes.</summary>
    Header,
}

/// <summary>One item of a karaoke submenu (the Mac's <c>MenuPanelMenuItem</c>).</summary>
/// <param name="Badge">A tag at the item's trailing edge (the Microphones menu's "Mic 2"), or null.</param>
/// <param name="Greyed">Shown greyed though it can be chosen (a picked microphone that isn't connected).</param>
public sealed record KaraokeMenuItem(string Id, string Title, bool Checked = false, bool Enabled = true, string? Help = null,
    KaraokeMenuItemKind Kind = KaraokeMenuItemKind.Item, string? Badge = null, bool Greyed = false)
{
    public static KaraokeMenuItem Separator(string id) => new(id, "", Kind: KaraokeMenuItemKind.Separator);

    public static KaraokeMenuItem Header(string title, string id) => new(id, title, Enabled: false, Kind: KaraokeMenuItemKind.Header);
}

/// <summary>The panel's Microphones row (shown while Scoring or Hear mics is on).</summary>
public interface IKaraokeMicrophones
{
    /// <summary>The row's value: "None", the one pick's name, or "N Mics".</summary>
    string Value { get; }

    /// <summary>The menu, read as it opens (it lists the devices then).</summary>
    IReadOnlyList<KaraokeMenuItem> MenuItems();

    /// <summary>An item of <see cref="MenuItems"/> was chosen.</summary>
    void Choose(string id);

    /// <summary>Scoring's status under the row while Scoring is on ("Pick a microphone to score…"), or null.</summary>
    string? ScoringCaption { get; }

    /// <summary>The value or caption changed. Any thread.</summary>
    event EventHandler? Changed;
}

/// <summary>One display Karaoke can cover.</summary>
public readonly record struct KaraokeDisplay(string Id, string Name);

/// <summary>The panel's Full screen row (the Mac's <c>KaraokeScreen</c>).</summary>
public interface IKaraokeFullScreen
{
    /// <summary>The connected displays, read as the menu opens.</summary>
    IReadOnlyList<KaraokeDisplay> Displays();

    /// <summary>The display covered now, or null (the row says Off).</summary>
    KaraokeDisplay? Raised { get; }

    /// <summary>Covers <paramref name="displayId"/>, or none (Off, remembered as on purpose).</summary>
    void Choose(string? displayId);

    /// <summary>What is covered changed. Any thread.</summary>
    event EventHandler? Changed;
}
