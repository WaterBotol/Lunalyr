// Text messages (TextThread): the thread's model, its timing, motion and geometry. The Mac's TextMessagesLayoutTests'
// model tests; its drawing tests are ported in Lunalyr.Render.Compositions.Tests.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Timing;

namespace Lunalyr.Core.Tests.Compositions;

public class TextMessagesLayoutTests
{
    /// <summary>The Mac's <c>words(_:at:step:)</c>: words <paramref name="step"/> apart, each sung for 85% of it.</summary>
    internal static List<LyricWord> Words(string text, double start, double step = 0.3) =>
        [.. text.Split(' ').Select((part, i) => new LyricWord(part, start + i * step, start + i * step + step * 0.85))];

    private static bool[] Flat(IReadOnlyList<LyricWord> words) => new bool[words.Count];

    /// <summary>The Mac's <c>message(_:at:line:liftsBacking:symbols:)</c>: each word with a symbol accented with it.</summary>
    internal static List<ThreadMessage> Message(string text, double start, int line = 0, bool liftsBacking = true, bool symbols = true)
    {
        var words = Words(text, start);
        var plan = new Dictionary<LyricWord, RunAccent>();
        if (symbols)
            foreach (var word in words)
                if (LyricWordIcons.Symbol(word.Text) is { } symbol) plan[word] = new RunAccent(symbol, null);
        return TextThread.Messages(line, words, Flat(words), wordTimed: true, liftsBacking, plan);
    }

    private static LyricLine Line(string text, double start) => CompositionTestLines.Line(Words(text, start));

    // ---- Model ------------------------------------------------------------------------------------------------------

    // Ported from TextMessagesLayoutTests.swift: testBracketedBackingVocalsBecomeRepliesOfTheirOwn
    [Fact]
    public void BracketedBackingVocalsBecomeRepliesOfTheirOwn()
    {
        var messages = Message("Are you coming home (coming home)", 1);
        Assert.Equal(2, messages.Count);
        Assert.False(messages[0].Backing);
        Assert.Equal(["Are", "you", "coming", "home"], messages[0].Words.Select(word => word.Text));
        Assert.True(messages[1].Backing);
        Assert.Equal(["coming", "home"], messages[1].Words.Select(word => word.Text));
        Assert.NotEqual(messages[0].Id, messages[1].Id);
    }

    // Ported from TextMessagesLayoutTests.swift: testWithBackingVocalsOffTheBracketsStayInTheBubble
    [Fact]
    public void WithBackingVocalsOffTheBracketsStayInTheBubble()
    {
        var messages = Message("Stay (stay)", 1, liftsBacking: false);
        Assert.Single(messages);
        Assert.Equal(["Stay", "(stay)"], messages[0].Words.Select(word => word.Text));
    }

    // Ported from TextMessagesLayoutTests.swift: testGluedTokensJoinIntoOneBubbleWordWithTheirReading
    [Fact]
    public void GluedTokensJoinIntoOneBubbleWordWithTheirReading()
    {
        var tokens = new[] { "夜", "空", "に", "消", "え", "た" }
            .Select((text, i) => new LyricWord(text, 1 + i * 0.2, 1.18 + i * 0.2)).ToList();
        bool[] glue = [false, true, true, false, true, true];
        var readings = new Dictionary<LyricWord, string> { [tokens[0]] = "yozora ni", [tokens[3]] = "kieta" };
        var messages = TextThread.Messages(3, tokens, glue, wordTimed: true, liftsBacking: true, readings: readings);
        Assert.Single(messages);
        Assert.Equal(["夜空に", "消えた"], messages[0].Words.Select(word => word.Text));
        Assert.Equal(["yozora ni", "kieta"], messages[0].Words.Select(word => word.Reading));
        Assert.Equal(1, messages[0].Words[0].Start);
        Assert.Equal(tokens[2].End, messages[0].Words[0].End, 9);
    }

