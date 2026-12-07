// Karaoke scoring, round 3: several microphones. Ported from the Mac's KaraokeMics.swift (c64a988, cac94cb, 929bb9e;
// Test Builds 180–191, Lunalyr's own lines). The user picks each microphone beforehand (scoring doesn't listen until at
// least one is picked). A pick is a device, or one input channel of a device (an interface's Input 2). Each pick is
// scored on its own; the song gets one score, the mean of the mics that sang. Every mic's live pitch is drawn on one
// shared note grid, 2.5 octaves tall, that follows the voices up and down.

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>One microphone the user picked: a capture endpoint, or one input channel of it, with the name the user gave it.</summary>
/// <param name="Uid">The endpoint's id.</param>
/// <param name="Channel">The 0-based input channel; null = the whole device mixed to mono.</param>
/// <param name="Name">The user's name for it ("Lead"); null or blank = "Mic N".</param>
/// <param name="Device">The device's name when it was picked ("Scarlett 4i4"), so a pick can still be named while unplugged.</param>
public sealed record KaraokeMicPick(string Uid, int? Channel = null, string? Name = null, string? Device = null)
{
    /// <summary>Stable across renames: the device and channel only. Sessions, live state and results are keyed by it.</summary>
    public string Id => Channel is { } channel ? $"{Uid}#{channel}" : Uid;

    /// <summary>The name shown for the pick at <paramref name="index"/> (0-based, in pick order): the user's name, or "Mic N".</summary>
    public string DisplayName(int index)
    {
        var trimmed = Name?.Trim() ?? "";
        return trimmed.Length == 0 ? DefaultName(index) : trimmed;
    }

    public static string DefaultName(int index) => $"Mic {index + 1}";

    /// <summary>What it is: "Scarlett 4i4 · Input 2", "Shure MV7", from the device's current name or the one saved when it was picked.</summary>
    public string SourceName(string? connected = null)
    {
        var device = connected ?? Device ?? "Unknown Microphone";
        return Channel is { } channel ? $"{device} · Input {channel + 1}" : device;
    }

    /// <summary>"Mic 2 · Scarlett 4i4 · Input 2": its number and what it is.</summary>
    public string SourceLine(int index, string? connected = null) => $"{DefaultName(index)} · {SourceName(connected)}";

    /// <summary>The mic's colour: an index into the look's accent family, in pick order, wrapping.</summary>
    public static int ColourIndex(int index, int paletteCount) => paletteCount > 0 ? index % paletteCount : 0;

    /// <summary>The picks with repeats of the same device and channel dropped (the first kept).</summary>
    public static IReadOnlyList<KaraokeMicPick> Unique(IEnumerable<KaraokeMicPick> picks)
    {
        var seen = new HashSet<string>(StringComparer.Ordinal);
        return [.. picks.Where(p => seen.Add(p.Id))];
    }
}

/// <summary>One mic's live state as the screen draws it.</summary>
/// <param name="Id"><see cref="KaraokeMicPick.Id"/>.</param>
/// <param name="Index">Its place in the picks (Mic 1 is 0): its number and its colour.</param>
/// <param name="State">Its trail (absolute MIDI on each point), pop-ups and newest note.</param>
/// <param name="Failure">Why this mic isn't listening (unplugged, failed), or null.</param>
public sealed record KaraokeMicLive(string Id, int Index, string Name, KaraokeLiveState State, string? Failure = null);

/// <summary>Everything the live strip draws, published at once: each mic in pick order, and the one note window they share.</summary>
public sealed record KaraokeLiveBoard
{
    public static KaraokeLiveBoard Empty { get; } = new();

    public IReadOnlyList<KaraokeMicLive> Mics { get; init; } = [];
    public KaraokeViewFollow View { get; init; } = KaraokeViewFollow.Start;
    /// <summary>The song's own melody, as heard: the confident reference of the last <see cref="KaraokeScoring.TrailSeconds"/>, oldest first.</summary>
    public IReadOnlyList<KaraokeReferencePoint> Reference { get; init; } = [];

    /// <summary>The newest frame time across the mics (song seconds).</summary>
    public double Time => Mics.Count == 0 ? 0 : Mics.Max(m => m.State.Time);

    /// <summary>Mic 1's state (the single-trail ribbon draws it).</summary>
    public KaraokeLiveState First => Mics.Count > 0 ? Mics[0].State : KaraokeLiveState.Empty;

