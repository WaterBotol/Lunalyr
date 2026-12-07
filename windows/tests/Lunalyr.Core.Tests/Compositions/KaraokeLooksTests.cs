// The Mac's KaraokeLooksTests.swift (Test Builds 180–191: cf423e4, 9787454, 96abb8e, 2f93017), ported case for case where
// they test the schedule, the focus and roll, the countdown and the backing words. The drawing cases are in
// Lunalyr.Render.Compositions.Tests' KaraokeLooksRenderTests.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Tests.Compositions;

public sealed class KaraokeLooksTests
{
    /// <summary>The Mac's <c>line(_:_:_:tokens:)</c>: its words share the line's time evenly, each 0.02 s short of the next.</summary>
    internal static LyricLine Line(string text, double start, double end, string[]? tokens = null)
    {
        tokens ??= text.Split(' ');
        var step = (end - start) / tokens.Length;
        return new LyricLine
        {
            Start = start, End = end + 0.3, Text = text, WordTimed = true,
            Words = [.. tokens.Select((token, index) => new LyricWord(token, start + index * step, start + (index + 1) * step - 0.02))],
        };
    }

    /// <summary>Four English lines, a 5 s break, two Japanese lines with romaji.</summary>
    internal static LyricLine[] Song =>
    [
        Line("City lights are calling", 4, 6.6), Line("Every window burning gold", 7, 9.6),
        Line("I can hear the train", 10, 12.6), Line("Running through the night", 13, 15.6),
        new() { Start = 15.9, End = 21, Text = "", IsInstrumental = true },
        Line("夜空に光る星", 21, 23.6, ["夜空", "に", "光る", "星"]),
        Line("君の名前", 24, 26.6, ["君", "の", "名前"]),
    ];

    private static readonly KaraokeLook[] AllLooks = [KaraokeLook.Stage, KaraokeLook.Neon, KaraokeLook.Band, KaraokeLook.Scroll];

    // ---- Schedule extras ----

    // Ported from KaraokeLooksTests.swift: testEachLineKnowsWhenItsVerseComesInAndHasGone
    [Fact]
    public void EachLineKnowsWhenItsVerseComesInAndHasGone()
    {
        var entries = KaraokeSchedule.Build(Song).Lines;
        for (var k = 0; k < 4; k++)
        {
            Assert.Equal(entries[0].Appear, entries[k].VerseAppear, 9);
            Assert.Equal(entries[3].End + KaraokeSchedule.Linger, entries[k].VerseLeave, 9);
        }
        for (var k = 4; k < 6; k++)
        {
            Assert.Equal(21 - KaraokeSchedule.VerseLead, entries[k].VerseAppear, 9);
            Assert.Equal(entries[5].End + KaraokeSchedule.Linger, entries[k].VerseLeave, 9);
        }
    }

    // Ported from KaraokeLooksTests.swift: testTheExtrasLeaveStagesTimesAlone
    [Fact]
    public void TheExtrasLeaveStagesTimesAlone()
    {
        var entries = KaraokeSchedule.Build(Song).Lines;
        Assert.Equal([0, 1, 0, 1, 0, 1], entries.Select(e => e.StageRow));
        Assert.Equal(8.1, entries[2].Appear, 9);
        Assert.Equal(entries[3].End + KaraokeSchedule.Linger, entries[3].Leave, 9);
    }

    // Ported from KaraokeLooksTests.swift: testTheFocusMovesOnJustBeforeEachLineOnceTheOneBeforeIsSung
    [Fact]
    public void TheFocusMovesOnJustBeforeEachLineOnceTheOneBeforeIsSung()
    {
        var schedule = KaraokeSchedule.Build(Song);
        var entries = schedule.Lines;
        Assert.Null(KaraokeSchedule.Build([]).Focus(3));
        Assert.Equal(0, schedule.Focus(0)); // the first line is in focus before it is sung
        // Line one is sung by 6.58; line two takes over 0.35 s before 7.
        Assert.Equal(6.65, KaraokeSchedule.TakesFocus(entries[1], entries[0]), 9);
        Assert.Equal(0, schedule.Focus(6.6));
        Assert.Equal(1, schedule.Focus(6.7));
        // Through the break the last line keeps it; verse two's first line takes it as its verse comes in, in place.
        Assert.Equal(3, schedule.Focus(18.0));
        Assert.True(KaraokeSchedule.ArrivesInPlace(entries[4], entries[3]));
        Assert.Equal(18.5, KaraokeSchedule.TakesFocus(entries[4], entries[3]), 9);
        Assert.Equal(4, schedule.Focus(18.6));
    }