    // Ported from TextMessagesLayoutTests.swift: testATranslationRidesWithTheLeadBubbleOnly
    [Fact]
    public void ATranslationRidesWithTheLeadBubbleOnly()
    {
        var words = Words("I love you (love you)", 1);
        var messages = TextThread.Messages(0, words, Flat(words), wordTimed: true, liftsBacking: true, translation: " Je t’aime ");
        Assert.Equal("Je t’aime", messages[0].Translation);
        Assert.Null(messages[^1].Translation);
    }

    // Ported from TextMessagesLayoutTests.swift: testOneReactionPerBubbleStrongestFirst
    [Fact]
    public void OneReactionPerBubbleStrongestFirst()
    {
        // "light" is a weak match before the strong "tonight": the moon, not the bulb.
        var porch = Message("leave the porch light on tonight", 1)[0];
        Assert.Equal("moon.fill", TextThread.Reaction(porch)?.Symbol);
        Assert.Equal("🌙", TextThread.Reaction(porch)?.Emoji);
        Assert.Equal(porch.Words[^1].Start, TextThread.Reaction(porch)?.Start);
        // Two strong matches: the first sung.
        var phone = Message("my phone at midnight", 1)[0];
        Assert.Equal("iphone", TextThread.Reaction(phone)?.Symbol);
        // Only a weak match: that one.
        Assert.Equal("lightbulb.fill", TextThread.Reaction(Message("in the light", 1)[0])?.Symbol);
        // None without a symbol, none with Word symbols off, none on a backing reply.
        Assert.Null(TextThread.Reaction(Message("on my way", 1)[0]));
        Assert.Null(TextThread.Reaction(Message("love", 1, symbols: false)[0]));
        var replies = Message("home (home)", 1);
        Assert.NotNull(TextThread.Reaction(replies[0]));
        Assert.Null(TextThread.Reaction(replies[1]));
    }

    // Ported from TextMessagesLayoutTests.swift: testEveryWordSymbolHasAColourEmoji
    [Fact]
    public void EveryWordSymbolHasAColourEmoji()
    {
        var symbols = LyricWordIcons.Strong.Values.Union(LyricWordIcons.Weak.Values)
            .Union(WordAccents.DefaultSymbols.Select(pair => pair.Value)).ToHashSet();
        var missing = symbols.Where(symbol => TextThread.Emoji(symbol) is null).Order(StringComparer.Ordinal).ToList();
        Assert.True(missing.Count == 0, "Word symbols with no reaction emoji: " + string.Join(", ", missing));
        Assert.Equal("🏠", TextThread.Emoji("house"));
        Assert.Equal("🏠", TextThread.Emoji("house.fill"));
        Assert.Null(TextThread.Emoji("custom.symbol.of.their.own"));
    }

    // ---- Typing and timing ------------------------------------------------------------------------------------------

    // Ported from TextMessagesLayoutTests.swift: testTypingBubbleFillsALongGapBeforeTheSinger
    [Fact]
    public void TypingBubbleFillsALongGapBeforeTheSinger()
    {
        var first = Message("hello there", 1);
        var late = Message("after the break", 8, line: 1);
        var soon = Message("right away", 9.2, line: 2);
        var messages = first.Concat(late).Concat(soon).ToList();
        var elements = TextThread.Elements(messages, typing: true, songStart: false);
        Assert.Equal(4, elements.Count);
        Assert.True(elements[1].IsTyping, "no typing bubble in the gap");
        Assert.Equal(first[0].End + TextThread.TypingDelay, elements[1].From, 9);
        Assert.Equal(TextThread.Appear(late[0]), elements[1].To, 9);
        // A short gap has none, and the Interludes setting off turns them off.
        Assert.DoesNotContain(elements.Skip(3), element => element.IsTyping);
        Assert.Equal(3, TextThread.Elements(messages, typing: false, songStart: false).Count);
    }

