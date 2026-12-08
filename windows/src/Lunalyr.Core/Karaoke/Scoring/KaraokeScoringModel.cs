// Karaoke scoring: what the app holds while a song plays. Ported from the Mac's KaraokeScoringModel.swift (2c4e346,
// dd924cb, 28b56be, 929bb9e, 310ef90, ed1d155; Test Builds 180–191; 011dffb, ebf6d5f, 795eadf, fbce9a6; Test Builds
// 192–203; Lunalyr's own lines).
//
// The model listens only while all of these hold: Scoring is on, Karaoke is on, at least one microphone is picked, the
// song has timed lines, and it is playing. It closes the microphones as soon as one stops holding and when the singing
// is over: after the song's last line, or when the song reaches its end (Karaoke pauses each song just before it ends).
// It starts over for each song, and for each play of it. Each pick has its own session; the song gets one score, the
// mean of the mics that sang, which goes into the 30-day ranking. The caller feeds it the song's position (Update), so it
// has no clock of its own to go wrong.
//
// Pitch: while the mics listen, the PC's own audio is analysed too (the visualisers' loopback capture), but only if that
// capture is already known to work; it never asks. It gives the song's harmony (Key fit) and, through the voice separator,
// its own vocal melody (KaraokeMelody). One harmony and one reference per song serve every mic.
//
// Where the Mac's model lives on the main actor, this one is single-threaded by contract: every public member is called
// on the dispatcher's thread, and what arrives from the sessions' and the permission's threads is posted there.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.Tunes;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>The thread the scoring model runs on.</summary>
public interface IKaraokeDispatcher
{
    /// <summary>Runs <paramref name="action"/> on the model's thread, after what was posted before.</summary>
    void Post(Action action);

    /// <summary>Runs <paramref name="action"/> on the model's thread in <paramref name="seconds"/>.</summary>
    void PostAfter(double seconds, Action action);
}

/// <summary>Karaoke scoring's model (Mac <c>KaraokeScoringModel</c>).</summary>
public sealed class KaraokeScoringModel : IKaraokeScoring, IKaraokeLiveVoice
{
    /// <summary>Restarts after a mic's input stopped by itself, per mic and song; after this many that mic gives up.</summary>
    public const int MaximumRestarts = 3;
    /// <summary>The song is at its end from this long (s) before its duration, by the player's own position.</summary>
    public const double EndWithin = 1.0;
    /// <summary>The lyric time must be within this (s) of the duration too, so a stale position can't end a new song.</summary>
    public const double EndLyricSlack = 10.0;
    /// <summary>When the song stops at its end before its card: how far (song s) before that moment the card is placed.</summary>
    public const double EndCardSettle = 1.6;
    /// <summary>The live board goes out at most this often (s): the sessions' own cadence however many mics are picked.</summary>
    public const double PublishInterval = 0.03;
    /// <summary>The shortest song Karaoke pauses at the end of (the Mac's <c>KaraokeSongEndRule.shortest</c>).</summary>
    public const double ShortestSong = 30.0;
    /// <summary>How far (s) before a song's end Karaoke pauses it (the Mac's <c>KaraokeSongEndRule.lead</c>; Shell's KaraokeSongEndRule.Lead).</summary>
    public const double EndPauseLead = 0.75;

    /// <summary>What the model is wired to.</summary>
    public sealed record Options
    {
        /// <summary>Whether Scoring and Karaoke are both on.</summary>
        public required Func<bool> Enabled { get; init; }
        /// <summary>The picked microphones, in Mic order.</summary>
        public required Func<IReadOnlyList<KaraokeMicPick>> Picks { get; init; }
        /// <summary>A pick's audio input, made when first needed for a song.</summary>
        public required Func<KaraokeMicPick, IKaraokeAudioInput> MakeInput { get; init; }
        public required IKaraokeDispatcher Dispatcher { get; init; }
        /// <summary>The player's track and position (the song's end, the ranking).</summary>
        public Func<KaraokeNowPlaying?> NowPlaying { get; init; } = () => null;
        /// <summary>Where each song's score goes (in memory if not given).</summary>
        public KaraokeRanking? Ranking { get; init; }
        /// <summary>The host clock the inputs stamp frames with.</summary>
        public Func<double> HostNow { get; init; } = KaraokeSongClock.HostNow;
        /// <summary>The real clock, for the board's cadence.</summary>
        public Func<double> WallNow { get; init; } = KaraokeSongClock.HostNow;
        /// <summary>Each mic's level, for Karaoke Controls' meters.</summary>
        public KaraokeMicLevels? Levels { get; init; }
        /// <summary>The PC's audio for Pitch (null: Pitch is always left out).</summary>
        public IKaraokeMusicSource? Music { get; init; }
        /// <summary>The voice separator for the reference melody, made for the capture's rate (null: Key fit only).</summary>
        public Func<double, IKaraokeStreamSeparator?>? MakeSeparator { get; init; }
        /// <summary>Hear mics is playing a singer through the PC: the PC's audio then carries the singer too, so it isn't listened to.</summary>
        public Func<bool> MicsAudible { get; init; } = () => false;
        /// <summary>
        /// The song melodies kept on this PC, whose UltraStar charts give the notes ahead and what Pitch judges by (null:
        /// none used). Windows only reads charts from it: no tune is learned (no vocal remover).
        /// </summary>
        public KaraokeTuneStore? Guides { get; init; }
        public Logger Log { get; init; } = Logger.Null;
    }

