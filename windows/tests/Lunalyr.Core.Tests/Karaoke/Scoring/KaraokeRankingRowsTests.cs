// Karaoke Controls' Top Scores list, as rows (U7): the best five of the last 30 days, tonight's tagged.

using System.Globalization;
using Lunalyr.Core.Karaoke.Scoring;

namespace Lunalyr.Core.Tests.Karaoke.Scoring;

public sealed class KaraokeRankingRowsTests
{
    // Ported from KaraokeControlsTests.swift: testRankingRowsMarkTonightAndDateTheRest
    [Fact]
    public void RankingRowsMarkTonightAndDateTheRest()
    {
        var now = DateTimeOffset.FromUnixTimeSeconds(1_795_900_000); // Sat 28 Nov 2026, 9 pm in London
        var tonight = now.AddHours(-3);
        KaraokeRankingEntry Entry(int score, string title, string[] singers, double daysAgo, double hoursAgo = 0) =>
            new(Guid.NewGuid(), score, title, "Lunar Tides", singers, now.AddSeconds(-daysAgo * 86_400 - hoursAgo * 3600));
        var older = Entry(98, "Neon Harbour", ["Alto"], daysAgo: 7);
        var duet = Entry(96, "City Lights", ["Lead", "Alto"], daysAgo: 0, hoursAgo: 1);
        var gone = Entry(100, "Too Old", ["Bass"], daysAgo: 31);
        var earlier = Entry(94, "Paper Moon Radio", ["Lead", "Alto"], daysAgo: 0, hoursAgo: 2);
        var london = TimeZoneInfo.FindSystemTimeZoneById("GMT Standard Time");
        var rows = KaraokeRankingRow.Rows([earlier, older, gone, duet, .. Enumerable.Range(0, 4).Select(i => Entry(50 + i, $"Filler {i}", ["Bass"], daysAgo: 20))],
                                          now, tonight, duet.Id, culture: CultureInfo.GetCultureInfo("en-GB"), timeZone: london);
        Assert.Equal(5, rows.Count); // the top five
        Assert.Equal([1, 2, 3, 4, 5], rows.Select(r => r.Rank));
        Assert.Equal([98, 96, 94, 53, 52], rows.Select(r => r.Score)); // past 30 days left out
        Assert.Equal("Alto · Sat 21 Nov", rows[0].Detail);
        Assert.False(rows[0].Tonight);
        Assert.Equal("Lead & Alto", rows[1].Detail);
        Assert.True(rows[1].Tonight);
        Assert.True(rows[1].IsNew);
        Assert.True(rows[2].Tonight);
        Assert.False(rows[2].IsNew);
        Assert.Equal("Bass · Sun 8 Nov", rows[3].Detail);
        // Before Karaoke is turned on, nothing is tonight.
        Assert.All(KaraokeRankingRow.Rows([duet], now, null, null), row => Assert.False(row.Tonight));
        Assert.Empty(KaraokeRankingRow.Rows([], now, tonight, null));
    }

    // Ported from KaraokeControlsTests.swift: testTonightStartsWhenKaraokeTurnsOn
    [Fact]
    public void TonightStartsWhenKaraokeTurnsOn()
    {
        var now = DateTimeOffset.FromUnixTimeSeconds(1_800_000_000);
        var ranking = new KaraokeRanking(now: () => now);
        Assert.Null(ranking.TonightSince);
        var before = ranking.Add(80, "Before", "", ["Lead"]);
        now = now.AddSeconds(60);
        ranking.StartTonight();
        now = now.AddSeconds(60);
        var after = ranking.Add(70, "After", "", ["Lead"]);
        Assert.False(KaraokeRanking.IsTonight(before, ranking.TonightSince));
        Assert.True(KaraokeRanking.IsTonight(after, ranking.TonightSince));
    }
}