    // Ported from TextMessagesLayoutTests.swift: testBackingRepliesNeverGetATypingBubble
    [Fact]
    public void BackingRepliesNeverGetATypingBubble()
    {
        var lead = Message("we wait", 1);
        var reply = new ThreadMessage(1, 1, Message("ooh", 7)[0].Words, Backing: true, WordTimed: true);
        var elements = TextThread.Elements([.. lead, reply], typing: true, songStart: false);
        Assert.Equal([ThreadElement.Bubble(0), ThreadElement.Bubble(1)], elements);
    }

    // Ported from TextMessagesLayoutTests.swift: testTheSongsLeadInShowsTheTypingBubble
    [Fact]
    public void TheSongsLeadInShowsTheTypingBubble()
    {
        var messages = Message("first line", 12);
        Assert.Equal(ThreadElement.Typing(TextThread.TypingDelay, TextThread.Appear(messages[0])),
                     TextThread.Elements(messages, typing: true, songStart: true)[0]);
        Assert.Equal([ThreadElement.Bubble(0)], TextThread.Elements(messages, typing: true, songStart: false));
    }

    // Ported from TextMessagesLayoutTests.swift: testTheFrameClockKnowsWhenTheDotsAreUp
    [Fact]
    public void TheFrameClockKnowsWhenTheDotsAreUp()
    {
        var a = Line("one two", 1);
        var b = Line("three four", 8);
        LyricLine[] lines = [a, b];
        var end = a.Words.Max(word => word.End);
        Assert.False(TextThread.Typing(lines, end + 0.1));
        Assert.True(TextThread.Typing(lines, end + 1));
        Assert.True(TextThread.Typing(lines, 7.5));
        Assert.False(TextThread.Typing(lines, 9));
    }

    // Ported from TextMessagesLayoutTests.swift: testABubblePopsInWithASmallSpringAndSettles
    [Fact]
    public void ABubblePopsInWithASmallSpringAndSettles()
    {
        var messages = Message("hi", 2);
        var appear = TextThread.Appear(messages[0]);
        var bubble = ThreadElement.Bubble(0);
        Assert.False(TextThread.Pose(bubble, messages, appear - 0.01, reduceMotion: false).Shown);
        var peak = Enumerable.Range(0, 61).Select(i => TextThread.Pose(bubble, messages, appear + i * 0.01, false).Scale).Max();
        Assert.True(peak > 1.0);
        Assert.True(peak < 1.08);
        var settled = TextThread.Pose(bubble, messages, appear + 1.5, reduceMotion: false);
        Assert.Equal(1, settled.Scale, 0.001);
        Assert.Equal(1, settled.Room);
        Assert.Equal(1, settled.Opacity);
        // Reduce Motion: no spring, a fade.
        var still = TextThread.Pose(bubble, messages, appear + 0.05, reduceMotion: true);
        Assert.Equal(1, still.Scale);
        Assert.True(still.Opacity < 1);
    }

    // Ported from TextMessagesLayoutTests.swift: testTheThreadIsCentredOnTheSingersWidestBubble
    [Fact]
    public void TheThreadIsCentredOnTheSingersWidestBubble()
    {
        const double width = 1400, em = 34.56;
        var g = TextThread.Geometry(width, em);
        // The singer is on the received side: the column's left edge is centre − widest bubble / 2.
        Assert.Equal(0, TextThread.SingerSide);
        Assert.Equal(width / 2 - g.MaxBubble / 2, width / 2 + g.Offset - g.Column / 2, 3);
        // Room for replies on the right, and all of it on the stage.
        Assert.True(g.Column > g.MaxBubble);
        Assert.True(width / 2 + g.Offset + g.Column / 2 <= width);
        // Karaoke's large type: the replies keep clear of the stage's edge.
        var karaoke = TextThread.Geometry(1280, 0.068 * 720);
        Assert.True(640 + karaoke.Offset + karaoke.Column / 2 <= 1280 * 0.95 + 0.001);
        Assert.True(640 + karaoke.Offset - karaoke.Column / 2 >= 0);
        var small = TextThread.Geometry(640, 24.84);
        Assert.True(320 + small.Offset - small.Column / 2 >= 0);
        Assert.True(320 + small.Offset + small.Column / 2 <= 640);
    }

