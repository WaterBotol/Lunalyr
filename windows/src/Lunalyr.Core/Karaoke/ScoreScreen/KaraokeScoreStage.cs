// Karaoke scoring on screen: what outlives a frame. Ported from the Mac's KaraokeScoreView.swift (KaraokeScoreStage;
// 0dfd93e, 76f2319; Test Builds 180–191; ebf6d5f, fbce9a6; Test Builds 192–203; Lunalyr's own lines): the clock that
// keeps going while song time stands still at the song's end, the last song's card and stats (so they can leave once the
// next song has begun, or stay over it while Karaoke holds it paused), and the night stats as last worked out. Fed once
// per drawn frame by the karaoke overlays with plain values (Facts), so tests drive it. While singing: the live strip. At
// the end pause (or as the last line goes, on a song Karaoke won't pause): the D3 end card. Between songs, once the card
// has gone, when more than one song has been sung tonight: the night stats.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.Night;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Karaoke.ScoreScreen;

/// <summary>The strip at one moment.</summary>
/// <param name="Time">Song time now.</param>
/// <param name="Offset">px at 1080p.</param>
public sealed record KaraokeStripState(KaraokeLiveBoard Board, double Time, double Opacity = 1, double Offset = 0);

/// <summary>The end card at one moment.</summary>
public sealed record KaraokeCardState(KaraokeEndCard Card, KaraokeMotion Motion = default, KaraokeExit Exit = default);

/// <summary>The night stats at one moment.</summary>
public sealed record KaraokeStatsState(KaraokeNightStats Stats, KaraokeMotion Motion = default, KaraokeExit Exit = default,
                                       KaraokeNightStats? Previous = null, double? ChangeAge = null);

/// <summary>One frame's overlays: each null when it isn't drawn.</summary>
public readonly record struct KaraokeScoreFrame(KaraokeStripState? Strip, KaraokeCardState? Card, KaraokeStatsState? Stats)
{
    /// <summary>The scrim's strength: the card's or the stats', whichever is stronger.</summary>
    public double Scrim
    {
        get
        {
            var card = Card is { } c ? c.Motion.Progress(KaraokeCardTimeline.Scrim.Start, KaraokeCardTimeline.Scrim.Duration) * c.Exit.Scrim : 0;
            var stats = Stats is { } s ? s.Motion.Progress(KaraokeStatsTimeline.Scrim.Start, KaraokeStatsTimeline.Scrim.Duration) * s.Exit.Scrim : 0;
            return Math.Max(card, stats);
        }
    }
}

/// <summary>The score overlays' memory between frames. One per surface; not thread-safe (fed and read on the render thread).</summary>
public sealed class KaraokeScoreStage
{
    /// <summary>One frame's facts: the song, its time and play state, the wall time, and what scoring and the ranking hold.</summary>
    public sealed record Facts
    {
        public string? Song { get; init; }
        public IReadOnlyList<LyricLine> Lines { get; init; } = [];
        public double Time { get; init; }
        public bool Playing { get; init; }
        public double Wall { get; init; }
        public double? CardStart { get; init; }
        public KaraokeSongResult? Result { get; init; }
        public KaraokeRankingEntry? Entry { get; init; }
        public IReadOnlyList<KaraokeRankingEntry> Entries { get; init; } = [];
        public DateTimeOffset? TonightSince { get; init; }
        public KaraokeLiveBoard Board { get; init; } = KaraokeLiveBoard.Empty;
        public DateTimeOffset Now { get; init; } = DateTimeOffset.Now;
        /// <summary>The next song's title, when it is known (never on Windows: there is no queue to read).</summary>
        public string? UpNext { get; init; }
    }

    /// <summary>The last song's overlays leaving: when the song changed, the card clock it had reached, its card, and its stats if they were up.</summary>
    public sealed record Leaving(double At, double? Clock, KaraokeEndCard? Card, KaraokeNightStats? Stats);

