using Lunalyr.Core.MusicVideo;

namespace Lunalyr.Core.Tests.MusicVideo;

// Ported from MusicVideoMatchTests.swift: the YouTube pick must be the song itself, from the artist, and never a live or
// fan upload. The library-pick tests aren't ported (Windows has no Apple Music library to match against: the user chooses
// the file). The caption-hiding test is ported too (CaptionsAreForcedOff, since 14 Nov).
public sealed class MusicVideoMatchTests
{
    private static string? Pick(IReadOnlyList<YouTubeVideoResult> results, string title, string artist) =>
        YouTubeSearch.OfficialVideos(results, title, artist).FirstOrDefault()?.VideoId;

    // Ported from MusicVideoMatchTests.swift: testAFansLiveRecordingOfAnotherSongIsNeverPicked
    [Fact]
    public void AFansLiveRecordingOfAnotherSongIsNeverPicked()
    {
        var fan = new YouTubeVideoResult("AAAAAAAAAAA",
            "Dig What You Dug - 4K - Wallows - Republik, Honolulu - 02/28/23 - PhonesUP", "PhonesUP");
        Assert.Null(Pick([fan], "I Don't Want to Talk", "Wallows"));
        Assert.Null(Pick([fan], "Dig What You Dug", "Wallows"));
        var verified = fan with { VerifiedArtist = true, Channel = "Wallows" };
        Assert.Null(Pick([verified], "Dig What You Dug", "Wallows"));
        Assert.True(MusicVideoTitleMatch.IsLiveOrFanUpload(fan.Title, "Dig What You Dug"));
    }

    // Ported from MusicVideoMatchTests.swift: testLoveIsNotCherryFlavoredLove
    [Fact]
    public void LoveIsNotCherryFlavoredLove()
    {
        YouTubeVideoResult[] results =
        [
            new("BBBBBBBBBBB", "Wallows – Cherry Flavored Love (Official Video)", "Wallows", VerifiedArtist: true),
            new("CCCCCCCCCCC", "Wallows - Love (Live)", "Wallows", VerifiedArtist: true),
            new("DDDDDDDDDDD", "Wallows - Lovesick (Official Video)", "Wallows"),
        ];
        Assert.Null(Pick(results, "Love", "Wallows"));
        var love = new YouTubeVideoResult("EEEEEEEEEEE", "Wallows – Love (Official Music Video)", "Wallows");
        Assert.Equal("EEEEEEEEEEE", Pick([.. results, love], "Love", "Wallows"));
        Assert.Equal("BBBBBBBBBBB", Pick(results, "Cherry Flavored Love", "Wallows"));
        Assert.Equal("DDDDDDDDDDD", Pick(results, "Lovesick", "Wallows"));
    }

    // Ported from MusicVideoMatchTests.swift: testTitleIsComparedWithoutArtistQualifiersAndCredits
    [Theory]
    [InlineData("Wallows - Are You Bored Yet? (feat. Clairo) [Official Video]", "Are You Bored Yet? (feat. Clairo)", "Wallows")]
    [InlineData("Wallows - Are You Bored Yet? (feat. Clairo) [Official Video]", "Are You Bored Yet?", "Wallows & Clairo")]
    [InlineData("The Weeknd - Blinding Lights (Official Video) [HD]", "Blinding Lights", "The Weeknd")]
    [InlineData("Blinding Lights | The Weeknd | Official Music Video", "Blinding Lights", "The Weeknd")]
    [InlineData("The Weeknd Blinding Lights", "Blinding Lights", "The Weeknd")]
    [InlineData("The Weeknd: Blinding Lights - Remastered 2021", "Blinding Lights", "The Weeknd")]
    [InlineData("Song 2 ft. Someone (Official Video)", "Song 2", "Blur")]
    [InlineData("The Rolling Stones - (I Can't Get No) Satisfaction (Official Lyric Video)", "(I Can't Get No) Satisfaction", "The Rolling Stones")]
    [InlineData("Train - Hey, Soul Sister (Official Video)", "Hey, Soul Sister", "Train")]
    public void TitleIsComparedWithoutArtistQualifiersAndCredits(string video, string song, string artist) =>
        Assert.True(MusicVideoTitleMatch.Matches(video, song, artist), video);

    // Ported from MusicVideoMatchTests.swift: testTitleIsComparedWithoutArtistQualifiersAndCredits (the misses and live uploads)
    [Fact]
    public void OtherSongsAndLiveUploadsDontMatch()
    {
        foreach (var (video, song) in new[]
                 {
                     ("Wallows - Cherry Flavored Love", "Love"), ("Wallows - Lovesick", "Love"),
                     ("Wallows - Love Me Back", "Love"), ("Wallows - Remember When / Love", "Love"),
                 })
            Assert.False(MusicVideoTitleMatch.Matches(video, song, "Wallows"), video);
        Assert.False(MusicVideoTitleMatch.IsLiveOrFanUpload("Train - Hey, Soul Sister (Official Video)", "Hey, Soul Sister"));
        foreach (var live in new[]
                 {
                     "Wallows - Love (Live at Red Rocks)", "Wallows - Love | Concert", "Wallows - Love [Fancam]",
                     "Wallows - Love (Pro-Shot)", "Wallows - Love 2023-05-01", "Wallows - Love - Tour Edition",
                 })
            Assert.True(MusicVideoTitleMatch.IsLiveOrFanUpload(live, "Love"), live);
        Assert.False(MusicVideoTitleMatch.IsLiveOrFanUpload("Live Forever (Official Video)", "Live Forever"));
    }