    public bool Equals(KaraokeLiveBoard? other) =>
        other is not null && Mics.SequenceEqual(other.Mics) && View == other.View && Reference.SequenceEqual(other.Reference);

    public override int GetHashCode() => HashCode.Combine(Mics.Count, View, Reference.Count);
}

/// <summary>Above or below the note window.</summary>
public enum KaraokeEdge { Above, Below }

/// <summary>
/// The note window every mic's trail is drawn on (round 2c follow rule): <see cref="Span"/> semitones, centred on
/// <see cref="Centre"/> (a fractional MIDI note), following the voices. Immutable; <see cref="Step"/> returns the next.
/// Each step:
/// 1. For each mic voiced in the last <see cref="Window"/> s: m = the median of its voiced notes over that time; its
///    head is its newest voiced note. Mics silent that long are left out.
/// 2. Target: the midpoint of the lowest and highest median (one mic: m).
/// 3. When every head fits (highest − lowest ≤ span − 2·margin), the target is clamped so each head sits at least
///    <see cref="Margin"/> inside an edge. Otherwise it stays at the midpoint and voices outside show as chevrons.
/// 4. c += (target − c)·(1 − e^(−dt/τ)), τ = <see cref="Tau"/>, or <see cref="FastTau"/> while the heads fit and one is
///    within <see cref="NearEdge"/> of an edge or outside.
/// 5. Before anyone sings the centre is <see cref="StartCentre"/>; the first target is taken at once.
/// </summary>
public sealed record KaraokeViewFollow
{
    /// <summary>Semitones shown (2.5 octaves).</summary>
    public const double Span = 30.0;
    /// <summary>Heads are kept this far (semitones) inside an edge when they fit.</summary>
    public const double Margin = 3.0;
    /// <summary>The widest spread of heads that fits with the margin: 24 semitones.</summary>
    public const double FitSpread = Span - 2 * Margin;
    /// <summary>A head this close to an edge (or past it) speeds the follow up.</summary>
    public const double NearEdge = 2.0;
    /// <summary>Easing time constants (s).</summary>
    public const double Tau = 0.30;
    public const double FastTau = 0.12;
    /// <summary>Notes looked at for each mic's median (s).</summary>
    public const double Window = 1.5;
    /// <summary>D♯4: where the window sits before anyone sings.</summary>
    public const double StartCentre = 63.0;

    /// <summary>Before anyone sings.</summary>
    public static KaraokeViewFollow Start { get; } = new();

    /// <summary>One voiced mic as the follow sees it: the median note of the last <see cref="Window"/> s, and the newest voiced note.</summary>
    public readonly record struct Voice(string Id, int Index, double Median, double Head);

    /// <summary>A voice outside the window: drawn on the edge it left by, at "now", in its colour with its tag and note.</summary>
    public readonly record struct Chevron(string Id, int Index, KaraokeEdge Edge, double Midi);

    public double Centre { get; private init; } = StartCentre;
    /// <summary>Whether anyone has sung yet (the first target is snapped to).</summary>
    public bool Started { get; private init; }
    /// <summary>Voices outside the window after the last step.</summary>
    public IReadOnlyList<Chevron> Chevrons { get; private init; } = [];

    public double Low => Centre - Span / 2;
    public double High => Centre + Span / 2;

    /// <summary>The voice for one mic's live state at <paramref name="now"/> (song s), or null when it hasn't been voiced in the last <see cref="Window"/> s.</summary>
    public static Voice? VoiceOf(string id, int index, KaraokeLiveState state, double now)
    {
        var notes = new List<double>();
        foreach (var point in state.Trail)
            if (point.Time >= now - Window && point.Time <= now + 1e-9 && point.Midi is { } midi) notes.Add(midi);
        if (notes.Count == 0) return null;
        return new Voice(id, index, KaraokePitchSmoother.Median(notes), notes[^1]);
    }

    /// <summary>Where the window wants to be, and whether every head fits; null for no voices.</summary>
    public static (double Target, bool Fits)? Target(IReadOnlyList<Voice> voices)
    {
        if (voices.Count == 0) return null;
        double lowest = voices.Min(v => v.Median), highest = voices.Max(v => v.Median);
        double lowHead = voices.Min(v => v.Head), highHead = voices.Max(v => v.Head);
        var target = (lowest + highest) / 2;
        var fits = highHead - lowHead <= FitSpread + 1e-9;
        if (fits)
        {
            const double reach = Span / 2 - Margin;
            target = Math.Min(Math.Max(target, highHead - reach), lowHead + reach);
        }
        return (target, fits);
    }

