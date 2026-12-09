using Lunalyr.Core.Compositions;

namespace Lunalyr.Core.Tests.Compositions;

/// <summary>
/// The song title card is white, or one colour of your own per line, never the lyrics' colour (the owner, 20 Nov 2026;
/// the Mac's 43ce914).
/// </summary>
public sealed class OpeningTitleColourTests
{
    // Ported from OpeningTitleColourTests.swift: testWhiteUnlessYourOwnColoursAreOn
    [Fact]
    public void WhiteUnlessYourOwnColoursAreOn()
    {
        var off = OpeningTitleColours.Resolved(custom: false, title: "#FF0000", artist: "#00FF00", album: "#0000FF");
        Assert.Equal(OpeningTitleColours.White, off);
    }

    // Ported from OpeningTitleColourTests.swift: testEachLineTakesItsOwnColour
    [Fact]
    public void EachLineTakesItsOwnColour()
    {
        var on = OpeningTitleColours.Resolved(custom: true, title: "#FF0000", artist: "#00FF00", album: "#0000FF");
        Assert.Equal("#FF0000", OpeningTitleColours.Hex(on.Title));
        Assert.Equal("#00FF00", OpeningTitleColours.Hex(on.Artist));
        Assert.Equal("#0000FF", OpeningTitleColours.Hex(on.Album));
    }

    // Ported from OpeningTitleColourTests.swift: testAColourThatCannotBeReadIsWhite
    [Fact]
    public void AColourThatCannotBeReadIsWhite()
    {
        var on = OpeningTitleColours.Resolved(custom: true, title: "nonsense", artist: "", album: "#12345");
        Assert.Equal("#FFFFFF", OpeningTitleColours.Hex(on.Title));
        Assert.Equal("#FFFFFF", OpeningTitleColours.Hex(on.Artist));
        Assert.Equal("#FFFFFF", OpeningTitleColours.Hex(on.Album));
    }

    // Kept as picked: a dark colour is not lifted (the Mac applies no floor).
    [Fact]
    public void ADarkColourIsKeptAsPicked()
    {
        var on = OpeningTitleColours.Resolved(custom: true, title: "#101010", artist: "#000000", album: "#202a30");
        Assert.Equal("#101010", OpeningTitleColours.Hex(on.Title));
        Assert.Equal("#000000", OpeningTitleColours.Hex(on.Artist));
        Assert.Equal("#202A30", OpeningTitleColours.Hex(on.Album));
    }

    [Theory]
    [InlineData(" #2bd96b ", "#2BD96B")]
    [InlineData("2bd96b", "#2BD96B")]
    [InlineData("#FFF", "#FFFFFF")]
    [InlineData(null, "#FFFFFF")]
    [InlineData("##123456", "#FFFFFF")]
    public void AStoredColourIsTidiedOrWhite(string? stored, string expected) =>
        Assert.Equal(expected, OpeningTitleColours.Normalised(stored));
}
