using static Lunalyr.Platform.Desktop.DesktopAttach;

namespace Lunalyr.Platform.Windows.Tests.Desktop;

/// <summary>
/// Where the wallpaper windows stand among Progman's children on 24H2+, checked as data: an ultrawide tester saw
/// Windows' own wallpaper while Lunalyr reported drawing (Dec 2026), as when Explorer raises its WorkerW over ours.
/// </summary>
public sealed class DesktopPlacementTests
{
    private static readonly DesktopChild Icons = new(0x10, "SHELLDLL_DefView");
    private static readonly DesktopChild Worker = new(0x20, "WorkerW");
    private static readonly DesktopChild Ours = new(0x30, "LunalyrWallpaper_1");
    private static readonly DesktopChild Second = new(0x40, "LunalyrWallpaper_1");

    [Fact]
    public void BelowTheIconsAndAboveWindowsWallpaperIsInPlace()
    {
        Assert.Equal(Placement.InPlace, Check([Icons, Ours, Worker], [Ours.Handle]));
        Assert.Equal(Placement.InPlace, Check([Icons, Ours, Second, Worker], [Ours.Handle, Second.Handle]));
    }

    [Fact]
    public void BehindWindowsOwnWallpaperIsPutBack()
    {
        Assert.Equal(Placement.Restack, Check([Icons, Worker, Ours], [Ours.Handle]));
        // One display's window behind it is enough.
        Assert.Equal(Placement.Restack, Check([Icons, Ours, Worker, Second], [Ours.Handle, Second.Handle]));
    }

    [Fact]
    public void InFrontOfTheIconsIsPutBack() =>
        Assert.Equal(Placement.Restack, Check([Ours, Icons, Worker], [Ours.Handle]));

    [Fact]
    public void AnotherAppsWindowBetweenIsLeftAlone() =>
        Assert.Equal(Placement.InPlace, Check([Icons, new DesktopChild(0x50, "SomeoneElse"), Ours, Worker], [Ours.Handle]));

    [Fact]
    public void AWindowNoLongerOnTheDesktopIsMadeAgain() =>
        Assert.Equal(Placement.Rebuild, Check([Icons, Ours, Worker], [Ours.Handle, Second.Handle]));

    [Fact]
    public void WithoutTheIconsThereIsNothingToJudge() =>
        Assert.Equal(Placement.InPlace, Check([Worker, Ours], [Ours.Handle]));
}
