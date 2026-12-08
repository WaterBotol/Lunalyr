// Karaoke scoring, Tier 1: a performance score from the mic alone. Ported from the Mac's KaraokeScorer.swift (a201739,
// c64a988, 2c4e346, 310ef90, ed1d155; Test Builds 180–191; 8959e8d, fbce9a6; Test Builds 192–203; Lunalyr's own
// lines, no Verso lines). Lunalyr has the song's
// words and their times, so this scores how the singer performed: you sang the lines, on time, held notes steadily, used
// dynamics and vibrato, and (Pitch, KaraokeKeyFit.cs and KaraokeMelody.cs) held the song's notes where its vocal was heard
// or notes of its harmony where only the band was. The parts and weights are listed in KaraokeScoreTypes.cs.
//
// Duets: one channel carrying two voices gives a pitch track that jumps between them, so Steadiness, vibrato and the
// pitch range are unreliable there; Presence, Timing and loudness still mean something.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Timing;

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>
/// The song's sung lines and their words, with estimated word times for line-timed lyrics (as the karaoke stage draws
/// them; ends from <see cref="KaraokeSchedule.SingingEnd"/>).
/// </summary>
public sealed record KaraokeScoringSong
{
    public readonly record struct Word(double Start, double End, int Line);

    /// <summary>A sung line: its words are <c>Words[WordsFrom..WordsTo)</c>.</summary>
    public readonly record struct Line(double Start, double End, bool WordTimed, int WordsFrom, int WordsTo)
    {
        public bool HasWords => WordsTo > WordsFrom;
    }

    public IReadOnlyList<Line> Lines { get; }
    public IReadOnlyList<Word> Words { get; }

    public KaraokeScoringSong(IReadOnlyList<LyricLine> source)
    {
        var lines = new List<Line>();
        var words = new List<Word>();
        foreach (var line in source)
        {
            if (!KaraokeSchedule.IsSung(line)) continue;
            var end = KaraokeSchedule.SingingEnd(line);
            IReadOnlyList<LyricWord> lineWords = [.. line.Words.Where(w => w.End > w.Start || line.WordTimed)];
            if (lineWords.Count == 0) lineWords = EstimatedWords.Distribute(line.Text, line.Start, end);
            var first = words.Count;
            foreach (var word in lineWords)
                words.Add(new Word(word.Start, Math.Max(word.End, word.Start + 0.05), lines.Count));
            lines.Add(new Line(line.Start, end, line.WordTimed, first, words.Count));
        }
        Lines = lines;
        Words = words;
    }

    /// <summary>Breaks between lines long enough to be instrumental, trimmed, moved by <paramref name="offset"/>.</summary>
    public IReadOnlyList<(double From, double To)> Gaps(double offset)
    {
        var gaps = new List<(double, double)>();
        for (var index = 0; index + 1 < Lines.Count; index++)
        {
            var from = Lines[index].End + KaraokeScoring.PresenceTail;
            var to = Lines[index + 1].Start;
            if (to - from < KaraokeScoring.GapMinimum) continue;
            gaps.Add((from + offset + KaraokeScoring.GapMargin, to + offset - KaraokeScoring.GapMargin));
        }
        return gaps;
    }

    public bool Equals(KaraokeScoringSong? other) => other is not null && Lines.SequenceEqual(other.Lines) && Words.SequenceEqual(other.Words);

    public override int GetHashCode() => HashCode.Combine(Lines.Count, Words.Count);
}

/// <summary>
/// Fed analysed frames in time order (<see cref="Add"/>); gives the live state as it goes and the breakdown at any
/// point (<see cref="Score"/>, normally at the end). Deterministic. Not thread-safe: feed it from one thread.
/// </summary>
public sealed partial class KaraokeScorer
{
    // The running median pitch: a histogram of 10-cent bins above BinBase.
    private const double BinBase = 40.0;
    private const double BinCents = 10.0;
    private const int BinCount = 840;

    private readonly List<KaraokeFrame> _frames = [];
    /// <summary>Frames from after a step back not reached again yet, in song order.</summary>
    private readonly List<KaraokeFrame> _unsung = [];
    /// <summary>A gap in song time longer than this (s) is a skip ahead.</summary>
    private const double SkipAhead = 0.3;
    private readonly int[] _bins = new int[BinCount];
    private int _binTotal;

    // The live state, kept mutable here and handed out as a snapshot.
    private readonly List<KaraokeLivePoint> _trail = [];
    private readonly List<KaraokeTechniqueEvent> _events = [];
    private double _liveTime;
    private bool _liveVoiced;
    private double _liveLevel;
    private double? _liveCents, _liveMidi, _liveReference;
    private KaraokeLiveState? _snapshot = KaraokeLiveState.Empty;

    // The held note being sung (live).
    private double? _runStart;
    private double _runLastVoiced = double.NegativeInfinity;
    private readonly HashSet<KaraokeTechnique> _runEvents = [];
    private int _framesSinceVibratoCheck;

