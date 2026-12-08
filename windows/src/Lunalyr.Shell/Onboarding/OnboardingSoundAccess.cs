// The Sound step's two rows (the Mac's OnboardingSoundAccess.swift, 92d22c7; Lunalyr's own lines, blame-checked against
// a99fd65: none), in Windows' terms. The Mac asks macOS about the microphone and system audio, on a row's Allow Access…
// or on Continue. Windows has nothing to ask:
//
//     System audio   any app may hear what the PC plays (WASAPI loopback): always allowed, no prompt, no switch
//     Microphone     no prompt for a desktop app either; Windows' privacy switches decide (MicrophoneAccess.Allowed,
//                    which only reads them), and the row's Open Privacy Settings opens ms-settings:privacy-microphone
//
// Looking reads the switches and nothing else: no microphone or audio device is opened, no setting is changed, and
// Windows Settings opens only from the button.

namespace Lunalyr.Shell.Onboarding;

/// <summary>Whether Windows lets desktop apps use the microphone.</summary>
public enum OnboardingMicrophone
{
    Allowed,

    /// <summary>Off in Privacy &amp; security › Microphone (the device's switch, the user's, or desktop apps').</summary>
    Denied,
}

/// <summary>One row of the Sound step: its name, what it is for, how it stands and whether it offers Open Privacy Settings.</summary>
public sealed record OnboardingSoundRow(string Title, string Purpose, string Summary, bool Allowed, bool OpensSettings);

/// <summary>
/// The Sound step's model: reads the microphone's switches when asked (<see cref="Refresh"/>), and opens Windows'
/// microphone privacy page only from <see cref="OpenMicrophoneSettings"/>. Both are given, so tests read fixed answers
/// and open nothing.
/// <code>
/// var sound = new OnboardingSoundAccess(MicrophoneAccess.Allowed, uri => Launcher.LaunchUriAsync(uri));
/// </code>
/// </summary>
public sealed class OnboardingSoundAccess
{
    /// <summary>Windows Settings › Privacy &amp; security › Microphone.</summary>
    public static readonly Uri MicrophoneSettings = new("ms-settings:privacy-microphone");

    private readonly Func<bool> _microphoneAllowed;
    private readonly Action<Uri> _open;

    /// <param name="microphoneAllowed">Reads Windows' microphone switches (the app's: <c>MicrophoneAccess.Allowed</c>).</param>
    /// <param name="open">Opens a Windows Settings page.</param>
    public OnboardingSoundAccess(Func<bool> microphoneAllowed, Action<Uri> open)
    {
        _microphoneAllowed = microphoneAllowed ?? throw new ArgumentNullException(nameof(microphoneAllowed));
        _open = open ?? throw new ArgumentNullException(nameof(open));
        Refresh();
    }

    public OnboardingMicrophone Microphone { get; private set; }

    /// <summary>Reads the switches again (the step appearing, the window coming back from Windows Settings). Asks nothing.</summary>
    public void Refresh()
    {
        bool allowed;
        try
        {
            allowed = _microphoneAllowed();
        }
        catch (Exception ex) when (ex is not OutOfMemoryException)
        {
            // An unreadable answer isn't a refusal: Windows refuses only with an explicit Deny.
            allowed = true;
        }
        Microphone = allowed ? OnboardingMicrophone.Allowed : OnboardingMicrophone.Denied;
    }

    /// <summary>Opens Windows' microphone privacy page; only the row's button calls it.</summary>
    public void OpenMicrophoneSettings() => _open(MicrophoneSettings);

    /// <summary>The rows, in the Mac's order: system audio, then the microphone.</summary>
    public IReadOnlyList<OnboardingSoundRow> Rows =>
    [
        new(OnboardingCopy.SystemAudioTitle, OnboardingCopy.SystemAudioPurpose, SystemAudioSummary, Allowed: true, OpensSettings: false),
        new(OnboardingCopy.MicrophoneTitle, OnboardingCopy.MicrophonePurpose, Summary(Microphone), Microphone == OnboardingMicrophone.Allowed,
            OpensSettings: Microphone == OnboardingMicrophone.Denied),
    ];

    /// <summary>System audio needs no permission on Windows.</summary>
    public const string SystemAudioSummary = "Allowed. Windows doesn’t ask about it.";

    public static string Summary(OnboardingMicrophone microphone) => microphone == OnboardingMicrophone.Allowed
        ? "Allowed."
        : "Off for desktop apps. Turn on “Let desktop apps access your microphone” in Privacy & security › Microphone.";
}
