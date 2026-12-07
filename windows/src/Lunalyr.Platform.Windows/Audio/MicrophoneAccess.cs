// Whether Windows lets Lunalyr use a microphone: the Mac asks for microphone permission (AVCaptureDevice); an
// unpackaged Windows app has nothing to ask, only switches the user set in Settings › Privacy & security › Microphone.
// They are read (never written) from the capability consent store: the device-wide switch (HKLM and HKCU) and "Let
// desktop apps access your microphone" (HKCU's NonPackaged). Anything unreadable counts as allowed; a refusal
// Windows makes anyway surfaces when the microphone is opened (E_ACCESSDENIED), with the same message.

using Microsoft.Win32;

namespace Lunalyr.Platform.Audio;

/// <summary>Windows' microphone privacy switches, read only.</summary>
public static class MicrophoneAccess
{
    private const string Store = @"Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone";

    public const string DeniedMessage =
        "Microphone access is off for desktop apps. Turn on “Let desktop apps access your microphone” in Windows Settings › Privacy & security › Microphone.";

    /// <summary>Whether the switches let a desktop app use the microphone. Reads the registry; changes nothing.</summary>
    public static bool Allowed() =>
        Decide(Read(Registry.LocalMachine, Store), Read(Registry.CurrentUser, Store), Read(Registry.CurrentUser, Store + @"\NonPackaged"));

    /// <summary>
    /// The decision from the consent store's values ("Allow", "Deny" or absent): the device-wide switch, the user's own
    /// and the desktop apps' switch. Only an explicit "Deny" refuses.
    /// </summary>
    internal static bool Decide(string? machine, string? user, string? desktopApps) =>
        !Denied(machine) && !Denied(user) && !Denied(desktopApps);

    private static bool Denied(string? value) => string.Equals(value?.Trim(), "Deny", StringComparison.OrdinalIgnoreCase);

    private static string? Read(RegistryKey hive, string path)
    {
        try
        {
            using var key = hive.OpenSubKey(path, writable: false);
            return key?.GetValue("Value") as string;
        }
        catch (Exception ex) when (ex is System.Security.SecurityException or UnauthorizedAccessException or IOException)
        {
            return null;
        }
    }
}