    public KaraokeScorer(IReadOnlyList<LyricLine> lines) => Song = new KaraokeScoringSong(lines);

    public KaraokeScoringSong Song { get; }

    /// <summary>Every frame kept, in song order: after a step back the part sung again takes the place of what was sung there before.</summary>
    public IReadOnlyList<KaraokeFrame> Frames => _frames;

    /// <summary>The live state now (a snapshot).</summary>
    public KaraokeLiveState Live => _snapshot ??= new KaraokeLiveState
    {
        Time = _liveTime,
        Voiced = _liveVoiced,
        Level = _liveLevel,
        Cents = _liveCents,
        Midi = _liveMidi,
        Reference = _liveReference,
        Trail = [.. _trail],
        Events = [.. _events],
    };

    public void Reset()
    {
        _frames.Clear();
        _unsung.Clear();
        Array.Clear(_bins);
        _binTotal = 0;
        _trail.Clear();
        _events.Clear();
        _liveTime = 0;
        _liveVoiced = false;
        _liveLevel = 0;
        _liveCents = _liveMidi = _liveReference = null;
        _snapshot = KaraokeLiveState.Empty;
        _runStart = null;
        _runLastVoiced = double.NegativeInfinity;
        _runEvents.Clear();
        _framesSinceVibratoCheck = 0;
    }

    // ---- Live ----

    public void Add(KaraokeFrame frame)
    {
        Stepped(frame.Time);
        if (frame.Hz is { } given && !(double.IsFinite(given) && given > 0)) frame = frame with { Hz = null };
        if (!double.IsFinite(frame.Rms) || frame.Rms < 0) frame = frame with { Rms = 0 };
        _frames.Add(frame);

        if (frame.Hz is { } hz && frame.Rms >= KaraokeScoring.ActiveFloorRms)
        {
            var bin = (int)Math.Floor(KaraokePitch.Cents(hz, BinBase) / BinCents);
            if (bin is >= 0 and < BinCount)
            {
                _bins[bin]++;
                _binTotal++;
            }
        }
        var reference = MedianHz();
        var voiced = frame.Hz is not null && frame.Rms >= KaraokeScoring.ActiveFloorRms;
        double? cents = voiced && reference is { } r && frame.Hz is { } f ? KaraokePitch.Cents(f, r) : null;
        double? midi = voiced && frame.Hz is { } m ? KaraokePitch.Midi(m) : null;
        _liveTime = frame.Time;
        _liveVoiced = voiced;
        _liveLevel = frame.Rms;
        _liveCents = cents;
        _liveMidi = midi;
        _liveReference = reference;
        _trail.Add(new KaraokeLivePoint(frame.Time, cents, midi));
        var cutoff = frame.Time - KaraokeScoring.TrailSeconds;
        var keep = _trail.FindIndex(p => p.Time >= cutoff);
        if (keep > 0)
        {
            while (keep > 0 && _trail[keep - 1].Midi is not null && _trail[keep - 1].Time >= cutoff - KaraokeScoring.TrailPhrase) keep--;
            _trail.RemoveRange(0, keep);
        }
        NoticeTechniques(frame, voiced);
        _snapshot = null;
    }

    /// <summary>
    /// Keeps the frames and the trail in song order. After a step back the part sung again takes the place of what was sung
    /// there before, frame by frame as it comes; what was sung after it, and is not sung again, still counts (unsung).
    /// </summary>
    private void Stepped(double time)
    {
        if (_frames.Count > 0)
        {
            var last = _frames[^1].Time;
            if (time <= last)
            {
                var keep = _frames.FindLastIndex(f => f.Time < time) + 1;
                _unsung.InsertRange(0, _frames.GetRange(keep, _frames.Count - keep));
                _frames.RemoveRange(keep, _frames.Count - keep);
                _trail.RemoveAll(p => p.Time >= time);
                _events.RemoveAll(e => e.Time >= time);
                _runStart = null;
                _runLastVoiced = double.NegativeInfinity;
            }
            else if (time - last > SkipAhead)
            {
                // Skipped ahead over a part sung before: that part stands.
                var passed = _unsung.FindIndex(f => f.Time >= time);
                if (passed < 0) passed = _unsung.Count;
                _frames.AddRange(_unsung.GetRange(0, passed));
                _unsung.RemoveRange(0, passed);
                _trail.Add(new KaraokeLivePoint(last + KaraokePitch.HopSeconds, null, null));
                _runStart = null;
            }
        }
        var sung = _unsung.FindIndex(f => f.Time > time);
        if (sung < 0) sung = _unsung.Count;
        if (sung > 0) _unsung.RemoveRange(0, sung);
    }

    private double? MedianHz()
    {
        if (_binTotal <= 0) return null;
        var half = (_binTotal + 1) / 2;
        var seen = 0;
        for (var index = 0; index < BinCount; index++)
        {
            seen += _bins[index];
            if (seen >= half) return BinBase * Math.Pow(2, (index + 0.5) * BinCents / 1200);
        }
        return null;
    }