    private sealed class Mic
    {
        public KaraokeScoringSession? Session;
        public bool Running;
        /// <summary>Times its input was opened this song (for the log).</summary>
        public int Opens;
        public int Restarts;
        public string? Failure;
        public KaraokeLiveState Live = KaraokeLiveState.Empty;
    }

    private readonly Options _o;
    private readonly KaraokeSongClock _clock = new();
    private readonly Dictionary<string, Mic> _mics = new(StringComparer.Ordinal);

    private IReadOnlyList<LyricLine> _lines = [];
    private double[] _timing = [];
    private double? _firstStart;
    private string? _songId;
    private int _generation;
    private bool _finished;
    /// <summary>When the singing is over: the last line gone. The mics close and the song is scored and ranked here.</summary>
    private double? _singingEnd;
    /// <summary>The furthest song time since the singing was over.</summary>
    private double _furthest;
    /// <summary>The ranking entry the score made again after a skip back replaces.</summary>
    private KaraokeRankingEntry? _replacedEntry;
    /// <summary>How far back (s) a skip goes to count as one, once the singing is over.</summary>
    public const double SkipBack = 1.0;
    private double? _lastTime;
    private bool _lastPlaying;
    private bool? _musicPermitted;
    private KaraokeHarmonyFeed? _harmony;
    private bool _musicOn;
    private bool _musicHeldForHearMics;
    private KaraokeViewFollow _follow = KaraokeViewFollow.Start;
    private double? _followTime;
    private readonly KaraokeVoiceLag _lag = new();
    private bool _publishPending;
    private double _lastPublish = double.NegativeInfinity;
    private string[] _published = [];
    /// <summary>This song's chart, placed on the song's time, and the song it was looked up for.</summary>
    private KaraokeTune? _guide;
    private string? _guideSong;
    /// <summary>Octaves the guide is drawn away from where it is written.</summary>
    private int _guideOctave;
    private KaraokeGuideStatus _guideStatus = KaraokeGuideStatus.None;
    private bool _authorizing;
    private int _authorizingThread;

    // Published state (read from any thread).
    private volatile KaraokeLiveBoard _live = KaraokeLiveBoard.Empty;
    private KaraokeScoringStatus _status = KaraokeScoringStatus.Off;
    private KaraokeSongResult? _result;
    private KaraokeRankingEntry? _rankedEntry;
    private double? _cardStart;
    // What other threads read of the four above, replaced whole on each change (a struct or double? could tear).
    private sealed record Shared(KaraokeScoringStatus Status, KaraokeSongResult? Result, KaraokeRankingEntry? RankedEntry, double? CardStart,
                                 KaraokeGuideStatus GuideStatus);
    private volatile Shared _shared = new(KaraokeScoringStatus.Off, null, null, null, KaraokeGuideStatus.None);
    private (KaraokeLiveBoard Board, KaraokeVoiceSample? Sample) _voice = (KaraokeLiveBoard.Empty, null);

    public KaraokeScoringModel(Options options)
    {
        _o = options;
        Ranking = options.Ranking ?? new KaraokeRanking();
    }

    public KaraokeRanking Ranking { get; }
    public KaraokeScoringStatus Status => _shared.Status;
    public KaraokeLiveBoard Live => _live;
    public KaraokeSongResult? Result => _shared.Result;
    public KaraokeRankingEntry? RankedEntry => _shared.RankedEntry;
    /// <summary>
    /// The song time the end card comes in at: when Karaoke pauses the song at its end, <see cref="EndCardSettle"/> before
    /// that moment (song time stands still there, so the card is already in). The owner, 1 Dec 2026: "Yes, at the pause".
    /// A song Karaoke won't pause (a stream, a short track, an unknown player) gets it as its last line goes. Null until
    /// then: the score is made as the last line goes either way.
    /// </summary>
    public double? CardStart => _shared.CardStart;
    /// <summary>What the strip knows of this song ahead, for Karaoke Controls (the Mac's <c>guideStatus</c>).</summary>
    public KaraokeGuideStatus GuideStatus => _shared.GuideStatus;