    // Ported from KaraokeLooksTests.swift: testAFastLineWaitsForTheOneBeforeToBeSung
    [Fact]
    public void AFastLineWaitsForTheOneBeforeToBeSung()
    {
        // Line one is sung by 1.78: line two takes over then, not at 1.65.
        var fast = KaraokeSchedule.Build([Line("a b", 1, 1.8), Line("c d", 2.0, 3.0)]);
        Assert.Equal(1.78, KaraokeSchedule.TakesFocus(fast.Lines[1], fast.Lines[0]), 9);
        // Sung right up to it: line two still takes over 0.05 s before it starts.
        var tight = KaraokeSchedule.Build([Line("a b", 1, 2.0), Line("c d", 2.0, 3.0)]);
        Assert.Equal(1.95, KaraokeSchedule.TakesFocus(tight.Lines[1], tight.Lines[0]), 9);
    }

    // Ported from KaraokeLooksTests.swift: testTheRollRunsOverItsDurationAndAVersesFirstLineArrivesInPlace
    [Fact]
    public void TheRollRunsOverItsDurationAndAVersesFirstLineArrivesInPlace()
    {
        var schedule = KaraokeSchedule.Build(Song);
        double band = KaraokeSchedule.RollDuration(KaraokeLook.Band), scroll = KaraokeSchedule.RollDuration(KaraokeLook.Scroll);
        Assert.Equal(0.38, band);
        Assert.Equal(0.45, scroll);
        Assert.Equal(0, schedule.Roll(1, 6.65, band), 9);
        Assert.Equal(0.5, schedule.Roll(1, 6.65 + band / 2, band), 9);
        Assert.Equal(1, schedule.Roll(1, 6.65 + band, band), 9);
        Assert.Equal(1, schedule.Roll(0, 1, band)); // the song's first line
        Assert.Equal(1, schedule.Roll(4, 18.5, band)); // after the break
    }

    // Ported from KaraokeLooksTests.swift: testAVerseFadesInAndOut
    [Fact]
    public void AVerseFadesInAndOut()
    {
        var entry = KaraokeSchedule.Build(Song).Lines[0];
        Assert.Equal(0, KaraokeSchedule.VersePresence(entry, entry.VerseAppear - 0.01));
        Assert.Equal(1, KaraokeSchedule.VersePresence(entry, 8));
        Assert.Equal(0, KaraokeSchedule.VersePresence(entry, entry.VerseLeave + KaraokeSchedule.VerseFadeOut));
    }

    // ---- Pace ----

    // Ported from KaraokeLooksTests.swift: testRollsCountAsMovement. Text messages is not drawn in this build (its layout
    // is another package's), so its typing dots through the break are not asserted; it moves as Stage.
    [Fact]
    public void RollsCountAsMovement()
    {
        var schedule = KaraokeSchedule.Build(Song);
        // Between line one's wipe and line two's: Stage is still, Band and Scroll roll.
        Assert.False(schedule.IsActive(6.7));
        Assert.False(schedule.Moves(6.7, KaraokeLook.Stage));
        Assert.False(schedule.Moves(6.7, KaraokeLook.Neon));
        Assert.True(schedule.Moves(6.7, KaraokeLook.Band));
        Assert.True(schedule.Moves(6.7, KaraokeLook.Scroll));
        // A verse fading out after its linger.
        Assert.True(schedule.Moves(schedule.Lines[3].VerseLeave + 0.2, KaraokeLook.Band));
        // Scroll's last word still rising just after the wipe ends; Band is still.
        Assert.True(schedule.Moves(schedule.Lines[3].End + 0.15, KaraokeLook.Scroll));
        Assert.False(schedule.Moves(schedule.Lines[3].End + 0.15, KaraokeLook.Band));
        foreach (var look in AllLooks)
        {
            Assert.False(schedule.Moves(17.5, look), $"{look} in the break");
            Assert.True(schedule.Moves(5, look), $"{look} wiping");
            Assert.True(schedule.Moves(19.5, look), $"{look} counting in");
        }
        for (var time = 0.0; time <= 28; time += 0.05)
        {
            Assert.Equal(schedule.IsActive(time), schedule.Moves(time, KaraokeLook.Stage));
            Assert.Equal(schedule.IsActive(time), schedule.Moves(time, KaraokeLook.Neon));
        }
    }

    // Ported from KaraokeLooksTests.swift: testReduceMotionCrossFadesTheRoll
    [Fact]
    public void ReduceMotionCrossFadesTheRoll()
    {
        var schedule = KaraokeSchedule.Build(Song);
        var still = KaraokeLooks.Arrangements(schedule, 1, KaraokeLook.Band, 6.65 + 0.19, reduceMotion: true);
        Assert.Equal(2, still.Count);
        Assert.Equal([0, 1], still.Select(a => a.Focus));
        Assert.Equal([1.0, 1.0], still.Select(a => a.Roll)); // nothing moves: both at rest
        Assert.Equal(1, still[0].Weight + still[1].Weight, 9);
        Assert.Equal(0.5, still[1].Weight, 9);
        var moving = KaraokeLooks.Arrangements(schedule, 1, KaraokeLook.Band, 6.65 + 0.19, reduceMotion: false);
        Assert.Single(moving);
        Assert.Equal(0.5, moving[0].Roll, 9);
        // After the roll, one arrangement either way.
        Assert.Single(KaraokeLooks.Arrangements(schedule, 1, KaraokeLook.Scroll, 8, reduceMotion: true));
    }

