// Text messages' picture cards (the Mac's MessageCard.swift, Test Build 199's b937280): Lunalyr's own code (git blame -w
// -M -C finds no line from the Verso import), ported as it is. A lyric that plainly names rain, a time, a call, the moon
// and so on arrives as a card, as a link does in a chat (owner, 3 Dec). Pure: what a line is about, which lines of a song
// get one, and which are up as the song plays. The owner's decision for Windows, "Drop the aerials": the Mac's place,
// sea, drive and flight cards show a view from Apple Maps, and Windows has none, so those lines stay plain bubbles. A line
// is still read as the Mac reads it (a line naming Paris in the rain is about Paris), so no other line gains a card.

using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Parsing;
using Lunalyr.Core.Lyrics.Readings;

namespace Lunalyr.Core.Compositions;

/// <summary>What a card pictures.</summary>
public enum MessageCardSubject
{
    Place, Rain, Time, Call, Day, Sea, Drive, Flight, Heart, Money, Moon, Snow, Fire, Birthday,
}

/// <summary>A card's kind (the Mac's <c>MessageCard.Kind</c>): its subject, with a place, a clock time or a weekday.</summary>
public readonly record struct MessageCardKind
{
    private MessageCardKind(MessageCardSubject subject, MessagePlace? place = null, int minutes = 0, bool alarm = false, int day = 0)
    {
        Subject = subject;
        Place = place;
        Minutes = minutes;
        Alarm = alarm;
        Day = day;
    }

    public MessageCardSubject Subject { get; }
    public MessagePlace? Place { get; }
    /// <summary>A time card's minutes past twelve (0…719).</summary>
    public int Minutes { get; }
    /// <summary>A time card's: the line is about waking.</summary>
    public bool Alarm { get; }
    /// <summary>A day card's weekday, Monday 0.</summary>
    public int Day { get; }

    public static MessageCardKind At(MessagePlace place) => new(MessageCardSubject.Place, place);
    public static MessageCardKind Clock(int minutes, bool alarm) => new(MessageCardSubject.Time, minutes: minutes, alarm: alarm);
    public static MessageCardKind Weekday(int day) => new(MessageCardSubject.Day, day: day);
    public static MessageCardKind Rain => new(MessageCardSubject.Rain);
    public static MessageCardKind Call => new(MessageCardSubject.Call);
    public static MessageCardKind Sea => new(MessageCardSubject.Sea);
    public static MessageCardKind Drive => new(MessageCardSubject.Drive);
    public static MessageCardKind Flight => new(MessageCardSubject.Flight);
    public static MessageCardKind Heart => new(MessageCardSubject.Heart);
    public static MessageCardKind Money => new(MessageCardSubject.Money);
    public static MessageCardKind Moon => new(MessageCardSubject.Moon);
    public static MessageCardKind Snow => new(MessageCardSubject.Snow);
    public static MessageCardKind Fire => new(MessageCardSubject.Fire);
    public static MessageCardKind Birthday => new(MessageCardSubject.Birthday);

    /// <summary>Kinds are told apart by name; two places differ.</summary>
    public string Name => Subject switch
    {
        MessageCardSubject.Place => "place " + Place?.Landmark,
        _ => Subject.ToString().ToLowerInvariant(),
    };

    /// <summary>
    /// The Mac's views from Apple Maps (a place, the sea, the road, the airport). Windows has none of them (the owner's
    /// "Drop the aerials"), so a line about one stays a plain bubble.
    /// </summary>
    public bool IsAerial => Subject is MessageCardSubject.Place or MessageCardSubject.Sea or MessageCardSubject.Drive or MessageCardSubject.Flight;
}