    public event EventHandler? Changed;
    public event EventHandler? LiveChanged;

    // ---- Voice-lit ----

    /// <summary>The loudest mic's voice, for voice-lit lyrics (null while no mic has been heard).</summary>
    public KaraokeVoiceSample? Latest
    {
        get
        {
            var board = _live;
            var cached = _voice;
            if (ReferenceEquals(cached.Board, board)) return cached.Sample;
            var sample = VoiceSample(board);
            _voice = (board, sample);
            return sample;
        }
    }

    /// <summary>The loudest mic's level and vibrato (the Mac's KaraokeVoiceMeter reading the board).</summary>
    public static KaraokeVoiceSample? VoiceSample(KaraokeLiveBoard board)
    {
        if (board.Mics.Count == 0) return null;
        var loudest = board.Mics[0];
        foreach (var mic in board.Mics) if (mic.State.Level > loudest.State.Level) loudest = mic;
        var state = loudest.State;
        if (state.Trail.Count == 0 && state.Time == 0) return null;
        double vibrato = 0, rate = 5.5;
        // Vibrato noticed on the note still being held.
        if (state.Voiced)
        {
            for (var i = state.Events.Count - 1; i >= 0; i--)
            {
                var e = state.Events[i];
                if (e.Kind != KaraokeTechnique.Vibrato) continue;
                if (state.Time - e.Time < 1.5)
                {
                    vibrato = Math.Clamp((e.Extent ?? 30) / 60, 0, 1);
                    rate = e.Rate ?? rate;
                }
                break;
            }
        }
        return new KaraokeVoiceSample(state.Time, state.Level, vibrato, rate);
    }

    // ---- Feeding ----

    /// <summary>
    /// Feed it the playing song: an id that changes with the song, its lines, the position in song seconds (null when
    /// unknown) and whether it is playing. Cheap when nothing changed: call it on every tick and when playing changes.
    /// </summary>
    public void Update(string? songId, IReadOnlyList<LyricLine> lines, double? time, bool playing)
    {
        var timing = ReferenceEquals(lines, _lines) || lines.SequenceEqual(_lines) ? _timing : Timing(lines);
        if (songId != _songId || !timing.AsSpan().SequenceEqual(_timing))
        {
            if (songId == _songId && songId is not null && _mics.Count > 0)
                KaraokeLog.Event(_o.Log, "scoring started over: the song's lyric timing changed (a source swap or caption offset)");
            Begin(songId, lines, timing);
        }
        else if (time is { } t && _firstStart is { } first && t < first - 1 && _lastTime is { } last && last >= first)
        {
            // Back to the start (played again, or sought back): score afresh.
            KaraokeLog.Event(_o.Log, "scoring started over: the song went back to its start");
            Begin(songId, lines, timing);
        }
        else
        {
            _lines = lines;
            if (time is { } skippedTo) FollowSkip(skippedTo, playing);
        }
        _lastTime = time;
        _lastPlaying = playing;
        FindGuide();
        if (time is { } now) _clock.Set(now, _o.HostNow(), playing);
        else _clock.Set(0, _o.HostNow(), false);
        if (time is { } at)
        {
            if (!_finished && _singingEnd is { } end && at >= end) Finish();
            // At the end with no card yet: the pause (or its signal lost, the player's own end) brings it in.
            if (_cardStart is null && _o.NowPlaying() is { } player && AtEnd(player) && at >= player.Duration - EndLyricSlack)
            {
                FinishAtEnd(at);
            }
            else if (_cardStart is null && _finished && _o.NowPlaying() is { } due && CardDue(due) && at >= due.Duration - EndLyricSlack)
            {
                // Where the pause would place it: in by the song's last moments even when the pause lands on the next
                // song (the card then stays up over it, KaraokeScoreStage.CarriedNow).
                _cardStart = at;
                Announce();
            }
        }
        Refresh();
    }

