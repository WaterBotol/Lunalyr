// Karaoke scoring, round 3: several microphones. Ported from the Mac's KaraokeMics.swift (c64a988, cac94cb, 929bb9e;
// Test Builds 180–191; c34b460, fbce9a6; Test Builds 192–203; Lunalyr's own lines). The user picks each microphone beforehand (scoring doesn't listen until at
// least one is picked). A pick is a device, or one input channel of a device (an interface's Input 2). Each pick is
// scored on its own; the song gets one score, the mean of the mics that sang. Every mic's live pitch is drawn on one
// shared note grid, 2.5 octaves tall, that follows the voices up and down.

using Lunalyr.Core.Karaoke.Tunes;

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
    /// <summary>How far behind now the voices are drawn (<see cref="KaraokeVoiceLag"/>).</summary>
    public double Lag { get; init; }
    /// <summary>
    /// The song's notes known ahead (an UltraStar chart that fits it, N8), around now and in the octave nearest the
    /// window: the strip draws them as pale bars instead of <see cref="Reference"/>. Null when none is known.
    /// </summary>
    public IReadOnlyList<KaraokeTuneNote>? Guide { get; init; }

    /// <summary>The newest frame time across the mics (song seconds).</summary>
    public double Time => Mics.Count == 0 ? 0 : Mics.Max(m => m.State.Time);

    /// <summary>Mic 1's state (the single-trail ribbon draws it).</summary>
    public KaraokeLiveState First => Mics.Count > 0 ? Mics[0].State : KaraokeLiveState.Empty;

    public bool Equals(KaraokeLiveBoard? other) =>
        other is not null && Mics.SequenceEqual(other.Mics) && View == other.View && Reference.SequenceEqual(other.Reference)
        && Lag == other.Lag && (Guide is null ? other.Guide is null : other.Guide is not null && Guide.SequenceEqual(other.Guide));

    public override int GetHashCode() => HashCode.Combine(Mics.Count, View, Reference.Count, Lag);
}

/// <summary>
/// When the voices are drawn. A mic's notes come a batch at a time (Windows hands its sound over in pieces, as macOS does)
/// and a little after they were sung. Drawn as they came, the line would grow in jerks behind "now". This is how old the
/// newest note gets before the next batch: drawn that far behind, the line always has its next point and runs on
/// smoothly. It follows the slowest of the last <see cref="Kept"/> batches, gradually. Not thread-safe.
/// </summary>
public sealed class KaraokeVoiceLag
{
    public const double Least = 0.04;
    public const double Most = 0.35;
    public const double Spare = 0.03;
    public const int Kept = 40;
    /// <summary>Where it starts: the Mac's usual batch and the analysis frame.</summary>
    public const double Start = 0.16;

    private readonly List<double> _ages = [];

    public double Value { get; private set; } = Start;

    public void Reset()
    {
        Value = Start;
        _ages.Clear();
    }

    public void Add(double age)
    {
        // Longer than any batch: a seek, a pause, or the mic opened again.
        if (!double.IsFinite(age) || age < 0 || age >= 0.6) return;
        _ages.Add(age);
        if (_ages.Count > Kept) _ages.RemoveRange(0, _ages.Count - Kept);
        var target = Math.Min(Most, Math.Max(Least, _ages.Max() + Spare));
        Value += (target - Value) * (target > Value ? 0.2 : 0.03);
    }

    /// <summary>Whether nothing has been added since it was made or reset (the Mac compares the whole value).</summary>
    public bool IsFresh => _ages.Count == 0 && Value == Start;
}