    // Ported from TextMessagesLayoutTests.swift: testAReactionPopsUpBigThenDropsIntoItsBadge
    [Fact]
    public void AReactionPopsUpBigThenDropsIntoItsBadge()
    {
        Assert.False(TextThread.Flight(-0.01).Shown);
        var start = TextThread.Flight(0);
        Assert.True(start.Shown);
        Assert.Equal(0, start.Scale, 9);
        var peak = Enumerable.Range(1, 40).Select(i => TextThread.Flight(i * 0.01)).MaxBy(flight => flight.Scale);
        Assert.True(peak.Scale > TextThread.FlightScale, "it overshoots its big size");
        Assert.Equal(0, peak.Travel);
        Assert.NotEqual(0, TextThread.Flight(0.1).Angle);
        var landed = TextThread.Flight(TextThread.ReactionLand);
        Assert.Equal(1, landed.Travel, 9);
        Assert.InRange(landed.Scale, 0.92, 1.08);
        Assert.False(TextThread.Flight(TextThread.FlightEnd).Shown);
        Assert.True(TextThread.ReactionLand < TextThread.FlightEnd);
    }

    // Ported from TextMessagesLayoutTests.swift: testTheReactionCarriesItsWordsActionForTheEmojisEntrance
    [Fact]
    public void TheReactionCarriesItsWordsActionForTheEmojisEntrance()
    {
        var words = Words("watch it burn", 1);
        var plan = new Dictionary<LyricWord, RunAccent> { [words[2]] = new("flame", WordAction.Flicker) };
        var message = TextThread.Messages(0, words, Flat(words), wordTimed: true, liftsBacking: true, plan)[0];
        Assert.Equal(new ThreadReaction("flame", words[2].Start, WordAction.Flicker), TextThread.Reaction(message));
        Assert.Equal("🔥", TextThread.Reaction(message)?.Emoji);
    }

    // Ported from TextMessagesLayoutTests.swift: testADockedThreadLinesUpAsAChatAppsConversation (its geometry; the
    // drawing half is in Lunalyr.Render.Compositions.Tests)
    [Fact]
    public void ADockedThreadLinesUpAsAChatAppsConversation()
    {
        Assert.Equal(30, TextThread.DockType, 9);
        const double width = 1400;
        var dock = TextThread.DockGeometry(width, TextThread.DockType);
        Assert.Equal((16 + 28 + 8) * 2, dock.Leading, 9);
        Assert.Equal(width - dock.Leading - 16 * 2, dock.Column, 9);
        Assert.Equal(width * 0.6, dock.MaxBubble, 9);
        // The size slider scales it all.
        Assert.Equal(dock.Leading * 2, TextThread.DockGeometry(width, 60).Leading, 9);
    }

    // Ported from TextMessagesLayoutTests.swift: testAWordGlidesInForAsLongAsItIsSung
    [Fact]
    public void AWordGlidesInForAsLongAsItIsSung()
    {
        static ThreadWord Thread(string text, double start, double end) => new(text, start, end, new LyricWord(text, start, end));
        var word = Thread("home", 2, 2.8);
        Assert.Equal(0, TextThread.Glide(word, 2));
        Assert.Equal(0.5, TextThread.Glide(word, 2.4), 9);
        Assert.Equal(1, TextThread.Glide(word, 2.8), 9);
        Assert.Equal(0.5, TextThread.Glide(Thread("a", 0, 0.05), 0.1), 9);
        Assert.Equal(0.5, TextThread.Glide(Thread("long", 0, 5), 0.8), 9);
        Assert.Equal(0, TextThread.GlidePose(0).Opacity);
        var last = TextThread.GlidePose(0.001);
        for (var step = 2; step <= 100; step++)
        {
            var pose = TextThread.GlidePose(step / 100.0);
            Assert.True(pose.Scale <= 1.0000001, "never overshoots");
            Assert.True(pose.Scale >= last.Scale);
            Assert.True(pose.Drop <= last.Drop);
            last = pose;
        }
        // Still moving near the end, settled only at it.
        Assert.True(TextThread.GlidePose(0.85).Drop > 0);
        Assert.Equal(0, TextThread.GlidePose(1).Drop, 9);
        Assert.Equal(1, TextThread.GlidePose(1).Scale, 9);
        Assert.Equal(1, TextThread.GlidePose(TextThread.GlideFade).Opacity, 9);
    }

