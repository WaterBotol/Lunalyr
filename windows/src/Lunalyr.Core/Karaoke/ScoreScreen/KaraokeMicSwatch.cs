// Each mic's colour (the Mac's KaraokeMicSwatch, KaraokeControlsView.swift, b9f8b37; Lunalyr's own lines): karaoke blue
// for Mic 1, then three more in pick order, wrapping. Shared by the strip, the cards, the night stats and Karaoke
// Controls' rows, so a singer is one colour everywhere.

using Lunalyr.Core.Karaoke.Scoring;

namespace Lunalyr.Core.Karaoke.ScoreScreen;

/// <summary>A colour as sRGB components 0–1.</summary>
public readonly record struct KaraokeSwatch(double Red, double Green, double Blue)
{
    /// <summary>A colour from hue, saturation and brightness (each 0–1), as SwiftUI's <c>Color(hue:saturation:brightness:)</c>.</summary>
    public static KaraokeSwatch FromHsb(double hue, double saturation, double brightness)
    {
        var h = (hue - Math.Floor(hue)) * 6;
        var i = (int)Math.Floor(h);
        var f = h - i;
        var p = brightness * (1 - saturation);
        var q = brightness * (1 - saturation * f);
        var t = brightness * (1 - saturation * (1 - f));
        return (i % 6) switch
        {
            0 => new(brightness, t, p),
            1 => new(q, brightness, p),
            2 => new(p, brightness, t),
            3 => new(p, q, brightness),
            4 => new(t, p, brightness),
            _ => new(brightness, p, q),
        };
    }
}

/// <summary>The mics' colours.</summary>
public static class KaraokeMicSwatch
{
    /// <summary>Karaoke blue (Render's <c>KaraokeStage.KaraokeBlue</c>), then teal, violet and a pale sky.</summary>
    public static readonly IReadOnlyList<KaraokeSwatch> Colours =
    [
        new(0.16, 0.45, 1.0),
        KaraokeSwatch.FromHsb(0.49, 0.85, 0.92),
        KaraokeSwatch.FromHsb(0.75, 0.62, 1.0),
        KaraokeSwatch.FromHsb(0.56, 0.35, 1.0),
    ];

    /// <summary>The colour of the mic at <paramref name="index"/> (0-based, in pick order).</summary>
    public static KaraokeSwatch Colour(int index) => Colours[KaraokeMicPick.ColourIndex(Math.Max(0, index), Colours.Count)];
}