/// <summary>A Text messages bubble that carries a picture (see the file's header).</summary>
public sealed partial record MessageCard(MessageCardKind Kind)
{
    /// <summary>The small line under the words: the Mac's SF Symbol name (drawn from Segoe Fluent Icons), and its text.</summary>
    public (string Symbol, string Text) Caption => Kind.Subject switch
    {
        MessageCardSubject.Place => ("mappin.and.ellipse", Kind.Place?.Landmark ?? ""),
        MessageCardSubject.Rain => ("cloud.rain.fill", "Rain"),
        MessageCardSubject.Time => (Kind.Alarm ? "alarm.fill" : "clock.fill",
            string.Create(CultureInfo.InvariantCulture, $"{(Kind.Minutes / 60 == 0 ? 12 : Kind.Minutes / 60)}:{Kind.Minutes % 60:00}")),
        MessageCardSubject.Call => ("phone.fill", "Incoming call"),
        MessageCardSubject.Day => ("calendar", Capitalised(Days[Kind.Day][0])),
        MessageCardSubject.Sea => ("water.waves", "The sea"),
        MessageCardSubject.Drive => ("car.fill", "On the road"),
        MessageCardSubject.Flight => ("airplane", "On the way"),
        MessageCardSubject.Heart => ("heart.fill", "Heartbeat"),
        MessageCardSubject.Money => ("creditcard.fill", "Paid"),
        MessageCardSubject.Moon => ("moon.fill", "Full moon"),
        MessageCardSubject.Snow => ("snowflake", "Snow"),
        MessageCardSubject.Fire => ("flame.fill", "Fire"),
        _ => ("birthday.cake.fill", "Birthday"),
    };

    private static string Capitalised(string word) => word.Length == 0 ? word : char.ToUpperInvariant(word[0]) + word[1..];

    /// <summary>The setting that turns cards on (Settings, Text messages: "Picture cards"; on unless turned off).</summary>
    public const string SettingKey = "custom.messageCards";

    /// <summary>A card in ems of its bubble's type.</summary>
    public const double WidthEms = 13.4;
    /// <summary>The tallest a card usually gets (two rows of words), and the thread's foot.</summary>
    public const double SharpEms = 10.4;
    /// <summary>The least room a thread needs to show cards: a small floating panel keeps plain bubbles.</summary>
    public const double StageEms = 11.5;
    public const double WordShare = 0.92;
    /// <summary>A card's fill, under its words (red, green, blue).</summary>
    public const double FillRed = 0.075, FillGreen = 0.078, FillBlue = 0.09;

    // ---- Pace ---------------------------------------------------------------------------------------------------------

    /// <summary>The picture moves this long after it arrives, then slows evenly to a stop over <see cref="Settle"/> more,
    /// so an old card costs nothing.</summary>
    public const double Moves = 6.0;
    public const double Settle = 2.4;
    /// <summary>How long the frame clock keeps going for one.</summary>
    public const double Span = Moves + Settle;

    /// <summary>The picture's own clock, <paramref name="elapsed"/> after it arrived.</summary>
    public static double Clock(double elapsed, bool still)
    {
        if (still) return 3;
        if (!(elapsed > Moves)) return Math.Max(0, elapsed);
        var slowing = Math.Min(1, (elapsed - Moves) / Settle);
        return Moves + Settle * (slowing - slowing * slowing / 2);
    }

    // ---- Which lines --------------------------------------------------------------------------------------------------

    /// <summary>Lead lines between one card and the next: fewer when the verse or chorus has changed since.</summary>
    public const int Apart = 6;
    public const int ApartInSection = 16;
    /// <summary>Lead lines before the same kind comes back.</summary>
    public const int ApartAlike = 30;

    /// <summary>
    /// The song's cards by row. <paramref name="lines"/>: its sung rows in order, with their lead words and section. A
    /// line already sung never gets one, so a chorus coming back is plain bubbles again. A line about one of the Mac's
    /// views from above is a plain bubble here (<see cref="MessageCardKind.IsAerial"/>), and keeps no other card away.
    /// </summary>
    public static Dictionary<int, MessageCard> Cards(IReadOnlyList<(int Row, string Text, int Section)> lines)
    {
        ArgumentNullException.ThrowIfNull(lines);
        var result = new Dictionary<int, MessageCard>();
        var seen = new HashSet<string>(StringComparer.Ordinal);
        (int Index, int Section)? last = null;
        var alike = new Dictionary<string, int>(StringComparer.Ordinal);
        for (var index = 0; index < lines.Count; index++)
        {
            var line = lines[index];
            var fresh = seen.Add(TextThread.Normalised(line.Text));
            if (!fresh || KindOf(line.Text) is not { } kind || kind.IsAerial) continue;
            if (last is { } before && index - before.Index < (before.Section == line.Section ? ApartInSection : Apart)) continue;
            if (alike.TryGetValue(kind.Name, out var same) && index - same < ApartAlike) continue;
            result[line.Row] = new MessageCard(kind);
            last = (index, line.Section);
            alike[kind.Name] = index;
        }
        return result;
    }