    // Ported from MusicVideoMatchTests.swift: testOnlyTheArtistsOwnVevoOrVerifiedChannelCounts
    [Fact]
    public void OnlyTheArtistsOwnVevoOrVerifiedChannelCounts()
    {
        const string title = "Wallows - Love (Official Video)";
        Assert.Null(Pick([new("AAAAAAAAAAA", title, "Random Uploads")], "Love", "Wallows"));
        Assert.Null(Pick([new("AAAAAAAAAAA", title, "Wallows - Topic")], "Love", "Wallows"));
        Assert.Equal("AAAAAAAAAAA", Pick([new("AAAAAAAAAAA", title, "WallowsVEVO")], "Love", "Wallows"));
        Assert.Equal("AAAAAAAAAAA", Pick([new("AAAAAAAAAAA", title, "Wallows Official")], "Love", "Wallows"));
        Assert.Equal("AAAAAAAAAAA", Pick([new("AAAAAAAAAAA", title, "Atlantic Records", VerifiedArtist: true)], "Love", "Wallows"));
        Assert.Equal("AAAAAAAAAAA", Pick([new("AAAAAAAAAAA", "Are You Bored Yet? [Official Video]", "Clairo")], "Are You Bored Yet?", "Wallows & Clairo"));
    }

    // Ported from MusicVideoMatchTests.swift: testVerifiedArtistBadgeIsReadFromTheResults
    [Fact]
    public void VerifiedArtistBadgeIsReadFromTheResults()
    {
        const string html = """
            <html><script>var ytInitialData = {"contents":[{"videoRenderer":{"videoId":"4NRXx6U8ABQ",
            "title":{"runs":[{"text":"Wallows - Love (Official Video)"}]},"ownerText":{"runs":[{"text":"Atlantic"}]},
            "ownerBadges":[{"metadataBadgeRenderer":{"icon":{"iconType":"OFFICIAL_ARTIST_BADGE"},
            "style":"BADGE_STYLE_TYPE_VERIFIED_ARTIST"}}]}},{"videoRenderer":{"videoId":"BBBBBBBBBBB",
            "title":{"runs":[{"text":"x"}]},"ownerText":{"runs":[{"text":"y"}]},
            "ownerBadges":[{"metadataBadgeRenderer":{"style":"BADGE_STYLE_TYPE_VERIFIED"}}]}}]};</script></html>
            """;
        var results = YouTubeSearchPage.Results(html);
        Assert.Equal([true, false], results.Select(r => r.VerifiedArtist));
    }

    // Windows' own, beside the badge test: the Data API (the fallback) has no badge, so a result from it never claims one,
    // and a label's channel then doesn't count.
    [Fact]
    public void ApiResultsNeverClaimTheVerifiedBadge()
    {
        var results = YouTubeDataApi.ParseSearch(ApiFixtures.Search(("4NRXx6U8ABQ", "Wallows - Love (Official Video)", "Atlantic")));
        Assert.False(results.Single().VerifiedArtist);
        Assert.Null(Pick(results, "Love", "Wallows"));
    }

    // Ported from MusicVideoMatchTests.swift: testAShortArtistNameInsideAnotherChannelIsNotTheArtists
    [Fact]
    public void AShortArtistNameInsideAnotherChannelIsNotTheArtists()
    {
        Assert.False(YouTubeSearch.Channel("liquidmusic", "iu"));
        Assert.True(YouTubeSearch.Channel("iuofficial", "iu"));
        Assert.True(YouTubeSearch.Channel("officialiu", "iu"));
        Assert.True(YouTubeSearch.Channel("thisiswallowschannel", "wallows"));
        const string title = "IU - Love Wins All (Official MV)";
        Assert.Null(Pick([new("AAAAAAAAAAA", title, "Liquid Music")], "Love Wins All", "IU"));
        Assert.Equal("AAAAAAAAAAA", Pick([new("AAAAAAAAAAA", title, "IU Official")], "Love Wins All", "IU"));
    }

