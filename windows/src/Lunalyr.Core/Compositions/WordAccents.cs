// Word symbols and action words (the Mac's next/tester-fixes ad5a6a6 and cba108f, 15 Nov 2026, ported exactly): a small
// monochrome symbol beside a listed word ("love" a heart), and a short motion on a listed action word ("spin" turns,
// "fall" dips). English only, word-timed lines only. The symbol names are the Mac's SF Symbols; WordSymbolGlyphs maps
// each to the Segoe Fluent Icons glyph Windows draws.

using System.Text;
using Lunalyr.Core.Lyrics.Readings;

namespace Lunalyr.Core.Compositions;

/// <summary>What an action word does.</summary>
public enum WordAction
{
    Spin, Float, Dip, Shake, Hop, Grow, Shrink, Dissolve, Flicker, Frost, Bleed, Dark, Shatter, Melt, Echo, Pulse, Wave, Sink,
    // Added 23 Nov 2026 (the Mac's 6679e45 and a247717). Sunlight, the warm one with rays, went on 3 Dec 2026 (fbce9a6).
    /// <summary>A cool silver sheen sweeps across the letters; no rays.</summary>
    Moonlight,
    /// <summary>Darts forward with speed lines, the letters bunching as it brakes, then glides back.</summary>
    Rush,
    /// <summary>Slices jump sideways with a red and cyan split, in a few short bursts.</summary>
    Glitch,
    /// <summary>Small four-point twinkles light on a few letters in turn.</summary>
    Sparkle,
    /// <summary>The last letters lift off and fly up and away, then come home.</summary>
    Free,
    /// <summary>The word is pulled long on an elastic spring and snaps back.</summary>
    Stretch,
    // A candidate (WordAccents.CandidateActions), 26 Nov 2026, the owner's idea (the Mac's a512435).
    /// <summary>Drops into a hole that opens in the ground, then pops back up.</summary>
    Hide,
}

/// <summary>
/// The accents one run takes: a symbol name (SF Symbol, as stored) and an action, either or both. <c>Gentle</c>: a
/// chorus repeat of an action word already heard (every second repeat) moves at <c>LivelyAction.GentleShare</c>.
/// </summary>
public readonly record struct RunAccent(string? Symbol, WordAction? Action, bool Gentle = false)
{
    public bool IsEmpty => Symbol is null && Action is null;

    /// <summary>
    /// How much of the action's strength a long run takes (<see cref="WordAccents.Share"/>); 1 for a word, and for a
    /// <c>default</c> accent. Kept as what it falls short of 1, so an accent with the whole strength equals one made
    /// without it.
    /// </summary>
    public double Share { get => 1 - _shortOf; init => _shortOf = 1 - value; }

    private readonly double _shortOf;
}

/// <summary>The two word lists, keyed by <see cref="WordAccents.EnglishKey"/>, in their display order.</summary>
public sealed class WordAccentLists : IEquatable<WordAccentLists>
{
    public WordAccentLists(IReadOnlyList<KeyValuePair<string, string>> symbols, IReadOnlyList<KeyValuePair<string, WordAction>> actions)
    {
        SymbolOrder = symbols;
        ActionOrder = actions;
        foreach (var (word, symbol) in symbols) Symbols.TryAdd(word, symbol);
        foreach (var (word, action) in actions) Actions.TryAdd(word, action);
    }

    public Dictionary<string, string> Symbols { get; } = new(StringComparer.Ordinal);
    public Dictionary<string, WordAction> Actions { get; } = new(StringComparer.Ordinal);
    public IReadOnlyList<KeyValuePair<string, string>> SymbolOrder { get; }
    public IReadOnlyList<KeyValuePair<string, WordAction>> ActionOrder { get; }

    public static WordAccentLists Defaults { get; } = new(WordAccents.DefaultSymbols, WordAccents.DefaultActions);

    /// <summary>Lists are equal when they hold the same words with the same values, in the same order.</summary>
    public bool Equals(WordAccentLists? other) =>
        other is not null && (ReferenceEquals(this, other) || SymbolOrder.SequenceEqual(other.SymbolOrder) && ActionOrder.SequenceEqual(other.ActionOrder));

    public override bool Equals(object? obj) => Equals(obj as WordAccentLists);

    public override int GetHashCode() => HashCode.Combine(SymbolOrder.Count, ActionOrder.Count);
}

public static class WordAccents
{
    public const int MaxSymbolsPerLine = 2;
    public const int MaxActionsPerLine = 1;

