// Receive AirPlay (Windows only: the Mac's AirPlay Receiver is macOS's own) and the Karaoke swap's memory, the Mac's
// KaraokePlayerSwap keys (KaraokeGuide.swift, Test Build 179, a0868de, Lunalyr's own lines) without "custom.".

using System.Text.Json.Serialization;

namespace Lunalyr.Shell.Settings;

public sealed partial record AppSettings
{
    /// <summary>
    /// Settings › General › Receive AirPlay (Windows only): Lunalyr's own AirPlay 2 receiver, so an iPhone, iPad or Mac can
    /// play to this PC and Lunalyr shows the lyrics. Off by default: on, it opens a port and advertises on the network.
    /// </summary>
    public bool AirPlayReceiver { get; init; }

    /// <summary>
    /// The player chosen before Karaoke switched it to AirPlay (Mac <c>custom.karaoke.playerBefore</c>), put back when
    /// Karaoke goes off; null (and not written) when nothing is remembered.
    /// </summary>
    [JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)]
    public string? KaraokePlayerBefore { get; init; }

    /// <summary>"Don’t show this again" on the Karaoke how-to (Mac <c>custom.karaoke.guideHidden</c>).</summary>
    public bool KaraokeGuideHidden { get; init; }

    /// <summary>Receive AirPlay on or off.</summary>
    public AppSettings WithAirPlayReceiver(bool on) => this with { AirPlayReceiver = on };
}