    /// <summary>
    /// The last song's card, kept up over the next song while Karaoke holds that one paused at its start (its pause landed
    /// after the track had moved on): from the card clock it had reached at the change (<paramref name="Clock"/>, at wall
    /// <paramref name="At"/>), until the new song has played for <see cref="Grace"/> (<paramref name="Played"/>: since
    /// when) or the card's own time is up. Ported from the Mac's KaraokeScoreStage.Carried (ebf6d5f).
    /// </summary>
    public sealed record Carried(KaraokeEndCard Card, double Clock, double At, double? Played = null)
    {
        /// <summary>The next song plays for a moment before Karaoke's pause reaches the player: only playing on past this lets the card go.</summary>
        public const double Grace = 1.5;

        /// <summary>When the card starts to leave for the next song playing, if it does.</summary>
        public double? LeavesAt => Played is { } played ? played + Grace : null;

        public double CardClock(double wall) => Clock + (Math.Min(wall, LeavesAt ?? wall) - At);
    }

    /// <summary>Worked out again at most this often (wall s), or when the ranking changes.</summary>
    public const double StatsEvery = 1.0;

    private KaraokeInterludeClock _clock;
    private KaraokeSongResult? _cardKey;
    private Guid? _cardEntry;
    private double? _lastTime;
    private double? _cardStart;
    private double? _statsAt;
    private IReadOnlyList<KaraokeRankingEntry> _statsKey = [];
    private double[] _linesKey = [];

    public KaraokeInterludeClock Clock => _clock;
    public Leaving? LeavingNow { get; private set; }
    /// <summary>The last song's card kept up over the next song (see <see cref="Carried"/>).</summary>
    public Carried? CarriedNow { get; private set; }
    public KaraokeEndCard? Card { get; private set; }
    public KaraokeNightStats? Stats { get; private set; }
    public KaraokeNightStats? PreviousStats { get; private set; }
    public double? StatsChangedAt { get; private set; }
    /// <summary>The song's first sung line, and when its last line leaves (song s).</summary>
    public double? FirstLine { get; private set; }
    public double? LastLeave { get; private set; }

