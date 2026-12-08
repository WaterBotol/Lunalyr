using System.Text.Json.Nodes;
using Lunalyr.Core.Logging;
using Lunalyr.Shell.Onboarding;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Tests.Fakes;

namespace Lunalyr.Shell.Tests.Onboarding;

/// <summary>
/// The welcome shown again after an update (or from Show Welcome Again…) leaves an existing setup exactly as it was when
/// the person only reads and continues (the Mac's OnboardingAgainKeepsSettingsTests.swift, 09aa341). Settings are a temp
/// folder's store.
/// </summary>
public sealed class OnboardingAgainKeepsSettingsTests
{
    // Ported from OnboardingAgainKeepsSettingsTests.swift: testContinuingThroughEveryStepChangesNoSetting
    // (the Mac's settings and its onboarding share models; Windows' steps write only through OnboardingChoices when a
    // control is used, so the walk is the flow, then each control's write for the choice already made.)
    [Fact]
    public async Task ContinuingThroughEveryStepChangesNoSetting()
    {
        using var temp = new TempFolder();
        var file = Path.Combine(temp.Path, "settings.json");
        await File.WriteAllTextAsync(file, """
            { "schemaVersion": 1, "onboardingDone": true, "backgroundMode": "desktop", "lyricComposition": "hinge",
              "fontChoice": "installed", "fontFamily": "Georgia", "musicVideoOnline": true, "discordPresence": true,
              "discordStatusText": "lyric", "discordLyric": false, "trayLyric": true }
            """, TestContext.Current.CancellationToken);
        JsonObject before;
        await using (var store = AppSettingsStore.Open(temp.Path, Logger.Null))
        {
            Assert.True(await store.FlushAsync()); // as the app saves it, so only the walk can differ
            before = Read(file);
            var flow = new OnboardingFlow(firstRun: false);
            var steps = new List<OnboardingStep> { flow.Step };
            while (!flow.IsLastStep)
            {
                flow.Advance();
                steps.Add(flow.Step);
                foreach (var part in OnboardingSteps.LookParts) flow.LookPart = part;
                store.Update(AsShown);
            }
            Assert.Equal(OnboardingSteps.All, steps);
            flow.Finish(OnboardingEnding.Done);
            OnboardingGate.Complete(OnboardingEnding.Done, store, () => Assert.Fail("Done opens nothing"));
            Assert.True(await store.FlushAsync());
        }
        var after = Read(file);
        string[] ignored = ["onboardingRevision"];
        var keys = before.Select(p => p.Key).Union(after.Select(p => p.Key)).Where(k => !ignored.Contains(k));
        var changed = keys.Where(k => !JsonNode.DeepEquals(before[k], after[k])).ToList();
        Assert.Empty(changed); // settings changed by only continuing
        Assert.Equal("desktop", after["backgroundMode"]!.GetValue<string>());
        Assert.Equal("hinge", after["lyricComposition"]!.GetValue<string>());
        Assert.Equal("Georgia", after["fontFamily"]!.GetValue<string>());
    }

    /// <summary>Every control's write with the choice it shows already: each returns the same settings.</summary>
    [Fact]
    public void EachControlWritesNothingForTheChoiceAlreadyMade()
    {
        var offered = OnboardingTypefaces.Offered(["Georgia"]);
        foreach (var settings in new[]
        {
            new AppSettings(),
            ShippedDefaults.ForNewInstall(),
            new AppSettings { BackgroundMode = "musicVideo", LyricComposition = "road", FontChoice = "installed", FontFamily = "Georgia" },
            // A lyric line without the lyric reads as Artist, and stays stored as it was.
            new AppSettings { DiscordPresence = true, DiscordStatusText = "lyric", DiscordLyric = false },
            OnboardingChoices.WithFloating(new AppSettings(), on: true),
        })
        {
            Assert.Same(settings, AsShown(settings));
        }
        Assert.Contains(offered, f => f.Name == "Georgia"); // so the Georgia case above went through WithTypeface
    }

    /// <summary>What each step's controls would write if set to what they show (a control refreshing must not write).</summary>
    private static AppSettings AsShown(AppSettings s)
    {
        s = OnboardingChoices.WithDiscord(s, OnboardingChoices.Discord(s));
        s = OnboardingChoices.WithFloating(s, s.IsFloating);
        s = OnboardingChoices.WithLayout(s, s.LyricComposition);
        s = OnboardingCopy.WithVideoWallpaper(s, s.BackgroundMode == "musicVideo");
        var offered = OnboardingTypefaces.Offered(["Georgia"]);
        if (OnboardingTypefaces.Chosen(s, offered) is { } face) s = OnboardingChoices.WithTypeface(s, face, offered);
        return s;
    }

    private static JsonObject Read(string file) => JsonNode.Parse(File.ReadAllText(file))!.AsObject();
}
