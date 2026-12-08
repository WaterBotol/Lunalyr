// Text messages (TextThread): the thread's model, its timing, motion and geometry. The Mac's TextMessagesLayoutTests'
// model tests; its drawing tests are ported in Lunalyr.Render.Compositions.Tests.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Core.Motion;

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

    // Ported from TextMessagesLayoutTests.swift: testATranslationRepliesFromAcrossItsLine
    // Owner, 3 Dec: "for translations of other languages, make it reply to the original on the other side instead of
    // being under it".
    [Fact]
    public void ATranslationRepliesFromAcrossItsLine()
    {
        var words = Words("I love you (love you)", 1);
        List<ThreadMessage> Build(string? translation, List<LyricWord>? those = null)
        {
            var line = those ?? words;
            return TextThread.Messages(0, line, Flat(line), wordTimed: true, liftsBacking: true, translation: translation);
        }
        var messages = Build(" Je t’aime ");
        Assert.Equal([null, "Je t’aime", null], messages.Select(message => message.Translation)); // after its line, before a later backing reply
        var reply = messages[1];
        Assert.Equal(3, messages.Select(message => message.Id).Distinct().Count());
        Assert.Equal(1 + TextThread.TranslationDelay, TextThread.Appear(reply), 9);
        Assert.Equal("I love you", reply.Quote); // the line it answers over it, without the backing vocals
        var japanese = TextThread.Messages(0, [new LyricWord("窓を", 1, 2), new LyricWord("開けて", 2, 3), new LyricWord("baby", 3, 4)],
                                           [false, false, false], wordTimed: true, liftsBacking: true, translation: "Open it");
        Assert.Equal("窓を開けて baby", japanese[^1].Quote);
        Assert.Null(TextThread.Reaction(reply));
        Assert.Equal(40 * TextThread.TranslationShare, TextThread.Size(reply, 40)); // small beside the line
        Assert.True(TextThread.TranslationShare < 0.65);
        // A backing reply already there comes first.
        Assert.Equal([0, 1, TextThread.TranslationPart], Build("Je t’aime", Words("(ooh) I love you", 1)).Select(message => message.Part));
        // None for nothing, for a line said again, or for a line of backing vocals.
        Assert.Equal(2, Build("  ").Count);
        Assert.Equal(2, Build("I love you, love you!").Count);
        Assert.Single(Build("Oh", Words("(ooh)", 1)));
        // Across from its line, whoever sings it.
        LyricLine[] song = [SongLine("dejé la puerta abierta", 0), SongLine("ya te escucho desde el mar", 2, LyricPart.Duet),
                            SongLine("después de tanto esperar", 12)];
        var sides = TextThread.Sides(song);
        int[][] expected = [[0, 1], [1, 0], [1, 0]];
        for (var row = 0; row < song.Length; row++)
        {
            var line = song[row];
            var placed = TextThread.Messages(row, line.Words, Flat(line.Words), wordTimed: true, liftsBacking: true,
                                             translation: "said in English").Select(sides.Placed);
            Assert.Equal(expected[row], placed.Select(TextThread.Side));
        }
        // It neither makes a typing bubble nor puts one off.
        var late = Message("after the break", 8, line: 1);
        Assert.Equal([ThreadElement.Bubble(0), ThreadElement.Bubble(1), ThreadElement.Bubble(2),
                      ThreadElement.Typing(words[^1].End + TextThread.TypingDelay, 8 - 0.04), ThreadElement.Bubble(3)],
                     TextThread.Elements([.. Build("Je t’aime"), .. late], typing: true, songStart: false));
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

    // Ported from TextMessagesLayoutTests.swift: testABubbleGlidesInWithoutABounceAndSettles
    // Owner, 3 Dec: "i dont like how they come in n out". It opens or flies in and glides to a stop: no bounce, no step
    // from frame to frame, all but landed as its first word is sung, and exactly itself after that.
    [Fact]
    public void ABubbleGlidesInWithoutABounceAndSettles()
    {
        var messages = Message("hi", 2);
        foreach (var flies in new[] { false, true })
        {
            var opens = TextThread.Opens(messages[0], flies);
            var sections = new ThreadSections { Leaves = [null], Flies = flies ? new HashSet<int> { 0 } : new HashSet<int>() };
            ThreadPose Pose(double time, bool still = false) => TextThread.Pose(ThreadElement.Bubble(0), messages, time, still, sections);
            Assert.False(Pose(opens - 0.01).Shown);
            Assert.Equal(0, Pose(opens).Opacity);
            Assert.Equal(0, Pose(opens).Room);
            var last = Pose(opens);
            for (var step = 1; step <= 120; step++)
            {
                var next = Pose(opens + step / 120.0);
                Assert.True(next.Width >= last.Width);
                Assert.True(next.Width <= 1);
                Assert.True(next.Height <= 1);
                Assert.True(next.Room >= last.Room);
                Assert.True(Math.Abs(next.DropEms - last.DropEms) <= 0.45);
                last = next;
            }
            Assert.Equal(new ThreadPose(), Pose(opens + 0.6));
            // The first word is sung in a bubble that is there to read.
            var sung = Pose(2);
            Assert.True(sung.Width > (flies ? 0.97 : 0.9));
            Assert.True(Math.Abs(sung.Tilt) < 1.7);
            Assert.True(Math.Abs(sung.Out) < 0.1);
            Assert.True(sung.DropEms < 0.1);
            Assert.Equal(1, sung.Opacity);
            // Reduce Motion: a fade.
            var still = Pose(opens + 0.05, still: true);
            Assert.Equal([1.0, 1, 0, 0, 0, 0, 0], [still.Width, still.Height, still.Tilt, still.Out, still.Drop, still.DropEms, still.Blur]);
            Assert.True(still.Opacity < 1);
        }
    }

    /// <summary>The Mac test's <c>at(_:_:line:chunk:)</c>: a bubble in <paramref name="chunk"/>.</summary>
    private static List<ThreadMessage> At(string text, double start, int line, int chunk, bool symbols = true) =>
        [.. Message(text, start, line, symbols: symbols).Select(message => message with { Chunk = chunk })];

    // Ported from TextMessagesLayoutTests.swift: testASectionLeavesTogetherOnceItIsSung
    // At a new verse or chorus the old one's bubbles leave together, once they are sung, and the first new one flies in.
    [Fact]
    public void ASectionLeavesTogetherOnceItIsSung()
    {
        List<ThreadMessage> verse = [.. At("one two three", 1, 0, 0), .. At("four five six", 2, 1, 0)];
        List<ThreadMessage> chorus = [.. At("seven eight", 4, 2, 1), .. At("nine ten", 5, 3, 1)];
        List<ThreadMessage> messages = [.. verse, .. chorus];
        var sections = TextThread.Sections(messages, songStart: true);
        Assert.Equal([0, 2], sections.Flies.Order());
        var leave = sections.Leave(0)!.Value;
        Assert.Equal(TextThread.Appear(chorus[0]) - TextThread.LeaveLead, leave, 9);
        Assert.Equal([leave, leave, null, null], sections.Leaves);
        // Sung up to (or past) the chorus: not before its last word.
        var tight = TextThread.Sections([.. At("one two three", 3.2, 0, 0), .. chorus]);
        Assert.Equal(3.2 + 0.855 + 0.04, tight.Leave(0)!.Value, 9);
        Assert.Equal([1], tight.Flies); // a thread picked up mid-song starts as it is
        // Up, fading, and gone; from nothing, without a step.
        ThreadPose Pose(double time, bool still = false) => TextThread.Pose(ThreadElement.Bubble(1), messages, time, still, sections);
        Assert.Equal(new ThreadPose(), Pose(leave));
        Assert.True(Pose(leave + 1 / 60.0).Lift < 0.01);
        Assert.True(Pose(leave + TextThread.LeaveSpan * 0.8).Lift > 0.3);
        Assert.True(Pose(leave + TextThread.LeaveSpan * 0.98).Opacity < 0.02);
        Assert.False(Pose(leave + TextThread.LeaveSpan + 0.001).Shown);
        Assert.Equal(0, Pose(leave + 0.2, still: true).Lift);
        // A credit goes with the bubbles it came among, whatever its chunk, and is spelled out first.
        var cue = new CreditCue(0, "Written by Juniper Hale", 2.5, 5, EstimatedWords.Distribute("Written by Juniper Hale", 2.5, 4.2));
        var credited = TextThread.Sections([.. verse, .. TextThread.Credits([cue]), .. chorus]);
        Assert.Equal(leave, credited.Leave(0));
        Assert.True(credited.Leave(2)!.Value > 4.2);
        Assert.Null(credited.Leave(3));
    }

    // Ported from TextMessagesLayoutTests.swift: testTheDotsHandTheirRoomToTheirBubble
    // The dots give up their room exactly as their bubble takes it, so the thread above doesn't hop between them.
    [Fact]
    public void TheDotsHandTheirRoomToTheirBubble()
    {
        List<ThreadMessage> messages = [.. Message("hello there", 1), .. At("after the break", 8, 1, 1)];
        foreach (var sections in new[] { ThreadSections.None, TextThread.Sections(messages) })
        {
            var elements = TextThread.Elements(messages, typing: true, songStart: false);
            Assert.Equal(3, elements.Count);
            foreach (var still in new[] { false, true })
            {
                for (var step = 0; step <= 90; step++)
                {
                    var time = 7.4 + step / 90.0;
                    var rooms = elements.Skip(1).Sum(element => TextThread.Pose(element, messages, time, still, sections).Room);
                    Assert.Equal(1, rooms, 9);
                }
            }
        }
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

    // Windows' own, for the Text messages half of the Mac's 9f86259 (its tests are the rolling stages'): a bubble's run of
    // a script written without spaces previews as one word does, with its own motion; on its own it is a phrase.
    [Fact]
    public void ARunOfUnspacedWordsPreviewsInItsBubble()
    {
        var phrase = new LyricWord("夕焼けの帰り道", 12, 13);
        var word = new ThreadWord(phrase.Text, phrase.Start, phrase.End, phrase);
        var options = new WordRevealOptions();
        Assert.Equal(0, WordPresentation.Make(phrase, 1, 1, 11.95, options, eligibleSince: 10).Opacity);
        Assert.Equal(0.25, TextThread.Presentation(word, 1, 1, 11.95, options, 10).Opacity, tolerance: 0.01);
        Assert.Equal(0, TextThread.Presentation(word, 1, 1, 11.3, options, 10).Opacity, 6);
        var last = TextThread.Presentation(word, 1, 1, 11.4, options, 10).Opacity;
        for (var time = 11.4; time <= 13; time += 1 / 120.0)
        {
            var now = TextThread.Presentation(word, 1, time < 12 ? 1 : null, time, options, 10).Opacity;
            Assert.True(now > last - 0.01, $"no dip at {time}");
            Assert.True(now - last < 0.12, $"no step at {time}");
            last = now;
        }
        // Its own motion, not its stand-in's.
        Assert.Equal(WordPresentation.Make(phrase, 1, null, 12.4, options).Progress,
                     TextThread.Presentation(word, 1, null, 12.4, options, 10).Progress);
        // A word of a spaced script is as it was.
        var english = new LyricWord("home", 12, 13);
        Assert.Equal(WordPresentation.Make(english, 1, 1, 11.95, options, eligibleSince: 10),
                     TextThread.Presentation(new ThreadWord("home", 12, 13, english), 1, 1, 11.95, options, 10));
    }

    /// <summary>The Mac's <c>songLine(_:_:part:)</c>.</summary>
    private static LyricLine SongLine(string text, double start, LyricPart? part = null) => Line(text, start) with { Part = part };

    /// <summary>The Mac's <c>LyricCreditCues.Cue</c> for "Written by Juniper Hale" at <paramref name="at"/>.</summary>
    private static CreditCue Cue(int id, double at) =>
        new(id, "Written by Juniper Hale", at, at + 2, EstimatedWords.Distribute("Written by Juniper Hale", at, at + 1.5));

    // Ported from TextMessagesLayoutTests.swift: testTheMainVoiceAlternatesByChunkAlways
    [Fact]
    public void TheMainVoiceAlternatesByChunkAlways()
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
        // Verse, chorus, verse, then the chorus again after the break.
        Assert.Equal([2, 3, 7, 8], TextThread.Sides(song).MainSent.Order());
        Assert.Equal(new Dictionary<int, int> { [0] = 0, [1] = 0, [2] = 1, [3] = 1, [4] = 2, [5] = 2, [7] = 3, [8] = 3 },
                     TextThread.Sides(song).Chunks);
        // A gap long enough for the typing bubble starts a chunk too.
        LyricLine[] gapped = [Line("one line here", 0), Line("another line", 1.5), Line("after a long wait", 8)];
        Assert.Equal([2], TextThread.Sides(gapped).MainSent.Order());
        // Backing vocals no longer hold the singer on one side.
        LyricLine[] backed = [Line("are you coming home (coming home)", 0), Line("still out on the road", 1.5),
                              Line("after a long wait (wait)", 8)];
        Assert.Equal([2], TextThread.Sides(backed).MainSent.Order());
        // One repeated line inside a verse (or a new one inside a chorus) stays with its chunk rather than flipping on its
        // own: the verse holds through its lone hook; the chorus holds through its one new line.
        LyricLine[] lone =
        [
            Line("walking down the street", 0), Line("this is the hook", 1.5), Line("a verse goes on", 3),
            Line("and on it goes", 4.5), Line("this is the hook", 6), Line("this is the hook", 7.5),
            Line("one new line here", 9), Line("this is the hook", 10.5),
        ];
        Assert.Equal([4, 5, 6, 7], TextThread.Sides(lone).MainSent.Order());
    }

    // Ported from TextMessagesLayoutTests.swift: testBackingCreditsAndDuetSitAcrossFromTheMainVoice
    [Fact]
    public void BackingCreditsAndDuetSitAcrossFromTheMainVoice()
    {
        LyricLine[] song =
        [
            SongLine("are you coming home (coming home)", 0),
            SongLine("I hear you from the bay", 1.5, LyricPart.Duet),
            SongLine("both of us together", 3, LyricPart.Both),
            SongLine("after a long wait (wait)", 8),
            SongLine("I am on my way", 9.5, LyricPart.Duet),
        ];
        var sides = TextThread.Sides(song);
        // The duet's parts don't start a chunk.
        Assert.Equal([3, 4], sides.MainSent.Order());
        List<ThreadMessage> Messages(int row) =>
        [
            .. TextThread.Messages(row, song[row].Words, Flat(song[row].Words), wordTimed: true, liftsBacking: true)
                .Select(message => message with { Sent = sides.Sent(message) }),
        ];
        // First chunk: main received, its backing reply and the duet sent; both sing on the main side.
        Assert.Equal([0, 1], Messages(0).Select(TextThread.Side));
        Assert.Equal([1], Messages(1).Select(TextThread.Side));
        Assert.Equal([0], Messages(2).Select(TextThread.Side));
        // Second chunk: everything flips.
        Assert.Equal([1, 0], Messages(3).Select(TextThread.Side));
        Assert.Equal([0], Messages(4).Select(TextThread.Side));
        Assert.True(Messages(3)[1].Backing, "a reply on the left is still a backing bubble");
        // A credit goes across from whoever is singing when it comes.
        var credits = TextThread.Credits([Cue(0, 0.5), Cue(1, 8.6)]).Select(message => message with { Sent = sides.Sent(message) }).ToList();
        Assert.Equal([1, 0], credits.Select(TextThread.Side));
        Assert.All(credits, credit => Assert.True(credit.Backing));
        Assert.Equal(["Written", "by", "Juniper", "Hale"], credits[0].Words.Select(word => word.Text));
        Assert.True(credits[0].Line >= TextThread.CreditLines);
        // On their own (a preview), the lead is received and replies sent.
        var alone = Message("are you coming home (coming home)", 1);
        Assert.Equal([0, 1], alone.Select(TextThread.Side));
        Assert.Equal(1, TextThread.Side(TextThread.Credits([Cue(0, 0.5)])[0]));
    }

    // Ported from TextMessagesLayoutTests.swift: testBackingRepliesAcrossFromTheirOwnLineAtFullSize
    [Fact]
    public void BackingRepliesAcrossFromTheirOwnLineAtFullSize()
    {
        LyricLine[] song =
        [
            SongLine("hear my thoughts in every note (yeah yeah come on)", 0, LyricPart.Duet),
            SongLine("(uh huh)", 2.6, LyricPart.Duet),
            SongLine("make me your radio (turn it up)", 3.4),
            SongLine("(turn it up)", 5.6),
        ];
        var sides = TextThread.Sides(song);
        // A line of backing vocals answers the line before it.
        Assert.Equal(new Dictionary<int, int> { [0] = 0, [1] = 0, [2] = 2, [3] = 2 }, sides.Leads);
        List<int> Placed(int row) =>
        [
            .. TextThread.Messages(row, song[row].Words, Flat(song[row].Words), wordTimed: true, liftsBacking: true)
                .Select(message => TextThread.Side(sides.Placed(message))),
        ];
        // The second singer's line on the right, its backing vocals on the left.
        Assert.Equal([1, 0], Placed(0));
        Assert.Equal([0], Placed(1)); // a line of backing vocals: across from the line it follows
        // The main voice on the left, its backing vocals on the right.
        Assert.Equal([0, 1], Placed(2));
        Assert.Equal([1], Placed(3));
        // Full size, like the line; a credit stays small.
        const double em = 40;
        var backing = TextThread.Messages(2, song[2].Words, Flat(song[2].Words), wordTimed: true, liftsBacking: true)[1];
        Assert.True(backing.Backing);
        Assert.Equal(em, TextThread.Size(backing, em));
        var credit = TextThread.Credits([new CreditCue(0, "Written by Juniper Hale", 0, 2, EstimatedWords.Distribute("Written by Juniper Hale", 0, 1.5))])[0];
        Assert.Equal(em * TextThread.BackingShare, TextThread.Size(credit, em));
    }

    // Ported from TextMessagesLayoutTests.swift: testReactionsDontRepeatBackToBack
    [Fact]
    public void ReactionsDontRepeatBackToBack()
    {
        var thread = new List<ThreadMessage>();
        for (var i = 0; i < 8; i++) thread.AddRange(Message("send the call out, send the call out", i * 3, line: i));
        Assert.NotNull(TextThread.Reaction(thread[1])); // each would wear the phone on its own
        var reactions = TextThread.Reactions(thread);
        Assert.Equal([thread[0].Id], reactions.Keys); // only the first of the run
        Assert.Equal("☎️", reactions[thread[0].Id].Emoji);
        // Different lines with the same emoji: once in a run of a few.
        string[] texts = ["I call your name", "you call me back", "we call it off", "the call is lost",
                          "nothing much here", "the night goes on", "a quiet street", "another long road", "call me again"];
        var mixed = texts.SelectMany((text, i) => Message(text, i * 3, line: i)).ToList();
        var worn = TextThread.Reactions(mixed);
        Assert.True(worn.ContainsKey(mixed[0].Id));
        Assert.False(worn.ContainsKey(mixed[1].Id));
        Assert.False(worn.ContainsKey(mixed[2].Id));
        Assert.False(worn.ContainsKey(mixed[3].Id));
        Assert.Equal("☎️", worn[mixed[8].Id].Emoji); // four bubbles without it, and it can come back
        // A bubble with another symbol wears that one instead of a repeat.
        var two = Message("I call your name", 0, line: 0).Concat(Message("call me under the moon", 3, line: 1)).ToList();
        Assert.Equal("🌙", TextThread.Reactions(two)[two[1].Id].Emoji);
        // The same line after a verse in between wears it again.
        var back = Message("send the call out", 0, line: 0)
            .Concat(texts[4..8].SelectMany((text, i) => Message(text, (i + 1) * 3, line: i + 1)))
            .Concat(Message("send the call out", 15, line: 5)).ToList();
        Assert.True(TextThread.Reactions(back).ContainsKey(back[^1].Id));
        // A chorus coming back after a short verse wears it again: the look-back starts afresh with each chunk.
        ThreadMessage Chunked(string text, int line, int chunk) => Message(text, line * 3, line: line)[0] with { Chunk = chunk };
        ThreadMessage[] returning =
        [
            Chunked("send the call out", 0, 0), Chunked("send the call out", 1, 0),
            Chunked("nothing much here", 2, 1), Chunked("the night goes on", 3, 1),
            Chunked("send the call out", 4, 2), Chunked("send the call out", 5, 2),
        ];
        var again = TextThread.Reactions(returning);
        // Once per chorus, and the verse's moon.
        Assert.Equal([0, 3, 4], returning.Where(message => again.ContainsKey(message.Id)).Select(message => message.Line));
        // A bubble's reaction doesn't change as the lines before it leave the thread, as long as ReactionRun lead bubbles
        // come before it.
        var all = TextThread.Reactions(mixed);
        var tail = TextThread.Reactions(mixed.Skip(4));
        foreach (var message in mixed.Skip(4 + TextThread.ReactionRun))
            Assert.Equal(all.GetValueOrDefault(message.Id), tail.GetValueOrDefault(message.Id));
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
