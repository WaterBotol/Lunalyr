// The song title card's colours, ported from the Mac's OpeningTitle.Colours (43ce914, Lunalyr's own): white, or a colour
// of your own for each line.

using System.Globalization;
using Lunalyr.Core.Colour;

namespace Lunalyr.Core.Compositions;

/// <summary>
/// The title card's colours (the owner, 20 Nov 2026): white, or a colour of your own for each line (the title with its
/// reading, the artist, the album). Never the lyrics' colour, so the card looks the same whatever the lyrics do; each
/// line glows in its own colour. Kept app-wide, like the card's place. Kept as picked: no lightness floor.
/// </summary>
public readonly record struct OpeningTitleColours(SrgbColour Title, SrgbColour Artist, SrgbColour Album)
{
    /// <summary>The colour each line starts with, as <c>#RRGGBB</c> (the Mac's <c>OpeningTitle.whiteHex</c>).</summary>
    public const string WhiteHex = "#FFFFFF";

    private static readonly SrgbColour WhiteColour = new(1, 1, 1);

    /// <summary>The card as it ships: every line white, glowing white.</summary>
    public static OpeningTitleColours White { get; } = new(WhiteColour, WhiteColour, WhiteColour);

    /// <summary>White unless <paramref name="custom"/> is on; a colour that cannot be read is white.</summary>
    public static OpeningTitleColours Resolved(bool custom, string? title, string? artist, string? album) =>
        custom ? new(Read(title) ?? WhiteColour, Read(artist) ?? WhiteColour, Read(album) ?? WhiteColour) : White;

    /// <summary><c>#RRGGBB</c> (the hash optional, surrounding spaces ignored) as sRGB, or null.</summary>
    public static SrgbColour? Read(string? hex)
    {
        var text = (hex ?? "").Trim();
        if (text.StartsWith('#')) text = text[1..];
        if (text.Length != 6 || !uint.TryParse(text, NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out var value))
            return null;
        return new SrgbColour(((value >> 16) & 0xFF) / 255.0, ((value >> 8) & 0xFF) / 255.0, (value & 0xFF) / 255.0);
    }

    /// <summary>A stored colour, tidied: <c>#RRGGBB</c> in capitals, or white when it cannot be read.</summary>
    public static string Normalised(string? hex) => Read(hex) is null ? WhiteHex : "#" + (hex ?? "").Trim().TrimStart('#').ToUpperInvariant();

    /// <summary><paramref name="colour"/> as <c>#RRGGBB</c>.</summary>
    public static string Hex(SrgbColour colour)
    {
        static int Byte(double v) => (int)Math.Round(Math.Clamp(v, 0, 1) * 255);
        return $"#{Byte(colour.R):X2}{Byte(colour.G):X2}{Byte(colour.B):X2}";
    }
}
