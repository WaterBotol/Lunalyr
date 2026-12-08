using Lunalyr.Shell.Onboarding;

namespace Lunalyr.Shell.Tests.Onboarding;

/// <summary>
/// The welcome's Sound step: system audio and the microphone (the Mac's OnboardingSoundTests.swift, 92d22c7). Every
/// <see cref="OnboardingSoundAccess"/> here reads fixed answers and records what it would open: no test opens a microphone
/// or Windows Settings.
/// </summary>
public sealed class OnboardingSoundTests
{
    // Ported from OnboardingSoundTests.swift: testTheSoundStepFollowsYourMusic
    [Fact]
    public void TheSoundStepFollowsYourMusic()
    {
        var steps = OnboardingSteps.All.ToList();
        Assert.Equal(steps.IndexOf(OnboardingStep.Music) + 1, steps.IndexOf(OnboardingStep.Sound));
        Assert.Equal("Sound & microphone", OnboardingStep.Sound.Title());
        Assert.Equal("Step 3 of 7", OnboardingStep.Sound.Position());
    }

    // Ported from OnboardingSoundTests.swift: testThePrivacyPanesOpenWhereEachIsTurnedOn
    // (Windows' page for the microphone; system audio has no switch to open.)
    [Fact]
    public void ThePrivacyPanesOpenWhereEachIsTurnedOn()
    {
        Assert.Equal("ms-settings:privacy-microphone", OnboardingSoundAccess.MicrophoneSettings.OriginalString);
        var opened = new List<Uri>();
        var sound = new OnboardingSoundAccess(() => false, opened.Add);
        sound.OpenMicrophoneSettings();
        Assert.Equal([OnboardingSoundAccess.MicrophoneSettings], opened);
    }

    // Not ported: testContinueAsksTheMicrophoneThenSystemAudio, testContinueSkipsWhatMacOSHasAsked and
    // testTheStepSaysWhatContinueWillAsk. Windows raises no prompt for either, so Continue has nothing to ask; what
    // stands in for them is below: looking only reads, and nothing opens unless the button is used.

    [Fact]
    public void LookingReadsTheSwitchesAndOpensNothing()
    {
        var reads = 0;
        var allowed = true;
        var opened = new List<Uri>();
        var sound = new OnboardingSoundAccess(() => { reads++; return allowed; }, opened.Add);
        Assert.Equal(1, reads); // read once on creation
        Assert.Equal(OnboardingMicrophone.Allowed, sound.Microphone);
        _ = sound.Rows;
        Assert.Equal(1, reads); // the rows only show what was read
        allowed = false;
        sound.Refresh(); // the window active again, back from Windows Settings
        Assert.Equal(2, reads);
        Assert.Equal(OnboardingMicrophone.Denied, sound.Microphone);
        Assert.Empty(opened);

        // Walking past the step reads nothing more and opens nothing.
        var flow = new OnboardingFlow(firstRun: true, OnboardingStep.Music);
        flow.Advance();
        Assert.Equal(OnboardingStep.Sound, flow.Step);
        flow.Advance();
        Assert.Equal(OnboardingStep.Look, flow.Step);
        Assert.Equal(2, reads);
        Assert.Empty(opened);
    }

    [Fact]
    public void TheRowsSayWhatEachIsForAndHowItStands()
    {
        var sound = new OnboardingSoundAccess(() => true, _ => { });
        Assert.Equal(["System audio", "Microphone"], sound.Rows.Select(r => r.Title));
        Assert.All(sound.Rows, row => Assert.True(row.Allowed));
        Assert.All(sound.Rows, row => Assert.False(row.OpensSettings));
        Assert.Contains("Pitch", sound.Rows[0].Purpose);
        Assert.Contains("Hear mics", sound.Rows[1].Purpose);
        Assert.Equal(OnboardingSoundAccess.SystemAudioSummary, sound.Rows[0].Summary);

        var off = new OnboardingSoundAccess(() => false, _ => { });
        var microphone = off.Rows[1];
        Assert.False(microphone.Allowed);
        Assert.True(microphone.OpensSettings); // Open privacy settings, only while it's off
        Assert.Contains("Privacy & security › Microphone", microphone.Summary);
        Assert.True(off.Rows[0].Allowed); // system audio needs nothing on Windows

        // An unreadable answer isn't a refusal.
        var unreadable = new OnboardingSoundAccess(() => throw new UnauthorizedAccessException(), _ => { });
        Assert.Equal(OnboardingMicrophone.Allowed, unreadable.Microphone);
        Assert.DoesNotContain("learn", OnboardingCopy.SoundDetail, StringComparison.OrdinalIgnoreCase); // Windows learns no tunes
        Assert.Contains("Audio stays on this PC", OnboardingCopy.Sound);
    }
}