    /// <summary>Whether the follow runs fast: the heads fit and one is near or past an edge of the window centred on <paramref name="centre"/>.</summary>
    public static bool IsFast(IReadOnlyList<Voice> voices, double centre, bool fits) =>
        fits && voices.Any(v => Math.Abs(v.Head - centre) > Span / 2 - NearEdge);

    /// <summary>The window <paramref name="dt"/> seconds on, towards <paramref name="voices"/>.</summary>
    public KaraokeViewFollow Step(IReadOnlyList<Voice> voices, double dt)
    {
        var centre = Centre;
        var started = Started;
        if (Target(voices) is { } aim)
        {
            if (!started)
            {
                centre = aim.Target;
                started = true;
            }
            else
            {
                var tau = IsFast(voices, centre, aim.Fits) ? FastTau : Tau;
                var elapsed = double.IsFinite(dt) ? Math.Max(0, dt) : 0;
                centre += (aim.Target - centre) * (1 - Math.Exp(-elapsed / tau));
            }
        }
        double low = centre - Span / 2, high = centre + Span / 2;
        var chevrons = new List<Chevron>();
        foreach (var voice in voices)
        {
            if (voice.Head > high) chevrons.Add(new Chevron(voice.Id, voice.Index, KaraokeEdge.Above, voice.Head));
            else if (voice.Head < low) chevrons.Add(new Chevron(voice.Id, voice.Index, KaraokeEdge.Below, voice.Head));
        }
        return new KaraokeViewFollow { Centre = centre, Started = started, Chevrons = chevrons };
    }

    public bool Equals(KaraokeViewFollow? other) =>
        other is not null && Centre == other.Centre && Started == other.Started && Chevrons.SequenceEqual(other.Chevrons);

    public override int GetHashCode() => HashCode.Combine(Centre, Started, Chevrons.Count);
}

/// <summary>A song's result: each mic's breakdown, and the one score of the mics that sang. Null (no card) when no mic sang.</summary>
public sealed record KaraokeSongResult
{
    /// <summary>A mic counts as having sung with at least this share of the lyric words' time voiced; bleed from a neighbour or an idle open mic stays under it.</summary>
    public const double SangShare = 0.20;

    /// <summary>One mic's score.</summary>
    public sealed record Mic(string Id, int Index, string Name, KaraokeScore Score)
    {
        public bool Sang => Score.Details.VoicedShare >= SangShare;
    }

    private KaraokeSongResult(IReadOnlyList<Mic> mics, int total)
    {
        Mics = mics;
        Total = total;
    }

    /// <summary>The result of <paramref name="mics"/>, or null when no mic sang.</summary>
    public static KaraokeSongResult? Of(IEnumerable<Mic> mics)
    {
        var all = mics.OrderBy(m => m.Index).ToArray();
        return Combined([.. all.Where(m => m.Sang).Select(m => m.Score.Total)]) is { } total ? new KaraokeSongResult(all, total) : null;
    }

    /// <summary>Every mic that listened, in pick order.</summary>
    public IReadOnlyList<Mic> Mics { get; }
    /// <summary>The rounded mean of the singing mics' totals (0–100).</summary>
    public int Total { get; }

    /// <summary>The mics that sang, in pick order.</summary>
    public IReadOnlyList<Mic> Singers => [.. Mics.Where(m => m.Sang)];
    public IReadOnlyList<string> SingerNames => [.. Singers.Select(m => m.Name)];
    /// <summary>"Lead", "Lead &amp; Alto", "Lead, Alto &amp; Bass".</summary>
    public string Who => Joined(SingerNames);

    /// <summary>The one score: the mean of <paramref name="totals"/>, rounded half away from zero (93 and 99 give 96). Null for none.</summary>
    public static int? Combined(IReadOnlyList<int> totals)
    {
        if (totals.Count == 0) return null;
        var mean = (double)totals.Sum() / totals.Count;
        return (int)Math.Round(mean, MidpointRounding.AwayFromZero);
    }

    public static string Joined(IReadOnlyList<string> names) => names.Count switch
    {
        0 => "",
        1 => names[0],
        2 => $"{names[0]} & {names[1]}",
        _ => string.Join(", ", names.Take(names.Count - 1)) + " & " + names[^1],
    };

    public bool Equals(KaraokeSongResult? other) => other is not null && Total == other.Total && Mics.SequenceEqual(other.Mics);

    public override int GetHashCode() => HashCode.Combine(Total, Mics.Count);
}