    /// <summary>The default symbols, in the Mac's order.</summary>
    public static readonly IReadOnlyList<KeyValuePair<string, string>> DefaultSymbols = Pairs(
        ("love", "heart.fill"), ("loved", "heart.fill"), ("loving", "heart.fill"),
        ("heart", "heart"),
        ("broken", "heart.slash"), ("heartbreak", "heart.slash"),
        ("fire", "flame"), ("burn", "flame"), ("burning", "flame"),
        ("star", "star"), ("stars", "star"),
        ("moon", "moon"),
        ("sun", "sun.max"), ("sunshine", "sun.max"),
        ("rain", "cloud.rain"), ("raining", "cloud.rain"),
        ("night", "moon.stars"), ("midnight", "moon.stars"),
        ("dance", "figure.dance"), ("dancing", "figure.dance"),
        ("cry", "drop"), ("tears", "drop"), ("crying", "drop"),
        ("money", "dollarsign"), ("cash", "dollarsign"),
        ("crown", "crown"), ("king", "crown"), ("queen", "crown"),
        ("him", "person"), ("her", "person"),
        ("home", "house"),
        ("time", "clock"),
        ("music", "music.note"), ("song", "music.note"),
        ("sky", "cloud"),
        ("world", "globe"),
        ("call", "phone"), ("phone", "phone"));