    // Ported from MusicVideoMatchTests.swift: testASymbolWrittenForALetterStillNamesTheArtist (6cf06e4). "Ke$ha" was read
    // "keha", not "kesha". The Mac's own cases first, then Windows' earlier ones written from the handoff notes.
    [Fact]
    public void ASymbolWrittenForALetterStillNamesTheArtist()
    {
        YouTubeVideoResult kesha = new("BBBBBBBBBBB", "Ke$ha - We R Who We R (Official Video)", "kesha");
        Assert.Equal("BBBBBBBBBBB", Pick([kesha], "We R Who We R", "Kesha"));
        Assert.Equal("BBBBBBBBBBB", Pick([kesha], "We R Who We R", "Ke$ha")); // either spelling
        Assert.Equal("BBBBBBBBBBB", Pick([kesha with { Channel = "KeshaVEVO" }], "We R Who We R", "Kesha"));
        YouTubeVideoResult pink = new("CCCCCCCCCCC", "P!nk - So What (Official Video)", "PinkVEVO");
        Assert.Equal("CCCCCCCCCCC", Pick([pink], "So What", "P!nk"));
        Assert.Equal("CCCCCCCCCCC", Pick([pink], "So What", "Pink"));
        YouTubeVideoResult asap = new("DDDDDDDDDDD", "A$AP Rocky - Praise The Lord (Da Shine) (Official Video)", "ASAPROCKYUPTOWNVEVO");
        Assert.Equal("DDDDDDDDDDD", Pick([asap], "Praise The Lord (Da Shine)", "A$AP Rocky"));
        Assert.Equal("suicideboys", MusicVideoTitleMatch.LettersForSymbols("$uicideboy$"));
        Assert.Equal("Ty Dolla sign", MusicVideoTitleMatch.LettersForSymbols("Ty Dolla $ign"));
        // Not a letter: "Mamma Mia!" still equals "Mamma Mia", and "$5" stays.
        Assert.Equal(MusicVideoTitleMatch.SongKey("Mamma Mia"), MusicVideoTitleMatch.SongKey("Mamma Mia!"));
        Assert.Equal("$5 Shake", MusicVideoTitleMatch.LettersForSymbols("$5 Shake"));

        // Ke$ha against "kesha" and "KeshaVEVO", whichever side writes the $.
        Assert.Equal("kesha", MusicVideoTitleMatch.Folded("Ke$ha"));
        Assert.True(YouTubeSearch.Channel(MusicVideoTitleMatch.Folded("kesha"), MusicVideoTitleMatch.Folded("Ke$ha")));
        Assert.True(YouTubeSearch.Channel(MusicVideoTitleMatch.Folded("KeshaVEVO"), MusicVideoTitleMatch.Folded("Ke$ha")));
        Assert.Equal("AAAAAAAAAAA", Pick([new("AAAAAAAAAAA", "Ke$ha - TiK ToK (Official Video)", "KeshaVEVO")], "TiK ToK", "Kesha"));
        Assert.Equal("AAAAAAAAAAA", Pick([new("AAAAAAAAAAA", "Kesha - TiK ToK (Official Video)", "kesha")], "TiK ToK", "Ke$ha"));
        Assert.Equal("AAAAAAAAAAA", Pick([new("AAAAAAAAAAA", "Ke$ha - TiK ToK (Official Video)", "KeshaVEVO")], "TiK ToK", "Ke$ha"));
        Assert.True(MusicVideoTitleMatch.Matches("Ke$ha - TiK ToK (Official Video)", "TiK ToK", "Kesha"));
        Assert.True(MusicVideoTitleMatch.NamesArtist("Ke$ha - TiK ToK (Official Video)", "Kesha"));
        // P!nk and A$AP Rocky (and a $ inside the song title, on both sides).
        Assert.Equal("pink", MusicVideoTitleMatch.Folded("P!nk"));
        Assert.Equal("AAAAAAAAAAA", Pick([new("AAAAAAAAAAA", "P!nk - Try (Official Video)", "PinkVEVO")], "Try", "P!nk"));
        Assert.True(MusicVideoTitleMatch.Matches("P!nk - Try (Official Video)", "Try", "Pink"));
        Assert.Equal("asaprocky", MusicVideoTitleMatch.Folded("A$AP Rocky"));
        Assert.Equal("AAAAAAAAAAA", Pick([new("AAAAAAAAAAA", "A$AP Rocky - L$D (Official Video)", "AsapRockyVEVO")], "L$D", "A$AP Rocky"));
        Assert.True(MusicVideoTitleMatch.Matches("ASAP Rocky - LSD (Official Video)", "L$D", "A$AP Rocky"));
        Assert.Equal("suicideboys", MusicVideoTitleMatch.Folded("$uicideboy$"));
        Assert.Equal("tydollasign", MusicVideoTitleMatch.Folded("Ty Dolla $ign"));
        // Anywhere else they are punctuation: "Mamma Mia!" is still "Mamma Mia", and "$5" stays as it is.
        Assert.Equal(MusicVideoTitleMatch.Folded("Mamma Mia"), MusicVideoTitleMatch.Folded("Mamma Mia!"));
        Assert.True(MusicVideoTitleMatch.Matches("ABBA - Mamma Mia! (Official Music Video)", "Mamma Mia", "ABBA"));
        Assert.Equal("5", MusicVideoTitleMatch.Folded("$5"));
        Assert.Equal("$5", MusicVideoTitleMatch.LettersForSymbols("$5"));
        Assert.Equal("5 $", MusicVideoTitleMatch.LettersForSymbols("5 $"));
        Assert.Equal("Wow! Yes @ home", MusicVideoTitleMatch.LettersForSymbols("Wow! Yes @ home"));
        Assert.Equal("!nk P!", MusicVideoTitleMatch.LettersForSymbols("!nk P!"));
        Assert.Equal("", MusicVideoTitleMatch.LettersForSymbols(""));
    }

    // Ported from MusicVideoMatchTests.swift: testARadioEditFindsTheSongsOwnVideo (the owner, 20 Nov 2026: "Feel So Close -
    // Radio Edit" plays the song's video). It replaces Windows' own qualifier-word fix of the same day. The library part
    // isn't ported (Windows' library is the file the user chose).
    [Fact]
    public void ARadioEditFindsTheSongsOwnVideo()
    {
        Assert.Equal(["Feel So Close - Radio Edit", "Feel So Close"], MusicVideoTitleMatch.TitleVersions("Feel So Close - Radio Edit"));
        Assert.Equal("Summer", MusicVideoTitleMatch.TitleVersions("Summer - Extended Mix")[^1]);
        // The same key already: nothing more to search.
        Assert.Equal(["Let It Be - Remastered 2009"], MusicVideoTitleMatch.TitleVersions("Let It Be - Remastered 2009"));
        var video = new YouTubeVideoResult("AAAAAAAAAAA", "Calvin Harris - Feel So Close (Official Video)", "CalvinHarrisVEVO");
        Assert.Equal("AAAAAAAAAAA", Pick([video], "Feel So Close - Radio Edit", "Calvin Harris"));
        // A video naming the version itself comes first.
        var edit = new YouTubeVideoResult("BBBBBBBBBBB", "Calvin Harris - Feel So Close - Radio Edit (Official Video)", "CalvinHarrisVEVO");
        Assert.Equal("BBBBBBBBBBB", Pick([video, edit], "Feel So Close - Radio Edit", "Calvin Harris"));
    }