    // Ported from TextMessagesLayoutTests.swift: testASongWithoutRepliesAlternatesByChunk
    [Fact]
    public void ASongWithoutRepliesAlternatesByChunk()
    {
        var rest = new LyricLine { Start = 9, End = 11, Text = "", Words = [], IsInstrumental = true };
        LyricLine[] song =
        [
            Line("first verse line", 0), Line("second verse line", 1.5),   // verse
            Line("this is the hook", 3), Line("sing it back", 4.5),        // chorus (repeated below)
            Line("a quieter verse", 6), Line("still the verse", 7.2),      // verse
            rest,
            Line("this is the hook", 12), Line("sing it back", 13.5),      // chorus, after a rest
        ];
        Assert.Equal([2, 3, 7, 8], TextThread.AlternatingSides(song, liftsBacking: true).Order());
        // A gap long enough for the typing bubble starts a chunk too.
        LyricLine[] gapped = [Line("one line here", 0), Line("another line", 1.5), Line("after a long wait", 8)];
        Assert.Equal([2], TextThread.AlternatingSides(gapped, liftsBacking: true).Order());
        // Backing vocals reply instead.
        LyricLine[] backed = [Line("are you coming home (coming home)", 0), Line("this is the hook", 8)];
        Assert.Empty(TextThread.AlternatingSides(backed, liftsBacking: true));
        Assert.Equal([1], TextThread.AlternatingSides(backed, liftsBacking: false).Order());
    }

    // Ported from TextMessagesLayoutTests.swift: testSentChunksAndCreditsSitOnTheSentSide
    [Fact]
    public void SentChunksAndCreditsSitOnTheSentSide()
    {
        var lead = Message("this is the hook", 1)[0];
        Assert.Equal(TextThread.SingerSide, TextThread.Side(lead));
        lead = lead with { Sent = true };
        Assert.Equal(1 - TextThread.SingerSide, TextThread.Side(lead));
        Assert.False(lead.Backing, "full size, with its reaction");
        var cue = new CreditCue(0, "Written by Juniper Hale", 0.5, 9, EstimatedWords.Distribute("Written by Juniper Hale", 0.7, 2));
        var credit = TextThread.Credits([cue]);
        Assert.Single(credit);
        Assert.True(credit[0].Backing);
        Assert.Equal(["Written", "by", "Juniper", "Hale"], credit[0].Words.Select(word => word.Text));
        Assert.Equal(1 - TextThread.SingerSide, TextThread.Side(credit[0]));
        Assert.True(credit[0].Line >= TextThread.CreditLines);
    }

    // Ported from TextMessagesLayoutTests.swift: testWordsWrapIntoRowsWithinTheBubble
    [Fact]
    public void WordsWrapIntoRowsWithinTheBubble()
    {
        static List<int[]> Rows(double[] widths, double maxWidth, double spacing) =>
            [.. TextThread.Rows(widths, maxWidth, spacing).Select(row => row.ToArray())];
        Assert.Equal([[0, 1, 2]], Rows([40, 40, 40], 200, 10));
        Assert.Equal([[0, 1], [2]], Rows([80, 80, 80], 200, 10));
        // A word wider than the bubble keeps a row of its own.
        Assert.Equal([[0], [1]], Rows([300, 20], 200, 10));
        // A row that fits exactly still fits when summed a hair over.
        double[] widths = [62, 65, 131, 99, 127];
        var exact = widths.Sum() + 4 * 10.206;
        Assert.Single(TextThread.Rows(widths, exact - 0.0001, 10.206));
    }