    /// <summary>
    /// The default actions, in the Mac's order (16 Nov 2026; 23 Nov 2026, 6679e45 and a247717). Plurals, -ing and -ed
    /// fold through <see cref="EnglishForms"/>; irregular forms are listed. Phrases (<see cref="ActionPhrases"/>) let an
    /// everyday word move only in company: "go" floats in "let go", "turn" spins in "turn around". Vivid words the motion
    /// shows, not everyday ones ("love", "go", "night", "heart", "high", "rain" are left out: measured on a few hundred
    /// songs, they made action words constant).
    /// </summary>
    public static readonly IReadOnlyList<KeyValuePair<string, WordAction>> DefaultActions = Pairs(
        ("spin", WordAction.Spin), ("twirl", WordAction.Spin), ("whirl", WordAction.Spin), ("whirlwind", WordAction.Spin),
        ("spiral", WordAction.Spin), ("tornado", WordAction.Spin), ("dizzy", WordAction.Spin), ("carousel", WordAction.Spin),
        ("revolve", WordAction.Spin), ("swirl", WordAction.Spin), ("orbit", WordAction.Spin), ("turn around", WordAction.Spin),
        ("levitate", WordAction.Float), ("float", WordAction.Float), ("fly", WordAction.Float), ("flying", WordAction.Float),
        ("flew", WordAction.Float), ("soar", WordAction.Float), ("drift", WordAction.Float), ("heaven", WordAction.Float),
        ("clouds", WordAction.Float), ("weightless", WordAction.Float), ("wings", WordAction.Float), ("higher", WordAction.Float),
        ("balloon", WordAction.Float), ("feather", WordAction.Float), ("hover", WordAction.Float),
        // "let it go" too, on the owner's yes (6 lines in 3 of 180 songs).
        ("let go", WordAction.Float), ("let it go", WordAction.Float),
        ("fall", WordAction.Dip), ("falling", WordAction.Dip), ("fell", WordAction.Dip), ("drop", WordAction.Dip),
        ("dive", WordAction.Dip), ("tumble", WordAction.Dip), ("gravity", WordAction.Dip), ("plunge", WordAction.Dip),
        ("collapse", WordAction.Dip), ("crumble", WordAction.Dip),
        ("shake", WordAction.Shake), ("shook", WordAction.Shake), ("tremble", WordAction.Shake), ("shiver", WordAction.Shake),
        ("nervous", WordAction.Shake), ("quake", WordAction.Shake), ("earthquake", WordAction.Shake), ("scared", WordAction.Shake),
        ("rattle", WordAction.Shake),
        ("bounce", WordAction.Hop), ("jump", WordAction.Hop), ("leap", WordAction.Hop), ("hop", WordAction.Hop),
        ("dance", WordAction.Hop), ("dancing", WordAction.Hop),
        ("grow", WordAction.Grow), ("grew", WordAction.Grow), ("rise", WordAction.Grow), ("rising", WordAction.Grow),
        ("bigger", WordAction.Grow), ("bloom", WordAction.Grow), ("blossom", WordAction.Grow), ("swell", WordAction.Grow),
        ("expand", WordAction.Grow), ("towering", WordAction.Grow),
        ("shrink", WordAction.Shrink), ("smaller", WordAction.Shrink), ("tiny", WordAction.Shrink),
        ("fade", WordAction.Dissolve), ("disappear", WordAction.Dissolve), ("vanish", WordAction.Dissolve), ("gone", WordAction.Dissolve),
        ("dust", WordAction.Dissolve), ("ghost", WordAction.Dissolve), ("forget", WordAction.Dissolve), ("forgotten", WordAction.Dissolve),
        ("erase", WordAction.Dissolve), ("evaporate", WordAction.Dissolve), ("dissolve", WordAction.Dissolve),
        ("blur", WordAction.Dissolve), ("haze", WordAction.Dissolve), ("mist", WordAction.Dissolve),
        ("burn", WordAction.Flicker), ("burnt", WordAction.Flicker), ("fire", WordAction.Flicker), ("flame", WordAction.Flicker),
        ("blaze", WordAction.Flicker), ("ignite", WordAction.Flicker), ("spark", WordAction.Flicker), ("embers", WordAction.Flicker),
        ("smoke", WordAction.Flicker), ("heat", WordAction.Flicker),
        ("freeze", WordAction.Frost), ("frozen", WordAction.Frost), ("froze", WordAction.Frost), ("cold", WordAction.Frost),
        ("colder", WordAction.Frost), ("ice", WordAction.Frost), ("icy", WordAction.Frost), ("winter", WordAction.Frost),
        ("snow", WordAction.Frost), ("numb", WordAction.Frost), ("chill", WordAction.Frost), ("frost", WordAction.Frost),
        ("bleed", WordAction.Bleed), ("bled", WordAction.Bleed), ("blood", WordAction.Bleed), ("bloody", WordAction.Bleed),
        ("wound", WordAction.Bleed), ("scar", WordAction.Bleed), ("veins", WordAction.Bleed),
        ("dark", WordAction.Dark), ("darker", WordAction.Dark), ("darkest", WordAction.Dark), ("darkness", WordAction.Dark),
        ("shadow", WordAction.Dark), ("midnight", WordAction.Dark), ("black", WordAction.Dark), ("blackout", WordAction.Dark),
        ("void", WordAction.Dark),
        ("break", WordAction.Shatter), ("broke", WordAction.Shatter), ("broken", WordAction.Shatter), ("shatter", WordAction.Shatter),
        ("crack", WordAction.Shatter), ("pieces", WordAction.Shatter), ("crash", WordAction.Shatter), ("smash", WordAction.Shatter),
        ("heartbreak", WordAction.Shatter), ("apart", WordAction.Shatter), ("fracture", WordAction.Shatter),
        ("splinter", WordAction.Shatter), ("fall apart", WordAction.Shatter), ("fell apart", WordAction.Shatter),
        // "glass" on the owner's yes; "a glass of", "raise a glass" stay still (ActionPhrases.Blocking).
        ("glass", WordAction.Shatter),
        ("melt", WordAction.Melt), ("drip", WordAction.Melt), ("meltdown", WordAction.Melt), ("thaw", WordAction.Melt),
        ("liquid", WordAction.Melt), ("wax", WordAction.Melt),
        ("echo", WordAction.Echo), ("repeat", WordAction.Echo), ("resonate", WordAction.Echo), ("voices", WordAction.Echo),
        ("calling", WordAction.Echo), ("hollow", WordAction.Echo), ("canyon", WordAction.Echo),
        ("heartbeat", WordAction.Pulse), ("pulse", WordAction.Pulse), ("beat", WordAction.Pulse), ("alive", WordAction.Pulse),
        ("pounding", WordAction.Pulse), ("drum", WordAction.Pulse), ("drums", WordAction.Pulse),
        ("rhythm", WordAction.Pulse),
        ("wave", WordAction.Wave), ("ocean", WordAction.Wave), ("sea", WordAction.Wave), ("tide", WordAction.Wave),
        ("river", WordAction.Wave), ("surf", WordAction.Wave), ("shore", WordAction.Wave), ("flood", WordAction.Wave),
        ("sway", WordAction.Wave), ("water", WordAction.Wave),
        ("sink", WordAction.Sink), ("sank", WordAction.Sink), ("sunk", WordAction.Sink), ("drown", WordAction.Sink),
        ("deep", WordAction.Sink), ("deeper", WordAction.Sink), ("underwater", WordAction.Sink), ("abyss", WordAction.Sink),
        ("anchor", WordAction.Sink), ("quicksand", WordAction.Sink),
        // Added 23 Nov 2026 after the owner saw the renders (the Mac's a247717).
        ("moon", WordAction.Moonlight), ("moonlight", WordAction.Moonlight), ("moonlit", WordAction.Moonlight),
        ("moonbeam", WordAction.Moonlight), ("starlight", WordAction.Moonlight),
        // Not "run": measured on a library of 180 songs it was the most frequent trigger of all (46 lines).
        ("rush", WordAction.Rush), ("chase", WordAction.Rush), ("speed", WordAction.Rush), ("escape", WordAction.Rush),
        ("race", WordAction.Rush), ("fast", WordAction.Rush), ("racing", WordAction.Rush),
        ("glitch", WordAction.Glitch), ("static", WordAction.Glitch), ("signal", WordAction.Glitch), ("error", WordAction.Glitch),
        ("malfunction", WordAction.Glitch), ("machine", WordAction.Glitch), ("robot", WordAction.Glitch), ("rewind", WordAction.Glitch),
        ("shine", WordAction.Sparkle), ("shiny", WordAction.Sparkle), ("sparkle", WordAction.Sparkle), ("glitter", WordAction.Sparkle),
        ("diamond", WordAction.Sparkle), ("gold", WordAction.Sparkle), ("golden", WordAction.Sparkle), ("bright", WordAction.Sparkle),
        ("twinkle", WordAction.Sparkle), ("stars", WordAction.Sparkle),
        ("free", WordAction.Free), ("freedom", WordAction.Free), ("release", WordAction.Free), ("birds", WordAction.Free),
        ("break free", WordAction.Free), ("fly away", WordAction.Free),
        ("stretch", WordAction.Stretch), ("reach", WordAction.Stretch), ("distance", WordAction.Stretch),
        ("endless", WordAction.Stretch), ("far away", WordAction.Stretch), ("miles away", WordAction.Stretch));