    /// <summary>
    /// A skip back within the song. Once the singing was over it is sung again from there: the mics open again, the card
    /// goes, and the score made at the end takes the first one's place. A mic that isn't listening keeps nothing from after
    /// the new time, or the board would stay there.
    /// </summary>
    private void FollowSkip(double time, bool playing)
    {
        if (_finished)
        {
            _furthest = Math.Max(_furthest, time);
            if (playing && _singingEnd is { } end && time < Math.Min(end, _furthest) - SkipBack)
            {
                KaraokeLog.Event(_o.Log, $"scoring taken up again: the song was skipped back to {(int)time} s after its last line");
                _finished = false;
                _result = null;
                _cardStart = null;
                _replacedEntry = _rankedEntry ?? _replacedEntry;
                _rankedEntry = null;
                Announce();
            }
        }
        if (_lastTime is { } last && time < last - KaraokeSongClock.Jump)
        {
            KaraokeLog.Event(_o.Log, $"skipped back from {(int)last} s to {(int)time} s; {_mics.Values.Count(m => m.Running)} mic(s) listening, status {_status.Kind}");
            foreach (var mic in _mics.Values.Where(m => !m.Running)) mic.Live = KaraokeLiveState.Empty;
        }
    }

    /// <summary>The song stopped at its end (Karaoke's pause before the next song): the singing is over, if it wasn't already. Once per play.</summary>
    public void SongReachedEnd()
    {
        if (_songId is null || _lastTime is not { } time) return;
        FinishAtEnd(time);
        Refresh();
    }

    /// <summary>
    /// Whether the card is due by the player's position: as far from the end as Karaoke's pause would place it
    /// (<see cref="EndPauseLead"/> and <see cref="EndCardSettle"/>), on a song Karaoke pauses.
    /// </summary>
    public static bool CardDue(KaraokeNowPlaying playing) =>
        !playing.IsStream && playing.Duration >= ShortestSong && double.IsFinite(playing.Position)
        && playing.Position >= playing.Duration - EndPauseLead - EndCardSettle;

    /// <summary>Whether the player is at the song's end: a song of known length (not a stream, at least <see cref="ShortestSong"/>) within <see cref="EndWithin"/> of its duration.</summary>
    public static bool AtEnd(KaraokeNowPlaying playing) =>
        !playing.IsStream && playing.Duration >= ShortestSong && double.IsFinite(playing.Position) && playing.Position >= playing.Duration - EndWithin;

    /// <summary>Karaoke turned on: scores past 30 days drop off, and tonight starts.</summary>
    public void KaraokeTurnedOn()
    {
        Ranking.Prune();
        Ranking.StartTonight();
    }

    /// <summary>Opens or closes the microphones for the current state.</summary>
    public void Refresh()
    {
        var on = _o.Enabled();
        var picks = KaraokeMicPick.Unique(_o.Picks());
        var picked = picks.Select(p => p.Id).ToHashSet(StringComparer.Ordinal);
        // A pick removed: its mic closes and its score is dropped.
        foreach (var id in _mics.Keys.Where(id => !picked.Contains(id)).ToArray())
        {
            _mics[id].Session?.Stop();
            _mics.Remove(id);
        }
        // An input that stopped by itself (device gone, format change).
        foreach (var mic in _mics.Values)
        {
            if (!mic.Running || mic.Session?.Input is not { } input || input.IsRunning) continue;
            mic.Running = false;
            mic.Restarts++;
            if (mic.Restarts > MaximumRestarts) mic.Failure = "The microphone stopped. Check it is connected, then play the song again.";
        }
        var timed = _lines.Any(KaraokeSchedule.IsSung);
        var wanted = on && picks.Count > 0 && timed && _lastPlaying && _lastTime is not null && !_finished
                     && _status.Kind != KaraokeScoringStatusKind.Denied;
        if (wanted)
        {
            var closed = picks.Where(p => !_mics.TryGetValue(p.Id, out var mic) || (!mic.Running && mic.Failure is null)).ToList();
            if (closed.Count > 0 && _status.Kind != KaraokeScoringStatusKind.Asking) Listen(closed);
        }
        else
        {
            foreach (var mic in _mics.Values.Where(m => m.Running))
            {
                mic.Session?.Pause();
                mic.Running = false;
            }
        }
        var hearing = _o.MicsAudible();
        if (wanted && hearing) _musicHeldForHearMics = true;
        ListenToMusic(wanted && !hearing);
        SettleStatus(on, picks);
        PublishIfChanged(picks);
    }

    /// <summary>Key fit's music: listened to while the mics are wanted, if the capture is already known to work (never asks).</summary>
    private void ListenToMusic(bool wanted)
    {
        if (_o.Music is not { } music || _harmony is not { } harmony) return;
        if (wanted)
        {
            harmony.SetLatency(music.OutputLatency);
            if (_musicOn) return;
            _musicOn = true;
            if (!music.Permitted)
            {
                _musicPermitted ??= false;
                return;
            }
            _musicPermitted = true;
            harmony.MarkConnected();
            music.Start(harmony.Push);
        }
        else if (_musicOn)
        {
            _musicOn = false;
            music.Stop();
        }
    }