    private void NoticeTechniques(KaraokeFrame frame, bool voiced)
    {
        if (voiced)
        {
            if (_runStart is null || frame.Time - _runLastVoiced > KaraokeScoring.VoicingBridge + 0.011)
            {
                StartRun(frame.Time);
            }
            else if (LastVoicedHz(_frames.Count - 1) is { } previous && frame.Hz is { } hz
                     && Math.Abs(KaraokePitch.Cents(hz, previous)) > KaraokeScoring.RunBreakCents)
            {
                // A new note.
                StartRun(frame.Time);
            }
            _runLastVoiced = frame.Time;
        }
        else if (frame.Time - _runLastVoiced > KaraokeScoring.VoicingBridge + 0.011)
        {
            _runStart = null;
        }
        if (!voiced || _runStart is not { } start) return;
        var held = frame.Time - start;
        _framesSinceVibratoCheck++;

        if (!_runEvents.Contains(KaraokeTechnique.Vibrato) && held >= KaraokeScoring.VibratoWindow && _framesSinceVibratoCheck >= 5)
        {
            _framesSinceVibratoCheck = 0;
            var (cents, fps) = RecentCents(KaraokeScoring.VibratoWindow);
            if (Vibrato(cents, fps) is { } found)
            {
                _runEvents.Add(KaraokeTechnique.Vibrato);
                _events.Add(new KaraokeTechniqueEvent(KaraokeTechnique.Vibrato, frame.Time, start, found.Rate, found.Extent));
            }
        }
        if (!_runEvents.Contains(KaraokeTechnique.LongTone) && held >= KaraokeScoring.LongToneSeconds)
        {
            var (cents, fps) = RecentCents(KaraokeScoring.LongToneSeconds);
            var rate = Vibrato(cents, fps)?.Rate;
            if (Spread(cents, fps, rate) <= KaraokeScoring.LongToneSpread)
            {
                _runEvents.Add(KaraokeTechnique.LongTone);
                _events.Add(new KaraokeTechniqueEvent(KaraokeTechnique.LongTone, frame.Time, start));
            }
        }
    }

    private void StartRun(double time)
    {
        _runStart = time;
        _runEvents.Clear();
        _framesSinceVibratoCheck = 0;
    }

    private double? LastVoicedHz(int index)
    {
        for (var i = index - 1; i >= 0 && i >= index - 4; i--)
            if (_frames[i].Hz is { } hz) return hz;
        return null;
    }

    /// <summary>The last <paramref name="seconds"/> of voiced pitch, in cents from its first frame, and the frame rate.</summary>
    private (double[] Cents, double Fps) RecentCents(double seconds)
    {
        const double fps = 1 / KaraokePitch.HopSeconds;
        if (_frames.Count == 0) return ([], 100);
        var lastTime = _frames[^1].Time;
        var hz = new List<double>();
        for (var i = _frames.Count - 1; i >= 0 && _frames[i].Time >= lastTime - seconds; i--)
            if (_frames[i].Hz is { } value) hz.Add(value);
        if (hz.Count == 0) return ([], fps);
        hz.Reverse();
        var first = hz[0];
        return ([.. hz.Select(h => KaraokePitch.Cents(h, first))], fps);
    }

    // ---- The breakdown ----

    /// <summary>
    /// The breakdown. <paramref name="harmony"/> and <paramref name="reference"/> are the song's harmony and vocal melody
    /// from the PC's own audio; with neither, Pitch is left out (no system audio) and the other four are scaled to 100.
    /// </summary>
    public KaraokeScore Score(KaraokeHarmony.Track? harmony = null, KaraokeMelody.Reference? reference = null)
    {
        var result = Measure(out var notes, out var offset);
        (double From, double To)? span = Song.Lines.Count > 0
            ? (Song.Lines[0].Start + offset, Song.Lines[^1].End + offset + KaraokeScoring.PresenceTail)
            : null;
        var pitch = Pitch(notes, harmony, reference, span, offset);
        result = result with { KeyFitDetail = pitch.KeyFit, PitchDetail = pitch.Detail };
        if (pitch.Detail.Unavailable is { } reason) return result.LeaveOutPitch(reason);
        var points = KaraokeScoring.PitchPoints * pitch.Share;
        return result with { Pitch = result.Pitch with { Points = double.IsFinite(points) ? points : 0 } };
    }

