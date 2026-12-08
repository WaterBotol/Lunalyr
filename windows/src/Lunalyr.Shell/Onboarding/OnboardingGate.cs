using Lunalyr.Platform.Settings;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Onboarding;

/// <summary>
/// When the welcome shows by itself: on a true first run, and once after an update that changed it (the Mac's
/// <see cref="OnboardingRevision"/>, f896955). A first run is a launch that found no settings file (and no backup) in its
/// data folder and no record of a welcome seen; a damaged file counts as an existing user. Someone who has used Lunalyr
/// before (a <c>settings.json</c> was there, or <c>onboardingDone</c>) sees the welcome again once while the revision they
/// last finished is below <see cref="OnboardingRevision.Current"/>, as Show welcome… shows it (finishing just closes).
/// Never for the demo, a check (a capture flag, <c>--seconds</c>, <c>--stats</c>), a launch that asked for another window,
/// or a start at sign-in. Settings › General shows it again on request.
/// </summary>
public static class OnboardingGate
{
    /// <summary>
    /// A first run: the store found neither <c>settings.json</c> nor its backup, and nothing went wrong reading them (a
    /// file that couldn't be read is an existing user's).
    /// </summary>
    public static bool IsFirstRun(SettingsLoadReport report)
    {
        ArgumentNullException.ThrowIfNull(report);
        return report.Source == SettingsSource.Defaults && !report.HasProblems;
    }

    /// <summary>
    /// Whether the welcome shows by itself at this launch, as a first run or after an update, and why (for the log).
    /// </summary>
    /// <param name="firstRun">The store found no settings (<see cref="IsFirstRun"/>).</param>
    public static (OnboardingRevision.Decision Decision, string Reason) Decide(bool firstRun, AppSettings settings, ShellOptions options)
    {
        ArgumentNullException.ThrowIfNull(settings);
        ArgumentNullException.ThrowIfNull(options);
        // The Mac's hasOnboarded: an existing user is one, whether or not their file says so (Windows' test builds kept no
        // record before the welcome existed).
        var hasOnboarded = settings.OnboardingDone || !firstRun;
        var decision = OnboardingRevision.Decide(hasOnboarded, OnboardingRevision.Seen(settings));
        if (decision == OnboardingRevision.Decision.Nothing)
            return (decision, $"revision {OnboardingRevision.Seen(settings)} has been seen");
        if (Held(options) is { } held) return (OnboardingRevision.Decision.Nothing, held);
        return (decision, decision == OnboardingRevision.Decision.FirstRun
            ? "first run"
            : $"the welcome changed since revision {OnboardingRevision.Seen(settings)} (now {OnboardingRevision.Current})");
    }

    /// <summary>Why this launch never shows the welcome by itself, or null when it may.</summary>
    private static string? Held(ShellOptions options)
    {
        if (options.Demo) return "--demo";
        if (options.OnboardingCapturePath is not null) return "--onboarding-capture opens its own";
        if (options.FloatingCapturePath is not null || options.TickerCapturePath is not null || options.HudCapturePath is not null
            || options.SettingsLoaderCapturePath is not null || options.SettingsCapturePath is not null
            || options.FlyoutCapturePath is not null)
            return "a capture flag";
        if (options.StatsPath is not null) return "--stats";
        if (options.QuitAfterSeconds is not null) return "--seconds (a check)";
        if (options.OpenSettings) return options.SettingsPage is null ? "--settings" : "--settings-page";
        if (options.OpenLyricCard) return "--lyric-card";
        if (options.OpenYouTubeSearch) return "--youtube-search";
        if (options.Login) return "--login (started at sign-in, quietly)";
        return null;
    }

    /// <summary>
    /// The settings once the welcome is over, however it ended (Done, Open Settings, closed early, or a first run still open
    /// when Lunalyr quit): it never shows by itself again until the next revision (<see cref="OnboardingRevision.MarkSeen"/>).
    /// Unchanged settings come back as the same instance.
    /// </summary>
    public static AppSettings Completed(AppSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        var done = settings.OnboardingDone ? settings : settings with { OnboardingDone = true };
        return OnboardingRevision.MarkSeen(done);
    }

    /// <summary>Only Open Settings opens Settings.</summary>
    public static bool OpensSettings(OnboardingEnding ending) => ending == OnboardingEnding.OpenSettings;

    /// <summary>
    /// The welcome's last word, however it ended (the Mac's <c>completeFirstRun</c>): it counts as seen, saved at once,
    /// and Open Settings opens Settings. Windows follows the players from launch with no prompt, so there is nothing to
    /// start here.
    /// </summary>
    public static void Complete(OnboardingEnding ending, SettingsStore<AppSettings> settings, Action openSettings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        ArgumentNullException.ThrowIfNull(openSettings);
        settings.Update(Completed);
        if (OpensSettings(ending)) openSettings();
    }
}

/// <summary>
/// Opening the welcome or Settings while the welcome may be up (the Mac's <c>LunalyrNavigation.openOnboarding</c> and its
/// Settings window deferring to onboarding): a welcome already showing comes forward instead of a second one, and
/// Settings asked for from the tray or a second launch brings the welcome forward while it is up.
/// </summary>
public sealed class OnboardingNavigation(Action presentSettings, Action presentOnboarding, Func<bool> onboardingIsVisible,
                                         Action bringOnboardingForward)
{
    /// <summary>Settings › General's Show Welcome….</summary>
    public void OpenOnboarding()
    {
        if (onboardingIsVisible()) bringOnboardingForward();
        else presentOnboarding();
    }

    /// <summary>The tray's Open settings, or a second launch.</summary>
    public void OpenSettings()
    {
        if (onboardingIsVisible()) bringOnboardingForward();
        else presentSettings();
    }
}