    /// <summary>Closes the microphones and forgets the song (Karaoke turned off, quit).</summary>
    public void Stop()
    {
        ListenToMusic(false);
        foreach (var mic in _mics.Values) mic.Session?.Stop();
        _mics.Clear();
        _generation++;
        SetStatus(_o.Enabled() ? (_o.Picks().Count == 0 ? KaraokeScoringStatus.NoMicrophone : KaraokeScoringStatus.Waiting) : KaraokeScoringStatus.Off);
    }

    /// <summary>Waits for the frames already handed to every session (tests).</summary>
    public void Drain()
    {
        foreach (var mic in _mics.Values) mic.Session?.Drain();
        _harmony?.Drain();
    }

    // ---- The tune known ahead (the Mac's 2388a67; charts only on Windows) ----

    /// <summary>The notes around now that the board carries (s): what the strip shows behind and ahead of it.</summary>
    public const double GuideBehind = 4.5;
    public const double GuideAhead = 4.5;
    /// <summary>The guide changes octave only when the window's middle is this far (semitones) from its own.</summary>
    private const double OctaveSlack = 8.0;

    /// <summary>
    /// Looks the song's chart up once its name is known: the best of its charts that fits the lyrics' timing
    /// (<see cref="KaraokeChartFit"/>), placed on the song's time; none when none fits. The Mac falls back to a tune learned
    /// from an earlier play; Windows learns none.
    /// </summary>
    private void FindGuide()
    {
        if (_o.Guides is not { } guides || _o.NowPlaying() is not { } now || now.Title.Length == 0 || now.IsStream) return;
        var song = GuideKey(now);
        if (song == _guideSong) return;
        _guideSong = song;
        _guideOctave = 0;
        var timed = new KaraokeScoringSong(_lines);
        var charts = guides.Charts(now.Title, now.Artist);
        KaraokeTune? best = null;
        KaraokeChartFit.Fit? bestFit = null;
        foreach (var chart in charts)
        {
            if (KaraokeChartFit.Best(chart, timed) is not { Accepted: true } fit || (bestFit is { } so && !(fit.Score > so.Score))) continue;
            best = chart;
            bestFit = fit;
        }
        _guide = best is not null && bestFit is { } placed ? best.Shifted(placed.Offset) : null;
        var status = _guide is not null ? KaraokeGuideStatus.Chart
            : charts.Count > 0 ? KaraokeGuideStatus.ChartDoesNotFit(learned: false)
            : KaraokeGuideStatus.None;
        if (status == _guideStatus) return;
        _guideStatus = status;
        Announce();
    }

    /// <summary>The song a guide is for: the track can move on before its score is made.</summary>
    private static string GuideKey(KaraokeNowPlaying now) =>
        $"{now.Artist}\n{now.Title}\n{(long)Math.Round(now.Duration, MidpointRounding.AwayFromZero)}";

    /// <summary>
    /// Looks again: a chart was added or the melodies were cleared (Karaoke Controls). Posted to the model's thread, as
    /// everything that changes the model is.
    /// </summary>
    public void GuidesChanged() => _o.Dispatcher.Post(() =>
    {
        _guideSong = null;
        _guide = null;
        _guideOctave = 0;
        var had = _guideStatus;
        _guideStatus = KaraokeGuideStatus.None;
        FindGuide();
        if (_guideStatus == KaraokeGuideStatus.None && had != KaraokeGuideStatus.None) Announce();
    });

    /// <summary>The guide's notes within <see cref="GuideBehind"/> and <see cref="GuideAhead"/> of <paramref name="time"/>, in the octave nearest <paramref name="centre"/>.</summary>
    private List<KaraokeTuneNote>? GuideNotes(double time, double centre)
    {
        if (_guide is not { } guide || guide.Median is not { } median) return null;
        if (Math.Abs(centre - (median + 12 * _guideOctave)) > OctaveSlack)
            _guideOctave = (int)Math.Round((centre - median) / 12, MidpointRounding.AwayFromZero);
        double from = time - GuideBehind, to = time + GuideAhead;
        return [.. guide.Notes.Where(n => n.End >= from && n.Start <= to).Select(n => n with { Midi = n.Midi + 12 * _guideOctave })];
    }

    // ---- Inside ----

