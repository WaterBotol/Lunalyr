using Lunalyr.Install;
using Lunalyr.Shell.Flyout;
using Lunalyr.Shell.Onboarding;
using Lunalyr.Shell.Updates;

namespace Lunalyr.Shell.Tests;

/// <summary>
/// The tray panel's footer and update banner (the Mac's MenuBarFooter and MenuBarUpdateBanner), from plain update
/// states: no window, and no update check (nothing here touches the network).
/// </summary>
public sealed class TrayFooterTests
{
    private static readonly UpdateFeed Feed = new("Lunalyr", "2.4.0", "https://example.invalid/Lunalyr-2.4.0.exe", "00", 1);

    private static UpdateState State(UpdatePhase phase, UpdateFeed? feed = null) => new(phase, "", feed);

    [Fact]
    public void TheFooterIsTheMacsRowsInTheMacsOrder()
    {
        Assert.Equal(["Lunalyr Guide", "Settings…", "Check for Updates…", "Quit Lunalyr"], TrayFooter.Rows(State(UpdatePhase.Idle)));
        Assert.Equal("Every feature, explained: layouts, Karaoke, readings and help", TrayFooter.GuideHelp);
    }

    [Fact]
    public void ACopyWithNoUpdateServiceHidesCheckForUpdates()
    {
        Assert.Equal(["Lunalyr Guide", "Settings…", "Quit Lunalyr"], TrayFooter.Rows(State(UpdatePhase.Unconfigured)));
        Assert.False(TrayFooter.ShowsCheckRow(State(UpdatePhase.Unconfigured)));
        Assert.True(TrayFooter.ShowsCheckRow(State(UpdatePhase.Off)));
    }

    [Theory]
    [InlineData(UpdatePhase.Idle, true)]
    [InlineData(UpdatePhase.UpToDate, true)]
    [InlineData(UpdatePhase.Failed, true)]
    [InlineData(UpdatePhase.Available, true)]
    [InlineData(UpdatePhase.Ready, true)]
    [InlineData(UpdatePhase.Checking, false)]
    [InlineData(UpdatePhase.Downloading, false)]
    [InlineData(UpdatePhase.Off, false)]
    public void CheckForUpdatesIsGreyedWhileBusyOrOff(UpdatePhase phase, bool enabled) =>
        Assert.Equal(enabled, TrayFooter.CheckEnabled(State(phase)));

    // Ported from UpdateBadgeState.swift: headline(for:)
    [Fact]
    public void TheBannerHeadlineNamesTheVersion()
    {
        Assert.Equal("Lunalyr 2.4.0 is available", TrayUpdateBanner.Headline(" 2.4.0 "));
        Assert.Equal("A new version of Lunalyr is available", TrayUpdateBanner.Headline(null));
        Assert.Equal("A new version of Lunalyr is available", TrayUpdateBanner.Headline("  "));
        Assert.Equal("See what’s new, then install it when you’re ready.", TrayUpdateBanner.Message);
        Assert.Equal(("Update…", "Later"), (TrayUpdateBanner.Update, TrayUpdateBanner.Later));
    }

    [Fact]
    public void TheBannerShowsOnlyWhileAnUpdateWaitsAndUntilLater()
    {
        Assert.False(TrayUpdateBanner.Shows(State(UpdatePhase.Idle), null));
        Assert.False(TrayUpdateBanner.Shows(State(UpdatePhase.UpToDate), null));
        Assert.False(TrayUpdateBanner.Shows(State(UpdatePhase.Unconfigured), null));
        Assert.True(TrayUpdateBanner.Shows(State(UpdatePhase.Available, Feed), null));
        Assert.True(TrayUpdateBanner.Shows(State(UpdatePhase.Ready, Feed), null));
        Assert.False(TrayUpdateBanner.Shows(State(UpdatePhase.Available, Feed), "2.4.0"));
        Assert.True(TrayUpdateBanner.Shows(State(UpdatePhase.Available, Feed), "2.3.0"));
    }

    [Fact]
    public void TheWelcomePointsAtTheTrayPanel() =>
        Assert.Equal("Opens the guide beside the welcome. It’s in the tray panel any time.", OnboardingCopy.GuideHint);
}
