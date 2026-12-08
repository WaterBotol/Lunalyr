// A scoring session: input → smoothing → scorer. Ported from the Mac's KaraokeScoringSession (KaraokeMicrophone.swift,
// a201739, 2c4e346; Test Builds 180–191, Lunalyr's own lines). One per pick and song while Karaoke and Scoring are on:
// frames from the input are smoothed and stamped on the song's clock, fed to a KaraokeScorer on the session's own queue,
// and the live state is handed on about 30 times a second.

using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>One pick's scoring for one song.</summary>
public sealed class KaraokeScoringSession
{
    /// <summary>Frames between live updates (3 × 10 ms ≈ 33 a second).</summary>
    public const int LiveEvery = 3;

    private readonly KaraokeHarmonyFeed.SongClock _songTime;
    private readonly Action<KaraokeLiveState> _onLive;
    private readonly KaraokeWorkQueue _queue = new();
    private readonly KaraokeScorer _scorer;
    private readonly KaraokePitchSmoother _smoother = new();
    private readonly Func<double> _hostNow;
    private int _sinceLive;
    /// <summary>What the input delivered this song, for the log (touched on the queue).</summary>
    private readonly KaraokeCaptureStats _heard = new();

    /// <param name="songTime">Song seconds at a host time, or null while the song is paused or unknown (such frames are dropped). Called on the session's queue.</param>
    /// <param name="onLive">The live state, on the session's queue.</param>
    /// <param name="hostNow">The host clock (s), for how late frames arrive (the real one by default).</param>
    public KaraokeScoringSession(IReadOnlyList<LyricLine> lines, IKaraokeAudioInput input, KaraokeHarmonyFeed.SongClock songTime,
                                 Action<KaraokeLiveState> onLive, Func<double>? hostNow = null)
    {
        Input = input;
        _hostNow = hostNow ?? KaraokeSongClock.HostNow;
        _songTime = songTime;
        _onLive = onLive;
        _scorer = new KaraokeScorer(lines);
    }

    public IKaraokeAudioInput Input { get; }

    /// <summary>Opens the input for <paramref name="pick"/>. Call only when the user has Scoring on.</summary>
    public void Start(KaraokeMicPick pick) => Input.Start(pick, frame => _queue.Post(() => Receive(frame)));

    /// <summary>Closes the input, keeping what was scored (a pause); <see cref="Start"/> again carries on.</summary>
    public void Pause()
    {
        Input.Stop();
        _queue.Sync(() =>
        {
            _smoother.Reset();
            return 0;
        });
    }

    /// <summary>Closes the input and returns the breakdown, with Pitch judged against the song's reference and harmony (neither: Pitch left out).</summary>
    public KaraokeScore Stop(KaraokeHarmony.Track? harmony = null, KaraokeMelody.Reference? reference = null)
    {
        Input.Stop();
        return _queue.Sync(() =>
        {
            _smoother.Reset();
            return _scorer.Score(harmony, reference);
        });
    }

    /// <summary>The breakdown so far, without stopping.</summary>
    public KaraokeScore Score(KaraokeHarmony.Track? harmony = null, KaraokeMelody.Reference? reference = null) =>
        _queue.Sync(() => _scorer.Score(harmony, reference));

    /// <summary>The song as scored (for the per-line log).</summary>
    public KaraokeScoringSong Song => _scorer.Song;

    /// <summary>What the input delivered this song (for the log).</summary>
    public KaraokeCaptureStats CaptureStats => _queue.Sync(_heard.Copy);

    /// <summary>The live state now.</summary>
    public KaraokeLiveState Live => _queue.Sync(() => _scorer.Live);

    /// <summary>Waits for frames already handed over (tests).</summary>
    public void Drain() => _queue.Drain();

    private void Receive(KaraokeInputFrame frame)
    {
        var reading = _smoother.Push(frame.Reading);
        if (_songTime(frame.HostTime) is not { } time)
        {
            _heard.Dropped++;
            return;
        }
        _heard.Add(frame.Reading, _hostNow() - frame.HostTime);
        _scorer.Add(new KaraokeFrame(time, reading.Hz, reading.Rms));
        if (++_sinceLive < LiveEvery) return;
        _sinceLive = 0;
        _onLive(_scorer.Live);
    }
}