    // ---- Settings ---------------------------------------------------------------------------------------------------

    // Ported from TextMessagesLayoutTests.swift: testTheLayoutIsListedAndRevealsWordsAsSung (the layout's list, the
    // rotation and Match the style; the settings half is in Lunalyr.Shell.Tests)
    [Fact]
    public void TheLayoutIsListedAndRevealsWordsAsSung()
    {
        Assert.Equal("Text messages", CompositionKind.TextMessages.Title());
        Assert.Equal("textMessages", CompositionKind.TextMessages.Id());
        Assert.Contains("textMessages", LayoutRotation.Order);
        // In the rotation's list, but left out of a mix until the user adds it.
        var rotation = new LayoutRotation();
        Assert.Equal(0, rotation.Count("textMessages"));
        Assert.DoesNotContain("textMessages", rotation.Sequence(LayoutRotation.Order.ToList()));
        rotation.SetCounts(new Dictionary<string, int> { ["textMessages"] = 2 });
        Assert.Equal(2, rotation.Count("textMessages"));
        // The other layouts keep their one song each.
        Assert.Equal(1, rotation.Count("hinge"));
        Assert.Equal(WordArrival.Lift, WordArrival.Automatic.Resolved(CompositionKind.TextMessages));
    }

    // Ported from TextMessagesLayoutTests.swift: testTypeFitsASmallStage
    [Fact]
    public void TypeFitsASmallStage()
    {
        Assert.Equal(64 * TextThread.TypeShare, TextThread.TypeSize(64, 1400, 520));
        // The floating lyrics' small window: narrower type, so a bubble holds words.
        var small = TextThread.TypeSize(60, 350, 180);
        Assert.True(small <= 350 / 18.0);
        Assert.True(small <= 180 / 7.0);
    }

    // Ported from TextMessagesLayoutTests.swift: testTheThreadIsSetInTheChatFaceNotTheLyricFont (its corners; the face
    // is Segoe UI Variable Text, the system's, in place of SF)
    [Fact]
    public void TheThreadIsSetInTheChatFaceNotTheLyricFont()
    {
        Assert.Equal("Segoe UI Variable Text", TextThread.ChatFace);
        // Round corners, short of a pill (a one-row bubble is about 2 ems tall).
        Assert.True(TextThread.CornerEms < 0.8);
        Assert.True(TextThread.TightEms < TextThread.CornerEms);
        // Tight on the singer's side where the bubble stacks on another of theirs; the other side stays round.
        var corners = TextThread.Corners(0, 30, sameAbove: true, sameBelow: 1);
        Assert.Equal(30 * TextThread.TightEms, corners.TopLeading, 9);
        Assert.Equal(30 * TextThread.TightEms, corners.BottomLeading, 9);
        Assert.Equal(30 * TextThread.CornerEms, corners.TopTrailing, 9);
        var reply = TextThread.Corners(1, 30, sameAbove: false, sameBelow: 0);
        Assert.Equal(30 * TextThread.CornerEms, reply.TopTrailing, 9);
    }

    // ---- Karaoke ----------------------------------------------------------------------------------------------------

    /// <summary>The Mac's <c>karaokeLine</c>: words evenly across the line, the line ending 0.3 s after its singing.</summary>
    private static LyricLine KaraokeLine(string text, double start, double end)
    {
        var tokens = text.Split(' ');
        var step = (end - start) / tokens.Length;
        var words = tokens.Select((token, i) => new LyricWord(token, start + i * step, start + (i + 1) * step - 0.02)).ToList();
        return new LyricLine { Start = start, End = end + 0.3, Text = text, Words = words, WordTimed = true };
    }

    /// <summary>Two lines, a break, a verse with backing vocals.</summary>
    private static List<LyricLine> KaraokeSong =>
    [
        KaraokeLine("City lights are calling", 4, 6.6), KaraokeLine("Every window burning gold", 7, 9.6),
        new LyricLine { Start = 9.9, End = 15, Text = "", Words = [], IsInstrumental = true },
        KaraokeLine("Hold me close (so close) tonight", 15, 18),
    ];