/// <summary>
/// What of a trail is a note: a trail without its blips and its pinholes, for the strip and the window it sits in. The
/// tracker loses a held note for a moment now and then (a consonant, breath, the room); a gap of up to <see cref="Bridge"/>
/// s between two points that don't leap is joined, so one note is one line. A stretch of pitch that leaps in from its
/// neighbours and is gone within <see cref="Shortest"/> is a slip of the tracker, not a note. Display only; the scorer
/// keeps every frame. Pure.
/// </summary>
public static class KaraokeSteadyTrail
{
    /// <summary>Neighbouring points further apart than this (semitones) are a leap: separate notes, never joined by a line.</summary>
    public const double Leap = 2.5;
    /// <summary>A stretch between leaps or silences lasts at least this long (s). A new note therefore shows this much after it begins.</summary>
    public const double Shortest = 0.06;
    /// <summary>Gaps up to this long (s) inside a note are joined.</summary>
    public const double Bridge = 0.09;

    public static bool Leaps(double a, double b) => Math.Abs(a - b) > Leap;

    public static IReadOnlyList<KaraokeLivePoint> Steady(IReadOnlyList<KaraokeLivePoint> trail) =>
        // Joined first, so a note full of pinholes isn't taken for blips; again after, over the holes the blips leave.
        Joined(WithoutBlips(Joined(trail)));

    /// <summary>Short gaps filled along the line between their two sides.</summary>
    public static IReadOnlyList<KaraokeLivePoint> Joined(IReadOnlyList<KaraokeLivePoint> trail)
    {
        var output = trail.ToArray();
        int? last = null;
        for (var k = 0; k < trail.Count; k++)
        {
            if (trail[k].Midi is not { } midi) continue;
            if (last is { } from && k - from > 1 && trail[from].Midi is { } before && !Leaps(before, midi))
            {
                var span = trail[k].Time - trail[from].Time;
                if (span > 0 && span <= Bridge + KaraokePitch.HopSeconds + 1e-6)
                {
                    for (var hole = from + 1; hole < k; hole++)
                    {
                        var share = (trail[hole].Time - trail[from].Time) / span;
                        output[hole] = output[hole] with { Midi = before + (midi - before) * share };
                    }
                }
            }
            last = k;
        }
        return output;
    }

    /// <summary>The trail as far as <paramref name="time"/>, its last point exactly there: what is drawn at that time when the notes after it have already come.</summary>
    public static IReadOnlyList<KaraokeLivePoint> Cut(IReadOnlyList<KaraokeLivePoint> trail, double time)
    {
        var next = -1;
        for (var k = 0; k < trail.Count; k++) if (trail[k].Time > time) { next = k; break; }
        if (next < 0) return trail;
        if (next == 0) return [];
        var output = new List<KaraokeLivePoint>(next + 1);
        for (var k = 0; k < next; k++) output.Add(trail[k]);
        KaraokeLivePoint a = trail[next - 1], b = trail[next];
        if (a.Midi is { } from && b.Midi is { } to && !Leaps(from, to) && b.Time > a.Time && b.Time - a.Time < 0.1)
            output.Add(new KaraokeLivePoint(time, null, from + (to - from) * (time - a.Time) / (b.Time - a.Time)));
        return output;
    }

    private static KaraokeLivePoint[] WithoutBlips(IReadOnlyList<KaraokeLivePoint> trail)
    {
        var output = trail.ToArray();
        var i = 0;
        while (i < trail.Count)
        {
            if (trail[i].Midi is not { } last) { i++; continue; }
            var j = i;
            while (j + 1 < trail.Count && trail[j + 1].Midi is { } next && !Leaps(last, next)) { last = next; j++; }
            if (trail[j].Time - trail[i].Time + KaraokePitch.HopSeconds < Shortest - 1e-6)
                for (var k = i; k <= j; k++) output[k] = output[k] with { Midi = null, Cents = null };
            i = j + 1;
        }
        return output;
    }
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
    /// <summary>Where the last step was heading, and how fast (for <see cref="CentreAfter"/>).</summary>
    private double Aim { get; init; } = StartCentre;
    private double AimTau { get; init; } = Tau;

