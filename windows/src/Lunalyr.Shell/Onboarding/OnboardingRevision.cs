// Which welcome someone has been through, ported from the Mac's OnboardingRevision.swift (f896955; Lunalyr's own lines,
// blame-checked against a99fd65: none). The Mac keeps it in custom.onboarding.revision; Windows in settings.json's
// onboardingRevision (AppSettings.Onboarding.cs).

using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Onboarding;

/// <summary>
/// Which welcome someone has been through. When the welcome changes enough that everyone who updates should see it,
/// <see cref="Current"/> goes up by one, and the next launch after the update shows it once (as Settings › General's
/// Show welcome… does: finishing just closes). A fresh install has the first run instead, which records
/// <see cref="Current"/>.
/// <code>
/// OnboardingRevision.Decide(hasOnboarded: true, seen: 0)   // AfterUpdate
/// </code>
/// </summary>
public static class OnboardingRevision
{
    /// <summary>
    /// 3: the Mac's Test Build 203 welcome ("Stage": seven dark steps, the Sound step, Karaoke, the Guide link), the
    /// Mac's own number for it. Windows recorded nothing before (0), so everyone who used an earlier Windows build sees
    /// the new welcome once.
    /// </summary>
    public const int Current = 3;

    /// <summary>What a launch does about the welcome.</summary>
    public enum Decision
    {
        /// <summary>No welcome yet: the first run.</summary>
        FirstRun,

        /// <summary>Onboarded on an older revision: show it once, then remember.</summary>
        AfterUpdate,

        Nothing,
    }

    /// <param name="hasOnboarded">Read at launch, before the welcome runs.</param>
    /// <param name="seen">The revision last finished; 0 when none was recorded.</param>
    /// <param name="current">The welcome's revision now.</param>
    public static Decision Decide(bool hasOnboarded, int seen, int current = Current)
    {
        if (!hasOnboarded) return Decision.FirstRun;
        return seen < current ? Decision.AfterUpdate : Decision.Nothing;
    }

    /// <summary>The revision last finished in <paramref name="settings"/>; 0 when none was recorded.</summary>
    public static int Seen(AppSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        return settings.OnboardingRevision;
    }

    /// <summary>
    /// The welcome finished or closed: it isn't shown again until the next revision. Never lowers the revision (a newer
    /// one from a later build stays); unchanged settings come back as the same instance.
    /// </summary>
    public static AppSettings MarkSeen(AppSettings settings, int current = Current)
    {
        ArgumentNullException.ThrowIfNull(settings);
        return settings.OnboardingRevision < current ? settings with { OnboardingRevision = current } : settings;
    }
}