    /// <summary>
    /// The Mac's KaraokeSchedule (Test Build 191) for <see cref="KaraokeSong"/>, as entries: each line comes in well
    /// before its singing, and the verse after the break counts in from 3 s before it. Windows'
    /// KaraokeSchedule is still Test Build 178's, so these are built by hand (to re-point at the schedule once WP1 ports it).
    /// </summary>
    private static List<ThreadKaraokeEntry> KaraokeEntries =>
    [
        new(0, 1, 1, 6.6), new(1, 5.5, null, 9.6), new(3, 12, 12, 18),
    ];

    // Ported from TextMessagesLayoutTests.swift: testKaraokeBubblesArriveWholeAheadOfTheirSinging
    [Fact]
    public void KaraokeBubblesArriveWholeAheadOfTheirSinging()
    {
        var song = KaraokeSong;
        var entries = KaraokeEntries;
        // While the first line is sung the second has arrived: the line ahead, to read.
        var during = TextThread.Karaoke(song, null, entries, 6.0, keep: 10);
        Assert.True(during.SongStart);
        var leads = during.Messages.Where(message => !message.Backing).ToList();
        Assert.Equal([0, 1, 3], leads.Select(message => message.Line));
        Assert.Equal(entries[1].Appear, leads[1].Arrive);
        Assert.True(leads[1].Arrive < 6.0);
        Assert.All(leads, message => Assert.True(message.Whole));
        // Backing vocals reply, without a countdown; the verse after the break counts in.
        var later = TextThread.Karaoke(song, null, entries, 16, keep: 10);
        var reply = later.Messages.First(message => message.Backing);
        Assert.Equal(["so", "close"], reply.Words.Select(word => word.Text));
        Assert.Null(reply.Countdown);
        var verse = later.Messages.First(message => message.Line == 3 && !message.Backing);
        Assert.Equal(entries[2].Countdown, verse.Countdown);
        Assert.NotNull(verse.Countdown);
    }

    // Ported from TextMessagesLayoutTests.swift: testKaraokeCountsThreeTwoOneIntoAVerse
    [Fact]
    public void KaraokeCountsThreeTwoOneIntoAVerse()
    {
        var verse = TextThread.Karaoke(KaraokeSong, null, KaraokeEntries, 14, keep: 10).Messages
            .First(message => message.Line == 3 && !message.Backing);
        var from = Assert.IsType<double>(verse.Countdown);
        Assert.Null(TextThread.Count(verse, from - 0.1));
        Assert.Equal(3, TextThread.Count(verse, 12.5));
        Assert.Equal(2, TextThread.Count(verse, 13.5));
        Assert.Equal(1, TextThread.Count(verse, 14.5));
        Assert.Null(TextThread.Count(verse, 15.0));
    }

    // Ported from TextMessagesLayoutTests.swift: testKaraokeTypingDotsFillTheBreak (the schedule's frame clock,
    // `moves(at:look:)`, is WP1's Karaoke schedule and is not ported here)
    [Fact]
    public void KaraokeTypingDotsFillTheBreak()
    {
        Assert.False(TextThread.Typing(KaraokeEntries, 8));
        Assert.True(TextThread.Typing(KaraokeEntries, 11));
    }

    /// <summary>Lines a keep of one leaves out are dropped, and the thread no longer starts with the song.</summary>
    [Fact]
    public void KaraokeKeepsOnlyTheNewestLines()
    {
        var thread = TextThread.Karaoke(KaraokeSong, null, KaraokeEntries, 16, keep: 1);
        Assert.False(thread.SongStart);
        Assert.Equal([1, 3, 3], thread.Messages.Select(message => message.Line));
        var none = TextThread.Karaoke(KaraokeSong, null, KaraokeEntries, 0.5, keep: 10);
        Assert.Equal([0], none.Messages.Select(message => message.Line));
        Assert.True(none.SongStart);
    }
}
