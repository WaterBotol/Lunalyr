using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Tests.Compositions;

/// <summary>An action word still moving as its line leaves settles with it (the Mac's 43363d7).</summary>
public class ActionSettleTests
{
    // Ported from ActionSettleTests.swift: testAnActionRunsFullyUntilTheLineLeavesThenSettles
    [Fact]
    public void An_action_runs_fully_until_the_line_leaves_then_settles()
    {
        Assert.Equal(1, WordActionMotion.Settling(5, double.PositiveInfinity));
        Assert.Equal(1, WordActionMotion.Settling(9.9, 10));
        var midway = WordActionMotion.Settling(10 + WordActionMotion.Settle / 2, 10);
        Assert.True(midway > 0);
        Assert.True(midway < 1);
        Assert.Equal(0, WordActionMotion.Settling(10 + WordActionMotion.Settle, 10));
    }
}