    /// <summary>Start times and ends of the sung lines and their words.</summary>
    public static double[] Timing(IReadOnlyList<LyricLine> lines)
    {
        var song = new KaraokeScoringSong(lines);
        var timing = new List<double>(song.Lines.Count * 2 + song.Words.Count * 2);
        foreach (var line in song.Lines) { timing.Add(line.Start); timing.Add(line.End); }
        foreach (var word in song.Words) { timing.Add(word.Start); timing.Add(word.End); }
        return [.. timing];
    }

    private void Begin(string? songId, IReadOnlyList<LyricLine> lines, double[] timing)
    {
        foreach (var mic in _mics.Values) mic.Session?.Stop();
        _mics.Clear();
        ListenToMusic(false);
        _harmony = _o.Music is null ? null : new KaraokeHarmonyFeed(_clock.SongTime, _o.MakeSeparator);
        _musicPermitted = null;
        _musicHeldForHearMics = false;
        // Looked up again against these lines.
        _guide = null;
        _guideSong = null;
        _guideOctave = 0;
        _guideStatus = KaraokeGuideStatus.None;
        _generation++;
        _songId = songId;
        _lines = lines;
        _timing = timing;
        var firstSung = lines.FirstOrDefault(KaraokeSchedule.IsSung);
        _firstStart = firstSung?.Start;
        _finished = false;
        _furthest = 0;
        _replacedEntry = null;
        _lag.Reset();
        _follow = KaraokeViewFollow.Start;
        _followTime = null;
        _published = [];
        SetLive(KaraokeLiveBoard.Empty);
        _result = null;
        _rankedEntry = null;
        if (_status.Kind is KaraokeScoringStatusKind.Listening or KaraokeScoringStatusKind.Asking || _status.IsFailure)
            _status = KaraokeScoringStatus.Waiting;
        var schedule = KaraokeSchedule.Build(lines);
        _singingEnd = schedule.Lines.Count > 0 ? schedule.Lines[^1].Leave + KaraokeSchedule.LeaveSpan : null;
        _cardStart = null;
        Announce();
    }

    /// <summary>Whether Karaoke will pause this song at its end (KaraokeSongEndRule): a track of known length, not a stream, long enough.</summary>
    private bool PausesAtEnd() => _o.NowPlaying() is { } playing && !playing.IsStream && playing.Duration >= ShortestSong;

    /// <summary>Checks access once (one permission covers every device), then opens the picks not open yet.</summary>
    private void Listen(IReadOnlyList<KaraokeMicPick> picks)
    {
        SetStatus(KaraokeScoringStatus.Asking);
        var generation = _generation;
        foreach (var pick in picks)
            if (!_mics.TryGetValue(pick.Id, out var mic) || mic.Session is null) MakeSession(pick, generation);
        if (picks.Count == 0 || !_mics.TryGetValue(picks[0].Id, out var asker) || asker.Session is null) return;
        _authorizing = true;
        _authorizingThread = Environment.CurrentManagedThreadId;
        try
        {
            asker.Session.Input.Authorize(granted =>
            {
                void Answer()
                {
                    if (_generation != generation) return;
                    if (!granted)
                    {
                        SetStatus(KaraokeScoringStatus.Denied);
                        return;
                    }
                    SetStatus(KaraokeScoringStatus.Waiting);
                    Open();
                }
                // Answered at once on this thread: carry on here; otherwise on the model's thread.
                if (_authorizing && Environment.CurrentManagedThreadId == _authorizingThread) Answer();
                else _o.Dispatcher.Post(Answer);
            });
        }
        finally
        {
            _authorizing = false;
        }
    }

    private void MakeSession(KaraokeMicPick pick, int generation)
    {
        if (!_mics.TryGetValue(pick.Id, out var mic)) _mics[pick.Id] = mic = new Mic();
        var id = pick.Id;
        mic.Session = new KaraokeScoringSession(_lines, _o.MakeInput(pick), _clock.SongTime, state => _o.Dispatcher.Post(() =>
        {
            if (_generation == generation) Received(state, id);
        }), _o.HostNow);
    }

    private void Open()
    {
        // The state may have moved on while access was checked.
        var picks = KaraokeMicPick.Unique(_o.Picks());
        var timed = _lines.Any(KaraokeSchedule.IsSung);
        if (_o.Enabled() && picks.Count > 0 && timed && _lastPlaying && !_finished)
        {
            for (var index = 0; index < picks.Count; index++)
            {
                var pick = picks[index];
                if (!_mics.TryGetValue(pick.Id, out var existing) || existing.Session is null) MakeSession(pick, _generation);
                var mic = _mics[pick.Id];
                if (mic.Running || mic.Failure is not null || mic.Session is not { } session) continue;
                try
                {
                    session.Start(pick);
                    mic.Running = true;
                    mic.Opens++;
                }
                catch (Exception e)
                {
                    mic.Failure = $"{pick.DisplayName(index)}: {e.Message}";
                    KaraokeLog.Event(_o.Log, $"scoring capture failed to open: {e.Message}");
                }
            }
        }
        SettleStatus(_o.Enabled(), picks);
        PublishIfChanged(picks);
    }