    /// <summary>
    /// New actions and their words, shown to the owner as renders before they join <see cref="DefaultActions"/> (the Mac's
    /// <c>WordAction.candidateList</c>): the other languages' built-in lists leave them out, and they move only the user's
    /// own words. A word here is in no other list. The seven before were approved on 23 Nov 2026; Hide is the owner's idea
    /// of 25 Nov ("disappear", "vanish" and "gone" stay Dissolve).
    /// </summary>
    public static readonly IReadOnlyList<KeyValuePair<string, WordAction>> CandidateActions = Pairs(
        ("hide", WordAction.Hide), ("hidden", WordAction.Hide), ("burrow", WordAction.Hide), ("underground", WordAction.Hide));

    /// <summary>The actions still waiting for the owner's yes (the Mac's <c>WordAction.candidates</c>).</summary>
    public static readonly IReadOnlySet<WordAction> Candidates =
        CandidateActions.Select(pair => pair.Value).Except(DefaultActions.Select(pair => pair.Value)).ToHashSet();

    /// <summary>The stored name of an action (its raw value: "spin", "float", …).</summary>
    public static string Name(this WordAction action) => action switch
    {
        WordAction.Spin => "spin", WordAction.Float => "float", WordAction.Dip => "dip", WordAction.Shake => "shake",
        WordAction.Hop => "hop", WordAction.Grow => "grow", WordAction.Shrink => "shrink", WordAction.Dissolve => "dissolve",
        WordAction.Flicker => "flicker", WordAction.Frost => "frost", WordAction.Bleed => "bleed", WordAction.Dark => "dark",
        WordAction.Shatter => "shatter", WordAction.Melt => "melt", WordAction.Echo => "echo", WordAction.Pulse => "pulse",
        WordAction.Wave => "wave", WordAction.Sink => "sink", WordAction.Moonlight => "moonlight",
        WordAction.Rush => "rush", WordAction.Glitch => "glitch", WordAction.Sparkle => "sparkle", WordAction.Free => "free",
        WordAction.Stretch => "stretch", WordAction.Hide => "hide",
        _ => throw new ArgumentOutOfRangeException(nameof(action)),
    };

    /// <summary>The action's title in the list editor (the Mac's <c>WordAction.title</c>).</summary>
    public static string Title(this WordAction action) => action switch
    {
        WordAction.Spin => "Spin", WordAction.Float => "Float", WordAction.Dip => "Dip", WordAction.Shake => "Shake",
        WordAction.Hop => "Hop", WordAction.Grow => "Grow", WordAction.Shrink => "Shrink", WordAction.Dissolve => "Dissolve",
        WordAction.Flicker => "Burn", WordAction.Frost => "Freeze", WordAction.Bleed => "Bleed", WordAction.Dark => "Dark",
        WordAction.Shatter => "Shatter", WordAction.Melt => "Melt", WordAction.Echo => "Echo", WordAction.Pulse => "Heartbeat",
        WordAction.Wave => "Wave", WordAction.Sink => "Sink", WordAction.Moonlight => "Moonlight",
        WordAction.Rush => "Rush", WordAction.Glitch => "Glitch", WordAction.Sparkle => "Sparkle", WordAction.Free => "Free",
        WordAction.Stretch => "Stretch", WordAction.Hide => "Hide",
        _ => throw new ArgumentOutOfRangeException(nameof(action)),
    };

    public static readonly IReadOnlyList<WordAction> AllActions = Enum.GetValues<WordAction>();