    /// <summary>The four mic-only parts at their own weights; <paramref name="heldNotes"/> gets the held notes Steadiness measured, <paramref name="offset"/> the singer's steady offset.</summary>
    private KaraokeScore Measure(out IReadOnlyList<HeldNote> heldNotes, out double offset)
    {
        heldNotes = [];
        offset = 0;
        var result = KaraokeScore.Zero;
        var frames = _frames.Concat(_unsung).OrderBy(f => f.Time).ToArray();
        if (frames.Length < 2 || Song.Words.Count == 0) return result;
        var steps = new List<double>();
        for (var i = 1; i < frames.Length; i++)
            if (frames[i].Time - frames[i - 1].Time > 0) steps.Add(frames[i].Time - frames[i - 1].Time);
        var hop = Median(steps) ?? KaraokePitch.HopSeconds;
        var active = Activity(frames);
        if (!active.Contains(true)) return result;

        // Timing first: its offset moves every other window.
        var timing = TimingOf(Song, frames, active);
        offset = timing.Offset;
        var details = new KaraokeScoreDetails
        {
            Offset = timing.Offset,
            OnTimeShare = timing.OnTimeShare,
            OnsetsMatched = timing.Matched,
            OnsetsExpected = timing.Expected,
            WordTimed = Song.Lines.All(l => l.WordTimed),
        };
        var timingPoints = KaraokeScoring.TimingPoints * timing.Share;

        // Presence.
        var windows = Song.Words.Select(w => (w.Start + timing.Offset, w.End + timing.Offset + KaraokeScoring.PresenceTail)).ToList();
        var merged = Merge(windows);
        var wordTime = merged.Sum(w => w.To - w.From);
        var voicedTime = ActiveTime(merged, frames, active, hop);
        var voicedShare = wordTime > 0 ? Math.Min(1, voicedTime / wordTime) : 0;
        var gaps = Song.Gaps(timing.Offset).Where(g => g.To > g.From).ToList();
        var gapTime = gaps.Sum(g => g.To - g.From);
        var gapShare = gapTime > 0 ? Math.Min(1, ActiveTime(gaps, frames, active, hop) / gapTime) : 0;
        var presence = Math.Min(1, voicedShare / KaraokeScoring.PresenceFull)
                       - KaraokeScoring.GapWeight * Math.Max(0, gapShare - KaraokeScoring.GapAllowance);
        var presencePoints = KaraokeScoring.PresencePoints * Clamp(presence);

        // Steadiness.
        var held = HeldNotes(Song, frames, active, timing.Offset);
        heldNotes = held.Notes;
        var steady = Steadiness(held);
        var steadinessPoints = KaraokeScoring.SteadinessPoints * steady.Share;

        // Expression.
        var expression = ExpressionOf(Song, frames, active, timing.Offset, hop);
        var expressionPoints = KaraokeScoring.ExpressionPoints * expression.Share;

        static double Finite(double value) => double.IsFinite(value) ? value : 0;
        return result with
        {
            Presence = result.Presence with { Points = Finite(presencePoints) },
            Timing = result.Timing with { Points = Finite(timingPoints) },
            Steadiness = result.Steadiness with { Points = Finite(steadinessPoints) },
            Expression = result.Expression with { Points = Finite(expressionPoints) },
            Details = details with
            {
                VoicedShare = voicedShare,
                GapShare = gapShare,
                HeldSpread = steady.Spread,
                HeldMeasured = steady.Measured,
                HeldExpected = steady.Expected,
                VibratoNotes = steady.Vibrato,
                LongTones = _events.Count(e => e.Kind == KaraokeTechnique.LongTone),
                LoudnessRange = expression.Loudness,
                PitchRange = expression.Range,
                LinesSung = expression.Lines,
            },
        };
    }

    /// <summary>Which frames are singing (<see cref="KaraokeScoring.ActiveBelowMedianDb"/>).</summary>
    public static bool[] Activity(IReadOnlyList<KaraokeFrame> frames)
    {
        var voicedLevels = frames.Where(f => f.Hz is not null && f.Rms >= KaraokeScoring.ActiveFloorRms).Select(f => f.Rms).ToList();
        var result = new bool[frames.Count];
        if (Median(voicedLevels) is not { } median) return result;
        var floor = Math.Max(KaraokeScoring.ActiveFloorRms, median * Math.Pow(10, -KaraokeScoring.ActiveBelowMedianDb / 20));
        for (var i = 0; i < frames.Count; i++) result[i] = frames[i].Hz is not null && frames[i].Rms >= floor;
        return result;
    }

    // ---- Timing ----

    public readonly record struct TimingResult(double Share, double Offset, double OnTimeShare, int Matched, int Expected);

    /// <summary>The song's expected onsets: every word's start in a word-timed line, the first word's in a line-timed one; each with its tolerance.</summary>
    public static IReadOnlyList<(double Time, double Tolerance)> ExpectedOnsets(KaraokeScoringSong song)
    {
        var targets = new List<(double, double)>();
        foreach (var line in song.Lines)
        {
            if (!line.HasWords) continue;
            if (line.WordTimed)
            {
                var previous = double.NegativeInfinity;
                for (var w = line.WordsFrom; w < line.WordsTo; w++)
                {
                    var word = song.Words[w];
                    if (word.Start - previous < KaraokeScoring.OnsetSpacing) continue;
                    targets.Add((word.Start, KaraokeScoring.WordTolerance));
                    previous = word.Start;
                }
            }
            else
            {
                targets.Add((song.Words[line.WordsFrom].Start, KaraokeScoring.LineTolerance));
            }
        }
        return targets;
    }

