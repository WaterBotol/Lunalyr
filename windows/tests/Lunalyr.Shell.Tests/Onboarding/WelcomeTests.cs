using System.Text.Json;
using Lunalyr.Core.Logging;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Platform.Settings;
using Lunalyr.Platform.Windows.Tests.NowPlaying;
using Lunalyr.Shell.Onboarding;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Tests.Fakes;
using Lunalyr.Tests.Shared;

namespace Lunalyr.Shell.Tests.Onboarding;

/// <summary>
/// The first-run welcome (Shell/Onboarding): what it promises, the order of its steps, how it ends, and when it shows by
/// itself. The Mac's WelcomeTests where they apply on Windows (same inputs and outputs), then Windows' own.
/// </summary>
public sealed class WelcomeTests
{
    // Ported from WelcomeTests.swift: testTheWelcomeExplainsThePromptAndTheWayBack
    // (Windows asks nothing about players, so the note says so instead of naming macOS's prompt; the tray's way back is
    // the ^ overflow and opening Lunalyr again, as the Mac's is the notch and Applications. The Mac's player statuses,
    // asksOnContinue and shortcut keys have no Windows counterpart; its AirPlay line names Player › Automatic, Windows'
    // names Settings › General's Receive AirPlay, which is off by default.)
    [Fact]
    public void TheWelcomeExplainsThePromptAndTheWayBack()
    {
        var note = OnboardingCopy.MusicNote + " " + OnboardingCopy.MusicPromise;
        Assert.Contains("Windows asks you nothing", note);
        Assert.Contains("only reads the song and its position", note);
        foreach (var player in new[] { "Spotify", "Apple Music", "YouTube Music", "SoundCloud" }) Assert.Contains(player, note);
        Assert.Contains("controls playback only when you use its buttons", note);
        Assert.Contains("^", OnboardingCopy.TrayNote);
        Assert.Contains("open Lunalyr again to bring back Settings", OnboardingCopy.TrayNote);
        // What lyric services receive, as the Mac's About › Privacy says.
        Assert.Contains("title, artist, album and length", OnboardingCopy.Sources);
        Assert.Contains("Lyrics are never sent anywhere to be translated", OnboardingCopy.Translations);
        // The owner removed global shortcuts and the desktop player's search (14 Nov 2026): the welcome offers neither.
        Assert.Equal("Nudge them from the tray panel. Each song keeps its timing.", OnboardingCopy.Timing);
        foreach (var text in new[] { OnboardingCopy.Timing, OnboardingCopy.Player, OnboardingCopy.DoneFirstRun, OnboardingCopy.Floating, OnboardingCopy.Cards })
        {
            Assert.DoesNotContain("shortcut", text, StringComparison.OrdinalIgnoreCase);
            Assert.DoesNotContain("search", text, StringComparison.OrdinalIgnoreCase);
        }
        Assert.StartsWith("Open Settings", OnboardingCopy.DoneFirstRun);
        Assert.Contains("Receive AirPlay", OnboardingCopy.AirPlay);
    }

    // Ported from WelcomeTests.swift: testStepsRunInOrderWithNoWayBackFromTheFirst
    [Fact]
    public void StepsRunInOrderWithNoWayBackFromTheFirst()
    {
        var flow = new OnboardingFlow(firstRun: true);
        Assert.Equal(OnboardingStep.Welcome, flow.Step);
        Assert.False(flow.CanGoBack); // Back is absent on the first step
        flow.Back();
        Assert.Equal(OnboardingStep.Welcome, flow.Step);
        var visited = new List<OnboardingStep> { flow.Step };
        while (!flow.IsLastStep)
        {
            flow.Advance();
            visited.Add(flow.Step);
        }
        Assert.Equal(OnboardingSteps.All, visited);
        Assert.Equal([OnboardingStep.Welcome, OnboardingStep.Music, OnboardingStep.Sound, OnboardingStep.Look, OnboardingStep.Lyrics,
                      OnboardingStep.Karaoke, OnboardingStep.Extras], visited);
        // The Mac's "Extras & menu bar" is Windows' tray.
        Assert.Equal(["Welcome", "Your music", "Sound & microphone", "Look", "Lyrics", "Karaoke", "Extras & tray"],
                     visited.Select(s => s.Title()));
        flow.Advance();
        Assert.Equal(OnboardingStep.Extras, flow.Step); // Continue stops at the end
        flow.Back();
        Assert.Equal(OnboardingStep.Karaoke, flow.Step);
        Assert.True(flow.CanGoBack);
        Assert.Equal("Step 2 of 7", OnboardingStep.Music.Position());
        Assert.Equal("Step 7 of 7", OnboardingStep.Extras.Position());
    }