    // Ported from MusicVideoMatchTests.swift: testLiveAcousticRemixAndLanguageVersionsKeepTheirOwnTitle
    [Theory]
    [InlineData("Feel So Close - Live")]
    [InlineData("Feel So Close - Acoustic")]
    [InlineData("Feel So Close - Tiësto Remix")]
    [InlineData("Feel So Close - Sped Up")]
    [InlineData("Feel So Close - English Version")]
    public void LiveAcousticRemixAndLanguageVersionsKeepTheirOwnTitle(string title)
    {
        Assert.Equal([title], MusicVideoTitleMatch.TitleVersions(title));
        var video = new YouTubeVideoResult("AAAAAAAAAAA", "Calvin Harris - Feel So Close (Official Video)", "CalvinHarrisVEVO");
        Assert.Null(Pick([video], title, "Calvin Harris"));
    }

    // Ported from the same Mac test: a title that is only its own words is searched once.
    [Theory]
    [InlineData("Radio")]
    [InlineData("Clean")]
    public void ATitleThatIsOnlyItsOwnWordsIsSearchedOnce(string title) =>
        Assert.Equal([title], MusicVideoTitleMatch.TitleVersions(title));

    // Ported from MusicVideoMatchTests.swift: testAQuotedTitleBesideATieInIsTheSong
    [Fact]
    public void AQuotedTitleBesideATieInIsTheSong()
    {
        const string title = "YOASOBI「咲き誇れ」Official Music Video / NHK連続テレビ小説『ブラッサム』主題歌";
        Assert.True(MusicVideoTitleMatch.Matches(title, "咲き誇れ", "YOASOBI"));
        // The drama's name is quoted too, but it is the drama's.
        Assert.False(MusicVideoTitleMatch.Matches(title, "ブラッサム", "YOASOBI"));
        Assert.False(MusicVideoTitleMatch.Matches(title, "祝福", "YOASOBI"));
        Assert.Equal("AAAAAAAAAAA", Pick([new("AAAAAAAAAAA", title, "YOASOBI")], "咲き誇れ", "YOASOBI"));
        Assert.Equal(["Love"], MusicVideoTitleMatch.Quoted("Wallows - \"Love\" (Official Video)"));
        Assert.True(MusicVideoTitleMatch.Matches("Wallows - \"Love\" (Official Video)", "Love", "Wallows"));
        // Windows' own: a quote with more than the artist before it is about the song ("Dayglow - How I Made "Hot Rod"",
        // on the recorded results page for Hot Rod), not its video.
        Assert.False(MusicVideoTitleMatch.Matches("Dayglow - How I Made \"Hot Rod\"", "Hot Rod", "Dayglow"));
        Assert.False(MusicVideoTitleMatch.Matches("Dayglow - How I Made \"Hot Rod\"", "Hot Rod", "Dayglow — Fuzzybrain"));
    }

    // Windows' own, after its live miss for "告白气球" (20 Nov 2026): the results page YouTube gave for "周杰伦 告白气球",
    // as read that day. The song is in 【】 beside its English name, in traditional Chinese where the player has simplified.
    [Fact]
    public void AChineseTitleInTitleMarksIsTheSong()
    {
        YouTubeVideoResult[] page =
        [
            new("bu7nU9Mhpyo", "周杰倫 Jay Chou (特別演出: 派偉俊)【告白氣球 Love Confession】Official MV", "周杰倫 Jay Chou", VerifiedArtist: true),
            new("G9UQ63tWIqA", "周杰倫 - 告白氣球 歌詞", "音樂歌詞MusicLyrics"),
            new("JbAhrqKVAFw", "周杰倫 Jay Chou【告白氣球 Love Confession】MV花絮 Making of", "周杰倫 Jay Chou", VerifiedArtist: true),
            new("lckZQSHapeI", "[ CLIP ] 周杰伦《告白气球》《浙江卫视年中盛典》/浙江卫视官方HD/", "浙江卫视音乐频道 ZJSTV Music Channel - 欢迎订阅 -"),
            new("kXU6E7RSotI", "【周杰倫地表最強演唱會LIVE-告白汽球】 Jay Chou's The Invincible Concert LIVE (Love Confession)", "周杰倫 Jay Chou", VerifiedArtist: true),
            new("wIgduzASI6A", "Jay Chou 周杰倫【I Do】Official Music Video", "周杰倫 Jay Chou", VerifiedArtist: true),
            new("wxdl5wF-gX4", "周杰倫 Jay Chou《告白氣球》", "S L"),
            new("mLFhTFiX0uM", "周杰倫 Jay Chou【說好的幸福呢 The Promised Love】-Official Music Video", "周杰倫 Jay Chou", VerifiedArtist: true),
            new("K1BJ4M14ANQ", "周杰倫 Jay Chou【告白氣球 Love Confession】女生Rap版 - 蔡佩軒 Ariel Tsai", "蔡佩軒 Ariel Tsai", VerifiedArtist: true),
            new("enFGhIcD1d8", "告白氣球-周杰倫（周二珂 cover）", "老司機（laosiji）"),
        ];
        Assert.Equal(["bu7nU9Mhpyo"], YouTubeSearch.OfficialVideos(page, "告白气球", "周杰伦").Select(v => v.VideoId));
        // Listed in either script, or by its English name.
        Assert.Equal("bu7nU9Mhpyo", Pick(page, "告白氣球", "周杰倫"));
        Assert.Equal("bu7nU9Mhpyo", Pick(page, "Love Confession", "周杰伦"));
        Assert.Equal("bu7nU9Mhpyo", Pick(page, "告白气球", "Jay Chou"));
        Assert.Equal("wIgduzASI6A", Pick(page, "I Do", "周杰伦"));
        Assert.Equal("mLFhTFiX0uM", Pick(page, "说好的幸福呢", "周杰伦"));
        // The making-of and another singer's version name the song in 【】 too, then say what they are.
        Assert.False(MusicVideoTitleMatch.Matches(page[2].Title, "告白气球", "周杰伦"));
        Assert.False(MusicVideoTitleMatch.Matches(page[8].Title, "告白气球", "周杰伦"));
        Assert.True(MusicVideoTitleMatch.Matches(page[6].Title, "告白气球", "周杰伦")); // the song, from a channel not his
        // Its name in another script, not more of the song's or a version of it.
        Assert.False(MusicVideoTitleMatch.Matches("周杰倫【告白氣球 Piano Version】Official MV", "告白气球", "周杰伦"));
        Assert.False(MusicVideoTitleMatch.Matches("周杰倫【告白氣球二】Official MV", "告白气球", "周杰伦"));
        Assert.False(MusicVideoTitleMatch.Matches("周杰倫【告白】Official MV", "告白气球", "周杰伦"));
        Assert.False(MusicVideoTitleMatch.Matches("周杰倫【Love Confession 2】Official MV", "Love", "周杰伦"));
        // A tag before the quoted title is not the song: "【MV】YOASOBI「アイドル」" still names アイドル.
        Assert.True(MusicVideoTitleMatch.Matches("【MV】YOASOBI「アイドル」", "アイドル", "YOASOBI"));
        Assert.False(MusicVideoTitleMatch.Matches("【MV】YOASOBI「アイドル」", "MV", "YOASOBI"));
    }

