using System.Text.Json;
using Lunalyr.Core.Logging;
using Lunalyr.Shell.Onboarding;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Tests.Fakes;

namespace Lunalyr.Shell.Tests.Onboarding;

/// <summary>
/// The welcome shows once after an update that changed it, and never twice (the Mac's OnboardingRevisionTests.swift, same
/// inputs and expected values). Settings are a temp folder's store.
/// </summary>
public sealed class OnboardingRevisionTests
{
    // Ported from OnboardingRevisionTests.swift: testAFreshInstallHasTheFirstRun
    [Fact]
    public void AFreshInstallHasTheFirstRun()
    {
        Assert.Equal(OnboardingRevision.Decision.FirstRun, OnboardingRevision.Decide(hasOnboarded: false, seen: 0));
        Assert.Equal(OnboardingRevision.Decision.FirstRun, OnboardingRevision.Decide(hasOnboarded: false, seen: OnboardingRevision.Current));
    }

    // Ported from OnboardingRevisionTests.swift: testAnUpdateFromBeforeTheRevisionShowsItOnce
    [Fact]
    public void AnUpdateFromBeforeTheRevisionShowsItOnce()
    {
        // Windows' builds before this one recorded nothing.
        Assert.Equal(OnboardingRevision.Decision.AfterUpdate, OnboardingRevision.Decide(hasOnboarded: true, seen: 0));
        Assert.Equal(OnboardingRevision.Decision.AfterUpdate, OnboardingRevision.Decide(hasOnboarded: true, seen: 1, current: 2));
        Assert.Equal(OnboardingRevision.Decision.Nothing, OnboardingRevision.Decide(hasOnboarded: true, seen: 2, current: 2));
        // A newer revision from a later build, then a downgrade: nothing.
        Assert.Equal(OnboardingRevision.Decision.Nothing, OnboardingRevision.Decide(hasOnboarded: true, seen: 3, current: 2));
    }

    // Ported from OnboardingRevisionTests.swift: testMarkingSeenRemembersTheRevisionAndNeverLowersIt
    [Fact]
    public async Task MarkingSeenRemembersTheRevisionAndNeverLowersIt()
    {
        using var temp = new TempFolder();
        await using (var store = AppSettingsStore.Open(temp.Path, Logger.Null))
        {
            Assert.Equal(0, OnboardingRevision.Seen(store.Current));
            store.Update(s => OnboardingRevision.MarkSeen(s, current: 2));
            Assert.Equal(2, OnboardingRevision.Seen(store.Current));
            Assert.Equal(OnboardingRevision.Decision.Nothing,
                OnboardingRevision.Decide(hasOnboarded: true, seen: OnboardingRevision.Seen(store.Current), current: 2));
            store.Update(s => OnboardingRevision.MarkSeen(s, current: 1));
            Assert.Equal(2, OnboardingRevision.Seen(store.Current));
            Assert.True(await store.FlushAsync());
        }
        // Saved under its own key, and read back.
        var json = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(temp.Path, "settings.json"), TestContext.Current.CancellationToken));
        Assert.Equal(2, json.RootElement.GetProperty("onboardingRevision").GetInt32());
        await using var again = AppSettingsStore.Open(temp.Path, Logger.Null);
        Assert.Equal(2, OnboardingRevision.Seen(again.Current));
        var marked = new AppSettings { OnboardingRevision = 5 };
        Assert.Same(marked, OnboardingRevision.MarkSeen(marked)); // nothing to change: the same settings
    }

    // Ported from OnboardingRevisionTests.swift: testTheFirstRunRecordsTheRevision
    // (Windows' completeFirstRun is OnboardingGate.Complete.)
    [Fact]
    public async Task TheFirstRunRecordsTheRevision()
    {
        using var temp = new TempFolder();
        await using var store = AppSettingsStore.Open(temp.Path, Logger.Null);
        OnboardingGate.Complete(OnboardingEnding.Done, store, () => { });
        Assert.Equal(OnboardingRevision.Current, OnboardingRevision.Seen(store.Current));
        Assert.True(store.Current.OnboardingDone);
    }

    // Not ported: testOnboardingAfterAnUpdateHoldsBackTheWhatsNewNote (Windows has no What's new).

    // ---- Windows' own: the gate ----

    [Fact]
    public void AnExistingUserWhoSawNoRevisionSeesTheNewWelcomeOnce()
    {
        var none = ShellOptions.Parse([]);
        // A settings.json from an earlier Windows build (no onboardingRevision), whether or not its welcome was seen.
        Assert.Equal(OnboardingRevision.Decision.AfterUpdate, OnboardingGate.Decide(firstRun: false, new AppSettings(), none).Decision);
        Assert.Equal(OnboardingRevision.Decision.AfterUpdate,
            OnboardingGate.Decide(firstRun: false, new AppSettings { OnboardingDone = true }, none).Decision);
        // Seen once, never again.
        var seen = OnboardingGate.Completed(new AppSettings());
        Assert.Equal(OnboardingRevision.Current, seen.OnboardingRevision);
        Assert.Equal(OnboardingRevision.Decision.Nothing, OnboardingGate.Decide(firstRun: false, seen, none).Decision);
        // A first run's welcome finished counts too (the store found no file at launch, then the welcome recorded it).
        Assert.Equal(OnboardingRevision.Decision.Nothing, OnboardingGate.Decide(firstRun: true, seen, none).Decision);
        // Checks and starts at sign-in hold it back for a later launch.
        foreach (var args in new[] { new[] { "--demo" }, ["--login"], ["--seconds", "20"], ["--settings"] })
        {
            var (decision, reason) = OnboardingGate.Decide(firstRun: false, new AppSettings(), ShellOptions.Parse(args));
            Assert.Equal(OnboardingRevision.Decision.Nothing, decision);
            Assert.False(string.IsNullOrEmpty(reason));
        }
        // The installer's relaunch after an update shows it.
        Assert.Equal(OnboardingRevision.Decision.AfterUpdate,
            OnboardingGate.Decide(firstRun: false, new AppSettings(), ShellOptions.Parse(["--updated", "2.3.0"])).Decision);
    }

    [Fact]
    public void CompletingNeverLowersTheRevisionAndKeepsUnchangedSettings()
    {
        var later = new AppSettings { OnboardingDone = true, OnboardingRevision = OnboardingRevision.Current + 1 };
        Assert.Same(later, OnboardingGate.Completed(later));
        var done = OnboardingGate.Completed(new AppSettings());
        Assert.Same(done, OnboardingGate.Completed(done));
    }
}