    /// <summary>
    /// An action as a word list stores it (the Mac's <c>WordAction(listValue:)</c>): its raw value, or, for a list saved by
    /// hand or by an older build, its title or a former name. Unknown names and actions no longer offered (explode,
    /// scream, whisper, ghost, glow, electric, sunlight) give null, so the word is skipped rather than the list rewritten.
    /// </summary>
    public static WordAction? ParseAction(string? name)
    {
        var trimmed = name?.Trim().ToLowerInvariant();
        if (string.IsNullOrEmpty(trimmed)) return null;
        foreach (var action in AllActions)
            if (action.Name() == trimmed) return action;
        return trimmed switch
        {
            "freeze" or "ice" => WordAction.Frost,
            "warm flicker" or "burn" or "fire" => WordAction.Flicker,
            "heartbeat" => WordAction.Pulse,
            "fade" or "vanish" => WordAction.Dissolve,
            "fall" => WordAction.Dip,
            "jump" or "bounce" => WordAction.Hop,
            "drown" => WordAction.Sink,
            "break" => WordAction.Shatter,
            "blood" => WordAction.Bleed,
            "darkness" => WordAction.Dark,
            "turn" or "rotate" => WordAction.Spin,
            "fly" => WordAction.Float,
            "tremble" => WordAction.Shake,
            "ocean" => WordAction.Wave,
            "moon" => WordAction.Moonlight,
            "run" or "speed" => WordAction.Rush,
            "static" => WordAction.Glitch,
            "shine" or "twinkle" => WordAction.Sparkle,
            "fly away" or "freedom" => WordAction.Free,
            "far" => WordAction.Stretch,
            _ => null,
        };
    }

    /// <summary>
    /// An action word as its list keeps it (the Mac's <c>WordAccentsSection.actionKey</c>): an English phrase as its words
    /// one space apart ("let go"), English as matched, any other language folded (accents and case), CJK as written.
    /// Null when nothing is left.
    /// </summary>
    public static string? ActionKey(string? word)
    {
        if (ActionPhrases.Key(word) is { } phrase) return phrase;
        if (EnglishKey(word) is { } english) return english;
        var folded = ActionLexicon.Fold(word);
        return folded.Length == 0 ? null : folded;
    }

    /// <summary>
    /// The word lowercased with only a–z and 0–9 kept; null when it has any other letter (accented Latin, CJK…) or
    /// nothing is left.
    /// </summary>
    public static string? EnglishKey(string? word)
    {
        if (string.IsNullOrEmpty(word)) return null;
        var kept = new StringBuilder(word.Length);
        foreach (var rune in word.EnumerateRunes())
        {
            if (rune.Value is >= 'A' and <= 'Z') kept.Append((char)(rune.Value + 32));
            else if (rune.Value is >= 'a' and <= 'z' or >= '0' and <= '9') kept.Append((char)rune.Value);
            else if (Rune.IsLetter(rune)) return null;
        }
        return kept.Length == 0 ? null : kept.ToString();
    }

    /// <summary>
    /// The forms <paramref name="word"/> is looked up by, most literal first (the Mac's englishForms): the key, then
    /// -ies/-ied → y, -es, -s, and the stems of -ing, -ed and -in'. Every added form is at least 3 letters.
    /// </summary>
    public static List<string> EnglishForms(string? word)
    {
        var forms = new List<string>(6);
        if (EnglishKey(word) is not { } key) return forms;
        forms.Add(key);
        void Add(string form)
        {
            if (form.Length >= 3 && !forms.Contains(form)) forms.Add(form);
        }
        var length = key.Length;
        if ((key.EndsWith("ies", StringComparison.Ordinal) || key.EndsWith("ied", StringComparison.Ordinal)) && length > 4)
            Add(key[..^3] + "y");
        if (key.EndsWith("es", StringComparison.Ordinal) && length > 4) Add(key[..^2]);
        if (key.EndsWith('s') && !key.EndsWith("ss", StringComparison.Ordinal) && length > 3) Add(key[..^1]);
        var raw = word!.TrimEnd();
        string? stem = key.EndsWith("ing", StringComparison.Ordinal) ? key[..^3]
            : key.EndsWith("ed", StringComparison.Ordinal) ? key[..^2]
            : (raw.EndsWith("in'", StringComparison.OrdinalIgnoreCase) || raw.EndsWith("in’", StringComparison.OrdinalIgnoreCase))
              && key.EndsWith("in", StringComparison.Ordinal) ? key[..^2]
            : null;
        if (stem is { Length: >= 3 })
        {
            if (stem[^1] == stem[^2] && IsConsonant(stem[^1]) && stem[^1] is not ('l' or 's' or 'z')) Add(stem[..^1]);
            if (!(Syllables(stem) == 1 && EndsConsonantVowelConsonant(stem) && stem[^1] is not ('w' or 'x' or 'y'))) Add(stem);
            Add(stem + "e");
        }
        return forms;
    }