    /// <summary>Vocal onsets, in time order.</summary>
    public static IReadOnlyList<double> Onsets(IReadOnlyList<KaraokeFrame> frames, IReadOnlyList<bool> active)
    {
        var onsets = new List<double>();
        var lastActive = double.NegativeInfinity;
        void Add(double time)
        {
            if (onsets.Count > 0 && time - onsets[^1] < KaraokeScoring.OnsetSpacing) return;
            onsets.Add(time);
        }
        for (var index = 0; index < frames.Count; index++)
        {
            var frame = frames[index];
            if (!active[index]) continue;
            try
            {
                // Voicing after silence.
                if (frame.Time - lastActive >= KaraokeScoring.OnsetGap + 0.005)
                {
                    Add(frame.Time);
                    continue;
                }
                // A level rise.
                var level = Decibels(frame.Rms);
                var lowest = level;
                var back = index - 1;
                while (back >= 0 && frames[back].Time >= frame.Time - KaraokeScoring.OnsetRiseWindow)
                {
                    lowest = Math.Min(lowest, Decibels(frames[back].Rms));
                    back--;
                }
                if (level - lowest >= KaraokeScoring.OnsetRiseDb)
                {
                    // At the start of the rise: the first frame 3 dB over the low.
                    var rise = index;
                    while (rise - 1 > back && Decibels(frames[rise - 1].Rms) - lowest >= KaraokeScoring.OnsetRiseDb / 2) rise--;
                    Add(frames[rise].Time);
                    continue;
                }
                // A held pitch step (legato into a new note).
                if (frame.Hz is { } hz && index >= 1 && active[index - 1] && frames[index - 1].Hz is { } before
                    && Math.Abs(KaraokePitch.Cents(hz, before)) >= KaraokeScoring.OnsetStepCents)
                {
                    var holds = true;
                    for (var ahead = index + 1; ahead < frames.Count && frames[ahead].Time <= frame.Time + KaraokeScoring.OnsetHold; ahead++)
                    {
                        if (!active[ahead] || frames[ahead].Hz is not { } next
                            || Math.Abs(KaraokePitch.Cents(next, hz)) > KaraokeScoring.OnsetStepCents / 2)
                        {
                            holds = false;
                            break;
                        }
                    }
                    if (holds) Add(frame.Time);
                }
            }
            finally
            {
                lastActive = frame.Time;
            }
        }
        return onsets;
    }

    public static TimingResult TimingOf(KaraokeScoringSong song, IReadOnlyList<KaraokeFrame> frames, IReadOnlyList<bool> active)
    {
        var targets = ExpectedOnsets(song);
        var onsets = Onsets(frames, active);
        if (targets.Count == 0 || onsets.Count == 0) return new TimingResult(0, 0, 0, 0, targets.Count);

        int? Nearest(double time, double within, bool[] used)
        {
            // Binary search for the first onset at or after time − within.
            int low = 0, high = onsets.Count;
            while (low < high)
            {
                var mid = (low + high) / 2;
                if (onsets[mid] < time - within) low = mid + 1; else high = mid;
            }
            int? best = null;
            for (var index = low; index < onsets.Count && onsets[index] <= time + within; index++)
                if (!used[index] && (best is not { } b || Math.Abs(onsets[index] - time) < Math.Abs(onsets[b] - time))) best = index;
            return best;
        }

        // Pass 1: the steady offset, the median of the nearest onsets' errors.
        var none = new bool[onsets.Count];
        var errors = new List<double>();
        foreach (var target in targets)
            if (Nearest(target.Time, KaraokeScoring.OffsetSearch, none) is { } match) errors.Add(onsets[match] - target.Time);
        var offset = Math.Clamp(Median(errors) ?? 0, -KaraokeScoring.MaxOffset, KaraokeScoring.MaxOffset);

        // Pass 2: each start moved by the offset, matched once each.
        var used = new bool[onsets.Count];
        var credit = 0.0;
        var onTime = 0;
        var matched = 0;
        foreach (var target in targets)
        {
            if (Nearest(target.Time + offset, KaraokeScoring.MatchSearch, used) is not { } match) continue;
            used[match] = true;
            matched++;
            var error = Math.Abs(onsets[match] - (target.Time + offset));
            if (error <= target.Tolerance)
            {
                onTime++;
                credit += 1;
            }
            else
            {
                credit += Math.Max(0, 1 - (error - target.Tolerance) / target.Tolerance);
            }
        }
        var onTimeShare = matched > 0 ? (double)onTime / matched : 0;
        var needed = Math.Max(matched, targets.Count * KaraokeScoring.MatchExpected);
        return new TimingResult(Clamp(credit / Math.Max(needed, 1)), offset, onTimeShare, matched, targets.Count);
    }

    // ---- Steadiness ----

    public readonly record struct SteadinessResult(double Share, double Spread, int Measured, int Expected, int Vibrato);

    /// <summary>A held note: its voiced frames' song times and pitches (Hz), its scoop already left out.</summary>
    public sealed record HeldNote(IReadOnlyList<double> Times, IReadOnlyList<double> Hz);

