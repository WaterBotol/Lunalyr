using Lunalyr.Core.Compositions;

namespace Lunalyr.Core.Tests.Compositions;

/// <summary>
/// Road and Book as layouts (the Mac's LyricComposition, LyricLayoutRotation and EntranceSupport edits in d075554, ee0f5fc,
/// 79125ae and 73efed4): their ids, names and lines, how "Match the style" resolves, and their place in the rotation.
/// </summary>
public class RoadAndBookListingTests
{
    [Fact]
    public void RoadAndBookAreListedUnderTheMacsIdsAndNames()
    {
        Assert.Equal("road", CompositionKind.Road.Id());
        Assert.Equal("Road", CompositionKind.Road.Title());
        Assert.Equal("Each word rushes up the road and lands big; earlier words slide back towards the horizon.", CompositionKind.Road.Detail());
        Assert.Equal("book", CompositionKind.Book.Id());
        Assert.Equal("Book", CompositionKind.Book.Title());
        Assert.Equal("A close-up of a book page: each line set in the prose, highlighted as it is sung.", CompositionKind.Book.Detail());
        Assert.Equal(WordArrival.Fade, WordArrival.Automatic.Resolved(CompositionKind.Road));
        Assert.Equal(WordArrival.Fade, WordArrival.Automatic.Resolved(CompositionKind.Book));
    }

    [Fact]
    public void RoadIsAStageLayoutThatCarriesAndBookSetsItsOwnPage()
    {
        Assert.True(CompositionKind.Road.FillsStage());
        Assert.True(CompositionKind.Road.CarriesStage());
        Assert.False(CompositionKind.Book.FillsStage());
        Assert.False(CompositionKind.Book.CarriesStage());
        Assert.False(CompositionKind.Road.PartsLongRuns());
        Assert.False(CompositionKind.Book.HasEditorialTypography());
    }

    [Fact]
    public void BothAreOptInAfterScatteredAndAroundTextMessages()
    {
        var order = LayoutRotation.Order.ToList();
        Assert.Equal(order.IndexOf("scattered") + 1, order.IndexOf("road"));
        Assert.Equal(order.IndexOf("road") + 1, order.IndexOf("textMessages"));
        Assert.Equal("book", order[^1]);
        var rotation = new LayoutRotation();
        Assert.Equal(0, rotation.Count("road"));
        Assert.Equal(0, rotation.Count("book"));
        Assert.DoesNotContain("road", rotation.Sequence(order));
        Assert.DoesNotContain("book", rotation.Sequence(order));
        rotation.SetCounts(new Dictionary<string, int> { ["road"] = 2 });
        Assert.Equal(2, rotation.Sequence(order).Count(layout => layout == "road"));
    }
}