    private static bool IsVowel(char c) => c is 'a' or 'e' or 'i' or 'o' or 'u';
    private static bool IsConsonant(char c) => c is >= 'a' and <= 'z' && !IsVowel(c);

    private static int Syllables(string text)
    {
        var count = 0;
        var inVowel = false;
        foreach (var c in text)
        {
            var vowel = IsVowel(c);
            if (vowel && !inVowel) count++;
            inVowel = vowel;
        }
        return count;
    }

    private static bool EndsConsonantVowelConsonant(string text) =>
        text.Length >= 3 && IsConsonant(text[^3]) && IsVowel(text[^2]) && IsConsonant(text[^1]);

    /// <summary>The symbol <paramref name="word"/> takes from <paramref name="lists"/>: its first form that is listed.</summary>
    public static string? SymbolFor(string word, WordAccentLists lists)
    {
        foreach (var form in EnglishForms(word))
            if (lists.Symbols.TryGetValue(form, out var symbol)) return symbol;
        return null;
    }

    /// <summary>The action <paramref name="word"/> takes on its own (its line's script read from the word itself).</summary>
    public static WordAction? ActionFor(string word, WordAccentLists lists) =>
        ActionLexicon.Match(word, lists.Actions, new ActionLexicon.Script(word))?.Action;

    /// <summary>
    /// One line's accents, planned once in reading order: at most two symbols (a picture already in the line is not
    /// repeated) and one action (the first action word, from the user's list or the built-in lists for the line's
    /// script). A run may take both. <paramref name="runs"/> are the runs' texts, a glued run's tokens joined.
    /// <paramref name="gentle"/>: the line is a chorus repeat (<see cref="GentleLines"/>), so its action moves gently.
    /// </summary>
    public static RunAccent[] Plan(IReadOnlyList<string> runs, bool symbols, bool actions, WordAccentLists lists, bool gentle = false)
    {
        var plan = new RunAccent[runs.Count];
        if (!symbols && !actions) return plan;
        var shown = new List<string>(MaxSymbolsPerLine);
        // The line's one action (MaxActionsPerLine): a phrase, or a word on its own (ActionPhrases.Hit).
        var hit = actions ? ActionHit(runs, lists) : null;
        for (var i = 0; i < runs.Count; i++)
        {
            string? symbol = null;
            WordAction? action = null;
            // A picture already in the line is not shown again: on Windows by its glyph, since some symbol names share
            // one (moon and night, cloud and rain), so a line never shows the same picture twice.
            if (symbols && shown.Count < MaxSymbolsPerLine && SymbolFor(runs[i], lists) is { } found
                && !shown.Contains(WordSymbolGlyphs.Glyph(found) ?? found))
            {
                symbol = found;
                shown.Add(WordSymbolGlyphs.Glyph(found) ?? found);
            }
            if (hit is { } moved && moved.Run == i) action = moved.Action;
            plan[i] = new RunAccent(symbol, action, action is not null && gentle) { Share = action is { } a ? Share(a, runs[i]) : 1 };
        }
        return plan;
    }

    /// <summary>
    /// How much of <paramref name="action"/>'s strength the run <paramref name="text"/> takes (the Mac's
    /// <c>WordAccent.share(of:in:)</c>, c6345e2). Stretch widens a word by a share of its own width, which is meant for a
    /// word; a run of a script written without spaces can be a whole line (遠くへゆく was pulled out past its bubble), so
    /// such a run is widened no further than a word of three characters is. Every other action moves in ems.
    /// </summary>
    public static double Share(WordAction action, string text)
    {
        if (action != WordAction.Stretch || !LyricRuns.WrittenWithoutSpaces(text)) return 1;
        var count = 0;
        var elements = System.Globalization.StringInfo.GetTextElementEnumerator(text);
        while (elements.MoveNext())
            if (!string.IsNullOrWhiteSpace(elements.GetTextElement())) count++;
        return Math.Min(1, 3.0 / Math.Max(1, count));
    }

    /// <summary>
    /// The list key of the line's action word or phrase, if any (the same matching as <see cref="Plan"/>, so the two
    /// always agree): the chorus-repeat key.
    /// </summary>
    public static string? ActionKeyOf(IReadOnlyList<string> runs, WordAccentLists lists) => ActionHit(runs, lists)?.Key;

    /// <summary>
    /// The line's action (the Mac's <c>ActionPhrases.hit</c> over its visible runs): which of <paramref name="runs"/>
    /// moves, the key it matched and its action.
    /// </summary>
    private static (int Run, string Key, WordAction Action)? ActionHit(IReadOnlyList<string> runs, WordAccentLists lists)
    {
        var visible = new List<int>(runs.Count);
        for (var i = 0; i < runs.Count; i++)
            if (!string.IsNullOrWhiteSpace(runs[i]) && LyricRuns.IsVisible(runs[i])) visible.Add(i);
        var texts = visible.ConvertAll(i => runs[i]);
        var script = new ActionLexicon.Script(string.Join(' ', runs));
        return ActionPhrases.Hit(texts, lists.Actions, script) is { } hit ? (visible[hit.Run], hit.Key, hit.Action) : null;
    }

