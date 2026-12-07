// The instrumental break as three typing dots (the Mac's InterludeDots.swift, fbce9a6 and d41c2ee): as in Text messages'
// typing bubble but large and without the bubble, in the lyric colours. They light and hop in turn; with audio capture on
// the music's level and onsets swell them (60 ms attack, 250 ms release). They grow in, gather a little in the last two
// seconds before the next line, then shrink and fade into its first word. Everything drawn is worked out here, as pure
// functions of the cue, so it can be tested.
//
// Windows keeps the dots' colours out of the ink director (the Mac stores them on LyricInk.interludeDots): they are
// worked out from the ink at draw time, by the Mac's rules (Colours below).

using Lunalyr.Core.Colour;
using Lunalyr.Core.Lyrics.Timing;

namespace Lunalyr.Core.Motion;

public static class InterludeDots
{
    // ---- Size and turn ----

    /// <summary>A dot's diameter: this share of the layout's type size, 22…84 pt.</summary>
    public const double SizeFactor = 0.55;
    public const double MinDot = 22.0;
    public const double MaxDot = 84.0;

    /// <summary>Between dots, in dots.</summary>
    public const double Gap = 0.55;

    /// <summary>How high one hops, in dots.</summary>
    public const double Hop = 0.5;

    /// <summary>One dot's whole turn (s): Text messages' typing bubble's, a little slower at this size.</summary>
    public const double Turn = 1.35;

    /// <summary>How far each dot starts after the last (s).</summary>
    public const double Stagger = 0.2;

    /// <summary>A dot at rest is this lit; 0.7 with Increase Contrast.</summary>
    public const double Dimmest = 0.45;
    public const double DimmestIncreasedContrast = 0.7;

    /// <summary>The box the dots are drawn in, in dots: 5.6 wide, 2.6 high.</summary>
    public const double BoxWidth = 5.6, BoxHeight = 2.6;

    /// <summary>The dot's diameter in points for the layout's type size in points.</summary>
    public static double Dot(double baseSize) => Math.Min(MaxDot, Math.Max(MinDot, baseSize * SizeFactor));

    /// <summary>0…1: how far up its hop (and how lit) dot <paramref name="index"/> is.</summary>
    public static double Wave(int index, double elapsed)
    {
        var phase = (elapsed - index * Stagger) / Turn;
        return phase > 0 ? Math.Max(0, Math.Sin(2 * Math.PI * phase)) : 0;
    }

    // ---- Audio ----

    /// <summary>Level and onset smoothing: rise in <see cref="Attack"/> seconds, fall in <see cref="Release"/>.</summary>
    public const double Attack = 0.06;
    public const double Release = 0.25;

    /// <summary>Dot radius: up this much at full level, and this much on an onset.</summary>
    public const double LevelDotGrowth = 0.12;
    public const double OnsetDotGrowth = 0.25;

    /// <summary>
    /// The raw targets from the analyser's levels: <c>level</c> from loudness and bass, <c>onset</c> from the beat pulse,
    /// both 0…1.
    /// </summary>
    public static (double Level, double Onset) Targets(double rms, double bass, double pulse) =>
        (Math.Min(1, Math.Max(0, rms * 2.6 + bass * 0.8)), Math.Min(1, Math.Max(0, pulse)));

    // ---- Focus ----

    /// <summary>The last seconds, before the hand-off, in which the dots gather.</summary>
    public const double FocusWindow = 2.0;

    /// <summary>At full focus they are this size.</summary>
    public const double FocusScale = 0.86;

    /// <summary>
    /// 0…1: how far the dots have gathered, over the <see cref="FocusWindow"/> (at most half the break) that ends as
    /// the hand-off begins. 0 when the break's end is unknown.
    /// </summary>
    public static double Focus(double elapsed, double? span)
    {
        if (span is not { } s) return 0;
        var end = s - WallpaperMotion.InterludeOut;
        var window = Math.Min(FocusWindow, 0.5 * s);
        if (!(window > 0)) return 0;
        return Easing.Smoothstep((elapsed - (end - window)) / window);
    }