    /// <summary>
    /// The held notes Steadiness and Key fit measure: long words of word-timed lines, or (line-timed lyrics, or too few
    /// long words) the singer's own held runs inside the lines; and how many were expected.
    /// </summary>
    public static (IReadOnlyList<HeldNote> Notes, int Expected) HeldNotes(KaraokeScoringSong song, IReadOnlyList<KaraokeFrame> frames,
                                                                          IReadOnlyList<bool> active, double offset)
    {
        const double fps = 1 / KaraokePitch.HopSeconds;
        var notes = new List<HeldNote>();
        int expected;
        var heldWords = song.Words.Where(w => song.Lines[w.Line].WordTimed && w.End - w.Start >= KaraokeScoring.HeldWord).ToList();
        if (heldWords.Count >= KaraokeScoring.MinimumHeldWords)
        {
            expected = heldWords.Count;
            foreach (var word in heldWords)
            {
                double from = word.Start + offset + KaraokeScoring.HeldOnsetSkip, to = word.End + offset;
                var (lo, hi) = FramesIn(from, to, frames);
                if (hi <= lo) continue;
                var voiced = new List<int>();
                for (var i = lo; i < hi; i++) if (active[i] && frames[i].Hz is not null) voiced.Add(i);
                var span = Math.Max(to - from, KaraokePitch.HopSeconds);
                if (voiced.Count * KaraokePitch.HopSeconds < KaraokeScoring.HeldVoicedShare * span || voiced.Count == 0) continue;
                notes.Add(new HeldNote([.. voiced.Select(i => frames[i].Time)], [.. voiced.Select(i => frames[i].Hz!.Value)]));
            }
        }
        else
        {
            // Line-timed lyrics, or too few long words: the singer's own held runs inside the lines. Expected: one per line.
            expected = song.Lines.Count;
            foreach (var line in song.Lines)
            {
                var (lo, hi) = FramesIn(line.Start + offset, line.End + offset + KaraokeScoring.PresenceTail, frames);
                var times = new List<double>();
                var hzs = new List<double>();
                var lastTime = double.NegativeInfinity;
                void Close()
                {
                    if (hzs.Count * KaraokePitch.HopSeconds >= KaraokeScoring.HeldWord - KaraokeScoring.HeldOnsetSkip && hzs.Count > 0)
                        notes.Add(new HeldNote([.. times], [.. hzs]));
                    times.Clear();
                    hzs.Clear();
                }
                for (var index = lo; index < hi; index++)
                {
                    if (!active[index] || frames[index].Hz is not { } hz) continue;
                    var breaks = frames[index].Time - lastTime > KaraokeScoring.VoicingBridge + 0.011
                                 || (hzs.Count > 0 && Math.Abs(KaraokePitch.Cents(hz, hzs[^1])) > KaraokeScoring.RunBreakCents);
                    if (breaks) Close();
                    times.Add(frames[index].Time);
                    hzs.Add(hz);
                    lastTime = frames[index].Time;
                }
                Close();
            }
            // Skip each run's scoop, as for words.
            var skip = (int)Math.Round(KaraokeScoring.HeldOnsetSkip * fps, MidpointRounding.AwayFromZero);
            for (var n = 0; n < notes.Count; n++)
            {
                var drop = Math.Min(skip, notes[n].Hz.Count / 4);
                notes[n] = new HeldNote([.. notes[n].Times.Skip(drop)], [.. notes[n].Hz.Skip(drop)]);
            }
        }
        return (notes, expected);
    }

    /// <summary>Steadiness of the held notes (cents from each note's first frame).</summary>
    public static SteadinessResult Steadiness((IReadOnlyList<HeldNote> Notes, int Expected) held)
    {
        const double fps = 1 / KaraokePitch.HopSeconds;
        var notes = held.Notes.Where(n => n.Hz.Count > 0).Select(n => n.Hz.Select(h => KaraokePitch.Cents(h, n.Hz[0])).ToArray()).ToList();
        if (notes.Count == 0) return new SteadinessResult(0, 0, 0, held.Expected, 0);
        var qualities = new List<double>();
        var spreads = new List<double>();
        var vibrato = 0;
        foreach (var cents in notes)
        {
            var found = Vibrato(cents, fps);
            if (found is not null) vibrato++;
            var s = Spread(cents, fps, found?.Rate);
            spreads.Add(s);
            qualities.Add(Clamp((KaraokeScoring.SteadyBad - s) / (KaraokeScoring.SteadyBad - KaraokeScoring.SteadyGood)));
        }
        var mean = qualities.Average();
        var coverage = Math.Min(1, notes.Count / Math.Max(1, held.Expected * KaraokeScoring.HeldCoverage));
        var vibratoShare = Math.Min(1, vibrato / Math.Max(1, notes.Count * KaraokeScoring.VibratoShareFull));
        var share = Clamp((mean + KaraokeScoring.VibratoBonus * vibratoShare) * coverage);
        return new SteadinessResult(share, Median(spreads) ?? 0, notes.Count, held.Expected, vibrato);
    }