    private void SettleStatus(bool on, IReadOnlyList<KaraokeMicPick> picks)
    {
        if (!on)
        {
            foreach (var mic in _mics.Values.Where(m => m.Running))
            {
                mic.Session?.Pause();
                mic.Running = false;
            }
            SetStatus(KaraokeScoringStatus.Off);
        }
        else if (picks.Count == 0) SetStatus(KaraokeScoringStatus.NoMicrophone);
        else if (_status.Kind is KaraokeScoringStatusKind.Asking or KaraokeScoringStatusKind.Denied) return;
        else if (_mics.Values.Any(m => m.Running)) SetStatus(KaraokeScoringStatus.Listening);
        else if (picks.All(p => _mics.TryGetValue(p.Id, out var m) && m.Failure is not null))
            SetStatus(KaraokeScoringStatus.Failed(_mics[picks[0].Id].Failure!));
        else SetStatus(KaraokeScoringStatus.Waiting);
    }

    private void SetStatus(KaraokeScoringStatus status)
    {
        if (_status == status) return;
        _status = status;
        Announce();
    }

    /// <summary>Publishes the status, result, ranked entry and card time to other threads, then says so.</summary>
    private void Announce()
    {
        _shared = new Shared(_status, _result, _rankedEntry, _cardStart, _guideStatus);
        Changed?.Invoke(this, EventArgs.Empty);
    }

    /// <summary>The singing is over: every mic's score, the one score, the ranking.</summary>
    private void Finish()
    {
        if (_finished) return;
        _finished = true;
        _furthest = _lastTime ?? 0;
        // No pause to wait for: the card comes in now, as the singing ends.
        if (_cardStart is null && !PausesAtEnd()) _cardStart = _singingEnd ?? _lastTime;
        ListenToMusic(false);
        // One harmony and one reference for every mic (neither: Pitch is left out). A chart of the song is the reference.
        var track = _harmony?.Track();
        var heard = _harmony?.Reference();
        var reference = _guide is { } guide ? guide.Reference(heard) : heard;
        var picks = KaraokeMicPick.Unique(_o.Picks());
        var scored = new List<KaraokeSongResult.Mic>();
        for (var index = 0; index < picks.Count; index++)
        {
            var pick = picks[index];
            if (!_mics.TryGetValue(pick.Id, out var mic) || mic.Session is not { } session) continue;
            var score = session.Stop(track, reference);
            mic.Running = false;
            scored.Add(new KaraokeSongResult.Mic(pick.Id, index, pick.DisplayName(index), score));
        }
        _result = KaraokeSongResult.Of(scored);
        var playing = _o.NowPlaying();
        if (_result is { } result)
        {
            if (_replacedEntry is { } old)
            {
                Ranking.Remove(old.Id);
                _replacedEntry = null;
            }
            _rankedEntry = Ranking.Add(result.Total, playing?.Title ?? "", playing?.Artist ?? "", result.SingerNames);
        }
        // The log: what each mic's input delivered, then the first mic that sang (or listened), per line and in sum.
        var hearMics = _o.MicsAudible();
        for (var index = 0; index < picks.Count; index++)
        {
            if (!_mics.TryGetValue(picks[index].Id, out var mic) || mic.Session is not { } session)
            {
                KaraokeLog.Event(_o.Log, $"mic {index + 1}: never opened this song (status {_status.Kind})");
                continue;
            }
            KaraokeLog.Event(_o.Log, KaraokeLog.CaptureText(index + 1, session.CaptureStats, mic.Opens, mic.Restarts, mic.Failure, hearMics));
        }
        var first = _result?.Singers.FirstOrDefault() ?? scored.FirstOrDefault();
        if (first is not null && _mics.TryGetValue(first.Id, out var logged) && logged.Session is { } loggedSession)
            KaraokeLog.Song(_o.Log, playing?.Title ?? "", _result?.Total ?? first.Score.Total, first.Score,
                            KaraokeLog.Lines(loggedSession.Song, reference, first.Score), ReferenceNote());
        Announce();
    }

    /// <summary>Why the reference melody was, or wasn't, there, for the log.</summary>
    public string ReferenceNote() =>
        _guide is null ? HeardNote() : "an UltraStar chart was used; " + HeardNote();

