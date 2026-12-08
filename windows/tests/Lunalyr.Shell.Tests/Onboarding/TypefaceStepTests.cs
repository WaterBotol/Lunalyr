using Lunalyr.Core.Floating;
using Lunalyr.Shell.Onboarding;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests.Onboarding;

/// <summary>
/// The welcome's typefaces (the Mac's 2ed3445d, WelcomeTests' typeface cases), in Windows' faces: since the Mac's Stage
/// (7cf6149) a part of the look step rather than a step of their own.
/// </summary>
public sealed class TypefaceStepTests
{
    // Ported from WelcomeTests.swift: testTheTypefaceStepOffersFacesThatNeedNoDownload (its last line: where it all stays.
    // Windows' Settings has no Look page, so the line names Settings. The faces offered are Windows' own, below.)
    [Fact]
    public void TheTypefacesAreAPartOfTheLookStep()
    {
        Assert.Contains(OnboardingLookPart.Typeface, OnboardingSteps.LookParts);
        Assert.Equal("All of it stays in Settings.", OnboardingCopy.LookLater);
        Assert.Equal("look-typeface", new OnboardingCapturePage(OnboardingStep.Look, OnboardingLookPart.Typeface).Name);
    }

    [Fact]
    public void ChoosingTheFaceInUseWritesNothing()
    {
        var offered = OnboardingTypefaces.Offered(["Bahnschrift", "Georgia"]);
        var settings = ShippedDefaults.ForNewInstall();
        var system = OnboardingTypefaces.Chosen(settings, offered)!;
        Assert.Same(settings, OnboardingChoices.WithTypeface(settings, system, offered));
        var georgia = OnboardingChoices.WithTypeface(settings, offered.Single(f => f.Name == "Georgia"), offered);
        Assert.Equal("Georgia", georgia.FontFamily);
        Assert.Same(georgia, OnboardingChoices.WithTypeface(georgia, offered.Single(f => f.Name == "Georgia"), offered));
    }

    [Fact]
    public void OnlyInstalledFacesAreOfferedTheSystemFaceFirst()
    {
        var bare = OnboardingTypefaces.Offered([]);
        Assert.Equal(["Segoe UI Variable"], bare.Select(f => f.Name));
        var windows = OnboardingTypefaces.Offered(["Arial", "bahnschrift", "Georgia", "Segoe UI"]);
        Assert.Equal(["Segoe UI Variable", "Bahnschrift", "Georgia"], windows.Select(f => f.Name));
        var office = OnboardingTypefaces.Offered(["Bahnschrift", "Georgia", "Rockwell", "Arial Rounded MT Bold"]);
        Assert.Equal(5, office.Count);
    }

    [Fact]
    public void TheSystemFaceIsChosenOnANewInstall()
    {
        var offered = OnboardingTypefaces.Offered(["Bahnschrift"]);
        Assert.Equal("Segoe UI Variable", OnboardingTypefaces.Chosen(ShippedDefaults.ForNewInstall(), offered)!.Name);
        var bahnschrift = new AppSettings { FontChoice = "installed", FontFamily = "bahnschrift" };
        Assert.Equal("Bahnschrift", OnboardingTypefaces.Chosen(bahnschrift, offered)!.Name);
        Assert.Null(OnboardingTypefaces.Chosen(new AppSettings { FontChoice = "installed", FontFamily = "Papyrus" }, offered));
    }

    [Fact]
    public void APickGoesToEveryStyleAndEveryMonitor()
    {
        // A new install with two monitors seen: the Floating style and each monitor's slots are kept.
        var settings = MonitorLooks.DisplaysChanged(ShippedDefaults.ForNewInstall(), ["a", "b"]);
        settings = settings.WithTypefaceEverywhere("installed", "Georgia");
        Assert.Equal("installed", settings.FontChoice);
        Assert.Equal("Georgia", settings.FontFamily);
        Assert.Equal("Georgia", settings.LyricStyleFloating!["fontFamily"].GetString());
        foreach (var (_, look) in settings.Looks!)
        {
            Assert.Equal("installed", look["fontChoice"].GetString());
            Assert.Equal("Georgia", look["fontFamily"].GetString());
        }
        // The floating lyrics read it too.
        Assert.Equal("Georgia", settings.WithLyricsSurface(LyricsSurface.Floating).FontFamily);
    }
}