    /// <summary>The song's sung rows with words of their own outside backing vocals' brackets, as <see cref="Cards"/>
    /// takes them.</summary>
    public static List<(int Row, string Text, int Section)> Leads(IReadOnlyList<LyricLine> lines, bool lifts, IReadOnlyDictionary<int, int> chunks)
    {
        ArgumentNullException.ThrowIfNull(lines);
        ArgumentNullException.ThrowIfNull(chunks);
        var result = new List<(int Row, string Text, int Section)>();
        for (var row = 0; row < lines.Count; row++)
        {
            var line = lines[row];
            if (line.IsInstrumental || line.Credit == true || line.Words.Count == 0) continue;
            var text = line.Text;
            if (lifts && line.WordTimed)
            {
                var split = BackingVocals.Split(line.Words, LyricRuns.Glue(line, line.Words));
                if (!split.Main.Any(word => LyricRuns.IsVisible(word.Text))) continue;
                if (split.Backing.Count > 0) text = string.Join(" ", split.Main.Select(word => word.Text));
            }
            result.Add((row, text, chunks.GetValueOrDefault(row)));
        }
        return result;
    }

    // ---- What a line is about -----------------------------------------------------------------------------------------

    /// <summary>The one thing <paramref name="text"/> plainly pictures, or null. Deliberately narrow: words songs use for
    /// anything ("love", "night", "burn", "fly") are out.</summary>
    public static MessageCardKind? KindOf(string text)
    {
        var line = new Line(text);
        if (line.Has(BirthdayWords) || line.Contains("誕生日", "生日", "생일")) return MessageCardKind.Birthday;
        if (MessagePlace.Named(line) is { } place) return MessageCardKind.At(place);
        if (Time(line) is { } time) return MessageCardKind.Clock(time, line.Has("wake", "waking", "woke", "alarm", "alarms"));
        if (Day(line) is { } day) return MessageCardKind.Weekday(day);
        if (Calls(line) || line.Contains("電話", "电话", "전화")) return MessageCardKind.Call;
        if (line.Has("airplane", "airplanes", "aeroplane", "plane", "planes", "airport", "boarding pass", "flight", "avión", "aeropuerto")
            || line.Contains("飛行機", "飞机", "空港", "機場", "机场", "비행기", "공항")) return MessageCardKind.Flight;
        if (line.Has("moon", "full moon", "moonlight", "moonlit", "luna", "la lune")
            || line.Contains("満月", "月明かり", "月光", "お月様", "月が", "月は", "月の下", "月夜", "月亮", "달빛", "보름달")) return MessageCardKind.Moon;
        if (line.Has("snow", "snowing", "snowed", "snows", "snowfall", "snowflake", "snowflakes", "nieve", "la neige")
            || line.Contains("雪", "첫눈", "눈이 내", "함박눈")) return MessageCardKind.Snow;
        if (line.Has("rain", "raining", "rained", "rainy", "rains", "rainfall", "lluvia", "la pluie")
            || line.Contains("雨", "비가", "빗속", "빗소리")) return MessageCardKind.Rain;
        if (Fires(line) || line.Contains("焚き火", "炎", "火焰", "불길")) return MessageCardKind.Fire;
        if (line.Has("sea", "seaside", "seashore", "ocean", "oceans", "ocean waves", "océano")
            || line.Contains("海へ", "海が", "海の", "海に", "海を", "海は", "海辺", "大海", "看海", "海边", "海邊", "바다")) return MessageCardKind.Sea;
        if (Drives(line) || line.Contains("ドライブ", "高速道路", "드라이브")) return MessageCardKind.Drive;
        if (line.Has("heartbeat", "heartbeats", "heart beat", "heart beats", "heart beating", "heart is beating", "hearts beating",
                     "heart racing", "heart is racing", "heart races", "heart skips", "heart skipped", "heart pounding", "heart is pounding")
            || line.Contains("鼓動", "心跳", "심장 소리", "심장이 뛰")) return MessageCardKind.Heart;
        if (line.Has("money", "cash", "dollar", "dollars", "paycheck", "paycheque", "credit card", "dinero")
            || line.Contains("お金", "金钱", "돈이", "돈을")) return MessageCardKind.Money;
        return null;
    }