    /// <summary>What was heard of the song's own vocal, for the log.</summary>
    private string HeardNote()
    {
        if (_o.Music is null) return "no system-audio source";
        if (_musicHeldForHearMics && _musicPermitted != true) return "not listened to: Hear mics was playing the singers through the PC";
        switch (_musicPermitted)
        {
            case null: return "system audio not asked for (nothing played while scoring)";
            case false: return "system audio not yet known to work (it has to have worked once); nothing was asked";
        }
        if (_harmony?.Status is not { } status) return "no feed";
        if (status.HarmonyFrames == 0) return "the capture delivered nothing";
        if (status.AudibleFrames * 4 < status.HarmonyFrames) return "the capture heard almost nothing (playing elsewhere?)";
        if (_o.MakeSeparator is null) return "no voice separator";
        if (status.SeparatorMade == false) return "voice separation unavailable";
        var share = status.ReferenceFrames > 0 ? (int)Math.Round((double)status.ConfidentFrames / status.ReferenceFrames * 100, MidpointRounding.AwayFromZero) : 0;
        return $"voice separation ran; {share} % of its frames confident";
    }

    /// <summary>
    /// The song reached its end (Karaoke's pause): the card is placed so it is already in at <paramref name="time"/> (song
    /// time stops there), once per play of the song; the singing is scored now if it wasn't already.
    /// </summary>
    private void FinishAtEnd(double time)
    {
        var moved = false;
        if (_cardStart is not { } card || card > time - EndCardSettle)
        {
            _cardStart = time - EndCardSettle;
            moved = true;
        }
        if (!_finished) Finish();
        else if (moved) Announce();
    }

    // ---- Live ----

    private void Received(KaraokeLiveState state, string id)
    {
        if (!_mics.TryGetValue(id, out var mic)) return;
        // How old the newest note had become when this one came.
        if (_clock.SongTime(_o.HostNow()) is { } now && mic.Live.Time > 0 && state.Time > mic.Live.Time) _lag.Add(now - mic.Live.Time);
        mic.Live = state;
        _o.Levels?.Report(state.Level, id);
        if (_publishPending) return;
        // Every mic's update goes out together, at most once per PublishInterval (mics deliver out of phase).
        _publishPending = true;
        var wait = Math.Max(0, _lastPublish + PublishInterval - _o.WallNow());
        _o.Dispatcher.PostAfter(wait, () =>
        {
            _publishPending = false;
            _lastPublish = _o.WallNow();
            Publish(KaraokeMicPick.Unique(_o.Picks()), step: true);
        });
    }

    private string[] Signature(IReadOnlyList<KaraokeMicPick> picks) =>
        [.. picks.Select((p, i) => $"{p.Id}|{p.DisplayName(i)}|{(_mics.TryGetValue(p.Id, out var m) ? m.Failure : null) ?? ""}")];

    /// <summary>Republishes when a pick, a name or a failure changed (not every tick).</summary>
    private void PublishIfChanged(IReadOnlyList<KaraokeMicPick> picks)
    {
        if (!Signature(picks).SequenceEqual(_published)) Publish(picks, step: false);
    }

    private void Publish(IReadOnlyList<KaraokeMicPick> picks, bool step)
    {
        _published = Signature(picks);
        var mics = picks.Select((pick, index) =>
        {
            _mics.TryGetValue(pick.Id, out var mic);
            return new KaraokeMicLive(pick.Id, index, pick.DisplayName(index), mic?.Live ?? KaraokeLiveState.Empty, mic?.Failure);
        }).ToArray();
        var board = new KaraokeLiveBoard { Mics = mics };
        if (step)
        {
            var now = board.Time;
            var dt = _followTime is { } before ? Math.Clamp(now - before, 0, 1) : 0;
            var voices = new List<KaraokeViewFollow.Voice>();
            foreach (var m in mics) if (KaraokeViewFollow.VoiceOf(m.Id, m.Index, m.State, now) is { } voice) voices.Add(voice);
            _follow = _follow.Step(voices, dt).Marked(now);
            _followTime = now;
        }
        board = board with
        {
            View = _follow,
            Lag = _lag.Value,
            Reference = _harmony?.RecentReference(board.Time - KaraokeScoring.TrailSeconds, board.Time) ?? [],
            Guide = GuideNotes(board.Time, _follow.Centre),
        };
        if (!board.Equals(_live)) SetLive(board);
    }

    private void SetLive(KaraokeLiveBoard board)
    {
        _live = board;
        LiveChanged?.Invoke(this, EventArgs.Empty);
    }
}