    /// <summary>
    /// How unsteady a held note is (cents): vibrato removed with a moving average one period long (or
    /// <see cref="KaraokeScoring.JitterSmoothing"/>), then the RMS of the standard deviations over windows.
    /// </summary>
    public static double Spread(IReadOnlyList<double> cents, double fps, double? vibratoRate = null)
    {
        if (cents.Count < 3) return 0;
        var smoothing = vibratoRate is { } rate ? 1 / rate : KaraokeScoring.JitterSmoothing;
        var carrier = MovingAverage(cents, Math.Max(1, (int)Math.Round(smoothing * fps, MidpointRounding.AwayFromZero)));
        var window = Math.Max(3, (int)Math.Round(KaraokeScoring.SpreadWindow * fps, MidpointRounding.AwayFromZero));
        var hop = Math.Max(1, (int)Math.Round(KaraokeScoring.SpreadHop * fps, MidpointRounding.AwayFromZero));
        if (carrier.Length <= window) return StandardDeviation(carrier);
        var variances = new List<double>();
        for (var start = 0; start + window <= carrier.Length; start += hop)
        {
            var sd = StandardDeviation(carrier.AsSpan(start, window));
            variances.Add(sd * sd);
        }
        return Math.Sqrt(variances.Sum() / variances.Count);
    }

    /// <summary>A regular 4–8 Hz undulation in <paramref name="cents"/> (a pitch track at <paramref name="fps"/>): its rate (Hz) and extent (± cents), or null.</summary>
    public static (double Rate, double Extent)? Vibrato(IReadOnlyList<double> cents, double fps)
    {
        var lagMin = (int)Math.Floor(fps / KaraokeScoring.VibratoHighHz);
        var lagMax = (int)Math.Ceiling(fps / KaraokeScoring.VibratoLowHz);
        if (lagMin < 2 || cents.Count < lagMax * 3) return null;
        // High-pass: take off a centred moving average, which drift and slow wobble mostly live in.
        var trend = MovingAverage(cents, Math.Max(3, (int)Math.Round(KaraokeScoring.VibratoHighPass * fps, MidpointRounding.AwayFromZero)));
        var n = cents.Count;
        var wave = new double[n];
        for (var i = 0; i < n; i++) wave[i] = cents[i] - trend[i];
        var energy = 0.0;
        foreach (var w in wave) energy += w * w;
        if (!(energy > 0)) return null;
        // Normalised autocorrelation, corrected for the shrinking overlap.
        double R(int lag)
        {
            var sum = 0.0;
            for (var index = 0; index < n - lag; index++) sum += wave[index] * wave[index + lag];
            return sum / (n - lag) / (energy / n);
        }
        var correlations = new double[lagMax + 2];
        for (var lag = 0; lag <= lagMax + 1; lag++) correlations[lag] = lag < n ? R(lag) : 0;
        int? best = null;
        for (var lag = lagMin; lag <= lagMax; lag++)
        {
            if (lag < 1 || lag + 1 >= correlations.Length) continue;
            var value = correlations[lag];
            if (value < correlations[lag - 1] || value < correlations[lag + 1]) continue;
            if (best is not { } b || value > correlations[b]) best = lag;
        }
        if (best is not { } chosen || correlations[chosen] < KaraokeScoring.VibratoMinStrength) return null;
        var trough = 0.0;
        if (chosen > 1)
        {
            trough = double.PositiveInfinity;
            for (var lag = 1; lag < chosen; lag++) trough = Math.Min(trough, correlations[lag]);
        }
        if (trough > KaraokeScoring.VibratoMaxTrough) return null;
        double period = chosen;
        double a = correlations[chosen - 1], bb = correlations[chosen], c = correlations[chosen + 1];
        var curve = a - 2 * bb + c;
        if (curve < -1e-12) period += Math.Clamp(0.5 * (a - c) / curve, -0.5, 0.5);
        var rateHz = fps / period;
        var extent = Math.Sqrt(2 * energy / n);
        if (rateHz < KaraokeScoring.VibratoLowHz * 0.95 || rateHz > KaraokeScoring.VibratoHighHz * 1.05
            || extent < KaraokeScoring.VibratoMinExtent || extent > KaraokeScoring.VibratoMaxExtent) return null;
        return (rateHz, extent);
    }

    // ---- Expression ----