    /// <summary>
    /// Which lines of a song move gently (the Mac's <c>WordAccentPlan.gentleLines</c>): an action word acts in full the
    /// first time it is sung, and its later repeats alternate gentle and full (2nd gentle, 3rd full, 4th gentle…), so a
    /// chorus does not tire. A pure function of the song's lines (each line's lead runs, backing vocals already lifted
    /// out; null for a line without words) and the lists, so seeking and layout changes always agree.
    /// </summary>
    public static HashSet<int> GentleLines(IReadOnlyList<IReadOnlyList<string>?> lines, WordAccentLists lists)
    {
        var heard = new Dictionary<string, int>(StringComparer.Ordinal);
        var gentle = new HashSet<int>();
        for (var index = 0; index < lines.Count; index++)
        {
            if (lines[index] is not { Count: > 0 } runs || ActionKeyOf(runs, lists) is not { } key) continue;
            heard.TryGetValue(key, out var count);
            if (count % 2 != 0) gentle.Add(index);
            heard[key] = count + 1;
        }
        return gentle;
    }

    /// <summary>
    /// A stored symbol list made usable: each key folded, entries whose key folds to nothing or whose symbol Windows
    /// cannot draw dropped. Null (no stored list) is the defaults.
    /// </summary>
    public static List<KeyValuePair<string, string>> CleanSymbols(IReadOnlyDictionary<string, string>? stored)
    {
        if (stored is null) return [.. DefaultSymbols];
        var result = new List<KeyValuePair<string, string>>();
        foreach (var (word, symbol) in Ordered(stored, DefaultSymbols))
            if (EnglishKey(word) is { } key && WordSymbolGlyphs.Glyph(symbol) is not null && result.All(pair => pair.Key != key))
                result.Add(new(key, symbol.Trim()));
        return result;
    }

    public static List<KeyValuePair<string, WordAction>> CleanActions(IReadOnlyDictionary<string, string>? stored)
    {
        if (stored is null) return [.. DefaultActions];
        var result = new List<KeyValuePair<string, WordAction>>();
        var defaults = DefaultActions.Select(pair => new KeyValuePair<string, string>(pair.Key, pair.Value.Name())).ToList();
        // Keys: English words as EnglishKey, others folded (ActionLexicon.Fold). Values by raw value, title or former name;
        // a word whose action is no longer offered is skipped, and the stored list itself is left alone.
        foreach (var (word, name) in Ordered(stored, defaults))
            if (ActionKey(word) is { } key && ParseAction(name) is { } action && result.All(pair => pair.Key != key))
                result.Add(new(key, action));
        return result;
    }

    /// <summary>A list's display order: the default list's words first (in its order), then the user's own A to Z.</summary>
    public static IEnumerable<KeyValuePair<string, string>> Ordered(IReadOnlyDictionary<string, string> stored,
                                                                  IReadOnlyList<KeyValuePair<string, string>> defaults)
    {
        var defaultOrder = new Dictionary<string, int>(StringComparer.Ordinal);
        for (var i = 0; i < defaults.Count; i++) defaultOrder.TryAdd(defaults[i].Key, i);
        // A phrase is ordered by its phrase key ("let go"), a word by its English key.
        static string? Key(string word) => ActionPhrases.Key(word) ?? EnglishKey(word);
        return stored
            .OrderBy(pair => Key(pair.Key) is { } key && defaultOrder.TryGetValue(key, out var at) ? at : int.MaxValue)
            .ThenBy(pair => Key(pair.Key) ?? pair.Key, StringComparer.Ordinal);
    }

    private static KeyValuePair<string, T>[] Pairs<T>(params (string Word, T Value)[] pairs) =>
        pairs.Select(pair => new KeyValuePair<string, T>(pair.Word, pair.Value)).ToArray();
}

