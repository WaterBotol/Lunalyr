// A serial background queue for scoring's analysis (the Mac's private DispatchQueues in KaraokeScoringSession and
// KaraokeHarmonyFeed): work runs one item at a time, in order, off the caller's thread.

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>Runs posted work one item at a time, in order, on a pool thread. Never call <see cref="Sync{T}"/> or <see cref="Drain"/> from inside its own work.</summary>
public sealed class KaraokeWorkQueue
{
    private readonly Lock _lock = new();
    private readonly Queue<Action> _work = new();
    private bool _running;

    /// <summary>Runs <paramref name="action"/> after everything posted before it.</summary>
    public void Post(Action action)
    {
        lock (_lock)
        {
            _work.Enqueue(action);
            if (_running) return;
            _running = true;
        }
        ThreadPool.UnsafeQueueUserWorkItem(_ => Run(), null);
    }

    /// <summary>Runs <paramref name="work"/> after everything posted before it, and waits for its result.</summary>
    public T Sync<T>(Func<T> work)
    {
        T result = default!;
        Exception? failure = null;
        using var done = new ManualResetEventSlim();
        Post(() =>
        {
            try { result = work(); }
            catch (Exception e) { failure = e; }
            finally { done.Set(); }
        });
        done.Wait();
        if (failure is not null) throw new InvalidOperationException("Karaoke work failed.", failure);
        return result;
    }

    /// <summary>Waits for everything posted so far.</summary>
    public void Drain() => Sync(() => 0);

    private void Run()
    {
        while (true)
        {
            Action next;
            lock (_lock)
            {
                if (_work.Count == 0)
                {
                    _running = false;
                    return;
                }
                next = _work.Dequeue();
            }
            try { next(); }
            catch (Exception) { /* One bad item mustn't stop the queue; the analysis drops it. */ }
        }
    }
}