    // Ported from WelcomeTests.swift: testFinishingTheFirstRunCountsAndOnlyOpenSettingsOpensSettings
    // (Windows follows the players from launch with no prompt, so the Mac's "following the players, without asking"
    // checks have nothing to check here.)
    [Fact]
    public async Task FinishingTheFirstRunCountsAndOnlyOpenSettingsOpensSettings()
    {
        foreach (var (ending, opensSettings) in new[] { (OnboardingEnding.OpenSettings, true), (OnboardingEnding.Done, false), (OnboardingEnding.Closed, false) })
        {
            using var temp = new TempFolder();
            var navigated = new List<string>();
            await using (var store = AppSettingsStore.Open(temp.Path, Logger.Null))
            {
                Assert.False(store.Current.OnboardingDone);
                OnboardingGate.Complete(ending, store, () => navigated.Add("settings"));
                Assert.True(store.Current.OnboardingDone, ending.ToString());
                Assert.True(await store.FlushAsync());
            }
            var json = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(temp.Path, "settings.json"), TestContext.Current.CancellationToken));
            Assert.True(json.RootElement.GetProperty("onboardingDone").GetBoolean()); // saved under its own key
            Assert.Equal(opensSettings ? ["settings"] : [], navigated);
        }
    }

    // Ported from WelcomeTests.swift: testFinishingSaysHowItEndedAndShownAgainItJustCloses
    [Fact]
    public void FinishingSaysHowItEndedAndShownAgainItJustCloses()
    {
        var endings = new List<OnboardingEnding>();
        var firstRun = new OnboardingFlow(firstRun: true, OnboardingStep.Extras, endings.Add);
        firstRun.Finish(OnboardingEnding.OpenSettings);
        firstRun.Finish(OnboardingEnding.Done);
        var again = new OnboardingFlow(firstRun: false, OnboardingStep.Extras, endings.Add);
        again.Finish(OnboardingEnding.OpenSettings);
        again.Finish(OnboardingEnding.Done);
        Assert.Equal([OnboardingEnding.OpenSettings, OnboardingEnding.Done, OnboardingEnding.Done, OnboardingEnding.Done], endings);
    }

    // Ported from WelcomeTests.swift: testTheWindowIsAFixedSizeWithASeeThroughTitleBarAndClosesWithCommandW
    // (only its title and size: the NSWindow's style mask and ⌘W have no counterpart in a test without a window. The
    // Windows window is fixed-size with only a close button, closed by Esc or Alt+F4: checked in the captures.)
    [Fact]
    public void TheWindowIsAFixedSizeWithASeeThroughTitleBarAndClosesWithCommandW()
    {
        Assert.Equal("Welcome to Lunalyr", OnboardingCopy.WindowTitle); // Narrator and Alt+Tab name it
        Assert.Equal((640.0, 540.0), (OnboardingCopy.WindowWidth, OnboardingCopy.WindowHeight)); // title bar included: it is drawn over the step
        // Fits a 1366 × 768 display at 100% (minus the taskbar) with room to spare, as the Mac's fits a 13-inch Air.
        Assert.True(OnboardingCopy.WindowHeight < 768 - 48 - 66);
        Assert.True(OnboardingCopy.WindowWidth < 1366 / 1.5);
    }

    // Ported from DesignSystemTests.swift: testNavigationRecordsRequestsAndDefersToOnboarding
    // (the Mac's settings request and System Settings links aren't part of it on Windows; the Mac's Settings window
    // deferring to onboarding is the last line.)
    [Fact]
    public void NavigationRecordsRequestsAndDefersToOnboarding()
    {
        var events = new List<string>();
        var onboardingUp = false;
        var navigation = new OnboardingNavigation(() => events.Add("settings"), () => events.Add("onboarding"),
            () => onboardingUp, () => events.Add("forward"));
        navigation.OpenSettings();
        navigation.OpenOnboarding();
        onboardingUp = true;
        navigation.OpenOnboarding();
        navigation.OpenSettings();
        Assert.Equal(["settings", "onboarding", "forward", "forward"], events);
    }

    // Ported from LocalPlayerReviewTests.swift: testAccessRowsAndOnboardingNameOnlyWhatIsThere (its list line; the rest
    // names Mac players by what is installed, which Windows doesn't look at)
    [Fact]
    public void AccessRowsAndOnboardingNameOnlyWhatIsThere()
    {
        Assert.Equal("A, B and C", OnboardingCopy.List(["A", "B", "C"]));
        Assert.Equal("A and B", OnboardingCopy.List(["A", "B"]));
        Assert.Equal("A", OnboardingCopy.List(["A"]));
        Assert.Equal("", OnboardingCopy.List([]));
    }

    // ---- Windows' own ----

    [Fact]
    public void EachStepHasItsButtonsAndEnterPressesTheLast()
    {
        var flow = new OnboardingFlow(firstRun: true);
        Assert.Equal([OnboardingButton.Continue], flow.Buttons);
        flow.Advance();
        Assert.Equal([OnboardingButton.Back, OnboardingButton.Continue], flow.Buttons);
        Assert.Equal(OnboardingButton.Continue, flow.DefaultButton);
        while (!flow.IsLastStep) flow.Advance();
        Assert.Equal([OnboardingButton.Back, OnboardingButton.Done, OnboardingButton.OpenSettings], flow.Buttons);
        Assert.Equal(OnboardingButton.OpenSettings, flow.DefaultButton);

        var again = new OnboardingFlow(firstRun: false, OnboardingStep.Extras);
        Assert.Equal([OnboardingButton.Back, OnboardingButton.Done], again.Buttons);
        Assert.Equal(OnboardingButton.Done, again.DefaultButton);
    }

    [Fact]
    public void PressingTheButtonsMovesAndEnds()
    {
        var endings = new List<OnboardingEnding>();
        var changes = new List<OnboardingStepChange>();
        var flow = new OnboardingFlow(firstRun: true, onFinish: endings.Add);
        flow.StepChanged += (_, change) => changes.Add(change);
        flow.Press(OnboardingButton.Continue);
        flow.Press(OnboardingButton.Continue);
        flow.Press(OnboardingButton.Back);
        Assert.Equal(OnboardingStep.Music, flow.Step);
        Assert.Equal([true, true, false], changes.Select(c => c.Forward));
        Assert.Empty(endings); // moving between steps never ends it
        flow.Press(OnboardingButton.Done);
        flow.Press(OnboardingButton.OpenSettings);
        Assert.Equal([OnboardingEnding.Done, OnboardingEnding.OpenSettings], endings);
    }

    [Fact]
    public void TheFooterSaysWhereEachButtonGoes()
    {
        var flow = new OnboardingFlow(firstRun: true, OnboardingStep.Look);
        Assert.Equal("Back to Sound & microphone (Alt+Left)", OnboardingCopy.Help(OnboardingButton.Back, flow));
        Assert.Equal("On to Lyrics (Enter)", OnboardingCopy.Help(OnboardingButton.Continue, flow));
        Assert.Equal("Close and leave Lunalyr in the tray", OnboardingCopy.Help(OnboardingButton.Done, new OnboardingFlow(true, OnboardingStep.Extras)));
        Assert.Equal("Step 4 of 7, Look", OnboardingCopy.Announcement(OnboardingStep.Look));
        Assert.Equal("04 / 07", OnboardingStep.Look.Counter());
    }

    [Theory]
    [InlineData("music", OnboardingStep.Music)]
    [InlineData("LOOK", OnboardingStep.Look)]
    [InlineData("Lyrics", OnboardingStep.Lyrics)]
    [InlineData("sound", OnboardingStep.Sound)]
    [InlineData("Sound & microphone", OnboardingStep.Sound)]
    [InlineData("3", OnboardingStep.Sound)]
    [InlineData("karaoke", OnboardingStep.Karaoke)]
    [InlineData("tray", OnboardingStep.Extras)]
    [InlineData("menu-bar", OnboardingStep.Extras)]
    [InlineData("Encore", OnboardingStep.Extras)]
    [InlineData("Extras & tray", OnboardingStep.Extras)]
    [InlineData("7", OnboardingStep.Extras)]
    [InlineData("1", OnboardingStep.Welcome)]
    public void StepsAreFoundByNameTitleOrNumber(string text, OnboardingStep step) => Assert.Equal(step, OnboardingSteps.Parse(text));

    [Theory]
    [InlineData("")]
    [InlineData("0")]
    [InlineData("8")]
    [InlineData("settings")]
    [InlineData("typeface")] // a part of the look step now: look-typeface
    [InlineData(null)]
    public void UnknownStepsAreNone(string? text) => Assert.Null(OnboardingSteps.Parse(text));

    [Fact]
    public void TheLookStepSaysWhatTheWallpaperDraws()
    {
        Assert.StartsWith("Beach.mp4: ", OnboardingCopy.LookSummary(new AppSettings { BackgroundMode = "custom", WallpaperName = "Beach.mp4" }));
        Assert.Equal(SettingsCopy.WallpaperTypeOf("pattern").Summary, OnboardingCopy.LookSummary(new AppSettings { BackgroundMode = "pattern" }));
    }

    [Fact]
    public void ThePlayersStepListsWhatWindowsShares()
    {
        var time = new ManualTimeProvider();
        using var sessions = new FakeMediaSessionSource();
        Assert.Empty(OnboardingPlayers.Rows(sessions));
        Assert.Empty(OnboardingPlayers.Rows(null));
        var spotify = sessions.Add(new FakeMediaSession("Spotify.exe", time).SetPlayback(PlaybackStatus.Playing));
        sessions.Add(new FakeMediaSession("MSEdge", time).SetPlayback(PlaybackStatus.Paused), makeCurrent: false);
        var rows = OnboardingPlayers.Rows(sessions);
        Assert.Equal(2, rows.Count);
        Assert.True(rows[0].Followed);
        Assert.Equal("Playing · Lunalyr follows this one now", rows[0].Status);
        Assert.False(rows[1].Followed);
        Assert.Equal("Paused", rows[1].Status);
        Assert.Empty(spotify.Commands); // listing players sends them nothing
    }

    [Fact]
    public void ThePlayersStepMarksTheChosenPlayerAndLeavesTheOthersUnread()
    {
        var time = new ManualTimeProvider();
        using var sessions = new FakeMediaSessionSource();
        var spotify = sessions.Add(new FakeMediaSession("Spotify.exe", time).SetPlayback(PlaybackStatus.Paused));
        var edge = sessions.Add(new FakeMediaSession("MSEdge", time).SetPlayback(PlaybackStatus.Playing));
        var rows = OnboardingPlayers.Rows(sessions, "spotify");
        Assert.True(rows[0].Followed); // Windows calls Edge current; Spotify is the one chosen
        Assert.Equal("Paused · Lunalyr follows this one now", rows[0].Status);
        Assert.False(rows[1].Followed);
        Assert.Equal("Not followed: Lunalyr follows Spotify only", rows[1].Status);
        Assert.Equal(0, edge.Reads);
        Assert.Equal(["Microsoft Edge"], OnboardingPlayers.Rows(sessions, "automatic").Where(r => r.Followed).Select(r => r.Name));
        Assert.DoesNotContain(OnboardingPlayers.Rows(sessions, "appleMusic"), r => r.Followed); // not sharing anything
        Assert.Equal("Automatic follows whichever player is playing.", OnboardingCopy.FollowHelp);
        Assert.Equal("Choosing one means Lunalyr never reads the others.", OnboardingCopy.FollowCaption);
        Assert.Empty(spotify.Commands);
    }

    [Fact]
    public void UnderAutomaticThePlayersStepMarksTheSessionTheAppFollows()
    {
        var time = new ManualTimeProvider();
        using var sessions = new FakeMediaSessionSource();
        var spotify = sessions.Add(new FakeMediaSession("Spotify.exe", time).SetPlayback(PlaybackStatus.Playing));
        sessions.Add(new FakeMediaSession("MSEdge", time).SetPlayback(PlaybackStatus.Paused)); // Windows calls Edge current
        var rows = OnboardingPlayers.Rows(sessions, "automatic", followed: spotify);
        Assert.Equal([true, false], rows.Select(r => r.Followed));
        Assert.Equal(["Spotify"], OnboardingPlayers.Rows(sessions, "automatic", followed: spotify).Where(r => r.Followed).Select(r => r.Name));
        Assert.Equal(["Microsoft Edge"], OnboardingPlayers.Rows(sessions, "automatic").Where(r => r.Followed).Select(r => r.Name));
        Assert.Empty(spotify.Commands);
    }

    // ---- When it shows ----

    [Fact]
    public async Task OnlyALaunchThatFoundNoSettingsIsAFirstRun()
    {
        using var empty = new TempFolder();
        await using (var store = AppSettingsStore.Open(empty.Path, Logger.Null))
        {
            Assert.True(OnboardingGate.IsFirstRun(store.LoadReport));
        }

        // Someone upgrading from a test build: the file is there (without the new key).
        using var upgrading = new TempFolder();
        await File.WriteAllTextAsync(Path.Combine(upgrading.Path, "settings.json"), """{ "schemaVersion": 1, "lyricComposition": "spoken" }""",
            TestContext.Current.CancellationToken);
        await using (var store = AppSettingsStore.Open(upgrading.Path, Logger.Null))
        {
            Assert.False(OnboardingGate.IsFirstRun(store.LoadReport));
            Assert.False(store.Current.OnboardingDone);
            // Not a first run: the new welcome once, as after an update (OnboardingRevisionTests).
            Assert.Equal(OnboardingRevision.Decision.AfterUpdate,
                OnboardingGate.Decide(OnboardingGate.IsFirstRun(store.LoadReport), store.Current, ShellOptions.Parse([])).Decision);
        }

        // A damaged file is an existing user's, not a first run.
        using var damaged = new TempFolder();
        await File.WriteAllTextAsync(Path.Combine(damaged.Path, "settings.json"), "{ not json", TestContext.Current.CancellationToken);
        await using (var store = AppSettingsStore.Open(damaged.Path, Logger.Null))
        {
            Assert.Equal(SettingsSource.Defaults, store.LoadReport.Source);
            Assert.False(OnboardingGate.IsFirstRun(store.LoadReport));
        }

        // Only the backup left (a save interrupted): an existing user too.
        using var backupOnly = new TempFolder();
        await File.WriteAllTextAsync(Path.Combine(backupOnly.Path, "settings.json.bak"), """{ "schemaVersion": 1 }""",
            TestContext.Current.CancellationToken);
        await using (var store = AppSettingsStore.Open(backupOnly.Path, Logger.Null))
        {
            Assert.False(OnboardingGate.IsFirstRun(store.LoadReport));
        }
    }

    [Fact]
    public void AFirstRunShowsItUnlessTheLaunchIsADemoACheckOrAskedForAnotherWindow()
    {
        var fresh = new AppSettings();
        const OnboardingRevision.Decision firstRun = OnboardingRevision.Decision.FirstRun;
        Assert.Equal(firstRun, OnboardingGate.Decide(firstRun: true, fresh, ShellOptions.Parse([])).Decision);
        // Links, --quiet-windows, --no-playback and --data don't stop a first run.
        Assert.Equal(firstRun, OnboardingGate.Decide(true, fresh, ShellOptions.Parse(["lunalyr://card", "--quiet-windows", "--no-playback", "--data", "x"])).Decision);

        // An existing user, or a welcome already seen, is no first run: the current revision seen, nothing shows.
        Assert.NotEqual(firstRun, OnboardingGate.Decide(firstRun: false, fresh, ShellOptions.Parse([])).Decision);
        Assert.NotEqual(firstRun, OnboardingGate.Decide(true, fresh with { OnboardingDone = true }, ShellOptions.Parse([])).Decision);
        Assert.Equal(OnboardingRevision.Decision.Nothing,
            OnboardingGate.Decide(true, OnboardingGate.Completed(fresh), ShellOptions.Parse([])).Decision);
        string[][] never =
        [
            ["--demo"], ["--settings"], ["--settings-page", "general"], ["--lyric-card"], ["--seconds", "20"], ["--stats", "s.json"],
            ["--floating-capture", "f.png"], ["--ticker-capture", "t.png"], ["--hud-capture", "h.png"],
            ["--onboarding-capture", "o.png"], ["--login"], ["--youtube-search"], ["--settings-loader-capture", "l.png"],
            ["--settings-capture", "s.png"],
        ];
        foreach (var args in never)
        {
            var (decision, reason) = OnboardingGate.Decide(true, fresh, ShellOptions.Parse(args));
            Assert.Equal(OnboardingRevision.Decision.Nothing, decision);
            Assert.False(string.IsNullOrEmpty(reason));
        }
    }

    [Fact]
    public void FinishingIsRecordedOnceAndNeverCleared()
    {
        var done = OnboardingGate.Completed(new AppSettings());
        Assert.True(done.OnboardingDone);
        Assert.Equal(OnboardingRevision.Current, done.OnboardingRevision);
        Assert.Same(done, OnboardingGate.Completed(done));
        Assert.True(done.Normalized().OnboardingDone);
        Assert.True(OnboardingGate.OpensSettings(OnboardingEnding.OpenSettings));
        Assert.False(OnboardingGate.OpensSettings(OnboardingEnding.Closed));
    }

    // ---- The capture flag ----

    [Fact]
    public void TheCaptureFlagTakesAFileAndAStep()
    {
        var options = ShellOptions.Parse(["--onboarding-capture", "C:\\temp\\welcome.png", "--onboarding-step", "tray"]);
        Assert.Equal(Path.GetFullPath("C:\\temp\\welcome.png"), options.OnboardingCapturePath);
        Assert.Equal(OnboardingStep.Extras, options.OnboardingStep);
        Assert.Empty(options.Problems);

        var bad = ShellOptions.Parse(["--onboarding-capture", "x.png", "--onboarding-step", "settings"]);
        Assert.Null(bad.OnboardingStep);
        Assert.Contains(bad.Problems, p => p.Contains("--onboarding-step settings", StringComparison.Ordinal));
        Assert.Contains(ShellOptions.Parse(["--onboarding-capture"]).Problems, p => p.Contains("needs a value", StringComparison.Ordinal));
        Assert.Contains(ShellOptions.Parse(["--onboarding-step", "look"]).Problems, p => p.Contains("goes with --onboarding-capture", StringComparison.Ordinal));
        Assert.Null(ShellOptions.Parse(["--onboarding-capture", "x.png"]).OnboardingStep); // the capture starts at Welcome

        // The look step's parts (look-lyrics, the old name, is its layouts), karaoke's Neon, and the glass logo opening.
        var layout = ShellOptions.Parse(["--onboarding-capture", "x.png", "--onboarding-step", "look-layout"]);
        Assert.Equal(OnboardingStep.Look, layout.OnboardingStep);
        Assert.Equal(new OnboardingCapturePage(OnboardingStep.Look, OnboardingLookPart.Layout), layout.OnboardingPage);
        Assert.Equal("look-layout", layout.OnboardingPage!.Name);
        Assert.Equal("look-layout", ShellOptions.Parse(["--onboarding-capture", "x.png", "--onboarding-step", "look-lyrics"]).OnboardingPage!.Name);
        foreach (var part in new[] { "typeface", "video" })
            Assert.Equal("look-" + part, ShellOptions.Parse(["--onboarding-capture", "x.png", "--onboarding-step", "look-" + part]).OnboardingPage!.Name);
        var neon = ShellOptions.Parse(["--onboarding-capture", "x.png", "--onboarding-step", "karaoke-neon"]);
        Assert.Equal(OnboardingStep.Karaoke, neon.OnboardingStep);
        Assert.Equal(Lunalyr.Core.Compositions.KaraokeLook.Neon, neon.OnboardingPage!.KaraokeLook);
        Assert.Equal("karaoke-neon", neon.OnboardingPage.Name);
        Assert.Equal("karaoke", ShellOptions.Parse(["--onboarding-capture", "x.png", "--onboarding-step", "karaoke-stage"]).OnboardingPage!.Name);
        var opening = ShellOptions.Parse(["--onboarding-capture", "x.png", "--onboarding-step", "opening"]);
        Assert.Equal(OnboardingStep.Welcome, opening.OnboardingStep);
        Assert.True(opening.OnboardingPage!.Opening);
        Assert.Equal("opening", opening.OnboardingPage.Name);
        Assert.Equal("extras", ShellOptions.Parse(["--onboarding-capture", "x.png", "--onboarding-step", "7"]).OnboardingPage!.Name);
    }

    [Fact]
    public void TheLoaderCaptureOpensSettingsQuietly()
    {
        var options = ShellOptions.Parse(["--settings-loader-capture", "C:\\temp\\loader.png"]);
        Assert.Equal(Path.GetFullPath("C:\\temp\\loader.png"), options.SettingsLoaderCapturePath);
        Assert.True(options.OpenSettings);
        Assert.True(options.QuietWindows);
        Assert.Empty(options.Problems);
        Assert.Contains(ShellOptions.Parse(["--settings-loader-capture"]).Problems, p => p.Contains("needs a value", StringComparison.Ordinal));
    }

    [Fact]
    public void TheSettingsCaptureOpensSettingsQuietlyAndTakesAScale()
    {
        var options = ShellOptions.Parse(["--settings-capture", "C:\\temp\\general.png", "--settings-page", "general", "--settings-capture-scale", "150"]);
        Assert.Equal(Path.GetFullPath("C:\\temp\\general.png"), options.SettingsCapturePath);
        Assert.True(options.OpenSettings);
        Assert.True(options.QuietWindows);
        Assert.Equal("general", options.SettingsPage);
        Assert.Equal(1.5, options.SettingsCaptureScale);
        Assert.Empty(options.Problems);

        Assert.Equal(2.0, ShellOptions.Parse(["--settings-capture", "x.png", "--settings-capture-scale", "200%"]).SettingsCaptureScale);
        Assert.Null(ShellOptions.Parse(["--settings-capture", "x.png"]).SettingsCaptureScale);
        Assert.Contains(ShellOptions.Parse(["--settings-capture"]).Problems, p => p.Contains("needs a value", StringComparison.Ordinal));
        Assert.Contains(ShellOptions.Parse(["--settings-capture", "x.png", "--settings-capture-scale", "90"]).Problems,
            p => p.Contains("from 100 to 400", StringComparison.Ordinal));
        Assert.Contains(ShellOptions.Parse(["--settings-capture-scale", "125"]).Problems,
            p => p.Contains("goes with --settings-capture", StringComparison.Ordinal));
    }
}
