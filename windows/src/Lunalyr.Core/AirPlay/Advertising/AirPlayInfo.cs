// The body of GET /info: a binary plist describing the receiver, which senders fetch before pairing.

using Lunalyr.Core.AirPlay.Plist;

namespace Lunalyr.Core.AirPlay.Advertising;

/// <summary>Builds the /info dictionary.</summary>
public static class AirPlayInfo
{
    /// <summary>"vv" in /info. The spec suggested 2 but shairport-sync, which real senders accept, sends 0.</summary>
    public const int VolumeVersion = 0;

    /// <summary>volumeControlType in /info: shairport-sync's default, 3.</summary>
    public const int VolumeControlType = 3;

    /// <summary>ALAC 44100 Hz, 16-bit, stereo.</summary>
    public const ulong AlacFormat = 0x40000;

    /// <summary>AAC-LC 44100 Hz, float 24-bit, stereo.</summary>
    public const ulong AacLcFormat = 0x400000;

    /// <param name="advertisement">Name, identity and in-use state.</param>
    /// <param name="senderAddress">The asking sender's "ip:port".</param>
    /// <param name="initialVolume">The volume we start at, in dB.</param>
    public static PlistDictionary Build(AirPlayAdvertisement advertisement, string senderAddress, double initialVolume)
    {
        ArgumentNullException.ThrowIfNull(advertisement);
        ArgumentNullException.ThrowIfNull(senderAddress);
        var identity = advertisement.Identity;
        return new PlistDictionary
        {
            { "features", AirPlayFeatures.Value },
            { "featuresEx", AirPlayFeatures.Extended },
            { "statusFlags", (ulong)advertisement.StatusFlags },
            { "deviceID", identity.DeviceIdText },
            { "pi", identity.Pi.ToString("D") },
            { "psi", identity.Psi.ToString("D") },
            { "name", advertisement.Name },
            { "model", AirPlayAdvertisement.Model },
            { "pk", identity.PublicKey },
            { "srcvers", AirPlayAdvertisement.SourceVersion },
            { "protocolVersion", AirPlayAdvertisement.ProtocolVersion },
            { "initialVolume", initialVolume },
            { "vv", VolumeVersion },
            { "volumeControlType", VolumeControlType },
            { "senderAddress", senderAddress },
            {
                "supportedFormats", new PlistDictionary
                {
                    { "audioStream", AlacFormat },
                    { "bufferStream", AacLcFormat | AlacFormat },
                }
            },
            { "txtAirPlay", AirPlayAdvertisement.EncodeTxt(advertisement.AirPlayTxt()) },
            {
                "playbackCapabilities", new PlistDictionary
                {
                    { "supportsInterstitials", false },
                    { "supportsFPSSecureStop", false },
                    { "supportsUIForAudioOnlyContent", false },
                }
            },
            { "canRecordScreenStream", false },
            { "keepAliveSendStatsAsBody", false },
            { "screenDemoMode", false },
        };
    }
}