    public void Feed(Facts facts, KaraokeNight night)
    {
        ArgumentNullException.ThrowIfNull(facts);
        ArgumentNullException.ThrowIfNull(night);
        var wall = facts.Wall;
        if (facts.Song != _clock.Song)
        {
            if (_clock.Song is not null)
            {
                var old = CardClock(wall);
                var statsUp = KaraokeInterlude.StatsAge(old, AtEnd(wall)) is not null ? Stats : null;
                var cardUp = old is { } o && o >= 0 && o < KaraokeCardTimeline.ExitAt;
                // A card still up goes on over the next song while that one stands still at its start; a card already
                // leaving leaves.
                CarriedNow = cardUp && Card is { } up && old is { } reached ? new Carried(up, reached, wall) : null;
                var leavingCard = CarriedNow is null && old is { } c && c >= 0 && c < KaraokeCardTimeline.ExitAt + KaraokeExit.Clear;
                LeavingNow = (leavingCard && Card is not null) || statsUp is not null
                    ? new Leaving(wall, old, leavingCard ? Card : null, statsUp) : null;
            }
            _clock.Update(facts.Song, true, wall);
            Card = null;
            _cardKey = null;
            _cardEntry = null;
            _cardStart = null;
            _lastTime = null;
            night.BeginSong();
        }
        if (LeavingNow is { } leaving && (wall - leaving.At > KaraokeExit.Clear + 0.1 || wall < leaving.At)) LeavingNow = null;
        if (CarriedNow is { } carried)
        {
            // Paused again within the grace (Karaoke's pause arriving): held.
            if (facts.Playing) { if (carried.Played is null) carried = carried with { Played = wall }; }
            else if (carried.LeavesAt is { } leaves && wall < leaves) carried = carried with { Played = null };
            var gone = (carried.LeavesAt is { } leavesAt && wall - leavesAt > KaraokeExit.Clear + 0.1)
                       || carried.CardClock(wall) > KaraokeCardTimeline.ExitAt + KaraokeExit.Clear + 0.1 || wall < carried.At;
            CarriedNow = gone ? null : carried;
        }
        // Lines: when the strip comes in and goes.
        var timing = KaraokeScoringModel.Timing(facts.Lines);
        if (!timing.AsSpan().SequenceEqual(_linesKey))
        {
            _linesKey = timing;
            var schedule = KaraokeSchedule.Build(facts.Lines);
            FirstLine = schedule.Lines.Count > 0 ? facts.Lines[schedule.Lines[0].Row].Start : null;
            LastLeave = schedule.Lines.Count > 0 ? schedule.Lines[^1].Leave : null;
        }
        if (_cardStart is not null && facts.CardStart is null) _clock.RestartHold();
        _cardStart = facts.CardStart;
        _lastTime = facts.Time;
        // Only standing still once the card is due counts (a pause mid-song doesn't move the card on); the model has
        // already placed the card at a song's stop at its end.
        var late = _cardStart is { } start && facts.Time >= start - 0.05;
        _clock.Update(facts.Song, facts.Playing || !late, wall);
        // The night: ranges from the board, each result once.
        night.Sync(facts.TonightSince);
        night.Observe(facts.Board);
        night.Commit(facts.Result, facts.Board);
        // The card, made once per result.
        if (facts.Result is { } result)
        {
            if (!Equals(result, _cardKey) || facts.Entry?.Id != _cardEntry)
            {
                _cardKey = result;
                _cardEntry = facts.Entry?.Id;
                Card = KaraokeEndCard.Make(result, facts.Entry, facts.Entries, facts.Now, facts.TonightSince);
            }
        }
        else
        {
            Card = null;
            _cardKey = null;
        }
        // The night stats.
        if (!ReferenceEquals(facts.Entries, _statsKey) && !facts.Entries.SequenceEqual(_statsKey)
            || _statsAt is not { } at || wall - at >= StatsEvery || wall < at)
        {
            _statsKey = facts.Entries;
            _statsAt = wall;
            var next = KaraokeNightStats.Make(facts.Entries, facts.Now, facts.TonightSince, night.Ranges, facts.UpNext);
            if (next is not null && Stats is { } shown && !SameFigures(next, shown))
            {
                PreviousStats = shown;
                StatsChangedAt = wall;
            }
            Stats = next;
        }
    }

    /// <summary>Two stats with the same figures (the date and up next aside).</summary>
    public static bool SameFigures(KaraokeNightStats a, KaraokeNightStats b)
    {
        ArgumentNullException.ThrowIfNull(a);
        ArgumentNullException.ThrowIfNull(b);
        return a.Singers.SequenceEqual(b.Singers) && a.SongsTonight == b.SongsTonight && a.Scale == b.Scale;
    }

    /// <summary>The card clock: song seconds since the card was called, plus the wall seconds song time has stood still at the song's end.</summary>
    public double? CardClock(double wall) =>
        _cardStart is { } start && _lastTime is { } last ? last - start + _clock.Held(wall) : null;

    /// <summary>Whether the song has stood still at its end (the pause between songs): the night stats show only then.</summary>
    public bool AtEnd(double wall) => _clock.Held(wall) > 0;

