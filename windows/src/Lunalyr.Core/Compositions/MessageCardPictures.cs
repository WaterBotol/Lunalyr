// Text messages' picture cards' photographs (the Mac's MessageCardPictures.swift, Test Build 199's b937280): Lunalyr's own
// code (git blame -w -M -C finds no line from the Verso import), ported as it is without its views from above (the owner's
// "Drop the aerials": Windows asks Apple Maps for nothing, and goes online for nothing here). The photographs ship with the
// app and are read off the calling thread when a card is coming, then kept in memory for the rest of the run. A picture
// that isn't here in time leaves an ordinary bubble.

using Lunalyr.Core.Colour;

namespace Lunalyr.Core.Compositions;

/// <summary>The cards' pictures, read when a card is coming and kept, the latest drawn last to go. Thread-safe.</summary>
public sealed class MessageCardPictures : IMessageCardPictures
{
    private readonly Func<string, CoverArt?> _photo;
    private readonly Action<Action> _run;
    private readonly Func<double> _now;
    private readonly object _gate = new();
    private readonly Dictionary<string, CoverArt> _images = new(StringComparer.Ordinal);
    private readonly List<string> _order = [];
    private readonly HashSet<string> _loading = new(StringComparer.Ordinal);
    private readonly Dictionary<string, double> _failed = new(StringComparer.Ordinal);

    /// <param name="photo">Reads a bundled photograph by name (premultiplied BGRA), or null.</param>
    /// <param name="run">Runs a load off the calling thread (default: the thread pool); tests run it as they like.</param>
    /// <param name="now">Seconds, for when a failed load may be tried again (default: the system's tick count).</param>
    public MessageCardPictures(Func<string, CoverArt?> photo, Action<Action>? run = null, Func<double>? now = null)
    {
        _photo = photo ?? throw new ArgumentNullException(nameof(photo));
        _run = run ?? (static work => ThreadPool.QueueUserWorkItem(static state => ((Action)state!)(), work));
        _now = now ?? (static () => Environment.TickCount64 / 1000.0);
    }

    /// <summary>Pictures kept at once, the latest drawn: more than a long chat shows with those fetched ahead.</summary>
    public const int Kept = 12;
    /// <summary>Not read again for this long after a failed read (s).</summary>
    public const double Retry = 60.0;

    /// <summary>The photograph a card needs before it can be shown; null for one that is all drawn. (The Mac's views from
    /// above are never cards here.)</summary>
    public static string? Picture(MessageCardKind kind) => kind.Subject switch
    {
        MessageCardSubject.Moon => "CardMoon",
        MessageCardSubject.Snow => "CardSnow",
        MessageCardSubject.Fire => "CardFire",
        MessageCardSubject.Birthday => "CardBirthday",
        _ => null,
    };

    /// <summary>The picture, for drawing: one on screen is the last to go.</summary>
    public CoverArt? Image(string picture)
    {
        lock (_gate)
        {
            if (!_images.TryGetValue(picture, out var image)) return null;
            if (_order.Count == 0 || _order[^1] != picture)
            {
                _order.Remove(picture);
                _order.Add(picture);
            }
            return image;
        }
    }

    public bool Ready(MessageCard card)
    {
        ArgumentNullException.ThrowIfNull(card);
        if (Picture(card.Kind) is not { } picture) return true;
        lock (_gate) return _images.ContainsKey(picture);
    }

    public void Prepare(IEnumerable<MessageCard> cards)
    {
        ArgumentNullException.ThrowIfNull(cards);
        foreach (var card in cards)
            if (Picture(card.Kind) is { } picture) Load(picture);
    }

    private void Load(string picture)
    {
        lock (_gate)
        {
            if (_images.ContainsKey(picture) || _loading.Contains(picture)) return;
            if (_failed.TryGetValue(picture, out var failed) && !(_now() - failed > Retry)) return;
            _loading.Add(picture);
        }
        _run(() =>
        {
            CoverArt? image = null;
            try
            {
                image = _photo(picture);
            }
            catch (Exception exception) when (exception is IOException or UnauthorizedAccessException)
            {
                image = null;
            }
            finally
            {
                lock (_gate)
                {
                    _loading.Remove(picture);
                    if (image is null) _failed[picture] = _now();
                }
            }
            if (image is not null) Keep(image, picture);
        });
    }

    public void Keep(CoverArt image, string picture)
    {
        ArgumentNullException.ThrowIfNull(image);
        ArgumentNullException.ThrowIfNull(picture);
        lock (_gate)
        {
            _images[picture] = image;
            _order.Remove(picture);
            _order.Add(picture);
            while (_order.Count > Kept)
            {
                _images.Remove(_order[0]);
                _order.RemoveAt(0);
            }
        }
    }
}
