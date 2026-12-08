// Text messages' picture cards (MessageCard, MessageCardShow, MessageCardPictures): the Mac's MessageCardTests. Every
// line here is invented. Its photographs test is ported in Lunalyr.Render.Compositions.Tests (it reads them with WIC).

using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Tests.Compositions;

public class MessageCardTests
{
    private static string? Name(string text) => MessageCard.KindOf(text)?.Name;

    // Ported from MessageCardTests.swift: testLinesThatPictureSomething
    [Fact]
    public void LinesThatPictureSomething()
    {
        (string Text, string Kind)[] expected =
        [
            ("the moon came up for you", "moon"), ("お月様が見ていた", "moon"), ("달빛 아래 우리 둘", "moon"),
            ("it rained on all our letters", "rain"), ("駅に雨が降る", "rain"), ("빗속의 우산 하나", "rain"),
            ("first snow on the old town", "snow"), ("雪の朝", "snow"),
            ("you and me and the fire", "fire"), ("焚き火の前で", "fire"),
            ("carry me out to the sea", "sea"), ("海へ行く道", "sea"),
            ("we drove until the radio slept", "drive"), ("lost on the highway", "drive"), ("I'll drive", "drive"),
            ("I’m on the next plane home", "flight"), ("空港のベンチ", "flight"),
            ("I can hear your heartbeat", "heart"), ("my heart is beating in the hall", "heart"), ("鼓動を数えて", "heart"),
            ("spent my money on a map", "money"), ("お金なら少し", "money"),
            ("nobody sang on my birthday", "birthday"), ("誕生日の歌", "birthday"),
            ("call me when the lights go down", "call"), ("don't call me", "call"), ("電話を待つ", "call"),
            ("wake me up at seven", "time"), ("3 in the morning again", "time"), ("half past nine", "time"), ("5時の鐘", "time"),
            ("Friday never felt so far away", "day"), ("日曜の庭", "day"),
        ];
        foreach (var (text, kind) in expected) Assert.True(Name(text) == kind, $"{text}: {Name(text)}");
    }

    // Ported from MessageCardTests.swift: testLinesThatDoNot
    [Fact]
    public void LinesThatDoNot()
    {
        foreach (var text in new[] { "I love you tonight", "you drive me crazy", "it drives me wild", "you can call me crazy", "call me yours",
                                     "cease fire", "open fire", "花火が上がる", "we could fly", "so cold", "burn it down", "all the time", "one of these days",
                                     "ring ring", "what a plain old song", "season of rest", "raincoat weather", "two of us", "at one with you",
                                     "no one am I", "3時間だけ", "上海で会おう", "moonshine", "monkey business", "Romeo stood there", "Georgia in my head", "nice and easy" })
            Assert.True(Name(text) is null, text);
    }

    // Ported from MessageCardTests.swift: testPlaces
    // Windows keeps no place's coordinates or SF Symbol (it shows no place cards), so those checks are left out; a line
    // naming a place is still read as the Mac reads it.
    [Fact]
    public void Places()
    {
        static string? Landmark(string text) =>
            MessageCard.KindOf(text) is { Subject: MessageCardSubject.Place, Place: { } place } ? place.Landmark : null;
        Assert.Equal("Praça do Comércio, Lisbon", Landmark("Meet me by the water in Lisbon"));
        Assert.Equal("Tokyo Tower", Landmark("東京の空"));
        Assert.Equal("Tokyo Tower", Landmark("東京都の朝")); // not Kyoto
        Assert.Equal("Shibuya Crossing, Tokyo", Landmark("lost in Shibuya, Tokyo"));
        Assert.Equal("Griffith Observatory, Los Angeles", Landmark("back in L.A. again"));
        Assert.Null(Landmark("la la la"));
        foreach (var place in MessagePlace.All)
        {
            Assert.NotEmpty(place.Names);
            Assert.True(Landmark(place.Names[0]) is not null, place.Names[0]);
        }
        Assert.Equal(MessagePlace.All.Count, MessagePlace.All.Select(place => place.Landmark).Distinct().Count());
    }

