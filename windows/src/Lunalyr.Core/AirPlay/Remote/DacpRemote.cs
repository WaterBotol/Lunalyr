// DACP, the sender's remote control: an AirPlay sender that can be controlled from the receiver sends two RTSP headers,
// DACP-ID (a 64-bit id in hex) and Active-Remote (a number the sender checks on each command). It publishes a Bonjour
// service iTunes_Ctrl_<DACP-ID>._dacp._tcp on its own HTTP port, and takes GET /ctrl-int/1/<command> there with the
// Active-Remote header. Protocol facts as shairport-sync (MIT-style) uses them (rtsp.c reads the headers on GET /info and
// the AirPlay 2 SETUP), written down and implemented in Lunalyr's own structure; nothing was translated.
// Active-Remote is a credential for the phone's remote control: it is never logged, and the types below keep it out of
// their ToString.

using System.Globalization;

namespace Lunalyr.Core.AirPlay.Remote;

/// <summary>What a sender gave for its remote control: its DACP-ID and the Active-Remote value its commands need.</summary>
public sealed class DacpRemote : IEquatable<DacpRemote>
{
    /// <summary>The RTSP header naming the sender's remote-control service.</summary>
    public const string DacpIdHeader = "DACP-ID";

    /// <summary>The RTSP header (and HTTP header on each command) the sender checks.</summary>
    public const string ActiveRemoteHeader = "Active-Remote";

    /// <summary>The Bonjour service type senders publish their remote control under.</summary>
    public const string ServiceType = "_dacp._tcp";

    public DacpRemote(string dacpId, string activeRemote)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(dacpId);
        ArgumentException.ThrowIfNullOrWhiteSpace(activeRemote);
        DacpId = dacpId.Trim();
        ActiveRemote = activeRemote.Trim();
    }

    /// <summary>The sender's DACP-ID, upper-case hex as it sent it ("1A2B3C4D5E6F7081").</summary>
    public string DacpId { get; }

    /// <summary>The Active-Remote value. Never log it.</summary>
    public string ActiveRemote { get; }

    /// <summary>The Bonjour instance label: "iTunes_Ctrl_" + DACP-ID.</summary>
    public string InstanceName => "iTunes_Ctrl_" + DacpId;

    /// <summary>The full instance name to resolve: "iTunes_Ctrl_&lt;DACP-ID&gt;._dacp._tcp.local".</summary>
    public string ServiceName => InstanceName + "." + ServiceType + ".local";

    /// <summary>
    /// The pair from a request's headers, or null when either is missing or empty. The DACP-ID must be hex (it names a
    /// Bonjour instance) and Active-Remote a decimal number (as senders send it); anything else is ignored.
    /// </summary>
    public static DacpRemote? FromHeaders(string? dacpId, string? activeRemote)
    {
        if (string.IsNullOrWhiteSpace(dacpId) || string.IsNullOrWhiteSpace(activeRemote)) return null;
        var id = dacpId.Trim();
        var remote = activeRemote.Trim();
        if (id.Length > 16 || !id.All(char.IsAsciiHexDigit)) return null;
        if (!uint.TryParse(remote, NumberStyles.None, CultureInfo.InvariantCulture, out _)) return null;
        return new DacpRemote(id, remote);
    }

    public bool Equals(DacpRemote? other) =>
        other is not null && string.Equals(DacpId, other.DacpId, StringComparison.OrdinalIgnoreCase)
        && string.Equals(ActiveRemote, other.ActiveRemote, StringComparison.Ordinal);

    public override bool Equals(object? obj) => Equals(obj as DacpRemote);

    public override int GetHashCode() => HashCode.Combine(DacpId.ToUpperInvariant(), ActiveRemote);

    /// <summary>The DACP-ID only: Active-Remote never reaches a log line.</summary>
    public override string ToString() => $"DACP-ID {DacpId} (Active-Remote known)";
}

/// <summary>The DACP commands Lunalyr sends.</summary>
public enum DacpCommandKind
{
    Play,
    Pause,
    PlayPause,
    NextItem,
    PreviousItem,
    Seek,
}

/// <summary>One remote-control command: its kind and, for a seek, where to (song time).</summary>
public readonly record struct DacpCommand(DacpCommandKind Kind, TimeSpan Position = default)
{
    public static DacpCommand Play => new(DacpCommandKind.Play);

    public static DacpCommand Pause => new(DacpCommandKind.Pause);

    public static DacpCommand PlayPause => new(DacpCommandKind.PlayPause);

    public static DacpCommand NextItem => new(DacpCommandKind.NextItem);

    public static DacpCommand PreviousItem => new(DacpCommandKind.PreviousItem);

    /// <summary>A seek to <paramref name="position"/> (negative positions seek to the start).</summary>
    public static DacpCommand SeekTo(TimeSpan position) => new(DacpCommandKind.Seek, position < TimeSpan.Zero ? TimeSpan.Zero : position);

    /// <summary>The command's name for the log ("pause", "seek to 83.5 s").</summary>
    public string Name => Kind switch
    {
        DacpCommandKind.Play => "play",
        DacpCommandKind.Pause => "pause",
        DacpCommandKind.PlayPause => "playpause",
        DacpCommandKind.NextItem => "nextitem",
        DacpCommandKind.PreviousItem => "previtem",
        _ => string.Create(CultureInfo.InvariantCulture, $"seek to {Position.TotalSeconds:0.###} s"),
    };

    /// <summary>
    /// The request target: "/ctrl-int/1/pause", or for a seek "/ctrl-int/1/setproperty?dacp.playingtime=83500" (whole
    /// milliseconds from the song's start).
    /// </summary>
    public string PathAndQuery => "/ctrl-int/1/" + Kind switch
    {
        DacpCommandKind.Play => "play",
        DacpCommandKind.Pause => "pause",
        DacpCommandKind.PlayPause => "playpause",
        DacpCommandKind.NextItem => "nextitem",
        DacpCommandKind.PreviousItem => "previtem",
        _ => string.Create(CultureInfo.InvariantCulture, $"setproperty?dacp.playingtime={(long)Math.Max(0, Math.Round(Position.TotalMilliseconds))}"),
    };

    /// <summary>A DACP reply status that means the sender took the command (204 No Content, or 200).</summary>
    public static bool IsSuccess(int status) => status is 200 or 204;
}