    /// <summary>A line folded for matching: its words, lower-case and without punctuation, with a space either side of
    /// each.</summary>
    public sealed class Line
    {
        private readonly string _spaced;

        public Line(string text)
        {
            ArgumentNullException.ThrowIfNull(text);
            Raw = text;
            var bare = text.ToLowerInvariant().Replace("’", "'", StringComparison.Ordinal).Replace("'", "", StringComparison.Ordinal);
            // "3:30" and "a.m." stay whole.
            var dotted = bare.Replace("a.m", "am", StringComparison.Ordinal).Replace("p.m", "pm", StringComparison.Ordinal);
            var words = new List<string>();
            var current = new StringBuilder();
            void Flush()
            {
                var word = current.ToString().Trim(':');
                if (word.Length > 0) words.Add(word);
                current.Clear();
            }
            foreach (var rune in dotted.EnumerateRunes())
            {
                if (Kept(rune)) current.Append(rune.ToString());
                else Flush();
            }
            Flush();
            Words = words;
            _spaced = " " + string.Join(' ', words) + " ";
        }

        public string Raw { get; }
        public IReadOnlyList<string> Words { get; }

        /// <summary>Letters, marks and numbers (Foundation's alphanumerics), and the colon.</summary>
        private static bool Kept(Rune rune) => rune.Value == ':' || Rune.GetUnicodeCategory(rune) is
            UnicodeCategory.UppercaseLetter or UnicodeCategory.LowercaseLetter or UnicodeCategory.TitlecaseLetter
            or UnicodeCategory.ModifierLetter or UnicodeCategory.OtherLetter or UnicodeCategory.NonSpacingMark
            or UnicodeCategory.SpacingCombiningMark or UnicodeCategory.EnclosingMark or UnicodeCategory.DecimalDigitNumber
            or UnicodeCategory.LetterNumber or UnicodeCategory.OtherNumber;

        /// <summary>Any of these words or phrases, whole.</summary>
        public bool Has(params string[] phrases) => phrases.Any(phrase => _spaced.Contains(" " + phrase + " ", StringComparison.Ordinal));

        /// <summary>Any of these anywhere: for writing without spaces.</summary>
        public bool Contains(params string[] parts) => parts.Any(part => Raw.Contains(part, StringComparison.Ordinal));

        /// <summary>The word after each place <paramref name="phrase"/> stands; null at the line's end.</summary>
        public List<string?> After(string phrase)
        {
            var parts = phrase.Split(' ', StringSplitOptions.RemoveEmptyEntries);
            var result = new List<string?>();
            if (parts.Length > Words.Count) return result;
            for (var at = 0; at <= Words.Count - parts.Length; at++)
            {
                var match = true;
                for (var k = 0; k < parts.Length && match; k++) match = Words[at + k] == parts[k];
                if (match) result.Add(at + parts.Length < Words.Count ? Words[at + parts.Length] : null);
            }
            return result;
        }
    }

    private static readonly string[] BirthdayWords = ["birthday", "birthdays", "cumpleaños", "anniversaire"];

    private static readonly HashSet<string> Onward = new(StringComparer.Ordinal)
    {
        "when", "if", "up", "back", "tonight", "tomorrow", "later", "now", "maybe", "on", "in", "at", "late",
        "from", "sometime", "any", "anytime", "again", "and", "every", "after", "before",
    };

    /// <summary>"Call me", but not "call me crazy".</summary>
    private static bool Calls(Line line)
    {
        if (line.Has("phone call", "pick up the phone", "on the phone", "answer the phone", "telephone", "phone rings", "phone is ringing",
                     "phones ringing", "phone keeps ringing", "by the phone", "missed call", "missed calls")) return true;
        return new[] { "call me", "called me", "calling me" }.Any(phrase => line.After(phrase).Any(next => next is null || Onward.Contains(next)));
    }

    private static bool Fires(Line line)
    {
        if (line.Has("bonfire", "campfire", "fireplace", "by the fire", "flames", "wildfire")) return true;
        return !line.Has("fire me", "cease fire", "open fire", "fire away", "under fire") && line.Has("fire", "fires");
    }

