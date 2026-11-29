// Cover art senders push with SET_PARAMETER: the body is the image itself (image/jpeg, image/png…), and an empty body
// means the track has none.

namespace Lunalyr.Core.AirPlay.Metadata;

/// <summary>Cover art as sent. <see cref="IsCleared"/> when the sender says there is none.</summary>
public sealed record AirPlayArtwork(string ContentType, byte[] Bytes)
{
    public bool IsCleared => Bytes.Length == 0;

    /// <summary>True for the content types that carry artwork (anything starting "image").</summary>
    public static bool IsArtworkType(string? contentType) =>
        contentType is not null && contentType.StartsWith("image", StringComparison.OrdinalIgnoreCase);

    /// <summary>The artwork in a SET_PARAMETER body, or null when its content type isn't an image.</summary>
    public static AirPlayArtwork? FromBody(string? contentType, byte[] body)
    {
        ArgumentNullException.ThrowIfNull(body);
        return IsArtworkType(contentType) ? new AirPlayArtwork(contentType!, body) : null;
    }
}
