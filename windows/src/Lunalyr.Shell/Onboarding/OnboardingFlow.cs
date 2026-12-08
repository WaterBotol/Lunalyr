// The welcome (the Mac's "Stage", Test Build 203: 7cf6149, e6d0cfb and 92d22c7): its seven steps and what moving between
// them does. Ported from the Mac's OnboardingFlow.swift (Sources/UI/Onboarding/, Lunalyr's own lines: blame-checked
// against a99fd65, none). Windows asks no permission for a player (GSMTC needs none) nor for system audio, and a desktop
// app gets no microphone prompt either, so the Mac's "Continue asks about what macOS hasn't" has nothing to do here and is
// left out (OnboardingSoundAccess); the order of the steps, the look's parts, Back, Continue and the endings are the Mac's.

using Lunalyr.Core.Compositions;

namespace Lunalyr.Shell.Onboarding;

/// <summary>How the welcome ended.</summary>
public enum OnboardingEnding
{
    /// <summary>Open Settings: finish, then show Settings (first run only).</summary>
    OpenSettings,

    /// <summary>Done.</summary>
    Done,

    /// <summary>The window's close button (or Esc, or Alt+F4) before the end.</summary>
    Closed,
}

/// <summary>The seven steps, in order (the Mac's <c>OnboardingFlow.Step</c>).</summary>
public enum OnboardingStep
{
    Welcome,
    Music,
    Sound,
    Look,
    Lyrics,
    Karaoke,
    Extras,
}

/// <summary>The look step's four parts (the Mac's <c>LookPart</c>): the wallpaper, the lyrics' layout, their typeface, and music videos.</summary>
public enum OnboardingLookPart
{
    Wallpaper,
    Layout,
    Typeface,
    Video,
}

/// <summary>The steps' names and positions.</summary>
public static class OnboardingSteps
{
    public static IReadOnlyList<OnboardingStep> All { get; } = Enum.GetValues<OnboardingStep>();

    public static IReadOnlyList<OnboardingLookPart> LookParts { get; } = Enum.GetValues<OnboardingLookPart>();

    /// <summary>The step's name, for Narrator and the captures (each page's large title is its own line: <see cref="OnboardingCopy"/>).</summary>
    public static string Title(this OnboardingStep step) => step switch
    {
        OnboardingStep.Welcome => "Welcome",
        OnboardingStep.Music => "Your music",
        OnboardingStep.Sound => "Sound & microphone",
        OnboardingStep.Look => "Look",
        OnboardingStep.Lyrics => "Lyrics",
        OnboardingStep.Karaoke => "Karaoke",
        _ => "Extras & tray",
    };

    /// <summary>"Step 2 of 7": the progress segments, to Narrator.</summary>
    public static string Position(this OnboardingStep step) => $"Step {(int)step + 1} of {All.Count}";

    /// <summary>"02 / 07", the Mac's counter beside the progress rule.</summary>
    public static string Counter(this OnboardingStep step) =>
        string.Create(System.Globalization.CultureInfo.InvariantCulture, $"{(int)step + 1:00} / {All.Count:00}");

    /// <summary>The short name <c>--onboarding-step</c> takes and the capture files use: welcome, music, sound, look, lyrics, karaoke, extras.</summary>
    public static string Name(this OnboardingStep step) => step.ToString().ToLowerInvariant();

    /// <summary>
    /// A step from <c>--onboarding-step</c>: its short name, its title, or its number (1–7), in any case; null when it is
    /// none of them. "tray" and "menu bar" find the last step (the Mac's "Extras &amp; menu bar").
    /// </summary>
    public static OnboardingStep? Parse(string? text)
    {
        var wanted = Letters(text);
        if (wanted.Length == 0)
        {
            return int.TryParse(text?.Trim(), System.Globalization.NumberStyles.None, System.Globalization.CultureInfo.InvariantCulture, out var number)
                && number >= 1 && number <= All.Count
                ? All[number - 1]
                : null;
        }
        foreach (var step in All)
        {
            if (Letters(step.Name()) == wanted || Letters(step.Title()) == wanted) return step;
        }
        return wanted is "tray" or "menubar" or "encore" ? OnboardingStep.Extras : null;
    }

    /// <summary>The look part's name: Wallpaper, Layout, Typeface or Video (the Mac's tabs).</summary>
    public static string Title(this OnboardingLookPart part) => part.ToString();

    /// <summary>
    /// What <c>--onboarding-step</c> can show for a capture: a step (as <see cref="Parse"/>); <c>look-layout</c>,
    /// <c>look-typeface</c> or <c>look-video</c> (the look step on that part; <c>look-lyrics</c> is the layout part, its
    /// old name); <c>karaoke-neon</c> (the karaoke step on Neon's recording); or <c>opening</c> (the glass logo opening
    /// over the welcome). Null when it is none of them.
    /// </summary>
    public static OnboardingCapturePage? ParsePage(string? text)
    {
        var letters = Letters(text);
        if (letters is "opening" or "intro") return new(OnboardingStep.Welcome, Opening: true);
        if (letters is "looklyrics" or "lyricslayout" or "layouts") return new(OnboardingStep.Look, OnboardingLookPart.Layout);
        foreach (var part in LookParts)
        {
            if (letters == "look" + Letters(part.Title())) return new(OnboardingStep.Look, part);
        }
        if (letters is "karaokeneon" or "neon") return new(OnboardingStep.Karaoke, KaraokeLook: KaraokeLook.Neon);
        if (letters is "karaokestage") return new(OnboardingStep.Karaoke);
        return Parse(text) is { } step ? new(step) : null;
    }