    // Windows' own, after its live miss for "밤편지" (20 Nov 2026): a name with its other script in brackets.
    [Fact]
    public void ANameWithItsOtherScriptInBracketsIsEither()
    {
        const string mv = "[MV] IU(아이유) _ Through the Night(밤편지)";
        Assert.True(MusicVideoTitleMatch.Matches(mv, "밤편지", "아이유"));
        Assert.True(MusicVideoTitleMatch.Matches(mv, "Through the Night", "IU"));
        Assert.True(MusicVideoTitleMatch.Matches(mv, "Through the Night", "아이유"));
        Assert.True(MusicVideoTitleMatch.Matches(mv, "밤편지", "IU"));
        Assert.True(MusicVideoTitleMatch.Matches("아이유(IU) - 밤편지(Through the Night) [Official MV]", "Through the Night", "IU"));
        Assert.False(MusicVideoTitleMatch.Matches(mv, "편지", "아이유"));
        // Not a pair: one script only, or both inside the brackets.
        Assert.False(MusicVideoTitleMatch.Matches("Wallows - Love (Live)", "Live", "Wallows"));
        Assert.False(MusicVideoTitleMatch.Matches("IU - Through the Night (밤편지 Live)", "밤편지", "IU"));
        // The rest of the title still counts: a live clip naming the song this way is not its video.
        Assert.False(MusicVideoTitleMatch.Matches("[IU] Through the Night(밤편지) Concert Live Clip (@ 2017 Tour ‘Palette’)", "밤편지", "아이유"));
    }

    // Windows' own (21 Nov 2026): whether a title says whose video it is.
    [Fact]
    public void ATitleNamesItsArtistInWholeWordsOrInItsOwnScript()
    {
        const string mv = "[MV] IU(아이유) _ Through the Night(밤편지)";
        Assert.True(MusicVideoTitleMatch.NamesArtist(mv, "IU"));
        Assert.True(MusicVideoTitleMatch.NamesArtist(mv, "아이유"));
        Assert.True(MusicVideoTitleMatch.NamesArtist("[MV] IU아이유 _ 밤편지", "IU"));
        Assert.True(MusicVideoTitleMatch.NamesArtist("周杰倫Jay Chou【告白氣球】Official MV", "周杰伦"));
        Assert.True(MusicVideoTitleMatch.NamesArtist("周杰倫Jay Chou【告白氣球】Official MV", "Jay Chou"));
        Assert.True(MusicVideoTitleMatch.NamesArtist("[MV] BIBI, IU _ Song", "IU & BIBI"));
        Assert.True(MusicVideoTitleMatch.NamesArtist("[MV] Simon & Garfunkel _ Song", "Simon & Garfunkel"));
        Assert.False(MusicVideoTitleMatch.NamesArtist("[MV] Liquid _ Through the Night", "IU"));
        Assert.False(MusicVideoTitleMatch.NamesArtist("[MV] SUNMI(선미) _ Through the Night", "IU"));
        Assert.False(MusicVideoTitleMatch.NamesArtist("[MV] 아이유 _ 밤편지", "IU")); // not known to be hers
    }

