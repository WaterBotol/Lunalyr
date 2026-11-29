// RTSP header lists: kept in order, looked up without regard to case (senders write "CSeq", "Content-Type" and
// "content-length" interchangeably).

using System.Collections;

namespace Lunalyr.Core.AirPlay.Rtsp;

/// <summary>An ordered, case-insensitive header list.</summary>
public sealed class RtspHeaders : IEnumerable<KeyValuePair<string, string>>
{
    private readonly List<KeyValuePair<string, string>> _entries = [];

    public int Count => _entries.Count;

    /// <summary>The first value of <paramref name="name"/>, or null.</summary>
    public string? this[string name]
    {
        get
        {
            foreach (var entry in _entries)
                if (string.Equals(entry.Key, name, StringComparison.OrdinalIgnoreCase)) return entry.Value;
            return null;
        }
        set
        {
            _entries.RemoveAll(e => string.Equals(e.Key, name, StringComparison.OrdinalIgnoreCase));
            if (value is not null) _entries.Add(new(name, value));
        }
    }

    /// <summary>Adds a header, keeping any of the same name already there.</summary>
    public void Add(string name, string value)
    {
        ArgumentException.ThrowIfNullOrEmpty(name);
        ArgumentNullException.ThrowIfNull(value);
        _entries.Add(new(name, value));
    }

    public bool Contains(string name) => this[name] is not null;

    public IEnumerator<KeyValuePair<string, string>> GetEnumerator() => _entries.GetEnumerator();

    IEnumerator IEnumerable.GetEnumerator() => GetEnumerator();
}
