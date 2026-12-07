// The drama reel, ported from the Mac's KaraokeDramaReel (KaraokeDramas.swift, b165366; Lunalyr's own lines): the part
// playing now, and which video and part come next, one per song and another every 20–30 seconds of play. It remembers,
// for the session, the videos YouTube refused, and rests those that failed to load. The Mac's reel is main-actor bound;
// this one takes a lock instead (the app calls it from the controller's threads and the player's UI thread) and raises
// Changed outside it. Clocks, timers, random numbers and HTTP are seams, so tests drive every step by hand.

using Lunalyr.Core.MusicVideo;

namespace Lunalyr.Core.Karaoke.Backdrop;

/// <summary>How a drama failure is taken (Mac <c>KaraokeDramaReel.Failure</c>).</summary>
public enum KaraokeDramaFailure
{
    /// <summary>YouTube said no for good (player errors 2, 100, 101, 150, 152, 153; oEmbed 401, 403, 404): not tried again this session.</summary>
    Refused,
    /// <summary>It didn't load (offline, no answer in time, error 5): rested.</summary>
    Transient,
}

/// <summary>A part to play: a video and where in it. <paramref name="Serial"/> tells two parts apart even at the same place.</summary>
public sealed record KaraokeDramaCut(string VideoId, double Start, int Serial);

public sealed class KaraokeDramaReel
{
    private readonly Lock _gate = new();
    private readonly IReadOnlyList<KaraokeDrama> _videos;
    private readonly Random _random;
    private readonly IMusicVideoHttp? _http;
    private readonly Func<double> _uptime;
    private readonly Func<double, Action, Action> _schedule;

    private bool _active;
    private readonly HashSet<string> _skipped = new(StringComparer.Ordinal);
    private readonly Dictionary<string, (double Until, int Count)> _resting = new(StringComparer.Ordinal);
    private readonly Dictionary<string, bool> _checked = new(StringComparer.Ordinal);
    private readonly Dictionary<string, double> _lengths = new(StringComparer.Ordinal);
    private int _failuresInARow;
    private double? _waitingFor;
    private string? _lastVideo;
    private int _serial;
    private string? _songKey;
    private double _played;
    private double _jumpAfter = KaraokeDramaPick.JumpEveryLower;
    private Task? _checking;
    private CancellationTokenSource? _checkCts;
    private Action? _cancelWait;
    private int _waits;
    private KaraokeDramaCut? _cut;

    /// <param name="http">YouTube's oEmbed, asked once per video per session; null asks nothing (every video is tried).</param>
    /// <param name="uptime">Seconds on a steady clock.</param>
    /// <param name="schedule">Runs the work after a delay (seconds) and returns a cancel.</param>
    public KaraokeDramaReel(IMusicVideoHttp? http, Func<double> uptime, Func<double, Action, Action> schedule,
        Random? random = null, IReadOnlyList<KaraokeDrama>? videos = null)
    {
        _videos = videos ?? KaraokeDramas.Reel;
        _random = random ?? new Random();
        _http = http;
        _uptime = uptime;
        _schedule = schedule;
        foreach (var video in _videos) _lengths[video.Id] = video.Length;
    }

    /// <summary>The part to show changed, or whether there is one (any thread; never under the reel's lock).</summary>
    public event Action? Changed;

    /// <summary>The part to show, or null (the scene shows); each cut is a new one.</summary>
    public KaraokeDramaCut? Cut
    {
        get { lock (_gate) return _cut; }
    }

    /// <summary>There is a part to show: the drama layer may be chosen.</summary>
    public bool Available => Cut is not null;

    public bool IsActive
    {
        get { lock (_gate) return _active; }
    }

    /// <summary>Refused for this session.</summary>
    public IReadOnlySet<string> Skipped
    {
        get { lock (_gate) return new HashSet<string>(_skipped, StringComparer.Ordinal); }
    }

    /// <summary>Failed to load: not before Until; Count failures so far.</summary>
    public IReadOnlyDictionary<string, (double Until, int Count)> Resting
    {
        get { lock (_gate) return new Dictionary<string, (double, int)>(_resting, StringComparer.Ordinal); }
    }

    public int FailuresInARow
    {
        get { lock (_gate) return _failuresInARow; }
    }

    /// <summary>The delay before the next attempt, while one waits.</summary>
    public double? WaitingFor
    {
        get { lock (_gate) return _waitingFor; }
    }

