// The chat screen, full screen (the Mac's ChatFullScreen.swift, Test Builds 192–203: 12952a2 and 1dace24; Lunalyr's own
// code, git blame -w -M -C finds no line from the Verso import). The owner (1 Dec): the Text messages chat screen "should
// hide the menubar on that screen and be fullscreen"; (3 Dec) "Full screen by itself", the main display too. A display
// showing the chat screen is raised over the taskbar, its whole bounds, until it is left on purpose (the header's button or
// Esc); left on purpose, it stays out, across launches, until its button is pressed again. No system setting changes.
// Windows shows the chat screen on the main display only (ChatScreenState), so the displays showing it are that one or
// none; the rules keep the Mac's sets so a second display needs nothing new here.

namespace Lunalyr.Shell.ChatScreen;

/// <summary>
/// Which displays (by <c>DisplayChoice.Key</c>) the chat screen fills, over the taskbar. Any thread; <see cref="Changed"/>
/// is raised on the thread that made the change, outside the lock.
/// </summary>
public sealed class ChatFullScreen
{
    /// <summary>The displays left on purpose, kept (the Mac's key; not its test builds' "fullScreenOff").</summary>
    public const string OffKey = "custom.chatScreen.fullScreenLeft";

    private readonly object _gate = new();
    private readonly Action<IReadOnlyList<string>> _save;
    private readonly Choices _choices;
    private IReadOnlySet<string> _raised = new HashSet<string>(StringComparer.Ordinal);
    private IReadOnlySet<string> _showing = new HashSet<string>(StringComparer.Ordinal);

    /// <param name="load">The displays left on purpose, as kept (null or empty: none).</param>
    /// <param name="save">Keeps them, sorted, after each choice.</param>
    public ChatFullScreen(Func<IReadOnlyList<string>?>? load = null, Action<IReadOnlyList<string>>? save = null)
    {
        _save = save ?? (static _ => { });
        _choices = new Choices(load?.Invoke() ?? []);
    }

    /// <summary>Raised when <see cref="Raised"/> changes.</summary>
    public event Action? Changed;

    /// <summary>The displays raised now, by key: none until <see cref="Update"/> says which show the chat screen.</summary>
    public IReadOnlySet<string> Raised
    {
        get { lock (_gate) return _raised; }
    }

    /// <summary>The displays showing the chat screen now (the Mac's <c>ChatScreenState.displays</c>).</summary>
    public void Update(IEnumerable<string> showing)
    {
        ArgumentNullException.ThrowIfNull(showing);
        lock (_gate) _showing = new HashSet<string>(showing, StringComparer.Ordinal);
        Follow();
    }

    /// <summary>The header's button on <paramref name="display"/>.</summary>
    public void Toggle(string display)
    {
        ArgumentNullException.ThrowIfNull(display);
        IReadOnlyList<string> off;
        lock (_gate)
        {
            _choices.Toggle(display, _raised.Contains(display));
            off = _choices.Sorted();
        }
        _save(off);
        Follow();
    }

    /// <summary>Esc on a raised chat screen.</summary>
    public void Leave(string display)
    {
        ArgumentNullException.ThrowIfNull(display);
        IReadOnlyList<string> off;
        lock (_gate)
        {
            _choices.Leave(display);
            off = _choices.Sorted();
        }
        _save(off);
        Follow();
    }

    private void Follow()
    {
        lock (_gate)
        {
            var next = _choices.Raised(_showing);
            if (next.SetEquals(_raised)) return;
            _raised = next;
        }
        Changed?.Invoke();
    }

    /// <summary>What was chosen on purpose: the displays left, kept. Not thread-safe on its own.</summary>
    public sealed class Choices
    {
        private readonly HashSet<string> _off;

        public Choices(IEnumerable<string>? off = null) => _off = new HashSet<string>(off ?? [], StringComparer.Ordinal);

        /// <summary>The displays left on purpose.</summary>
        public IReadOnlySet<string> Off => _off;

        /// <summary>The displays raised: those showing the chat screen, not left on purpose.</summary>
        public HashSet<string> Raised(IEnumerable<string> showing)
        {
            var raised = new HashSet<string>(showing, StringComparer.Ordinal);
            raised.ExceptWith(_off);
            return raised;
        }

        /// <summary>The header's button on <paramref name="display"/>: out of full screen if it is in, else in.</summary>
        public void Toggle(string display, bool raised)
        {
            if (raised) Leave(display);
            else _off.Remove(display);
        }

        public void Leave(string display) => _off.Add(display);

        /// <summary>The displays left, sorted, as they are kept.</summary>
        public IReadOnlyList<string> Sorted() => [.. _off.Order(StringComparer.Ordinal)];
    }
}