    // Ported from MessageCardTests.swift: testClockTimes
    [Fact]
    public void ClockTimes()
    {
        static int? Time(string text) => MessageCard.Time(new MessageCard.Line(text));
        Assert.Equal(185, Time("3:05 and wide awake"));
        Assert.Equal(180, Time("3am"));
        Assert.Equal(240, Time("4 a.m. again"));
        Assert.Equal(120, Time("two o'clock"));
        Assert.Equal(615, Time("quarter past ten"));
        Assert.Equal(45, Time("quarter to one")); // 12:45
        Assert.Equal(0, Time("twelve o'clock"));
        Assert.Equal(0, Time("meet at midnight"));
        Assert.Equal(450, Time("7時半"));
        Assert.Equal(600, Time("十時"));
        Assert.Null(Time("seven summers"));
        Assert.Equal(MessageCardKind.Clock(420, alarm: true), MessageCard.KindOf("wake me up at seven"));
        Assert.Equal("12:30", new MessageCard(MessageCardKind.Clock(30, alarm: false)).Caption.Text);
        Assert.Equal(MessageCardKind.Weekday(6), MessageCard.KindOf("Sundays with you"));
        Assert.Equal("Sunday", new MessageCard(MessageCardKind.Weekday(6)).Caption.Text);
    }

    private static List<(int Row, string Text, int Section)> Song(Dictionary<int, string> texts, int count, Func<int, int>? chunk = null) =>
        [.. Enumerable.Range(0, count).Select(row => (row, texts.GetValueOrDefault(row) ?? $"plain line {row}", chunk?.Invoke(row) ?? 0))];

    // Ported from MessageCardTests.swift: testCardsAreSpacedOut
    // Its two places (Paris, then London) are the moon and the rain here, and its line sung before follows the snow:
    // a line about a place makes no card on Windows (TheViewsFromAboveStayPlainBubbles).
    [Fact]
    public void CardsAreSpacedOut()
    {
        // Within one section: 16 lines apart.
        Assert.Equal([0, 16], MessageCard.Cards(Song(new() { [0] = "the moon", [8] = "the rain", [16] = "the snow" }, 20)).Keys.Order());
        // A new section: 6.
        Assert.Equal([0, 7], MessageCard.Cards(Song(new() { [0] = "the moon", [5] = "the rain", [7] = "the snow" }, 20, row => row / 4)).Keys.Order());
        // The same thing: 30; another thing: no such wait.
        Assert.Equal([0, 31], MessageCard.Cards(Song(new() { [0] = "the moon", [20] = "a moon", [31] = "my moon" }, 40)).Keys.Order());
        Assert.Equal([0, 17], MessageCard.Cards(Song(new() { [0] = "the moon", [17] = "the rain" }, 20)).Keys.Order());
        // A line sung before is a plain bubble, even when its first time had no card.
        Assert.Equal([0], MessageCard.Cards(Song(new() { [0] = "the snow", [3] = "the rain, again", [20] = "The rain again" }, 30)).Keys.Order());
    }

    // Windows' own (the owner's "Drop the aerials"): a line about a place, the sea, a drive or a flight stays a plain
    // bubble, and keeps no other card away.
    [Fact]
    public void TheViewsFromAboveStayPlainBubbles()
    {
        var lines = Song(new() { [0] = "in Paris", [1] = "carry me out to the sea", [2] = "lost on the highway", [3] = "on the next plane home",
                                 [4] = "the moon" }, 10);
        Assert.Equal([4], MessageCard.Cards(lines).Keys);
        Assert.All(new[] { "in Paris", "carry me out to the sea", "lost on the highway", "on the next plane home" },
                   text => Assert.True(MessageCard.KindOf(text)!.Value.IsAerial, text));
        Assert.All(new[] { "the moon", "the rain", "3am", "call me later", "Friday", "my heartbeat", "money", "snow", "the fire", "birthday" },
                   text => Assert.False(MessageCard.KindOf(text)!.Value.IsAerial, text));
    }