    public static (double Share, double Loudness, double Range, int Lines) ExpressionOf(KaraokeScoringSong song, IReadOnlyList<KaraokeFrame> frames,
                                                                                       IReadOnlyList<bool> active, double offset, double hop)
    {
        var levels = new List<double>();
        var pitches = new List<double>();
        foreach (var line in song.Lines)
        {
            double from = line.Start + offset, to = line.End + offset + KaraokeScoring.PresenceTail;
            var (lo, hi) = FramesIn(from, to, frames);
            var slice = new List<int>();
            for (var i = lo; i < hi; i++) if (active[i]) slice.Add(i);
            foreach (var i in slice) if (frames[i].Hz is { } hz) pitches.Add(hz);
            if (slice.Count * hop < KaraokeScoring.LineVoicedShare * Math.Max(to - from, hop)) continue;
            if (Median([.. slice.Select(i => Decibels(frames[i].Rms))]) is { } level) levels.Add(level);
        }
        if (levels.Count < KaraokeScoring.MinimumLines || pitches.Count == 0) return (0, 0, 0, levels.Count);
        var loudness = Percentile(levels, 0.9) - Percentile(levels, 0.1);
        var reference = pitches[0];
        var cents = pitches.Select(p => KaraokePitch.Cents(p, reference)).ToList();
        var range = (Percentile(cents, 0.95) - Percentile(cents, 0.05)) / 100;
        var dynamics = Clamp(loudness / KaraokeScoring.DynamicsFull);
        var used = Clamp((range - KaraokeScoring.RangeNone) / (KaraokeScoring.RangeFull - KaraokeScoring.RangeNone));
        var coverage = Math.Min(1, levels.Count / Math.Max(1, song.Lines.Count * KaraokeScoring.LineCoverage));
        var share = Clamp((KaraokeScoring.DynamicsWeight * dynamics + KaraokeScoring.RangeWeight * used) * coverage);
        return (share, loudness, range, levels.Count);
    }

    // ---- Helpers ----

    public static double Clamp(double value) => double.IsFinite(value) ? Math.Clamp(value, 0, 1) : 0;

    public static double Decibels(double rms) => 20 * Math.Log10(Math.Max(rms, 1e-6));

    public static double? Median(IReadOnlyList<double> values) => values.Count == 0 ? null : KaraokePitchSmoother.Median(values);

    /// <summary>Linear-interpolated percentile <paramref name="p"/> (0–1).</summary>
    public static double Percentile(IReadOnlyList<double> values, double p)
    {
        if (values.Count == 0) return 0;
        var sorted = values.ToArray();
        Array.Sort(sorted);
        if (sorted.Length == 1) return sorted[0];
        var position = p * (sorted.Length - 1);
        var low = (int)Math.Floor(position);
        var high = Math.Min(low + 1, sorted.Length - 1);
        return sorted[low] + (sorted[high] - sorted[low]) * (position - low);
    }

    public static double StandardDeviation(ReadOnlySpan<double> values)
    {
        if (values.Length <= 1) return 0;
        var mean = 0.0;
        foreach (var v in values) mean += v;
        mean /= values.Length;
        var sum = 0.0;
        foreach (var v in values) sum += (v - mean) * (v - mean);
        return Math.Sqrt(sum / values.Length);
    }

    /// <summary>A centred moving average <paramref name="length"/> samples long (shorter at the ends).</summary>
    public static double[] MovingAverage(IReadOnlyList<double> values, int length)
    {
        if (length <= 1 || values.Count <= 1) return [.. values];
        var sums = new double[values.Count + 1];
        for (var i = 0; i < values.Count; i++) sums[i + 1] = sums[i] + values[i];
        var half = length / 2;
        var result = new double[values.Count];
        for (var index = 0; index < values.Count; index++)
        {
            int from = Math.Max(0, index - half), to = Math.Min(values.Count, index - half + length);
            result[index] = (sums[to] - sums[from]) / Math.Max(1, to - from);
        }
        return result;
    }

    /// <summary>Overlapping windows joined, in time order.</summary>
    public static IReadOnlyList<(double From, double To)> Merge(IEnumerable<(double From, double To)> windows)
    {
        var merged = new List<(double From, double To)>();
        foreach (var window in windows.OrderBy(w => w.From))
        {
            if (merged.Count > 0 && window.From <= merged[^1].To)
                merged[^1] = (merged[^1].From, Math.Max(merged[^1].To, window.To));
            else
                merged.Add(window);
        }
        return merged;
    }

    /// <summary>Indices [lo, hi) of the frames inside [from, to] (frames sorted by time).</summary>
    public static (int Lo, int Hi) FramesIn(double from, double to, IReadOnlyList<KaraokeFrame> frames)
    {
        int low = 0, high = frames.Count;
        while (low < high)
        {
            var mid = (low + high) / 2;
            if (frames[mid].Time < from) low = mid + 1; else high = mid;
        }
        var end = low;
        while (end < frames.Count && frames[end].Time <= to) end++;
        return (low, end);
    }

    /// <summary>Seconds of singing inside <paramref name="windows"/> (merged, in order), each active frame standing for one hop.</summary>
    public static double ActiveTime(IEnumerable<(double From, double To)> windows, IReadOnlyList<KaraokeFrame> frames, IReadOnlyList<bool> active, double hop)
    {
        var total = 0.0;
        foreach (var (from, to) in windows)
        {
            var (lo, hi) = FramesIn(from, to, frames);
            var count = 0;
            for (var i = lo; i < hi; i++) if (active[i]) count++;
            total += count * hop;
        }
        return total;
    }
}
