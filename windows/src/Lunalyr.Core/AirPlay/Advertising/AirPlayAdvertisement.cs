// What the receiver publishes over mDNS: the _airplay._tcp and _raop._tcp TXT records, the RAOP instance name, and
// the TXT wire form (each "key=value" prefixed by its length byte), which /info also returns as txtAirPlay.

using System.Text;

namespace Lunalyr.Core.AirPlay.Advertising;

/// <summary>Everything the advertisement depends on.</summary>
/// <param name="Name">The display name senders list ("Lunalyr").</param>
/// <param name="Identity">The kept identity.</param>
/// <param name="AppVersion">The app's version, sent as fv.</param>
/// <param name="InUse">True while a sender holds the receiver (statusFlags bit 17).</param>
public sealed record AirPlayAdvertisement(string Name, AirPlayIdentity Identity, string AppVersion, bool InUse = false)
{
    /// <summary>The model name senders see.</summary>
    public const string Model = "Lunalyr";

    /// <summary>The AirPlay source version we claim (the AirTunes/366.0 of the RTSP Server header).</summary>
    public const string SourceVersion = "366.0";

    public const string ProtocolVersion = "1.1";

    public const string AirPlayService = "_airplay._tcp";
    public const string RaopService = "_raop._tcp";

    public uint StatusFlags => AirPlayStatusFlags.For(InUse);

    /// <summary>The _raop._tcp instance name: "&lt;DEVICEID hex&gt;@&lt;name&gt;".</summary>
    public string RaopInstanceName => Identity.DeviceIdHex + "@" + Name;

    /// <summary>The _airplay._tcp TXT record, in order.</summary>
    public IReadOnlyList<KeyValuePair<string, string>> AirPlayTxt()
    {
        var flags = AirPlayStatusFlags.Text(StatusFlags);
        var pi = Identity.Pi.ToString("D");
        return
        [
            new("acl", "0"),
            new("deviceid", Identity.DeviceIdText),
            new("fex", AirPlayFeatures.Extended),
            new("features", AirPlayFeatures.TxtValue),
            new("flags", flags),
            new("gid", pi),
            new("igl", "0"),
            new("gcgl", "0"),
            new("model", Model),
            new("protovers", ProtocolVersion),
            new("pi", pi),
            new("psi", Identity.Psi.ToString("D")),
            new("pk", Identity.PublicKeyHex),
            new("srcvers", SourceVersion),
            new("fv", AppVersion),
        ];
    }

    /// <summary>The _raop._tcp TXT record, in order.</summary>
    public IReadOnlyList<KeyValuePair<string, string>> RaopTxt() =>
    [
        new("cn", "0,1"),
        new("da", "true"),
        new("et", "0,1"),
        new("ft", AirPlayFeatures.TxtValue),
        new("fv", AppVersion),
        new("sf", AirPlayStatusFlags.Text(StatusFlags)),
        new("md", "0,1,2"),
        new("am", Model),
        new("pk", Identity.PublicKeyHex),
        new("tp", "UDP"),
        new("vn", "65537"),
        new("vs", SourceVersion),
    ];

    /// <summary>A TXT record's wire form: each "key=value" as UTF-8 after its length byte.</summary>
    public static byte[] EncodeTxt(IEnumerable<KeyValuePair<string, string>> entries)
    {
        ArgumentNullException.ThrowIfNull(entries);
        var output = new List<byte>();
        foreach (var (key, value) in entries)
        {
            var bytes = Encoding.UTF8.GetBytes(key + "=" + value);
            if (bytes.Length > 255) throw new ArgumentException($"TXT entry \"{key}\" is longer than 255 bytes.", nameof(entries));
            output.Add((byte)bytes.Length);
            output.AddRange(bytes);
        }
        return [.. output];
    }
}