    // ---- Pose ----

    /// <summary>Arrival grows from this scale; leaving shrinks to <see cref="ExitScale"/>.</summary>
    public const double EnterScale = 0.55;
    public const double ExitScale = 0.30;

    public static InterludeDotsPose Pose(in InstrumentalCue cue, bool reduceMotion)
    {
        var audio = reduceMotion ? null : cue.Audio;
        var level = audio?.Level ?? 0;
        var onset = audio?.Onset ?? 0;
        var focus = Focus(cue.Elapsed, cue.Span);
        var arrive = EnterScale + (1 - EnterScale) * cue.Entering;
        var leave = 1 - (1 - ExitScale) * cue.Leaving;
        var tighten = 1 - (1 - FocusScale) * focus;
        return new InterludeDotsPose(cue.Opacity, reduceMotion ? 1 : arrive * leave * tighten,
                                     1 + LevelDotGrowth * level + OnsetDotGrowth * onset);
    }

    // ---- Colour ----

    /// <summary>At or below this OKLab chroma a colour counts as neutral.</summary>
    public const double NeutralChroma = 0.03;

    /// <summary>Hue step to the neighbouring colours when the palette has one colour.</summary>
    public const double NeighbourHueStep = 0.4;

    public const double NeighbourMinChroma = 0.06;

    private static readonly OkLab Black = new(0, 0, 0);

    /// <summary>
    /// The two neighbours of a palette with one colour: its hue a step either way. A neutral (Static white, or its deep
    /// charcoal) has no hue, so its neighbours are <paramref name="tint"/> (the album accent) and the accent a step round.
    /// </summary>
    public static (OkLab, OkLab) Neighbours(OkLab colour, OkLab? tint)
    {
        if (colour.Chroma <= NeutralChroma && tint is { } t)
        {
            var tintChroma = Math.Max(t.Chroma, NeighbourMinChroma);
            return (OkLab.FromLch(t.L, tintChroma, t.Hue), OkLab.FromLch(t.L, tintChroma, t.Hue + NeighbourHueStep));
        }
        var chroma = Math.Max(colour.Chroma, NeighbourMinChroma);
        return (OkLab.FromLch(colour.L, chroma, colour.Hue + NeighbourHueStep),
                OkLab.FromLch(colour.L, chroma, colour.Hue - NeighbourHueStep));
    }

    /// <summary>
    /// The dots' three colours from the lyric ink: the highlight (the ink's <see cref="LyricInk.Dot"/>) and its two
    /// neighbours, the neighbours made readable and toned like it. Null for ink no director made with no album accent
    /// either (the dots then take the accent, or white). The Mac's director rules: Sung sweep with a palette takes its
    /// second and third colours; the other palettes the colours at 0.15 and 0.85 of the gradient; one colour, its hue a
    /// step either way. Static white keeps the album accent white type has always had.
    /// </summary>
    public static InterludeDotStops? Stops(in LyricInk ink, OkLab? accent)
    {
        OkLab primary;
        (OkLab, OkLab) neighbours;
        var stops = Math.Max(1, ink.StopCount);
        if (ink.Dot is { } dot)
        {
            primary = Perceptual.ToOkLab(new Double3(dot.R, dot.G, dot.B));
            if (ink.Mode == LyricColourMode.SungSweep && stops > 1)
                neighbours = (ink.Stops.S1, ink.Stops.S2 == ink.Stops.S0 ? ink.Stops.S1 : ink.Stops.S2);
            else if (ink.Mode != LyricColourMode.Standard && (stops > 1 || ink.Mode == LyricColourMode.MusicReactive))
                neighbours = (ink.Gradient(0.15), ink.Gradient(0.85));
            else
                neighbours = Neighbours(primary, accent);
        }
        else if (accent is { } a)
        {
            // White type: the album accent, readable, and the accent a step either way.
            primary = Perceptual.Readable(a, ink.Backdrop, ink.Contrast);
            neighbours = Neighbours(a, null);
        }
        else return null;
        var ink1 = ink;
        OkLab Fit(OkLab source)
        {
            var light = Perceptual.Readable(source, ink1.Backdrop, ink1.Contrast);
            return ink1.Dark > 0.0005
                ? Perceptual.Mix(light, Perceptual.Deep(source, ink1.DeepBackdrop, ink1.Contrast), Math.Min(1, ink1.Dark))
                : light;
        }
        return new InterludeDotStops(primary, Fit(neighbours.Item1), Fit(neighbours.Item2));
    }