    /// <summary>
    /// On: each video is checked once (oEmbed), then a part is picked. Off: nothing shows; what was learnt this session is
    /// kept.
    /// </summary>
    public void SetActive(bool on)
    {
        var changed = false;
        lock (_gate)
        {
            if (on == _active) return;
            _active = on;
            if (!on)
            {
                _checkCts?.Cancel();
                _checkCts = null;
                _checking = null;
                StopWaiting();
                changed = Set(null);
            }
            else
            {
                var unchecked_ = _videos.Select(v => v.Id).Where(id => !_checked.ContainsKey(id) && !_skipped.Contains(id)).ToList();
                if (unchecked_.Count == 0 || _http is null)
                {
                    changed = PickNext();
                }
                else
                {
                    var cts = new CancellationTokenSource();
                    _checkCts = cts;
                    _checking = CheckThenPickAsync(unchecked_, cts);
                }
            }
        }
        if (changed) Changed?.Invoke();
    }

    /// <summary>A new song: another video than the last, at a random place. Nothing playing keeps the part on screen.</summary>
    public void SongChanged(string? key)
    {
        bool changed;
        lock (_gate)
        {
            if (key is null || key == _songKey) return;
            _songKey = key;
            if (!_active || _checking is not null || _waitingFor is not null) return;
            changed = PickNext();
        }
        if (changed) Changed?.Invoke();
    }

    /// <summary>
    /// Seconds of the part played on screen (none while it is held still); <paramref name="position"/> is where the video is
    /// now. Cuts to the next part once the part has played its 20–30 seconds.
    /// </summary>
    public void NotePlayed(double seconds, double? position)
    {
        bool changed;
        lock (_gate)
        {
            if (_cut is not { } cut || !double.IsFinite(seconds) || seconds <= 0) return;
            // A late tick is never taken for a long stretch of play.
            _played += Math.Min(seconds, 2);
            if (_played < _jumpAfter) return;
            var others = Usable(_uptime()).Where(id => id != cut.VideoId).ToList();
            if (KaraokeDramaPick.CutsToAnotherVideo(others.Count, _random) && KaraokeDramaPick.Video(others, cut.VideoId, _random) is { } next)
                changed = Show(next);
            else
                changed = Show(cut.VideoId, position ?? cut.Start);
        }
        if (changed) Changed?.Invoke();
    }

    /// <summary>The part's video plays: the run of failures is over.</summary>
    public void NotePlaying(string videoId)
    {
        lock (_gate)
        {
            if (_cut?.VideoId != videoId) return;
            _failuresInARow = 0;
            _resting.Remove(videoId);
        }
    }

    /// <summary>The video's length, from its player.</summary>
    public void NoteLength(double length, string videoId)
    {
        lock (_gate)
        {
            if (!double.IsFinite(length) || length <= 60 || (_lengths.TryGetValue(videoId, out var known) && known == length)) return;
            _lengths[videoId] = length;
        }
    }

    /// <summary>
    /// The part on screen could not be shown: the video is left out (refused for the session, rested after a load failure),
    /// nothing shows meanwhile (the scene), and the next one is tried after a wait that doubles with each failure in a row.
    /// Only the part on screen counts.
    /// </summary>
    public void ReportFailure(string videoId, KaraokeDramaFailure failure)
    {
        bool changed;
        lock (_gate)
        {
            if (_cut is not { } cut || cut.VideoId != videoId) return;
            NoteFailure(videoId, failure);
            changed = Set(null);
            WaitThenPick();
        }
        if (changed) Changed?.Invoke();
    }

    /// <summary>Waits for the checks in flight (for tests).</summary>
    public async Task SettleAsync()
    {
        Task? checking;
        lock (_gate) checking = _checking;
        if (checking is not null) await checking.ConfigureAwait(false);
    }

    /// <summary>The videos that may be shown now.</summary>
    public IReadOnlyList<string> Usable(double? now = null)
    {
        lock (_gate) return Usable(now ?? _uptime());
    }

    // ---- Inside (under _gate unless said) ----

    private List<string> Usable(double now) =>
        _videos.Select(v => v.Id).Where(id => !_skipped.Contains(id) && (!_resting.TryGetValue(id, out var rest) || rest.Until <= now)).ToList();