    /// <summary>
    /// The centre <paramref name="dt"/> seconds after the last step, still heading where that step was: the board comes
    /// about 30 times a second, and a window drawn only where the steps left it would jerk the whole strip.
    /// </summary>
    public double CentreAfter(double dt)
    {
        if (!Started || !double.IsFinite(dt)) return Centre;
        return Centre + (Aim - Centre) * (1 - Math.Exp(-Math.Min(0.2, Math.Max(0, dt)) / AimTau));
    }

    /// <summary>Where the window was after one of the last steps (song s).</summary>
    public readonly record struct Mark(double Time, double Centre);

    /// <summary>Where the window was after each of the last steps.</summary>
    public IReadOnlyList<Mark> Marks { get; private init; } = [];
    /// <summary>Long enough to reach back past <see cref="KaraokeVoiceLag.Most"/>.</summary>
    public const double MarksKept = 0.8;

    /// <summary>This window, remembering where the last step left it, at song time <paramref name="time"/>.</summary>
    public KaraokeViewFollow Marked(double time)
    {
        var marks = Marks.Where(m => m.Time < time && m.Time >= time - MarksKept).ToList();
        marks.Add(new Mark(time, Centre));
        return this with { Marks = marks };
    }

    /// <summary>
    /// The centre at song time <paramref name="time"/>, on the way between two steps: drawn behind now like the voices, the
    /// window glides though its steps come a batch at a time and each knows better than the last where to go.
    /// </summary>
    public double CentreAt(double time)
    {
        if (Marks.Count == 0) return Centre;
        Mark first = Marks[0], last = Marks[^1];
        if (time >= last.Time) return CentreAfter(time - last.Time);
        if (time <= first.Time) return first.Centre;
        var next = -1;
        for (var k = 0; k < Marks.Count; k++) if (Marks[k].Time > time) { next = k; break; }
        if (next <= 0) return first.Centre;
        Mark a = Marks[next - 1], b = Marks[next];
        return a.Centre + (b.Centre - a.Centre) * (time - a.Time) / (b.Time - a.Time);
    }

    public double Low => Centre - Span / 2;
    public double High => Centre + Span / 2;

    /// <summary>The voice for one mic's live state at <paramref name="now"/> (song s), or null when it hasn't been voiced in the last <see cref="Window"/> s.</summary>
    public static Voice? VoiceOf(string id, int index, KaraokeLiveState state, double now)
    {
        var steady = KaraokeSteadyTrail.Steady(state.Trail);
        var trail = steady.Any(p => p.Midi is not null && p.Time >= now - Window) ? steady : state.Trail;
        var notes = new List<double>();
        foreach (var point in trail)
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
        double heading = Aim, headingTau = AimTau;
        if (Target(voices) is { } aim)
        {
            if (!started)
            {
                centre = aim.Target;
                started = true;
                heading = aim.Target;
            }
            else
            {
                var tau = IsFast(voices, centre, aim.Fits) ? FastTau : Tau;
                var elapsed = double.IsFinite(dt) ? Math.Max(0, dt) : 0;
                centre += (aim.Target - centre) * (1 - Math.Exp(-elapsed / tau));
                heading = aim.Target;
                headingTau = tau;
            }
        }
        double low = centre - Span / 2, high = centre + Span / 2;
        var chevrons = new List<Chevron>();
        foreach (var voice in voices)
        {
            if (voice.Head > high) chevrons.Add(new Chevron(voice.Id, voice.Index, KaraokeEdge.Above, voice.Head));
            else if (voice.Head < low) chevrons.Add(new Chevron(voice.Id, voice.Index, KaraokeEdge.Below, voice.Head));
        }
        return this with { Centre = centre, Started = started, Chevrons = chevrons, Aim = heading, AimTau = headingTau };
    }

    public bool Equals(KaraokeViewFollow? other) =>
        other is not null && Centre == other.Centre && Started == other.Started && Chevrons.SequenceEqual(other.Chevrons)
        && Aim == other.Aim && AimTau == other.AimTau && Marks.SequenceEqual(other.Marks);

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