    // Windows' own (20 Nov 2026): an art track, a teaser or another channel's upload is never the video.
    [Fact]
    public void ArtTracksTeasersAndOtherChannelsAreNotTheVideo()
    {
        var love = new YouTubeVideoResult("AAAAAAAAAAA", "Love", "Wallows", VerifiedArtist: true, ArtTrack: true);
        Assert.Null(Pick([love], "Love", "Wallows"));
        Assert.Equal("AAAAAAAAAAA", Pick([love with { ArtTrack = false }], "Love", "Wallows"));
        Assert.True(YouTubeVideoResult.IsArtTrackDescription("Provided to YouTube by Kakao Entertainment Through the Night (밤편지) · IU"));
        Assert.False(YouTubeVideoResult.IsArtTrackDescription("[MV] IU(아이유) _ Through the Night(밤편지) *English subtitles"));
        Assert.False(YouTubeVideoResult.IsArtTrackDescription(null));
        var teaser = new YouTubeVideoResult("BBBBBBBBBBB", "[Teaser] IU(아이유) _ Through the Night(밤편지)", "1theK (원더케이)");
        Assert.Null(Pick([teaser], "밤편지", "아이유"));
        var fan = new YouTubeVideoResult("CCCCCCCCCCC", "[MV] IU(아이유) _ Through the Night(밤편지)", "LoveKpopSubs");
        Assert.Null(Pick([fan], "밤편지", "아이유"));
        Assert.Equal("CCCCCCCCCCC", Pick([fan with { Channel = "1theK (원더케이)" }], "밤편지", "아이유"));
        // A label's upload is the artist's only when its title names them: 1theK carries many artists' videos.
        Assert.Null(Pick([new("EEEEEEEEEEE", "[MV] SUNMI(선미) _ Through the Night", "1theK (원더케이)")], "Through the Night", "IU"));
        Assert.Null(Pick([new("FFFFFFFFFFF", "Through the Night (Official MV)", "1theK (원더케이)")], "Through the Night", "IU"));
        Assert.Null(Pick([new("GGGGGGGGGGG", "[MV] Liquid _ Through the Night", "1theK (원더케이)")], "Through the Night", "IU"));
        // The artist's own channel or a verified artist's needs no name in the title.
        Assert.Equal("HHHHHHHHHHH", Pick([new("HHHHHHHHHHH", "Through the Night (Official MV)", "이지금 [IU Official]", VerifiedArtist: true)],
            "Through the Night", "IU"));
        // A song named for one of the words keeps its video.
        Assert.Equal("DDDDDDDDDDD", Pick([new("DDDDDDDDDDD", "Wallows - Trailer (Official Video)", "Wallows")], "Trailer", "Wallows"));
    }

    // Ported from MusicVideoMatchTests.swift: testMissesFromBeforeThePlainTitleSearchAreLookedUpAgain (and the original
    // title's 5).
    [Fact]
    public void MissesFromBeforeTheVersionSearchesAreLookedUpAgain()
    {
        var storage = new MemoryMusicVideoStorage();
        var now = MusicVideoWorld.Start;
        Assert.Equal(8, MusicVideoCache.MissVersion);
        storage.Set(MusicVideoCache.Key, "{\"old\":{\"at\":" + now.ToUnixTimeSeconds() + ",\"miss\":\"none\"},"
            + "\"four\":{\"at\":" + now.ToUnixTimeSeconds() + ",\"miss\":\"none\",\"v\":5},"
            + "\"six\":{\"at\":" + now.ToUnixTimeSeconds() + ",\"miss\":\"none\",\"v\":6},"
            + "\"seven\":{\"at\":" + now.ToUnixTimeSeconds() + ",\"miss\":\"none\",\"v\":7}}");
        var cache = new MusicVideoCache(storage);
        Assert.Null(cache.Lookup("old", now));
        Assert.Null(cache.Lookup("four", now)); // before "<artist> <title>" alone was searched
        Assert.Null(cache.Lookup("six", now)); // before titles in Chinese title marks matched
        Assert.Null(cache.Lookup("seven", now)); // before names with their other script in brackets, and label channels
        cache.Store(MusicVideoResolution.Of(MusicVideoMiss.NotFound), "new", now);
        Assert.Equal(MusicVideoResolution.Of(MusicVideoMiss.NotFound), new MusicVideoCache(storage).Lookup("new", now));
    }

    // Ported from MusicVideoMatchTests.swift: testEveryOlderCachedPickIsThrownAway
    [Fact]
    public void EveryOlderCachedPickIsThrownAway()
    {
        var storage = new MemoryMusicVideoStorage();
        var now = MusicVideoWorld.Start;
        Assert.Equal(3, MusicVideoCache.Version);
        storage.Set(MusicVideoCache.Key, "{\"song\":{\"at\":" + now.ToUnixTimeSeconds() + ",\"video\":\"4NRXx6U8ABQ\",\"v\":2}}");
        Assert.Null(new MusicVideoCache(storage).Lookup("song", now));
    }

    // Ported from MusicVideoMatchTests.swift: testEmbedShowsOnlyTheVideo (the documented parameters, in the embed's address;
    // the owner chose the Mac's overscan and hiding, 14 Nov 2026, in place of milestone 6's player "as YouTube draws it")
    [Fact]
    public void EmbedShowsOnlyTheVideo()
    {
        var html = YouTubeEmbed.Html("4NRXx6U8ABQ", 0, page: 1, language: "fr");
        foreach (var needle in new[]
                 {
                     "controls=0", "disablekb=1", "fs=0", "iv_load_policy=3", "rel=0", "playsinline=1", "cc_load_policy=0", "hl=fr",
                     "mute=1", "pointer-events:none", "opacity:0", "scale(" + YouTubeEmbed.Number(YouTubeEmbed.Overscan) + ")",
                     "overflow:hidden",
                 })
            Assert.Contains(needle, html);
        Assert.True(YouTubeEmbed.Overscan >= 1.2, "enough to push the title bar and logo off-screen");
        Assert.Contains("function visibleFor(state) { return state === 1; }", html);
        Assert.Contains("post('state', state)", html);
        Assert.DoesNotContain("cc_lang_pref", html);
        Assert.DoesNotContain("alert", YouTubeEmbed.Html("4NRXx6U8ABQ", 0, language: "x'); alert(1"));
    }