    /// <summary>Not under the lock: asks oEmbed for each video at once, then picks.</summary>
    private async Task CheckThenPickAsync(List<string> ids, CancellationTokenSource cts)
    {
        await Task.Yield();
        var http = _http!;
        var answers = await Task.WhenAll(ids.Select(async id => (id, allowed: await EmbeddableAsync(id, http, cts.Token).ConfigureAwait(false))))
            .ConfigureAwait(false);
        bool changed;
        lock (_gate)
        {
            if (cts.IsCancellationRequested || !ReferenceEquals(_checkCts, cts)) return;
            foreach (var (id, allowed) in answers)
            {
                if (allowed is not { } yes) continue;
                _checked[id] = yes;
                if (!yes) _skipped.Add(id);
            }
            _checking = null;
            _checkCts = null;
            if (!_active) return;
            changed = PickNext();
        }
        if (changed) Changed?.Invoke();
    }

    /// <summary>
    /// YouTube's oEmbed answer for a video: false when it refuses (401, 403: embedding is off; 404: gone), true for 200,
    /// null for anything else (no answer, offline: the player will tell).
    /// </summary>
    public static async Task<bool?> EmbeddableAsync(string videoId, IMusicVideoHttp http, CancellationToken ct = default)
    {
        ArgumentNullException.ThrowIfNull(http);
        if (KaraokeDramas.OEmbedUrl(videoId) is not { } url) return null;
        MusicVideoHttpReply reply;
        try
        {
            reply = await http.GetAsync(url, new Dictionary<string, string>(), ct).ConfigureAwait(false);
        }
        catch (Exception ex) when (ex is HttpRequestException or OperationCanceledException or InvalidOperationException or IOException)
        {
            return null;
        }
        return reply.Status switch
        {
            200 => true,
            401 or 403 or 404 => false,
            _ => null,
        };
    }

    private bool PickNext()
    {
        if (!_active) return false;
        var last = _cut?.VideoId ?? _lastVideo;
        if (KaraokeDramaPick.Video(Usable(_uptime()), last, _random) is not { } id)
        {
            var changed = Set(null);
            WakeWhenRested();
            return changed;
        }
        return Show(id);
    }

    private bool Show(string videoId, double? awayFrom = null)
    {
        _serial++;
        var length = _lengths.TryGetValue(videoId, out var known) ? known : 0;
        var start = KaraokeDramaPick.Start(length, _random, awayFrom);
        _played = 0;
        _jumpAfter = KaraokeDramaPick.JumpDelay(_random);
        _lastVideo = videoId;
        return Set(new KaraokeDramaCut(videoId, start, _serial));
    }

    private void NoteFailure(string videoId, KaraokeDramaFailure failure)
    {
        _failuresInARow++;
        if (failure == KaraokeDramaFailure.Refused)
        {
            _skipped.Add(videoId);
            _resting.Remove(videoId);
            return;
        }
        var count = (_resting.TryGetValue(videoId, out var rest) ? rest.Count : 0) + 1;
        _resting[videoId] = (_uptime() + KaraokeDramaBackoff.Rest(count), count);
    }

    /// <summary>The next attempt, after the back-off; or, with every video resting, once the first is rested; with every video refused, never.</summary>
    private void WaitThenPick()
    {
        StopWaiting();
        var now = _uptime();
        var delay = KaraokeDramaBackoff.RetryDelay(_failuresInARow);
        if (Usable(now + delay).Count == 0)
        {
            if (_resting.Count == 0) return;
            delay = Math.Max(delay, _resting.Values.Min(r => r.Until) - now);
        }
        Wait(delay);
    }

    private void WakeWhenRested()
    {
        StopWaiting();
        if (_resting.Count == 0) return;
        var earliest = _resting.Values.Min(r => r.Until);
        Wait(Math.Max(KaraokeDramaBackoff.RetryDelay(_failuresInARow), earliest - _uptime()));
    }

    private void Wait(double delay)
    {
        _waitingFor = delay;
        var wait = ++_waits;
        _cancelWait = _schedule(delay, () =>
        {
            bool changed;
            lock (_gate)
            {
                // A wait stopped or replaced meanwhile (a timer that fired as it was stopped) does nothing.
                if (wait != _waits || _waitingFor is null) return;
                _cancelWait = null;
                _waitingFor = null;
                changed = PickNext();
            }
            if (changed) Changed?.Invoke();
        });
    }

    private void StopWaiting()
    {
        _waits++;
        _cancelWait?.Invoke();
        _cancelWait = null;
        _waitingFor = null;
    }

    /// <summary>Sets the part; true when it changed (raise <see cref="Changed"/> after the lock).</summary>
    private bool Set(KaraokeDramaCut? cut)
    {
        if (_cut == cut) return false;
        _cut = cut;
        return true;
    }
}
