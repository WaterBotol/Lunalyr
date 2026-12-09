// The tray panel's footer rows and update banner, ported from the Mac's MenuBarFooter.swift and
// MenuBarUpdateBanner.swift (Lunalyr's own lines; blame-checked against a99fd65, none from it). Windows differences:
// no keyboard shortcut for the guide, and no "shortcuts" in its help (the Windows guide has no shortcuts page).

using Lunalyr.Shell.Updates;

namespace Lunalyr.Shell.Flyout;

/// <summary>The footer, in the Mac's order: Lunalyr Guide, Settings…, Check for Updates…, Quit Lunalyr.</summary>
public static class TrayFooter
{
    public const string Guide = "Lunalyr Guide";
    public const string GuideHelp = "Every feature, explained: layouts, Karaoke, readings and help";
    public const string Settings = "Settings…";
    public const string CheckForUpdates = "Check for Updates…";
    public const string CheckDisabledHelp = "Available once the update service has started";
    public const string Quit = "Quit Lunalyr";

    /// <summary>The rows top to bottom; Check for Updates… only in a copy with an update service.</summary>
    public static IReadOnlyList<string> Rows(UpdateState updates) => ShowsCheckRow(updates)
        ? [Guide, Settings, CheckForUpdates, Quit]
        : [Guide, Settings, Quit];

    /// <summary>A copy with no update service built in has nothing to check, so the row is hidden.</summary>
    public static bool ShowsCheckRow(UpdateState updates) => updates.Phase != UpdatePhase.Unconfigured;

    /// <summary>Greyed while a check or download is running, or checks are off for this run.</summary>
    public static bool CheckEnabled(UpdateState updates) =>
        updates.Phase is not (UpdatePhase.Unconfigured or UpdatePhase.Checking or UpdatePhase.Downloading or UpdatePhase.Off);
}

/// <summary>
/// The top of the panel while an update is waiting: "Lunalyr 2.1.0 is available", with Update… and Later. Later hides
/// it for that version for the rest of the run; Settings › General keeps saying it.
/// </summary>
public static class TrayUpdateBanner
{
    public const string Message = "See what’s new, then install it when you’re ready.";
    public const string Update = "Update…";
    public const string UpdateHelp = "See what’s new and install the update";
    public const string Later = "Later";
    public const string LaterHelp = "Hide this until tomorrow’s check. Settings › General still shows the update.";

    public static string Headline(string? version)
    {
        var trimmed = version?.Trim() ?? "";
        return trimmed.Length == 0 ? "A new version of Lunalyr is available" : $"Lunalyr {trimmed} is available";
    }

    /// <summary>Shown when a newer version was found or downloaded, unless Later was clicked for that version.</summary>
    public static bool Shows(UpdateState updates, string? dismissedVersion) =>
        updates.Phase is UpdatePhase.Available or UpdatePhase.Downloading or UpdatePhase.Ready
        && updates.NewVersion != dismissedVersion;
}