    /// <summary>
    /// The colours as drawn, left to right (the first neighbour, the highlight in the middle, the second neighbour), and
    /// the shade under them that keeps them readable over a picture: white at 35 % under deep dots, else black at 25 %.
    /// Without stops, all three take <paramref name="fallback"/>.
    /// </summary>
    public static InterludeDotColours Colours(in LyricInk ink, OkLab? accent, OkLab fallback)
    {
        if (Stops(ink, accent) is not { } stops)
            return new InterludeDotColours(fallback, fallback, fallback, Black, 0.25);
        var deep = ink.Dark > 0.5;
        return new InterludeDotColours(stops.Neighbour1, stops.Primary, stops.Neighbour2,
                                       deep ? OkLab.White : Black, deep ? 0.35 : 0.25);
    }

    /// <summary>The least a dot is lit: higher with Increase Contrast (the ink's contrast at 4.5:1).</summary>
    public static double DimmestFor(in LyricInk ink) => ink.Contrast >= LyricInk.IncreasedContrast ? DimmestIncreasedContrast : Dimmest;
}

/// <summary>The music, smoothed: <c>Level</c> from loudness and bass, <c>Onset</c> from the beat pulse, both 0…1.</summary>
public readonly record struct InterludeDotsAudio(double Level, double Onset);

/// <summary>The dots on one frame.</summary>
/// <param name="Opacity">The cue's opacity.</param>
/// <param name="Scale">Overall scale: arrival × leaving × focus; 1 with Reduce Motion.</param>
/// <param name="DotScale">Dot radius multiplier (the music).</param>
public readonly record struct InterludeDotsPose(double Opacity, double Scale, double DotScale);

/// <summary>The highlight and its two neighbours (OKLab).</summary>
public readonly record struct InterludeDotStops(OkLab Primary, OkLab Neighbour1, OkLab Neighbour2);

/// <summary>The three dots' colours left to right, and the shade under them (colour and opacity).</summary>
public readonly record struct InterludeDotColours(OkLab Left, OkLab Middle, OkLab Right, OkLab Shade, double ShadeOpacity)
{
    public OkLab this[int index] => index switch { 0 => Left, 1 => Middle, _ => Right };
}

/// <summary>
/// One-pole follower with separate attack and release, stepped once per frame while a break is on screen (the Mac's
/// <c>InterludeDots.AudioFollower</c>).
/// </summary>
public sealed class InterludeDotsAudioFollower
{
    private double? _lastWall;

    public InterludeDotsAudio Audio { get; private set; }

    public static double Approach(double value, double target, double dt)
    {
        var tau = target > value ? InterludeDots.Attack : InterludeDots.Release;
        return value + (target - value) * (1 - Math.Exp(-dt / tau));
    }

    /// <summary>Steps to <paramref name="wall"/>; the same wall twice returns the same values.</summary>
    public InterludeDotsAudio Step(double level, double onset, double wall)
    {
        var dt = _lastWall is { } last ? wall - last : 0;
        if (dt > 0 || dt < -1 || _lastWall is null)
        {
            _lastWall = wall;
            // A long gap (the break began, or frames stalled) is one frame.
            var step = Math.Min(0.1, Math.Max(0, dt));
            if (step > 0) Audio = new InterludeDotsAudio(Approach(Audio.Level, level, step), Approach(Audio.Onset, onset, step));
        }
        return Audio;
    }
}
