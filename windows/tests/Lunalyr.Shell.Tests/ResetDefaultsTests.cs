using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests;

/// <summary>
/// Reset Adjustments and Reset Title Position put things back as a new install has them (ShippedDefaults, the Mac's
/// defaults), not at the older values a settings file from before them keeps (the hand-off's "known gap", 19 Nov 2026).
/// </summary>
public sealed class ResetDefaultsTests
{
    [Fact]
    public void ResetAdjustmentsGoesToTheNewInstallsDarkening()
    {
        var s = new AppSettings { ScrimStrength = 1.6, EffectSpeed = 1.5 };
        Assert.False(s.AdjustmentsAreDefault);
        var reset = s.WithDefaultAdjustments();
        Assert.Equal(ShippedDefaults.ScrimStrength, reset.ScrimStrength);
        Assert.Equal(1, reset.EffectSpeed);
        Assert.True(reset.AdjustmentsAreDefault);
        Assert.Equal(ShippedDefaults.NewInstall().ScrimStrength, reset.ScrimStrength);
    }

    [Fact]
    public void ResetTitlePositionGoesToTheNewInstallsPlace()
    {
        var moved = new AppSettings().WithTitlePlacement(new Core.Compositions.OpeningTitlePlacement((0.4, 0.3), 1.2));
        Assert.False(moved.TitleAtShippedPlace);
        var reset = moved.WithTitlePlacementReset();
        Assert.True(reset.TitleAtShippedPlace);
        var fresh = ShippedDefaults.NewInstall();
        Assert.Equal(fresh.OpeningTitleLeft, reset.OpeningTitleLeft);
        Assert.Equal(fresh.OpeningTitleLift, reset.OpeningTitleLift);
        Assert.Equal(fresh.OpeningTitleScale, reset.OpeningTitleScale, 6);
        Assert.True(fresh.TitleAtShippedPlace);
    }
}