    // Ported from MessageCardTests.swift: testThePictureSlowsToAStop
    [Fact]
    public void ThePictureSlowsToAStop()
    {
        Assert.Equal(0, MessageCard.Clock(-1, still: false));
        Assert.Equal(2, MessageCard.Clock(2, still: false));
        var end = MessageCard.Clock(MessageCard.Span, still: false);
        Assert.Equal(end, MessageCard.Clock(MessageCard.Span + 60, still: false));
        Assert.Equal(end, MessageCard.Clock(MessageCard.Span - 0.01, still: false), 0.001); // no jump at the end
        var last = 0.0;
        for (var step = 1; step <= 100; step++)
        {
            var now = MessageCard.Clock(step * 0.1, still: false);
            Assert.True(now >= last);
            Assert.True(now - last <= 0.1001);
            last = now;
        }
        Assert.Equal(MessageCard.Clock(0, still: true), MessageCard.Clock(9, still: true)); // Reduce Motion: still
    }

    // Ported from MessageCardTests.swift: testALateOrMissingPictureLeavesAPlainBubble
    // Its sea and flight cards (views from Apple Maps) are the moon and snow photographs here, read by a fake.
    [Fact]
    public void ALateOrMissingPictureLeavesAPlainBubble()
    {
        var asked = 0;
        var online = false;
        var art = new CoverArt(4, 2, new byte[4 * 2 * 4]);
        var pictures = new MessageCardPictures(_ => { asked++; return online ? art : null; }, run: work => work(), now: () => 0);
        var cards = new Dictionary<int, MessageCard> { [2] = new(MessageCardKind.Moon), [9] = new(MessageCardKind.Rain) };
        double Starts(int row) => row * 10.0;
        var show = new MessageCardShow();
        Assert.Empty(show.Shown(cards, Starts, 5, pictures));
        Assert.Equal(1, asked);
        // Not here as the line comes: a plain bubble, and it stays one.
        Assert.Empty(show.Shown(cards, Starts, 19.5, pictures));
        Assert.Equal(1, asked); // not read again at once
        pictures.Keep(art, "CardMoon");
        Assert.Empty(show.Shown(cards, Starts, 21, pictures)); // never turns into a card while it shows
        // Back before it: decided again. A drawn card needs no picture.
        Assert.Empty(show.Shown(cards, Starts, 10, pictures));
        Assert.Equal([64], show.Shown(cards, Starts, 21, pictures).Keys.Order());
        Assert.Equal([64, 288], show.Shown(cards, Starts, 91, pictures).Keys.Order());
        online = true;
        pictures.Prepare([new MessageCard(MessageCardKind.Snow)]);
        Assert.True(pictures.Ready(new MessageCard(MessageCardKind.Snow)));
        for (var n = 0; n < MessageCardPictures.Kept + 3; n++)
        {
            Assert.NotNull(pictures.Image("CardSnow")); // one being drawn stays
            pictures.Keep(art, $"Other{n}");
        }
        Assert.False(pictures.Ready(new MessageCard(MessageCardKind.Moon))); // only the newest are kept
    }

    // Ported from MessageCardTests.swift: testBackingWordsNeverMakeACard
    [Fact]
    public void BackingWordsNeverMakeACard()
    {
        static LyricWord Word(string text, double at) => new(text, at, at + 0.4);
        var line = new LyricLine
        {
            Start = 0, End = 4, Text = "stay a while (in the rain)", WordTimed = true,
            Words = [Word("stay", 0), Word("a", 0.5), Word("while", 1), Word("(in", 1.5), Word("the", 2), Word("rain)", 2.5)],
        };
        Assert.Empty(MessageCard.Cards(MessageCard.Leads([line], lifts: true, new Dictionary<int, int>())));
        Assert.Single(MessageCard.Cards(MessageCard.Leads([line], lifts: false, new Dictionary<int, int>())));
    }

    // Ported from MessageCardTests.swift: testTheNewestCardStaysSharp
    [Fact]
    public void TheNewestCardStaysSharp()
    {
        double height = 600, em = 38;
        ThreadTopEdge plain = ThreadTopEdge.Free(em, height), card = ThreadTopEdge.Free(em, height, card: 1);
        Assert.True(card.Zone < plain.Zone);
        Assert.True(height - card.Zone >= em * MessageCard.SharpEms - 0.01);
        Assert.Equal(plain, ThreadTopEdge.Free(em, height, card: 0));
    }
}