    // Ported from MusicVideoMatchTests.swift: testCaptionsAreForcedOff (the Mac's calls, at the Mac's moments; the page
    // attaches to its own privacy-enhanced iframe instead of the Mac's `host` option).
    [Fact]
    public void CaptionsAreForcedOff()
{
        var html = YouTubeEmbed.Html("4NRXx6U8ABQ", 0);
        foreach (var needle in new[] { "player.unloadModule('captions')", "player.unloadModule('cc')", "player.setOption('captions', 'track', {})" })
            Assert.Contains(needle, html);
        Assert.Contains("ready = true; event.target.mute(); hideCaptions();", html);
        Assert.Contains("if (state === -1 || state === 1 || state === 5) { hideCaptions(); }", html);
        Assert.Contains("onApiChange: function () { hideCaptions(); }", html);
        Assert.DoesNotContain("host:", html);
        Assert.Contains("new YT.Player('player'", html);
        Assert.Equal("fr", YouTubeEmbed.PlayerLanguage(new System.Globalization.CultureInfo("fr-FR")));
        Assert.Equal("en", YouTubeEmbed.PlayerLanguage(new System.Globalization.CultureInfo("en-AU")));
    }

    // Ported from MusicVideoCaptionSyncTests.swift: testTheCaptureScriptOnlyWorksInYouTubesFrameAndTheEmbedAsksForCaptionsOnlyWhenWanted
    // (the captions load unseen only for caption sync; Windows reads the replies from WebView2, so the page only asks)
    [Fact]
    public void TheEmbedAsksForCaptionsOnlyWhenWanted()
    {
        var plain = YouTubeEmbed.Html("wIgmyE5Juzw", 0);
        Assert.Contains("cc_load_policy=0", plain);
        Assert.Contains("var captionsWanted = false", plain);
        var wanted = YouTubeEmbed.Html("wIgmyE5Juzw", 0, captions: "en-GB");
        Assert.Contains("cc_load_policy=1", wanted);
        Assert.Contains("cc_lang_pref=en", wanted);
        Assert.Contains("var captionsWanted = true, captionTrack = 'en'", wanted);
        Assert.Contains("mute=1", wanted); // still muted
        Assert.Contains("player.loadModule('captions')", wanted);
        Assert.Contains("window.lunalyrCaptionsDone = function", wanted);
        // The video's own track when the lyrics' language isn't known: loaded, but no language asked for.
        var any = YouTubeEmbed.Html("wIgmyE5Juzw", 0, captions: "");
        Assert.Contains("cc_load_policy=1", any);
        Assert.DoesNotContain("cc_lang_pref", any);
        Assert.Null(YouTubeEmbed.CaptionLanguage("en'); alert(1"));
        Assert.Equal("ko", YouTubeEmbed.CaptionLanguage("ko"));
        Assert.Null(YouTubeEmbed.CaptionLanguage(null));
    }

    // Ported from MusicVideoMatchTests.swift: testPlayerIsVisibleOnlyWhilePlaying (and Windows' HasPlayer: the page's window
    // may be shown beneath the wallpaper from ready until it fails or closes)
    [Fact]
    public void PlayerIsVisibleOnlyWhilePlaying()
    {
        // -1 unstarted, 0 ended, 1 playing, 2 paused, 3 buffering, 5 cued.
        Assert.Equal([1], new[] { -1, 0, 1, 2, 3, 5 }.Where(YouTubeEmbed.ShowsVideo));
        Assert.True(YouTubeEmbed.ShowsVideo(new MusicVideoDrift.Sample(3, true)));
        Assert.False(YouTubeEmbed.ShowsVideo(new MusicVideoDrift.Sample(3, false)));
        Assert.False(YouTubeEmbed.ShowsVideo(new MusicVideoDrift.Sample(3, true, true)));

        var session = new YouTubeEmbedSession(sleep: (_, ct) => Task.Delay(Timeout.Infinite, ct));
        var page = session.Attach("4NRXx6U8ABQ").Page;
        YouTubeEmbedSession.Effect State(int value, bool trusted = true) =>
            session.Receive(new(YouTubeEmbedSession.MessageKind.State, value, "4NRXx6U8ABQ", page), trusted);
        Assert.Equal(YouTubeEmbedSession.Effect.Show(true), State(1));
        Assert.Equal(YouTubeEmbedSession.Effect.Show(false), State(2)); // paused: YouTube's pause button would show
        Assert.Equal(YouTubeEmbedSession.Effect.Show(false), State(0)); // held past the end
        Assert.Equal(YouTubeEmbedSession.Effect.Show(false), State(3));
        Assert.Equal(YouTubeEmbedSession.Effect.None, State(1, trusted: false));
        Assert.Equal(new YouTubeEmbedSession.Message(YouTubeEmbedSession.MessageKind.State, 1, "4NRXx6U8ABQ", page),
            YouTubeEmbedSession.Message.Parse("{\"type\":\"state\",\"value\":1,\"video\":\"4NRXx6U8ABQ\",\"page\":" + page + "}"));
        Assert.False(session.HasPlayer);
        Assert.Equal(YouTubeEmbedSession.Effect.Ready,
            session.Receive(new(YouTubeEmbedSession.MessageKind.Ready, 0, "4NRXx6U8ABQ", page), true));
        Assert.True(session.HasPlayer);
        session.Receive(new(YouTubeEmbedSession.MessageKind.Error, 150, "4NRXx6U8ABQ", page), true);
        Assert.Equal(YouTubeEmbedSession.Effect.Show(false), State(1)); // a failed video stays hidden
        Assert.False(session.HasPlayer);
        // A closed player (a long pause, the type changed) has no window to show, whatever arrives late.
        page = session.Attach("4NRXx6U8ABQ").Page;
        session.Receive(new(YouTubeEmbedSession.MessageKind.Ready, 0, "4NRXx6U8ABQ", page), true);
        Assert.True(session.HasPlayer);
        session.Stop();
        Assert.False(session.HasPlayer);
    }