    private static readonly HashSet<string> Mad = new(StringComparer.Ordinal)
    {
        "me", "you", "us", "him", "her", "them", "myself", "everybody", "everyone",
    };

    /// <summary>Driving, but not "drive me crazy".</summary>
    private static bool Drives(Line line)
    {
        if (line.Has("highway", "highways", "freeway", "motorway", "road trip", "on the road", "down the road")) return true;
        return new[] { "drive", "drives", "driving", "drove" }.Any(word => line.After(word).Any(next => next is null || !Mad.Contains(next)));
    }

    public static readonly string[][] Days =
    [
        ["monday", "mondays", "lunes"], ["tuesday", "tuesdays", "martes"], ["wednesday", "wednesdays", "miércoles"],
        ["thursday", "thursdays", "jueves"], ["friday", "fridays", "viernes"], ["saturday", "saturdays", "sábado"],
        ["sunday", "sundays", "domingo"],
    ];

    private static readonly string[][] EastDays =
        [["月曜", "월요일"], ["火曜", "화요일"], ["水曜", "수요일"], ["木曜", "목요일"], ["金曜", "금요일"], ["土曜", "토요일"], ["日曜", "일요일"]];

    /// <summary>The first weekday a line names, Monday 0.</summary>
    private static int? Day(Line line)
    {
        foreach (var word in line.Words)
            for (var day = 0; day < Days.Length; day++)
                if (Days[day].Contains(word)) return day;
        for (var day = 0; day < EastDays.Length; day++)
            if (line.Contains(EastDays[day])) return day;
        return null;
    }

    private static readonly Dictionary<string, int> Numbers = new(StringComparer.Ordinal)
    {
        ["one"] = 1, ["two"] = 2, ["three"] = 3, ["four"] = 4, ["five"] = 5, ["six"] = 6, ["seven"] = 7, ["eight"] = 8,
        ["nine"] = 9, ["ten"] = 10, ["eleven"] = 11, ["twelve"] = 12,
    };

    private static int? Integer(string text) =>
        text.Length > 0 && int.TryParse(text, NumberStyles.None, CultureInfo.InvariantCulture, out var value) ? value : null;

    /// <summary>A clock time a line plainly says, in minutes past twelve (0…719).</summary>
    public static int? Time(Line line)
    {
        ArgumentNullException.ThrowIfNull(line);
        if (line.Has("midnight", "noon") || line.Contains("真夜中の12時", "자정")) return 0;
        var words = line.Words;
        static int? Hour(string word)
        {
            if (Numbers.TryGetValue(word, out var named)) return named;
            if (word.Length > 2 || Integer(word) is not { } value || value is < 1 or > 12) return null;
            return value;
        }
        for (var index = 0; index < words.Count; index++)
        {
            var word = words[index];
            var next = index + 1 < words.Count ? words[index + 1] : null;
            var after = index + 2 < words.Count ? words[index + 2] : null;
            var before = index > 0 ? words[index - 1] : null;
            // 3:30, 3:30am
            var digits = word.Replace("am", "", StringComparison.Ordinal).Replace("pm", "", StringComparison.Ordinal);
            var parts = digits.Split(':', StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length == 2 && parts[1].Length == 2 && Integer(parts[0]) is { } h && Integer(parts[1]) is { } m
                && h is >= 0 and <= 23 && m is >= 0 and <= 59)
                return h % 12 * 60 + m;
            // 3am
            if (digits != word && Hour(digits) is { } bare) return bare % 12 * 60;
            if (Hour(word) is not { } hour) continue;
            // three oclock, three am, "three thirty", three in the morning ("no one am I" is not one in the morning)
            if (next is "oclock" or "am" or "pm" && !(next == "am" && after == "i")) return hour % 12 * 60;
            if (next == "in" && after == "the" && index + 3 < words.Count && words[index + 3] is "morning" or "afternoon" or "evening")
                return hour % 12 * 60;
            if (before == "past" && index > 1 && words[index - 2] == "half") return hour % 12 * 60 + 30;
            if (before == "past" && index > 1 && words[index - 2] == "quarter") return hour % 12 * 60 + 15;
            if (before == "to" && index > 1 && words[index - 2] == "quarter") return (hour + 11) % 12 * 60 + 45;
            // "wake me up at seven": only with waking, or "at one" could be anything.
            if (before == "at" && line.Has("wake", "waking", "woke", "alarm")) return hour % 12 * 60;
        }
        return EastTime(line.Raw);
    }