/// <summary>
/// Two- and three-word action phrases ("let go", "fall apart"), and the few phrases that keep a word from moving ("take
/// a break" is no shatter): the Mac's <c>ActionPhrases</c> (6679e45, a247717). A phrase is a list key whose words (each
/// as <see cref="WordAccents.EnglishKey"/>) are one space apart. Each of its words matches a run through
/// <see cref="WordAccents.EnglishForms"/> (falling apart, letting go); irregular forms are listed. The accent goes on
/// the phrase's last word, and a phrase comes before a single word starting at the same place, so "fall apart" shatters
/// where "fall" alone would dip.
/// </summary>
public static class ActionPhrases
{
    /// <summary>Built-in, whatever the list: words in these phrases never move (a list phrase of the same words wins).</summary>
    public static readonly IReadOnlyList<string[]> Blocking =
    [
        ["take", "a", "break"], ["give", "me", "a", "break"], ["out", "cold"], ["ice", "cream"],
        ["glass", "of"], ["raise", "a", "glass"], ["raise", "your", "glass"], ["raise", "our", "glass"],
    ];

    /// <summary>
    /// <paramref name="text"/> as a phrase key: its words as <see cref="WordAccents.EnglishKey"/>, one space apart. Null
    /// for a single word, or if any word is not plain English letters.
    /// </summary>
    public static string? Key(string? text)
    {
        if (string.IsNullOrEmpty(text)) return null;
        var parts = text.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
        if (parts.Length < 2) return null;
        var keys = new string[parts.Length];
        for (var i = 0; i < parts.Length; i++)
        {
            if (WordAccents.EnglishKey(parts[i]) is not { } key) return null;
            keys[i] = key;
        }
        return string.Join(' ', keys);
    }

    /// <summary>
    /// The line's action, if any: which run (of <paramref name="runs"/>, the line's visible runs as they spell their
    /// words) moves, the key it matched and its action. Reading order; at each run a list phrase starting there (longest
    /// first), then a blocking phrase (its runs are skipped), then the run as a single word
    /// (<see cref="ActionLexicon.Match"/>). The first wins.
    /// </summary>
    public static (int Run, string Key, WordAction Action)? Hit(IReadOnlyList<string> runs, IReadOnlyDictionary<string, WordAction> actions,
                                                              ActionLexicon.Script script)
    {
        var phrases = actions
            .Where(pair => pair.Key.Contains(' ', StringComparison.Ordinal))
            .Select(pair => (Words: pair.Key.Split(' '), pair.Key, Action: pair.Value))
            .OrderByDescending(phrase => phrase.Words.Length)
            .ThenBy(phrase => phrase.Key, StringComparer.Ordinal)
            .ToList();
        var forms = new List<string>?[runs.Count];
        bool Matches(string[] words, int start)
        {
            if (start + words.Length > runs.Count) return false;
            for (var offset = 0; offset < words.Length; offset++)
            {
                var index = start + offset;
                var found = forms[index] ??= WordAccents.EnglishForms(runs[index]);
                if (!found.Contains(words[offset])) return false;
            }
            return true;
        }
        var at = 0;
        while (at < runs.Count)
        {
            foreach (var phrase in phrases)
                if (Matches(phrase.Words, at)) return (at + phrase.Words.Length - 1, phrase.Key, phrase.Action);
            var block = Blocking.FirstOrDefault(words => Matches(words, at));
            if (block is not null)
            {
                at += block.Length;
                continue;
            }
            if (ActionLexicon.Match(runs[at], actions, script) is { } found) return (at, found.Key, found.Action);
            at++;
        }
        return null;
    }
}

/// <summary>
/// The Segoe Fluent Icons glyph Windows draws for each word symbol (the Mac's SF Symbol names), from the Mac's hand-off
/// table. "dollarsign" is a "$" set in the lyric font. A name with no glyph draws nothing and takes no room.
/// </summary>
public static class WordSymbolGlyphs
{
    /// <summary>Set in the lyric font rather than the icon font.</summary>
    public const string Dollar = "$";

    private static readonly Dictionary<string, string> Glyphs = new(StringComparer.Ordinal)
    {
        ["heart.fill"] = "",
        ["heart"] = "",
        ["heart.slash"] = "",
        // The Mac's flame: Segoe Fluent Icons has one (U+ECAD, as Portal uses), so no stand-in is needed.
        ["flame"] = "",
        ["star"] = "",
        ["moon"] = "",
        ["sun.max"] = "",
        ["cloud.rain"] = "",
        ["moon.stars"] = "",
        ["figure.dance"] = "",
        ["drop"] = "",
        ["dollarsign"] = Dollar,
        ["crown"] = "",
        ["person"] = "",
        ["house"] = "",
        ["clock"] = "",
        ["music.note"] = "",
        ["cloud"] = "",
        ["globe"] = "",
        ["phone"] = "",
    };

    /// <summary>The glyph for <paramref name="symbol"/>, or null when Windows has none for it.</summary>
    public static string? Glyph(string? symbol) => symbol is not null && Glyphs.TryGetValue(symbol.Trim(), out var glyph) ? glyph : null;

    /// <summary>The symbol names Windows can draw (for the list editor's suggestions).</summary>
    public static IEnumerable<string> Names => Glyphs.Keys;
}
