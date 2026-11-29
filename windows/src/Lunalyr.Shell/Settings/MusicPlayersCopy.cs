// Settings › General › Music: the Music player card's line and Receive AirPlay (Windows only: the Mac's AirPlay
// Receiver is macOS's own), with the Mac's AirPlay idle words (TB179) where the AirPlay choice is followed.

using Lunalyr.Core.NowPlaying;
using Lunalyr.Shell.Flyout;

namespace Lunalyr.Shell.Settings;

public static class MusicPlayersCopy
{
    /// <summary>Lunalyr's own AirPlay receiver (airPlayReceiver).</summary>
    public const string ReceiveAirPlay = "Receive AirPlay";

    public const string ReceiveAirPlayDescription =
        "Lets an iPhone, iPad or Mac play to this PC: choose Lunalyr in its AirPlay list. Lunalyr plays the sound and shows the lyrics. Windows may ask to let Lunalyr use your network.";

    /// <summary>The short note under the switch while it is on but not receiving (the controller's AirPlayProblem), or null.</summary>
    public static string? ReceiveAirPlayNote(string? problem) => string.IsNullOrWhiteSpace(problem) ? null : problem;

    /// <summary>
    /// The Music player card's line: what is followed now ("Following Spotify: Midnight Rain."), and how Automatic picks;
    /// with AirPlay chosen and nothing playing, the Mac's "Following AirPlay" and its prompt.
    /// </summary>
    /// <param name="player">The followed player's name, or null with nothing followed.</param>
    /// <param name="title">The song it plays, or null.</param>
    /// <param name="choice">The player choice.</param>
    /// <param name="receiverOn">Receive AirPlay is on.</param>
    public static string PlayerDescription(string? player, string? title, string? choice, bool receiverOn)
    {
        var airPlay = PlayerChoice.Normalize(choice) == PlayerChoice.AirPlay;
        var now = player is not null
            ? $"Following {player}{(title is not null ? $": {title}" : "")}."
            : airPlay ? $"{FlyoutText.FollowingAirPlay}. {(receiverOn ? FlyoutText.AirPlayIdlePrompt + "." : "Turn on Receive AirPlay below.")}"
            : "No player is sharing what it plays right now.";
        return airPlay ? now : $"{now} Automatic follows whichever player is playing.";
    }
}