    private static readonly Dictionary<string, int> EastNumbers = new(StringComparer.Ordinal)
    {
        ["一"] = 1, ["二"] = 2, ["三"] = 3, ["四"] = 4, ["五"] = 5, ["六"] = 6, ["七"] = 7, ["八"] = 8, ["九"] = 9,
        ["十"] = 10, ["十一"] = 11, ["十二"] = 12,
    };

    /// <summary>3時, 三時, 3時半 (never 3時間, a length of time); 3点 and 세 시 are left out.</summary>
    private static int? EastTime(string raw)
    {
        var text = Halfwidth(raw);
        var match = EastHour().Match(text);
        if (!match.Success) return null;
        var found = match.Groups[1].Value;
        if ((Integer(found) ?? (EastNumbers.TryGetValue(found, out var named) ? named : null)) is not { } hour || hour is < 0 or > 24) return null;
        return hour % 12 * 60 + (text.AsSpan(match.Index + match.Length).StartsWith("半", StringComparison.Ordinal) ? 30 : 0);
    }

    /// <summary>Fullwidth letters, digits and signs as their ASCII selves (the Mac's fullwidthToHalfwidth, for what a
    /// time is written with).</summary>
    private static string Halfwidth(string text)
    {
        var builder = new StringBuilder(text.Length);
        foreach (var c in text) builder.Append(c is >= '！' and <= '～' ? (char)(c - 0xFEE0) : c == '　' ? ' ' : c);
        return builder.ToString();
    }

    [GeneratedRegex("([0-9]{1,2}|十[一二]?|[一二三四五六七八九])時(?!間|代)", RegexOptions.CultureInvariant)]
    private static partial Regex EastHour();
}

/// <summary>What a card's pictures are here for (the Mac's <c>MessageCardPictures</c>, as <see cref="MessageCardShow"/>
/// asks it).</summary>
public interface IMessageCardPictures
{
    /// <summary>Whether <paramref name="card"/> can be drawn now: its picture is here, or it needs none.</summary>
    bool Ready(MessageCard card);

    /// <summary>Starts loading what these cards need.</summary>
    void Prepare(IEnumerable<MessageCard> cards);
}

/// <summary>
/// Which cards are up (the Mac's <c>MessageCardShow</c>): a line's picture must be here a little before it is sung, or it
/// is an ordinary bubble, and stays one while it shows. Going back to before the line decides again.
/// </summary>
public sealed class MessageCardShow
{
    /// <summary>Decided this long before the line (s).</summary>
    public const double Ahead = 1.0;
    /// <summary>Pictures are fetched for the lines this far ahead.</summary>
    public const double Fetch = 90.0;
    private readonly Dictionary<int, bool> _decided = [];

    /// <summary><paramref name="cards"/> by row in, by message id (a line's lead bubble) out.</summary>
    public Dictionary<int, MessageCard> Shown(IReadOnlyDictionary<int, MessageCard> cards, Func<int, double> starts, double time,
                                              IMessageCardPictures pictures)
    {
        ArgumentNullException.ThrowIfNull(cards);
        ArgumentNullException.ThrowIfNull(starts);
        ArgumentNullException.ThrowIfNull(pictures);
        var result = new Dictionary<int, MessageCard>();
        foreach (var (row, card) in cards.OrderBy(pair => pair.Key))
        {
            var start = starts(row);
            if (!(start <= time + Fetch)) break;
            if (time < start - Ahead)
            {
                _decided.Remove(row);
                pictures.Prepare([card]);
                continue;
            }
            if (!_decided.TryGetValue(row, out var decided))
            {
                decided = _decided[row] = pictures.Ready(card);
                if (!decided) pictures.Prepare([card]);
            }
            // A picture long gone from memory: plain again.
            if (decided && pictures.Ready(card)) result[unchecked(row * 32)] = card;
        }
        return result;
    }
}

