// The song's title in Karaoke mode, ported from the Mac's KaraokeTitle.swift (23fe510, 2f93017; Lunalyr's own lines).
// Karaoke's rows sit where the usual title card goes, so in Karaoke mode the title moves: a card in the middle through
// the intro, the title large with the artist under it and a short rule in the look's colour between them, gone half a
// second before the first line comes in; then "Title · Artist", small, in a top corner for the rest of the song. A song
// that starts singing at once (under two seconds to the first line) has no card, only the corner. Everything is a pure
// function of the song's time. Drawn on the wallpaper only, not in the floating lyrics.

using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Compositions;

/// <summary>The karaoke title's timing and placement (the Mac's <c>KaraokeTitle</c>).</summary>
public static class KaraokeTitle
{
    /// <summary>The card needs this long before the first line comes in, or there is none.</summary>
    public const double Shortest = 2.0;
    /// <summary>The card has gone this long before the first line comes in.</summary>
    public const double Clearance = 0.5;
    public const double FadeIn = 0.45, FadeOut = 0.5;
    /// <summary>The card rises into place over this long, from 0.015 of the height below.</summary>
    public const double Rise = 0.8, RiseShare = 0.015;
    /// <summary>The corner fades in over this long, as the card leaves.</summary>
    public const double CornerFade = 0.5;
    /// <summary>Without timed lines, how long the card stays.</summary>
    public const double UntimedCard = 8.0;

    /// <summary>The title's baseline (share of the height), and the artist's below it.</summary>
    public const double TitleBaseline = 0.43, ArtistDrop = 0.09;
    /// <summary>The corner's inset from the side (share of width) and top (share of height).</summary>
    public const double CornerSide = 0.035, CornerTop = 0.065;
    /// <summary>The card's lines fit this share of the width; the corner title this share.</summary>
    public const double CardRoom = 0.86, CornerRoom = 0.45;
    /// <summary>The rule: this share of the width at full length, drawn out from 0.2 s over 0.6 s, 0.034 of the height under the title, 0.006 thick (at least 2).</summary>
    public const double RuleShare = 0.12, RuleFrom = 0.2, RuleSpan = 0.6, RuleDrop = 0.034, RuleThickness = 0.006;
    /// <summary>The corner title's opacity at full strength.</summary>
    public const double CornerOpacity = 0.92;

    /// <summary>When the card has gone, or null for no card.</summary>
    public static double? CardEnd(double? firstAppear, KaraokeTitleMode mode)
    {
        if (!mode.Intro()) return null;
        if (firstAppear is not { } first) return UntimedCard;
        var end = first - Clearance;
        return end >= Shortest ? end : null;
    }

    /// <summary>The card's strength at <paramref name="time"/> (0 when there is none).</summary>
    public static double Card(double time, double? end)
    {
        if (end is not { } e || !(time < e)) return 0;
        return Easing.Smoothstep(time / FadeIn) * (1 - Easing.Smoothstep((time - e + FadeOut) / FadeOut));
    }

    /// <summary>The corner title's strength at <paramref name="time"/>.</summary>
    public static double Corner(double time, double? end, KaraokeTitleMode mode)
    {
        if (!mode.Corner()) return 0;
        var from = end is { } e ? e - 0.1 : 0;
        return Easing.Smoothstep((time - from) / CornerFade);
    }

    /// <summary>Whether the title is moving at <paramref name="time"/> (so the layer draws every frame).</summary>
    public static bool Moves(double time, double? firstAppear, KaraokeTitleMode mode)
    {
        var end = CardEnd(firstAppear, mode);
        if (end is { } e)
        {
            if (time >= -0.05 && time <= Math.Max(FadeIn, Rise) + 0.05) return true;
            if (time >= e - FadeOut - 0.05 && time <= e + 0.05) return true;
        }
        if (mode.Corner())
        {
            var from = end is { } f ? f - 0.1 : 0;
            if (time >= from - 0.05 && time <= from + CornerFade + 0.05) return true;
        }
        return false;
    }

    /// <summary>
    /// The first moment at or after <paramref name="time"/> when the title moves (for the frame clock's rest), infinity
    /// when it never moves again.
    /// </summary>
    public static double NextMove(double time, double? firstAppear, KaraokeTitleMode mode)
    {
        if (Moves(time, firstAppear, mode)) return time;
        var end = CardEnd(firstAppear, mode);
        var next = double.PositiveInfinity;
        void Consider(double from)
        {
            if (from > time) next = Math.Min(next, from);
        }
        if (end is { } e)
        {
            Consider(-0.05);
            Consider(e - FadeOut - 0.05);
        }
        if (mode.Corner()) Consider((end is { } f ? f - 0.1 : 0) - 0.05);
        return next;
    }

    /// <summary>The corner title's text: "Title  ·  Artist", or the title alone.</summary>
    public static string CornerText(string title, string? artist) =>
        string.IsNullOrWhiteSpace(artist) ? title : $"{title}  ·  {artist}";
}
