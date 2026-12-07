// Which display the karaoke screen covers, ported from the Mac's KaraokeScreenTitleTests.swift (23fe510, f60eaea): the
// three display tests. The title and settings tests of that file are U1's (WP1).

using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests;

public sealed class KaraokeScreenTests
{
    private static readonly KaraokeDisplay Laptop = new("MAC", "Built-in Display");
    private static readonly KaraokeDisplay Tv = new("TV", "LG TV");

    [Fact]
    public void ItCoversTheDisplayItWasTurnedOnFrom()
    {
        // Ported from KaraokeScreenTitleTests.swift: testItCoversTheDisplayItWasTurnedOnFrom
        Assert.Equal("MAC", KaraokeScreen.AutomaticChoice("MAC", false, [Laptop, Tv]));
        Assert.Equal("TV", KaraokeScreen.AutomaticChoice("TV", false, [Laptop, Tv]));
        Assert.Null(KaraokeScreen.AutomaticChoice("TV", true, [Laptop, Tv]));
        Assert.Null(KaraokeScreen.AutomaticChoice("TV", false, [Laptop]));
        Assert.Null(KaraokeScreen.AutomaticChoice(null, false, [Laptop, Tv]));
    }

    [Fact]
    public void TheChosenDisplayIsRaisedOnlyWhileKaraokeIsOnAndItIsConnected()
    {
        // Ported from KaraokeScreenTitleTests.swift: testTheChosenDisplayIsRaisedOnlyWhileKaraokeIsOnAndItIsConnected
        Assert.Equal("TV", KaraokeScreen.Raised(true, "TV", [Laptop, Tv]));
        Assert.Null(KaraokeScreen.Raised(false, "TV", [Laptop, Tv]));
        Assert.Null(KaraokeScreen.Raised(true, "TV", [Laptop]));
        Assert.Null(KaraokeScreen.Raised(true, null, [Laptop, Tv]));
    }

    [Fact]
    public void ChoosingOffIsRememberedAsOnPurpose()
    {
        // Ported from KaraokeScreenTitleTests.swift: testChoosingOffIsRememberedAsOnPurpose
        var settings = KaraokeScreen.Choose(new AppSettings(), "TV");
        Assert.Equal("TV", settings.KaraokeScreen);
        Assert.False(settings.KaraokeScreenDeclined);
        settings = KaraokeScreen.Choose(settings, null);
        Assert.Null(settings.KaraokeScreen);
        Assert.True(settings.KaraokeScreenDeclined);
    }

    [Fact]
    public void TurningKaraokeOnPicksItsDisplayAndOffForgetsTheRefusal()
    {
        // The Mac's KaraokeScreen.karaokeChanged.
        var on = new AppSettings { Karaoke = true };
        Assert.Equal("TV", KaraokeScreen.KaraokeTurned(on, "TV", [Laptop, Tv])?.KaraokeScreen);
        Assert.Null(KaraokeScreen.KaraokeTurned(on with { KaraokeScreenDeclined = true }, "TV", [Laptop, Tv]));
        Assert.Null(KaraokeScreen.KaraokeTurned(on with { KaraokeScreen = "TV" }, "TV", [Laptop, Tv]));
        var off = new AppSettings { Karaoke = false, KaraokeScreenDeclined = true, KaraokeScreen = null };
        Assert.False(KaraokeScreen.KaraokeTurned(off, "TV", [Laptop, Tv])!.KaraokeScreenDeclined);
        Assert.Null(KaraokeScreen.KaraokeTurned(new AppSettings(), "TV", [Laptop, Tv]));
    }
}