/// <summary>
/// Somewhere songs name that has one unmistakable sight (the Mac's <c>MessagePlace</c>, without the Apple Maps camera
/// each had: Windows shows no place cards). Kept so a line naming one is read as the Mac reads it.
/// </summary>
public sealed record MessagePlace(IReadOnlyList<string> Names, string Landmark)
{
    public static MessagePlace? Named(MessageCard.Line line)
    {
        ArgumentNullException.ThrowIfNull(line);
        if (line.Raw.Contains("L.A.", StringComparison.Ordinal) && All.FirstOrDefault(place => place.Names.Contains("los angeles")) is { } angeles)
            return angeles;
        return All.FirstOrDefault(place => place.Names.Any(name =>
            name.All(c => c < '⺀') ? line.Has(name) : line.Contains(name)));
    }

    private static MessagePlace P(string landmark, params string[] names) => new(names, landmark);

    /// <summary>The narrower name first where one holds another (Shibuya before Tokyo).</summary>
    public static readonly IReadOnlyList<MessagePlace> All =
    [
        // Europe
        P("Praça do Comércio, Lisbon", "lisbon", "lisboa"),
        P("Eiffel Tower, Paris", "paris", "パリ", "巴黎", "파리의"),
        P("Big Ben, London", "london", "ロンドン", "伦敦"),
        P("Colosseum, Rome", "rome"),
        P("St Mark’s, Venice", "venice"),
        P("Duomo, Milan", "milan", "milano"),
        P("Sagrada Família, Barcelona", "barcelona"),
        P("Plaza Mayor, Madrid", "madrid"),
        P("Brandenburg Gate, Berlin", "berlin"),
        P("Dam Square, Amsterdam", "amsterdam"),
        P("Schönbrunn, Vienna", "vienna"),
        P("Old Town Square, Prague", "prague"),
        P("Parliament, Budapest", "budapest"),
        P("Acropolis, Athens", "athens"),
        P("Ha’penny Bridge, Dublin", "dublin"),
        P("Edinburgh Castle", "edinburgh"),
        P("Pier Head, Liverpool", "liverpool"),
        P("Palace Pier, Brighton", "brighton"),
        P("Royal Palace, Stockholm", "stockholm"),
        P("Nyhavn, Copenhagen", "copenhagen"),
        // The Americas
        P("Brooklyn Bridge", "brooklyn"),
        P("Times Square, New York", "times square"),
        P("Central Park, New York", "central park"),
        P("Empire State Building, New York", "new york", "nyc", "manhattan", "ニューヨーク", "纽约", "뉴욕"),
        P("Hollywood Sign, Los Angeles", "hollywood"),
        P("Santa Monica Pier", "santa monica"),
        P("Malibu Pier", "malibu"),
        P("Griffith Observatory, Los Angeles", "los angeles"),
        P("Golden Gate Bridge, San Francisco", "san francisco"),
        P("The Strip, Las Vegas", "las vegas", "vegas"),
        P("Willis Tower, Chicago", "chicago"),
        P("South Beach, Miami", "miami"),
        P("Space Needle, Seattle", "seattle"),
        P("Ryman Auditorium, Nashville", "nashville"),
        P("Jackson Square, New Orleans", "new orleans"),
        P("Diamond Head, Hawaii", "hawaii", "honolulu", "waikiki", "ハワイ", "하와이"),
        P("CN Tower, Toronto", "toronto"),
        P("Canada Place, Vancouver", "vancouver"),
        P("Copacabana, Rio de Janeiro", "rio de janeiro"),
        // Asia and Oceania
        P("Shibuya Crossing, Tokyo", "shibuya", "渋谷"),
        P("Shinjuku, Tokyo", "shinjuku", "新宿"),
        P("Tokyo Tower", "tokyo", "東京", "东京", "도쿄"),
        P("Kinkaku-ji, Kyoto", "kyoto", "京都"),
        P("Osaka Castle", "osaka", "大阪"),
        P("Mount Fuji", "mount fuji", "mt fuji", "富士山"),
        P("Gyeongbokgung, Seoul", "seoul", "서울", "首爾", "首尔"),
        P("Sydney Opera House", "sydney"),
        P("Flinders Street, Melbourne", "melbourne"),
        P("Sky Tower, Auckland", "auckland"),
        // Africa
        P("Pyramids of Giza", "cairo", "egypt"),
    ];
}
