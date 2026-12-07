// The Mac's KaraokeScreenTitleTests.swift, its title cases (23fe510). Its settings cases are in Lunalyr.Shell.Tests'
// KaraokeOptionsTests; its display cases belong to Karaoke's full screen.

using Lunalyr.Core.Compositions;

namespace Lunalyr.Core.Tests.Compositions;

public sealed class KaraokeTitleTests
{
    // Ported from KaraokeScreenTitleTests.swift: testTheCardLeavesBeforeTheFirstLineComesIn
    [Fact]
    public void TheCardLeavesBeforeTheFirstLineComesIn()
    {
        var end = KaraokeTitle.CardEnd(9.5, KaraokeTitleMode.IntroThenCorner)!.Value;
        Assert.Equal(9.0, end, 9);
        Assert.Equal(1, KaraokeTitle.Card(3, end), 9);
        Assert.Equal(0, KaraokeTitle.Card(9.0, end), 9);
        Assert.Equal(0, KaraokeTitle.Corner(2, end, KaraokeTitleMode.IntroThenCorner), 9);
        Assert.Equal(1, KaraokeTitle.Corner(10, end, KaraokeTitleMode.IntroThenCorner), 9);
    }

    // Ported from KaraokeScreenTitleTests.swift: testASongThatSingsAtOnceHasOnlyTheCorner
    [Fact]
    public void ASongThatSingsAtOnceHasOnlyTheCorner()
    {
        Assert.Null(KaraokeTitle.CardEnd(1.5, KaraokeTitleMode.IntroThenCorner));
        Assert.Equal(1, KaraokeTitle.Corner(0.6, null, KaraokeTitleMode.IntroThenCorner), 9);
    }

    // Ported from KaraokeScreenTitleTests.swift: testEachTitleModeShowsWhatItSays
    [Fact]
    public void EachTitleModeShowsWhatItSays()
    {
        Assert.Null(KaraokeTitle.CardEnd(12, KaraokeTitleMode.CornerOnly));
        Assert.Null(KaraokeTitle.CardEnd(12, KaraokeTitleMode.Off));
        Assert.Equal(0, KaraokeTitle.Corner(20, 11.5, KaraokeTitleMode.IntroOnly));
        Assert.Equal(0, KaraokeTitle.Corner(20, null, KaraokeTitleMode.Off));
        Assert.Equal(KaraokeTitle.UntimedCard, KaraokeTitle.CardEnd(null, KaraokeTitleMode.IntroOnly));
    }

    // Ported from KaraokeScreenTitleTests.swift: testTheTitleMovesOnlyWhileItFades
    [Fact]
    public void TheTitleMovesOnlyWhileItFades()
    {
        Assert.True(KaraokeTitle.Moves(0.2, 9.5, KaraokeTitleMode.IntroThenCorner));
        Assert.False(KaraokeTitle.Moves(4, 9.5, KaraokeTitleMode.IntroThenCorner));
        Assert.True(KaraokeTitle.Moves(8.8, 9.5, KaraokeTitleMode.IntroThenCorner));
        Assert.False(KaraokeTitle.Moves(30, 9.5, KaraokeTitleMode.IntroThenCorner));
        Assert.False(KaraokeTitle.Moves(30, 9.5, KaraokeTitleMode.Off));
    }

    // Windows only: the frame clock's next move (it rests between the title's fades).
    [Fact]
    public void TheNextMoveIsWhereTheNextFadeStarts()
    {
        Assert.Equal(0.2, KaraokeTitle.NextMove(0.2, 9.5, KaraokeTitleMode.IntroThenCorner));
        Assert.Equal(8.45, KaraokeTitle.NextMove(4, 9.5, KaraokeTitleMode.IntroThenCorner), 9);
        Assert.Equal(double.PositiveInfinity, KaraokeTitle.NextMove(30, 9.5, KaraokeTitleMode.IntroThenCorner));
    }
}
