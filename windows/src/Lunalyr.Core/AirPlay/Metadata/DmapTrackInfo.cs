// Track metadata senders push with SET_PARAMETER as application/x-dmap-tagged: an 8-byte outer container header (tag +
// length), then items of [4-byte tag][4-byte big-endian length][value]. Unknown tags are skipped; a length that runs
// past the end stops parsing with what was read so far.

using System.Buffers.Binary;
using System.Text;

namespace Lunalyr.Core.AirPlay.Metadata;

/// <summary>What a DMAP metadata body says about the track. Missing items are null.</summary>
public sealed record DmapTrackInfo(
    string? Title = null,
    string? Artist = null,
    string? Album = null,
    string? AlbumArtist = null,
    string? Genre = null,
    uint? DurationMilliseconds = null,
    ulong? PersistentId = null)
{
    /// <summary>The duration as a TimeSpan, when the sender gave one.</summary>
    public TimeSpan? Duration => DurationMilliseconds is { } ms ? TimeSpan.FromMilliseconds(ms) : null;

    /// <summary>Reads a DMAP body. Never throws; malformed input yields what could be read.</summary>
    public static DmapTrackInfo Parse(ReadOnlySpan<byte> body)
    {
        const int header = 8;
        var info = new DmapTrackInfo();
        if (body.Length < header) return info;
        var at = header;
        while (body.Length - at >= header)
        {
            var tag = Encoding.ASCII.GetString(body.Slice(at, 4));
            var length = BinaryPrimitives.ReadUInt32BigEndian(body[(at + 4)..]);
            at += header;
            if (length > (uint)(body.Length - at)) break;
            var value = body.Slice(at, (int)length);
            at += (int)length;
            info = tag switch
            {
                "minm" => info with { Title = Text(value) },
                "asar" => info with { Artist = Text(value) },
                "asal" => info with { Album = Text(value) },
                "asaa" => info with { AlbumArtist = Text(value) },
                "asgn" => info with { Genre = Text(value) },
                "astm" when value.Length == 4 => info with { DurationMilliseconds = BinaryPrimitives.ReadUInt32BigEndian(value) },
                "mper" when value.Length == 8 => info with { PersistentId = BinaryPrimitives.ReadUInt64BigEndian(value) },
                _ => info,
            };
        }
        return info;
    }

    private static string Text(ReadOnlySpan<byte> value) => Encoding.UTF8.GetString(value).TrimEnd('\0');
}