    // Ported from MusicVideoMatchTests.swift: testNonLatinAndKpopTitlesMatch
    [Theory]
    [InlineData("YOASOBI「アイドル」 Official Music Video", "アイドル", "YOASOBI")]
    [InlineData("米津玄師 MV「Lemon」", "Lemon", "米津玄師")]
    [InlineData("ヨルシカ - 『ただ君に晴れ』 (Music Video)", "ただ君に晴れ", "ヨルシカ")]
    [InlineData("BLACKPINK - 'Shut Down' M/V", "Shut Down", "BLACKPINK")]
    [InlineData("NewJeans (뉴진스) 'Ditto' Official MV", "Ditto", "NewJeans")]
    [InlineData("IVE 아이브 'I AM' MV", "I AM", "IVE")]
    [InlineData("BTS (방탄소년단) ‘Dynamite’ Official MV", "Dynamite", "BTS")]
    [InlineData("Wallows - Don't Want to Talk (Official Video)", "Don't Want to Talk", "Wallows")]
    [InlineData("Artist - Rock 'n' Roll Star (Official Video)", "Rock 'n' Roll Star", "Artist")]
    [InlineData("IU 좋은 날", "좋은 날", "IU")]
    public void NonLatinAndKpopTitlesMatch(string video, string song, string artist) =>
        Assert.True(MusicVideoTitleMatch.Matches(video, song, artist), video);

    // Ported from MusicVideoMatchTests.swift: testNonLatinAndKpopTitlesMatch (still exact)
    [Fact]
    public void NonLatinTitlesStayExact()
    {
        Assert.False(MusicVideoTitleMatch.Matches("BLACKPINK - 'Shut Down' M/V", "Down", "BLACKPINK"));
        Assert.False(MusicVideoTitleMatch.Matches("YOASOBI「アイドル」 Official Music Video", "アイ", "YOASOBI"));
        Assert.False(MusicVideoTitleMatch.Matches("IVE 아이브 'I AM' MV", "I", "IVE"));
        Assert.Equal("AAAAAAAAAAA", Pick([new("AAAAAAAAAAA", "YOASOBI「アイドル」 Official Music Video", "Ayase / YOASOBI")], "アイドル", "YOASOBI"));
    }

    // Ported from MusicVideoMatchTests.swift: testTheSampleKeepsThePlayerMuted
    [Fact]
    public void TheSampleKeepsThePlayerMuted() =>
        Assert.Contains("if (player.isMuted && !player.isMuted()) player.mute();", YouTubeEmbed.Html("4NRXx6U8ABQ", 0));

    // Ported from MusicVideoMatchTests.swift: testAReadyPlayerThatNeverPlaysFallsBack
    [Fact]
    public void AReadyPlayerThatNeverPlaysFallsBack()
    {
        var session = new YouTubeEmbedSession(sleep: (_, ct) => Task.Delay(Timeout.Infinite, ct));
        var page = session.Attach("4NRXx6U8ABQ").Page;
        Assert.Equal(YouTubeEmbedSession.Effect.None, session.NotePlayback(true, false, 0));
        Assert.Equal(YouTubeEmbedSession.Effect.Ready, session.Receive(new(YouTubeEmbedSession.MessageKind.Ready, 0, "4NRXx6U8ABQ", page), true));
        Assert.Equal(YouTubeEmbedSession.Effect.None, session.NotePlayback(true, false, 100));
        Assert.Equal(YouTubeEmbedSession.Effect.None, session.NotePlayback(true, false, 110));
        Assert.Equal(YouTubeEmbedSession.Effect.None, session.NotePlayback(true, true, 115));
        Assert.Equal(YouTubeEmbedSession.Effect.None, session.NotePlayback(true, false, 116));
        Assert.Equal(YouTubeEmbedSession.Effect.None, session.NotePlayback(false, false, 130));
        Assert.Equal(YouTubeEmbedSession.Effect.None, session.NotePlayback(true, false, 131));
        Assert.Equal(YouTubeEmbedSession.Effect.None, session.NotePlayback(true, false, 150));
        Assert.Equal(YouTubeEmbedSession.Effect.Fail("4NRXx6U8ABQ", MusicVideoPlaybackFailure.Transient), session.NotePlayback(true, false, 151));
        Assert.Equal(YouTubeEmbedSession.Effect.None, session.NotePlayback(true, false, 200));
        var next = session.Attach("4NRXx6U8ABQ").Page;
        session.Receive(new(YouTubeEmbedSession.MessageKind.Ready, 0, "4NRXx6U8ABQ", next), true);
        Assert.Equal(YouTubeEmbedSession.Effect.None, session.NotePlayback(true, false, 300));
        session.Stop();
    }
}
