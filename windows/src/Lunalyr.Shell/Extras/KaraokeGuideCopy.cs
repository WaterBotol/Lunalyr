// The Karaoke how-to's words: the Mac's KaraokeGuideCopy (KaraokeGuide.swift, Test Build 179, a0868de; Lunalyr's own
// lines, blame-checked against a99fd65: none), in Windows terms: "this PC", and Lunalyr's own Receive AirPlay switch for
// macOS's AirPlay Receiver in System Settings.

namespace Lunalyr.Shell.Extras;

/// <summary>One step of the how-to.</summary>
public sealed record KaraokeGuideStep(string Title, string Detail);

/// <summary>The words of the how-to, kept together so tests and Narrator read the same.</summary>
public static class KaraokeGuideCopy
{
    public const string Title = "Sing along with Karaoke";

    public const string Lead = "Windows can’t lower a song’s vocals by itself. Play the song where it can, and Lunalyr shows the words.";

    public static IReadOnlyList<KaraokeGuideStep> Steps { get; } =
    [
        new("Turn on Sing on an iPhone or iPad", "Play the song in Apple Music, then turn on Sing to lower the vocals."),
        new("AirPlay it to this PC",
            "Open Control Center, tap AirPlay and choose Lunalyr. If Lunalyr isn’t listed, turn on Receive AirPlay in Lunalyr’s Settings."),
        new("Lunalyr follows along",
            "While Karaoke is on, Player is set to AirPlay and the words appear in time. Your player comes back when you turn Karaoke off."),
    ];

    /// <summary>The line about videos (the Mac's <c>youTube</c>).</summary>
    public const string Video = "A karaoke or instrumental video works too: play it in a browser on this PC, and Lunalyr follows it the same way.";

    public const string DontShow = "Don’t show this again";

    public const string Done = "Done";

    /// <summary>Where it can be opened again: Settings, next to Karaoke, and the tray while Karaoke is on.</summary>
    public const string Reopen = Flyout.FlyoutText.HowToSingAlong;

    /// <summary>What Narrator reads for step <paramref name="index"/> (0-based): "Step 1: … . …".</summary>
    public static string Spoken(int index)
    {
        var step = Steps[index];
        return $"Step {index + 1}: {step.Title}. {step.Detail}";
    }
}
