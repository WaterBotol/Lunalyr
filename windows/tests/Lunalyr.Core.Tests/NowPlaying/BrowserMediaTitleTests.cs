using Lunalyr.Core.NowPlaying;

namespace Lunalyr.Core.Tests.NowPlaying;

// Written from the Mac's 29 Nov handoff notes (System Now Playing, Test Build 179); the Mac commit and its tests are not
// yet available, so these use the notes' word list and rules rather than the Mac's test inputs.
public sealed class BrowserMediaTitleTests
{
    [Theory]
    [InlineData("Wallows - Scrawny", "WallowsVEVO", "Wallows", "Scrawny")]
    [InlineData("Wallows – Scrawny", "Some Channel", "Wallows", "Scrawny")]
    [InlineData("Wallows — Scrawny", "Some Channel", "Wallows", "Scrawny")]
    [InlineData("Scrawny", "Wallows - Topic", "Wallows", "Scrawny")]
    [InlineData("Scrawny", "WallowsVEVO", "Wallows", "Scrawny")]
    [InlineData("Scrawny", "Wallows", "Wallows", "Scrawny")]
    public void TheTitleIsReadAsArtistAndTitle(string title, string channel, string artist, string song) =>
        Assert.Equal((artist, song), BrowserMediaTitle.Read(title, channel));

    [Fact]
    public void TheFirstSeparatorInTheTitleWins()
    {
        Assert.Equal(("A", "B – C"), BrowserMediaTitle.Read("A - B – C", "Channel"));
        Assert.Equal(("A", "B - C"), BrowserMediaTitle.Read("A — B - C", "Channel"));
        Assert.Null(BrowserMediaTitle.Split("A-B"));
        Assert.Null(BrowserMediaTitle.Split(" - B"));
    }

    [Theory]
    [InlineData("YOASOBI - Idol (Official Music Video)", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol [Official Video]", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol (Lyrics)", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol (Lyric Video)", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol (Karaoke Version)", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol (Instrumental)", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol (Inst.)", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol (Off Vocal)", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol (Official Audio)", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol [MV]", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol [M/V]", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol (Sing Along)", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol (Backing Track)", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol [HD]", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol [4K]", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol (Visualizer)", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol (Visualiser)", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol【MV】", "YOASOBI", "Idol")]
    [InlineData("[MV] YOASOBI - Idol", "YOASOBI", "Idol")]
    [InlineData("YOASOBI - Idol (Official Video) [HD]", "YOASOBI", "Idol")]
    public void BracketedVideoNotesAreDropped(string title, string artist, string song) =>
        Assert.Equal((artist, song), BrowserMediaTitle.Read(title, "Channel"));

    [Theory]
    [InlineData("Queen - Bohemian Rhapsody (Remastered 2011)", "Bohemian Rhapsody (Remastered 2011)")]
    [InlineData("Artist - Song (feat. Someone)", "Song (feat. Someone)")]
    [InlineData("Artist - Song (Live)", "Song (Live)")]
    // Whole words only: "Hide" holds "hd" nowhere, "Videotape" is not "video", "Audiomachine" is not "audio".
    [InlineData("Artist - Song (Videotape)", "Song (Videotape)")]
    [InlineData("Artist - Song (Audiomachine Remix)", "Song (Audiomachine Remix)")]
    [InlineData("Artist - Song (Instrumentality)", "Song (Instrumentality)")]
    [InlineData("Artist - Song (Mvmt. 2)", "Song (Mvmt. 2)")]
    public void OtherBracketsStay(string title, string song) =>
        Assert.Equal(song, BrowserMediaTitle.Read(title, "Channel").Title);

    [Theory]
    [InlineData("Artist - Song | Official Video", "Song")]
    [InlineData("Song | Artist - Topic", "Song")]
    [InlineData("Artist - Song | Lyrics | 2024", "Song")]
    public void AnythingAfterAPipeIsDropped(string title, string song) =>
        Assert.Equal(song, BrowserMediaTitle.Read(title, "Channel").Title);

    [Theory]
    [InlineData("Artist - Song Karaoke", "Song")]
    [InlineData("Artist - Song - Karaoke Version", "Song")]
    [InlineData("Artist - Song Instrumental", "Song")]
    [InlineData("Artist - Song Instrumental Version", "Song")]
    [InlineData("Artist - Song off vocal", "Song")]
    [InlineData("Artist - Song / Off Vocal", "Song")]
    [InlineData("Artist - Superkaraoke", "Superkaraoke")]
    [InlineData("Artist - Instrumental", "Instrumental")]
    public void TrailingKaraokePhrasesAreDropped(string title, string song) =>
        Assert.Equal(song, BrowserMediaTitle.Read(title, "Channel").Title);

    [Theory]
    [InlineData("Wallows - Topic", "Wallows")]
    [InlineData("TaylorSwiftVEVO", "TaylorSwift")]
    [InlineData("Taylor Swift VEVO", "Taylor Swift")]
    [InlineData("VEVO", "VEVO")]
    [InlineData("Topic", "Topic")]
    public void TheChannelsTopicAndVevoAreDropped(string channel, string artist) =>
        Assert.Equal(artist, BrowserMediaTitle.CleanChannel(channel));

    [Fact]
    public void NothingIsLeftEmpty()
    {
        Assert.Equal(("Channel", "(Official Video)"), BrowserMediaTitle.Read("(Official Video)", "Channel"));
        Assert.Equal(("Channel", "Song"), BrowserMediaTitle.Read("[MV] - Song", "Channel"));
    }

    [Fact]
    public void OnlyBrowserSessionsWithoutAnAlbumAreRead()
    {
        var video = new MediaTrackInfo("YOASOBI - Idol (Official Music Video)", "Ayase / YOASOBI", "", "");
        var read = BrowserMediaTitle.Normalize(video, MediaSourceKind.Browser);
        Assert.Equal(("Idol", "YOASOBI", ""), (read.Title, read.Artist, read.AlbumTitle));

        // Spotify or YouTube Music in a tab report an album and a real title: left as reported.
        var song = new MediaTrackInfo("Here Comes the Sun - Remastered 2009", "The Beatles", "Abbey Road", "The Beatles");
        Assert.Same(song, BrowserMediaTitle.Normalize(song, MediaSourceKind.Browser));
        Assert.Same(video, BrowserMediaTitle.Normalize(video, MediaSourceKind.Spotify));
        Assert.Same(video, BrowserMediaTitle.Normalize(video, MediaSourceKind.Other));
        var plain = new MediaTrackInfo("Idol", "YOASOBI", "", "");
        Assert.Same(plain, BrowserMediaTitle.Normalize(plain, MediaSourceKind.Browser));
    }
}
