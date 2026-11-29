// The value model AirPlay's binary property lists are read into and written from: just the types bplist00 carries
// on the wire (no null, no UID). Containers compare by content so tests can check whole trees.

using System.Collections;

namespace Lunalyr.Core.AirPlay.Plist;

/// <summary>One property-list value. Build trees with the implicit conversions and collection initialisers.</summary>
public abstract record PlistValue
{
    public static implicit operator PlistValue(string value) => new PlistString(value);
    public static implicit operator PlistValue(bool value) => new PlistBoolean(value);
    public static implicit operator PlistValue(int value) => new PlistInteger(value);
    public static implicit operator PlistValue(long value) => new PlistInteger(value);
    public static implicit operator PlistValue(ulong value) => new PlistInteger(value);
    public static implicit operator PlistValue(double value) => new PlistReal(value);
    public static implicit operator PlistValue(byte[] value) => new PlistData(value);
}

/// <summary>A string (written as ASCII when every character is, UTF-16BE otherwise).</summary>
public sealed record PlistString(string Value) : PlistValue;

/// <summary>A boolean.</summary>
public sealed record PlistBoolean(bool Value) : PlistValue;

/// <summary>A 64-bit float.</summary>
public sealed record PlistReal(double Value) : PlistValue;

/// <summary>A point in time (bplist stores seconds since 1 January 2001 UTC as a double).</summary>
public sealed record PlistDate(DateTimeOffset Value) : PlistValue
{
    /// <summary>The bplist epoch.</summary>
    public static readonly DateTimeOffset Epoch = new(2001, 1, 1, 0, 0, 0, TimeSpan.Zero);
}

/// <summary>An integer anywhere from <see cref="long.MinValue"/> to <see cref="ulong.MaxValue"/>.</summary>
public sealed record PlistInteger : PlistValue
{
    public PlistInteger(Int128 value)
    {
        if (value < long.MinValue || value > ulong.MaxValue)
            throw new ArgumentOutOfRangeException(nameof(value), "A plist integer is a signed or unsigned 64-bit value.");
        Value = value;
    }

    public Int128 Value { get; }

    /// <summary>The value as a uint64, or null when it is negative.</summary>
    public ulong? AsUInt64 => Value < 0 ? null : (ulong)Value;

    /// <summary>The value as an int64, or null when it is above <see cref="long.MaxValue"/>.</summary>
    public long? AsInt64 => Value > long.MaxValue ? null : (long)Value;
}

/// <summary>A byte string. Equality compares the bytes.</summary>
public sealed record PlistData(byte[] Value) : PlistValue
{
    public bool Equals(PlistData? other) => other is not null && Value.AsSpan().SequenceEqual(other.Value);

    public override int GetHashCode() => Value.Length;
}

/// <summary>An ordered list. Equality compares the items in order.</summary>
public sealed record PlistArray() : PlistValue, IEnumerable<PlistValue>
{
    private readonly List<PlistValue> _items = [];

    public PlistArray(IEnumerable<PlistValue> items) : this() => _items.AddRange(items);

    public IReadOnlyList<PlistValue> Items => _items;

    public int Count => _items.Count;

    public PlistValue this[int index] => _items[index];

    public void Add(PlistValue item) => _items.Add(item ?? throw new ArgumentNullException(nameof(item)));

    public bool Equals(PlistArray? other) => other is not null && _items.SequenceEqual(other._items);

    public override int GetHashCode() => _items.Count;

    public IEnumerator<PlistValue> GetEnumerator() => _items.GetEnumerator();

    IEnumerator IEnumerable.GetEnumerator() => GetEnumerator();
}

/// <summary>
/// A string-keyed dictionary that keeps its keys in insertion (or file) order. Equality compares keys and values in
/// order. The typed getters return null when the key is missing or holds another type.
/// </summary>
public sealed record PlistDictionary() : PlistValue, IEnumerable<KeyValuePair<string, PlistValue>>
{
    private readonly List<KeyValuePair<string, PlistValue>> _entries = [];
    private readonly Dictionary<string, int> _index = new(StringComparer.Ordinal); // key → place in _entries

    public IReadOnlyList<KeyValuePair<string, PlistValue>> Entries => _entries;

    public int Count => _entries.Count;

    /// <summary>Adds a key, or replaces its value when it is already there (keeping its place).</summary>
    public void Add(string key, PlistValue value)
    {
        ArgumentNullException.ThrowIfNull(key);
        ArgumentNullException.ThrowIfNull(value);
        if (_index.TryGetValue(key, out var at))
        {
            _entries[at] = new(key, value);
            return;
        }
        _index.Add(key, _entries.Count);
        _entries.Add(new(key, value));
    }

    public PlistValue? this[string key]
    {
        get => _index.TryGetValue(key, out var at) ? _entries[at].Value : null;
        set
        {
            if (value is null) Remove(key);
            else Add(key, value);
        }
    }

    public bool ContainsKey(string key) => _index.ContainsKey(key);

    public bool Remove(string key)
    {
        if (!_index.Remove(key, out var at)) return false;
        _entries.RemoveAt(at);
        for (var i = at; i < _entries.Count; i++) _index[_entries[i].Key] = i;
        return true;
    }

    public string? GetString(string key) => (this[key] as PlistString)?.Value;

    public bool? GetBoolean(string key) => (this[key] as PlistBoolean)?.Value;

    public byte[]? GetData(string key) => (this[key] as PlistData)?.Value;

    public PlistDictionary? GetDictionary(string key) => this[key] as PlistDictionary;

    public PlistArray? GetArray(string key) => this[key] as PlistArray;

    public ulong? GetUInt64(string key) => (this[key] as PlistInteger)?.AsUInt64;

    public long? GetInt64(string key) => (this[key] as PlistInteger)?.AsInt64;

    /// <summary>A real, or an integer read as one (senders are not consistent about which they send).</summary>
    public double? GetDouble(string key) => this[key] switch
    {
        PlistReal r => r.Value,
        PlistInteger i => (double)i.Value,
        _ => null,
    };

    public bool Equals(PlistDictionary? other)
    {
        if (other is null || other._entries.Count != _entries.Count) return false;
        for (var i = 0; i < _entries.Count; i++)
        {
            if (!string.Equals(_entries[i].Key, other._entries[i].Key, StringComparison.Ordinal)
                || !_entries[i].Value.Equals(other._entries[i].Value)) return false;
        }
        return true;
    }

    public override int GetHashCode() => _entries.Count;

    public IEnumerator<KeyValuePair<string, PlistValue>> GetEnumerator() => _entries.GetEnumerator();

    IEnumerator IEnumerable.GetEnumerator() => GetEnumerator();
}