    // Ported from KaraokeLooksTests.swift: testEachLookSetsItsOwnTypeSize (the Mac's scale 1 is the shipped lyric size, 1.5)
    [Fact]
    public void EachLookSetsItsOwnTypeSize()
    {
        Assert.Equal(KaraokeLayout.TypeSize(1080, 1.5), KaraokeLayout.TypeSize(KaraokeLook.Stage, 1080, 1.5));
        Assert.Equal(92, KaraokeLayout.TypeSize(KaraokeLook.Neon, 1080, 1.5));
        Assert.Equal(76, KaraokeLayout.TypeSize(KaraokeLook.Band, 1080, 1.5));
        Assert.Equal(81, KaraokeLayout.TypeSize(KaraokeLook.Scroll, 1080, 1.5));
    }

    // ---- Countdown ----

    // Ported from KaraokeLooksTests.swift: testTheCountdownShowsThreeTwoOneIntoAVerse
    [Fact]
    public void TheCountdownShowsThreeTwoOneIntoAVerse()
    {
        var schedule = KaraokeSchedule.Build(Song);
        Assert.Null(KaraokeCountdown.Count(schedule, 0, 0.9)); // more than three seconds out
        var three = KaraokeCountdown.Count(schedule, 0, 1.0)!.Value;
        Assert.Equal(3, three.Number);
        Assert.Equal(1.18, three.Scale, 9); // it pops in
        Assert.Equal(1, KaraokeCountdown.Count(schedule, 0, 1.5)!.Value.Scale, 9); // and settles
        Assert.Equal(2, KaraokeCountdown.Count(schedule, 0, 2.5)?.Number);
        Assert.Equal(1, KaraokeCountdown.Count(schedule, 0, 3.5)?.Number);
        Assert.Equal(1, KaraokeCountdown.Count(schedule, 0, 3.5)?.Opacity);
        // After the line starts, the 1 fades over 0.15 s.
        var fading = KaraokeCountdown.Count(schedule, 0, 4.07)!.Value;
        Assert.Equal(1, fading.Number);
        Assert.InRange(fading.Opacity, 1e-6, 1 - 1e-6);
        Assert.Null(KaraokeCountdown.Count(schedule, 0, 4.2));
        Assert.Null(KaraokeCountdown.Count(schedule, 1, 6.5)); // only a verse's first line counts in
        Assert.Equal(3, KaraokeCountdown.Count(schedule, 4, 18.2)?.Number); // after the break
    }

    // Ported from KaraokeLooksTests.swift: testWithLessRoomTheCountStartsFromTheLargestNumberThatFits
    [Fact]
    public void WithLessRoomTheCountStartsFromTheLargestNumberThatFits()
    {
        // The song starts singing at 2.6 s: no room for the 3.
        var schedule = KaraokeSchedule.Build([Line("a b", 2.6, 4)]);
        Assert.NotNull(schedule.Lines[0].Countdown);
        Assert.Null(KaraokeCountdown.Count(schedule, 0, 0.0));
        Assert.Equal(2, KaraokeCountdown.Count(schedule, 0, 0.7)?.Number);
        Assert.Equal(1, KaraokeCountdown.Count(schedule, 0, 1.7)?.Number);
    }

    // Ported from KaraokeLooksTests.swift: testTheCountdownSecondsCountAsMovement
    [Fact]
    public void TheCountdownSecondsCountAsMovement()
    {
        var schedule = KaraokeSchedule.Build(Song);
        foreach (var look in AllLooks)
        foreach (var time in new[] { 18.1, 18.9, 19.5, 20.5, 21.1 })
            Assert.True(schedule.Moves(time, look), $"{look} at {time}");
    }

    // ---- Backing vocals ----

    // Ported from KaraokeLooksTests.swift: testBackingWordsAreLiftedOutOfTheLead
    [Fact]
    public void BackingWordsAreLiftedOutOfTheLead()
    {
        var lifted = KaraokeBacking.Lift(Line("City lights are calling (calling) out my name", 4, 6.6))!;
        Assert.Equal("City lights are calling out my name", lifted.Lead.Text);
        Assert.Equal(["City", "lights", "are", "calling", "out", "my", "name"], lifted.Lead.Words.Select(w => w.Text));
        Assert.Single(lifted.Groups);
        Assert.Equal("calling", lifted.Groups[0].Text);
        Assert.Equal(3, lifted.Groups[0].Anchor); // under the lead word it follows
        Assert.Null(KaraokeBacking.Lift(Line("no backing here", 1, 2)));
        // A line-timed line has no word times to lift them by.
        Assert.Null(KaraokeBacking.Lift(new LyricLine { Start = 1, End = 3, Text = "line timed (oh)" }));
    }