    /// <summary>
    /// The overlays at <paramref name="wall"/>. The scene on screen (<paramref name="live"/>) draws the strip and this
    /// song's card and stats; a scene fading out draws the last song's, leaving, so an exit fades with its own scene.
    /// </summary>
    public KaraokeScoreFrame Frame(KaraokeLiveBoard board, double time, double wall, bool listening, bool reduced, bool live = true)
    {
        ArgumentNullException.ThrowIfNull(board);
        if (!live && LeavingNow is { } leaving)
        {
            var age = Math.Max(0, wall - leaving.At);
            KaraokeCardState? leavingCard = null;
            KaraokeStatsState? leavingStats = null;
            if (leaving.Card is { } card && leaving.Clock is { } old)
            {
                var natural = old - KaraokeCardTimeline.ExitAt;
                var exit = new KaraokeExit(natural > 0 ? natural + age : age, reduced);
                if (!exit.Done) leavingCard = new KaraokeCardState(card, new KaraokeMotion(old, reduced), exit);
            }
            if (leaving.Stats is { } stats && leaving.Clock is { } was)
            {
                var exit = new KaraokeExit(age, reduced);
                if (!exit.Done) leavingStats = new KaraokeStatsState(stats, new KaraokeMotion(was - KaraokeInterlude.StatsStart, reduced), exit);
            }
            return new KaraokeScoreFrame(null, leavingCard, leavingStats);
        }
        KaraokeStripState? strip = null;
        if (live && listening && board.Mics.Count > 0 && FirstLine is { } first && LastLeave is { } lastLeave)
        {
            var presence = KaraokeStripTimeline.Presence(time - (first - KaraokeStripTimeline.Lead),
                                                         time - (lastLeave + KaraokeStripTimeline.LeaveAfter), reduced);
            if (presence.Opacity > 0.002) strip = new KaraokeStripState(board, time, presence.Opacity, presence.X);
        }
        var clock = CardClock(wall);
        KaraokeCardState? cardState = null;
        if (Card is { } shownCard && KaraokeInterlude.Card(clock, reduced) is { } phase)
        {
            cardState = new KaraokeCardState(shownCard, phase.Motion, phase.Exit);
        }
        else if (live && CarriedNow is { } carried && KaraokeInterlude.Card(carried.CardClock(wall), reduced) is { } carriedPhase)
        {
            // The last song's card, until this one plays.
            KaraokeExit? played = carried.LeavesAt is { } leaves && wall >= leaves ? new KaraokeExit(wall - leaves, reduced) : null;
            var exit = played is { } byPlay && (byPlay.Age ?? -1) > (carriedPhase.Exit.Age ?? -1) ? byPlay : carriedPhase.Exit;
            if (!exit.Done) cardState = new KaraokeCardState(carried.Card, carriedPhase.Motion, exit);
        }
        KaraokeStatsState? statsState = null;
        if (Stats is { } shownStats && KaraokeInterlude.StatsAllowed(true, shownStats.SongsTonight)
            && KaraokeInterlude.StatsAge(clock, AtEnd(wall)) is { } statsAge)
        {
            double? change = StatsChangedAt is { } changed && wall - changed is var since && since >= 0 && since < 2 ? since : null;
            statsState = new KaraokeStatsState(shownStats, new KaraokeMotion(statsAge, reduced), default,
                                               change is null ? null : PreviousStats, change);
        }
        return new KaraokeScoreFrame(strip, cardState, statsState);
    }

    /// <summary>
    /// Whether anything moves at <paramref name="wall"/> (so the layer gets every frame, song time standing still or
    /// not): from the card's call until the stats have settled (or the card has cleared when no stats are due), a change
    /// in the stats, and a last song's overlays leaving.
    /// </summary>
    public bool Moves(double wall, bool listening)
    {
        if (listening) return true;
        if (CarriedNow is not null) return true;
        if (LeavingNow is { } leaving && wall >= leaving.At && wall - leaving.At <= KaraokeExit.Clear + 0.1) return true;
        if (CardClock(wall) is not { } clock) return false;
        var statsDue = Stats is not null && AtEnd(wall);
        if (Card is null && !statsDue) return false;
        var end = statsDue ? KaraokeInterlude.StatsStart + KaraokeStatsTimeline.Settled : KaraokeCardTimeline.ExitAt + KaraokeExit.Clear + 0.1;
        if (clock >= -0.05 && clock <= end) return true;
        return statsDue && StatsChangedAt is { } changed && wall >= changed && wall - changed < 1.5 && clock >= KaraokeInterlude.StatsStart;
    }
}