    private static string Letters(string? s) => new([.. (s ?? "").ToLowerInvariant().Where(char.IsAsciiLetter)]);
}

/// <summary>A page of the welcome for <c>--onboarding-capture</c>: a step, the look step's part, karaoke's look, or the opening.</summary>
public sealed record OnboardingCapturePage(OnboardingStep Step, OnboardingLookPart LookPart = OnboardingLookPart.Wallpaper,
                                           KaraokeLook KaraokeLook = KaraokeLook.Stage, bool Opening = false)
{
    /// <summary>The capture's name: the step's, "look-layout" and so on, "karaoke-neon" or "opening".</summary>
    public string Name =>
        Opening ? "opening"
        : Step == OnboardingStep.Look && LookPart != OnboardingLookPart.Wallpaper ? "look-" + LookPart.Title().ToLowerInvariant()
        : Step == OnboardingStep.Karaoke && KaraokeLook == KaraokeLook.Neon ? "karaoke-neon"
        : Step.Name();
}

/// <summary>Which way the step on screen changed: the window slides the new one in from that side.</summary>
public sealed record OnboardingStepChange(OnboardingStep From, OnboardingStep To)
{
    public bool Forward => To > From;
}

/// <summary>
/// The welcome as a plain model, so its order can be tested without a window:
/// <code>
/// var flow = new OnboardingFlow(firstRun: true, onFinish: ending => …);
/// flow.Advance();                          // Welcome → Your music
/// flow.Finish(OnboardingEnding.OpenSettings);
/// </code>
/// Nothing here asks Windows for anything, and nothing here changes a setting: the steps' controls do, and only when
/// used.
/// </summary>
public sealed class OnboardingFlow
{
    private readonly Action<OnboardingEnding> _onFinish;

    /// <param name="firstRun">First run: finishing can open Settings. Shown again from Settings › General, the same steps run and finishing just closes.</param>
    public OnboardingFlow(bool firstRun, OnboardingStep step = OnboardingStep.Welcome, Action<OnboardingEnding>? onFinish = null)
    {
        FirstRun = firstRun;
        Step = Enum.IsDefined(step) ? step : OnboardingStep.Welcome;
        _onFinish = onFinish ?? (_ => { });
    }

    public OnboardingStep Step { get; private set; }

    public bool FirstRun { get; }

    /// <summary>Which part of the look step is showing; kept here so Back returns to it (the Mac's <c>lookPart</c>).</summary>
    public OnboardingLookPart LookPart { get; set; } = OnboardingLookPart.Wallpaper;

    /// <summary>The karaoke look whose recording the karaoke step shows (a picture only: choosing it sets nothing).</summary>
    public KaraokeLook KaraokeLook { get; set; } = KaraokeLook.Stage;

    /// <summary>The step changed (Continue or Back).</summary>
    public event EventHandler<OnboardingStepChange>? StepChanged;

    public bool CanGoBack => Step != OnboardingStep.Welcome;

    /// <summary>The last step finishes: Done, and on the first run Open Settings.</summary>
    public bool IsLastStep => Step == OnboardingSteps.All[^1];

    /// <summary>The step Back goes to, or null on the first.</summary>
    public OnboardingStep? Previous => CanGoBack ? Step - 1 : null;

    /// <summary>The step Continue goes to, or null on the last.</summary>
    public OnboardingStep? Next => IsLastStep ? null : Step + 1;

    /// <summary>Continue. Stops at the end. Asks nothing (see the file's note).</summary>
    public void Advance()
    {
        if (Next is { } next) Go(next);
    }

    public void Back()
    {
        if (Previous is { } previous) Go(previous);
    }

    /// <summary>
    /// Says how it ended. Shown again, Open Settings is just Done (Settings is open already: that is where it was shown
    /// from).
    /// </summary>
    public void Finish(OnboardingEnding ending) =>
        _onFinish(FirstRun ? ending : ending == OnboardingEnding.OpenSettings ? OnboardingEnding.Done : ending);

    /// <summary>The buttons at the foot of the step on screen, in reading order (the primary one last).</summary>
    public IReadOnlyList<OnboardingButton> Buttons
    {
        get
        {
            var buttons = new List<OnboardingButton>();
            if (CanGoBack) buttons.Add(OnboardingButton.Back);
            if (!IsLastStep) buttons.Add(OnboardingButton.Continue);
            else if (FirstRun)
            {
                buttons.Add(OnboardingButton.Done);
                buttons.Add(OnboardingButton.OpenSettings);
            }
            else buttons.Add(OnboardingButton.Done);
            return buttons;
        }
    }

    /// <summary>What Enter presses: the last of <see cref="Buttons"/>.</summary>
    public OnboardingButton DefaultButton => Buttons[^1];

    /// <summary>Presses a footer button.</summary>
    public void Press(OnboardingButton button)
    {
        switch (button)
        {
            case OnboardingButton.Back: Back(); break;
            case OnboardingButton.Continue: Advance(); break;
            case OnboardingButton.Done: Finish(OnboardingEnding.Done); break;
            case OnboardingButton.OpenSettings: Finish(OnboardingEnding.OpenSettings); break;
        }
    }

    private void Go(OnboardingStep target)
    {
        var from = Step;
        if (from == target) return;
        Step = target;
        StepChanged?.Invoke(this, new OnboardingStepChange(from, target));
    }
}

/// <summary>The footer's buttons.</summary>
public enum OnboardingButton
{
    Back,
    Continue,
    Done,
    OpenSettings,
}
