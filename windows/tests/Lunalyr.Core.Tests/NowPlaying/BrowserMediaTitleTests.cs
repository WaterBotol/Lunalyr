using Lunalyr.Core.NowPlaying;

namespace Lunalyr.Core.Tests.NowPlaying;

// Written from the Mac's 29 Nov handoff notes (System Now Playing, Test Build 179), then corrected to the Mac's commit
// a0868de (SystemNowPlayingFilter.videoSong) and its five fixes in 26a72b7; its own test is AKaraokeVideoNamesItsSong.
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
    public void TheFirstDashOfAnyKindEndsTheArtist()
    {
        // Whichever dash comes first in the title (the Mac's 26a72b7; until then " - " was tried first, wherever it was).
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
    // The dash or slash a dropped phrase leaves goes with it (the Mac's 26a72b7).
    [InlineData("Artist - Song - Karaoke Version", "Song")]
    [InlineData("Artist - Song Instrumental", "Song")]
    [InlineData("Artist - Song Instrumental Version", "Song")]
    [InlineData("Artist - Song off vocal", "Song")]
    [InlineData("Artist - Song / Off Vocal", "Song")]
    [InlineData("Artist - Song Instrumental Karaoke", "Song")]
    [InlineData("Artist - Superkaraoke", "Superkaraoke")]
    [InlineData("Artist - Instrumental", "Instrumental")]
    public void TrailingKaraokePhrasesAreDropped(string title, string song) =>
        Assert.Equal(song, BrowserMediaTitle.Read(title, "Channel").Title);

    [Theory]
    [InlineData("Wallows - Topic", "Wallows")]
    [InlineData("TaylorSwiftVEVO", "TaylorSwift")]
    [InlineData("Taylor Swift VEVO", "Taylor Swift")]
    [InlineData("VEVO", "VEVO")]
    [InlineData("Wallows Vevo", "Wallows Vevo")] // as written
    [InlineData("Wallows - topic", "Wallows - topic")]
    [InlineData("Topic", "Topic")]
    public void TheChannelsTopicAndVevoAreDropped(string channel, string artist) =>
        Assert.Equal(artist, BrowserMediaTitle.CleanChannel(channel));

    [Fact]
    public void NothingIsLeftEmpty()
    {
        Assert.Equal(("Channel", "(Official Video)"), BrowserMediaTitle.Read("(Official Video)", "Channel"));
        // Notes are dropped from the artist's side too (the Mac's 26a72b7), and the dash they leave with them.
        Assert.Equal(("Channel", "Song"), BrowserMediaTitle.Read("[MV] - Song", "Channel"));
        Assert.Equal(("YOASOBI", "Idol"), BrowserMediaTitle.Read("[MV] YOASOBI - Idol", "Channel"));
    }

    // The Mac's bracket rule: ( [ 【 （ ［ open, ) ] 】 ） ］ close (fullwidth since 26a72b7), words matched against ASCII
    // letters and digits only.
    [Fact]
    public void BracketsAndWordsAreTheMacs()
    {
        Assert.Equal("Idol", BrowserMediaTitle.Read("YOASOBI - Idol （Official Video）", "Channel").Title);
        Assert.Equal("Idol", BrowserMediaTitle.Read("YOASOBI - Idol (ライブvideo)", "Channel").Title);
        Assert.Equal("Idol (inst.version)", BrowserMediaTitle.Read("YOASOBI - Idol (inst.version)", "Channel").Title);
    }

    // Ported from SystemNowPlayingTests.swift: testAKaraokeVideoNamesItsSong (the Mac's "artist | title" read-back; its
    // AirPlay reading, not a browser's, is a session of another kind on Windows)
    [Fact]
    public void AKaraokeVideoNamesItsSong()
    {
        static string Song(string title, string channel)
        {
            var found = BrowserMediaTitle.Read(title, channel);
            return $"{found.Artist} | {found.Title}";
        }
        Assert.Equal("YOASOBI | Idol", Song("YOASOBI - Idol (Karaoke Version)", "Sing King"));
        Assert.Equal("Adele | Hello", Song("Adele – Hello [Instrumental] | Lyrics on screen", "KaraFun"));
        Assert.Equal("YOASOBI | Idol", Song("Idol (Official Music Video)", "YOASOBI"));
        Assert.Equal("YOASOBI | Racing into the Night", Song("Racing into the Night", "YOASOBI - Topic"));
        Assert.Equal("Ed Sheeran | Shape of You", Song("Shape of You Karaoke Version", "Ed SheeranVEVO"));
        // A note about the recording stays.
        Assert.Equal("Frank Sinatra | Fly Me to the Moon (2008 Remastered)", Song("Fly Me to the Moon (2008 Remastered)", "Frank Sinatra"));
        // Words are matched whole, not inside other words.
        Assert.Equal("Artist | Childhood (feat. Someone)", Song("Childhood (feat. Someone)", "Artist"));

        // The Mac's 26a72b7. What a dropped note leaves behind goes with it.
        Assert.Equal("Artist | Song", Song("Artist - Song - Karaoke Version", "Sing King"));
        Assert.Equal("Artist | Song", Song("Artist - Song - (Karaoke)", "Sing King"));
        Assert.Equal("Artist | Song", Song("Song / Off Vocal", "Artist"));
        // Every bare note at the end goes, one after another.
        Assert.Equal("Artist | Song", Song("Artist - Song Instrumental - Karaoke", "Channel"));
        Assert.Equal("Artist | Song", Song("Artist - Song - Instrumental - Karaoke", "Channel"));
        // Nothing dropped, nothing trimmed.
        Assert.Equal("Artist | Song -", Song("Artist - Song -", "Channel"));
        // Tildes stay.
        Assert.Equal("Artist | Song ～English ver.～", Song("Artist - Song ～English ver.～ (Official Video)", "Channel"));
        // Notes on the artist's side.
        Assert.Equal("YOASOBI | Idol", Song("[MV] YOASOBI - Idol", "Ayase / YOASOBI"));
        Assert.Equal("YOASOBI | Idol", Song("【MV】 YOASOBI - Idol", "Channel"));
        Assert.Equal("YOASOBI | Idol", Song("[MV] - Idol", "YOASOBI"));
        // A bracket that is part of the name stays.
        Assert.Equal("(G)I-DLE | Queencard", Song("(G)I-DLE - Queencard (Official Music Video)", "Channel"));
        // The first dash, whichever kind, ends the artist.
        Assert.Equal("A | B - C", Song("A — B - C", "Channel"));
        Assert.Equal("A | B — C", Song("A - B — C", "Channel"));
        Assert.Equal("A | B — C", Song("A – B — C", "Channel"));
        // Fullwidth brackets, with or without a space before them.
        Assert.Equal("YOASOBI | Idol", Song("YOASOBI - Idol（Official Video）", "Channel"));
        Assert.Equal("YOASOBI | Idol", Song("YOASOBI - Idol （Official Video）", "Channel"));
        Assert.Equal("YOASOBI | Idol", Song("YOASOBI - Idol［MV］", "Channel"));
        Assert.Equal("YOASOBI | Idol（2023 Remaster）", Song("Idol（2023 Remaster）", "YOASOBI"));

        var chrome = BrowserMediaTitle.Normalize(new MediaTrackInfo("YOASOBI - Idol (Karaoke Version)", "Sing King", "", ""), MediaSourceKind.Browser);
        Assert.Equal(("YOASOBI", "Idol"), (chrome.Artist, chrome.Title));
        // Another app's own song details are used as they are.
        var app = new MediaTrackInfo("A - B (Karaoke)", "YOASOBI", "", "");
        Assert.Equal("A - B (Karaoke)", BrowserMediaTitle.Normalize(app, MediaSourceKind.Other).Title);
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