    // Ported from KaraokeLooksTests.swift: testEachRunIsAnchoredToTheWordBeforeItOrTheFirst
    [Fact]
    public void EachRunIsAnchoredToTheWordBeforeItOrTheFirst()
    {
        var first = KaraokeBacking.Lift(Line("(oh) hold me", 1, 3))!;
        Assert.Equal([0], first.Groups.Select(g => g.Anchor));
        Assert.Equal("hold me", first.Lead.Text);
        Assert.Equal(first.Lead.Words[0].Start, first.Lead.Start, 9); // the lead starts with its words
        var two = KaraokeBacking.Lift(Line("run (oh, oh) through the night (yeah)", 1, 4))!;
        Assert.Equal(["oh, oh", "yeah"], two.Groups.Select(g => g.Text));
        Assert.Equal([0, 3], two.Groups.Select(g => g.Anchor));
        var wide = KaraokeBacking.Lift(Line("君の（名前）", 1, 3, ["君", "の", "（名前）"]))!;
        Assert.Equal(["名前"], wide.Groups.Select(g => g.Text));
        Assert.Equal([1], wide.Groups.Select(g => g.Anchor));
        Assert.Equal("君の", wide.Lead.Text);
    }

    // Ported from KaraokeLooksTests.swift: testALineOfOnlyBackingWordsHasAnEmptyLead
    [Fact]
    public void ALineOfOnlyBackingWordsHasAnEmptyLead()
    {
        var only = KaraokeBacking.Lift(Line("(ooh ooh)", 5, 6))!;
        Assert.Empty(only.Lead.Words);
        Assert.Equal(["ooh ooh"], only.Groups.Select(g => g.Text));
        var schedule = KaraokeSchedule.Build([Line("sing it", 1, 2), Line("(ooh ooh)", 2.5, 3.5)]);
        var entry = schedule.Lines[1];
        Assert.Equal(2.5, entry.Start, 9);
        Assert.Equal(only.Groups[0].End - 5 + 2.5, entry.End, 6); // its singing is the backing's
    }

    // Ported from KaraokeLooksTests.swift: testTheLeadIsTimedByItsOwnWordsAndLingersAfterItsBacking
    [Fact]
    public void TheLeadIsTimedByItsOwnWordsAndLingersAfterItsBacking()
    {
        // The lead is sung 1-3, its backing 3.5-4.5 (overlapping nothing).
        var hold = Line("hold me", 1, 3);
        var held = hold with { Text = "hold me (oh oh)", Words = [.. hold.Words, new("(oh", 3.5, 4.0), new("oh)", 4.0, 4.5)] };
        var entry = KaraokeSchedule.Build([held]).Lines[0];
        Assert.Equal(held.Words[1].End, entry.End, 9); // the lead's wipe ends with its words
        Assert.Equal(4.5, entry.SungUntil, 9);
        Assert.Equal(4.5 + KaraokeSchedule.Linger, entry.Leave, 9);
        var schedule = KaraokeSchedule.Build([held]);
        foreach (var look in AllLooks) Assert.True(schedule.Moves(4.1, look), $"{look}: the backing's wipe");
        // Backing sung over the lead keeps its own times.
        var plain = Line("hold me", 1, 3);
        var over = plain with { Text = "hold (hold) me", Words = [plain.Words[0], new("(hold)", 1.1, 1.8), plain.Words[1]] };
        var overlap = KaraokeBacking.Lift(over)!;
        Assert.Equal(1.1, overlap.Groups[0].Start, 9);
        Assert.Equal(["hold", "me"], overlap.Lead.Words.Select(w => w.Text));
        Assert.Equal(over.Words[2].End, KaraokeSchedule.Build([over]).Lines[0].End, 9);
    }

    // Windows only: a saved Text messages look draws Stage until its layout is in this build, and the tray offers the rest.
    [Fact]
    public void TextMessagesDrawsStageUntilItsLayoutIsHere()
    {
        Assert.Equal(KaraokeLook.Stage, KaraokeLooks.Drawn(KaraokeLook.TextMessages));
        Assert.Equal(KaraokeLook.Scroll, KaraokeLooks.Drawn(KaraokeLook.Scroll));
        Assert.DoesNotContain(KaraokeLook.TextMessages, KaraokeLooks.Offered);
    }
}
