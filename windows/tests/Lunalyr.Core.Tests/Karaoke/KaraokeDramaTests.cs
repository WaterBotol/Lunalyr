// Karaoke's drama compilations, ported from the Mac's KaraokeDramaTests.swift (b165366). Every seam is faked: no web view,
// no player, no YouTube and no network (oEmbed answers come from DramaHttp), timers fired by hand, numbers from a seeded
// generator, no settings.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.Backdrop;
using Lunalyr.Core.MusicVideo;

namespace Lunalyr.Core.Tests.Karaoke;

/// <summary>oEmbed answers by video id (200 unless told otherwise); records each ask.</summary>
internal sealed class DramaHttp : IMusicVideoHttp
{
    private readonly Lock _gate = new();
    private readonly List<string> _asked = [];

    public Dictionary<string, int> Status { get; } = new(StringComparer.Ordinal);
    public bool Offline { get; set; }

    public IReadOnlyList<string> Asked
    {
        get { lock (_gate) return [.. _asked]; }
    }

    public Task<MusicVideoHttpReply> GetAsync(Uri url, IReadOnlyDictionary<string, string> headers, CancellationToken ct)
    {
        Assert.Equal("www.youtube.com", url.Host);
        Assert.Equal("/oembed", url.AbsolutePath);
        var id = url.AbsoluteUri[^11..];
        int code;
        lock (_gate)
        {
            _asked.Add(id);
            code = Status.TryGetValue(id, out var status) ? status : 200;
        }
        if (Offline) throw new HttpRequestException("offline");
        return Task.FromResult(new MusicVideoHttpReply(code, "{}"u8.ToArray()));
    }
}

/// <summary>Timers fired by hand.</summary>
internal sealed class DramaTimers
{
    private readonly List<(int Id, double Delay, Action Work)> _pending = [];
    private int _next;

    public IReadOnlyList<(int Id, double Delay, Action Work)> Pending => _pending;

    public Action Add(double delay, Action work)
    {
        var id = ++_next;
        _pending.Add((id, delay, work));
        return () => _pending.RemoveAll(p => p.Id == id);
    }

    public IReadOnlyList<double> Delays => [.. _pending.Select(p => p.Delay)];

    public void FireAll()
    {
        var due = _pending.ToList();
        _pending.Clear();
        foreach (var (_, _, work) in due) work();
    }
}

/// <summary>A drama player that plays when told and reports what it was asked.</summary>
internal sealed class FakeDramaSurface : IKaraokeDramaSurface
{
    public List<string> Events { get; } = [];
    public List<(KaraokeDramaCut Cut, bool SameVideo)> Shown { get; } = [];
    public List<MusicVideoHold> Holds { get; } = [];
    public double Time { get; set; }
    public bool Playing { get; set; }
    public bool Loaded { get; set; } = true;
    public double? Duration { get; set; }

    public void Show(KaraokeDramaCut cut, bool sameVideo)
    {
        Shown.Add((cut, sameVideo));
        Events.Add(sameVideo ? "seek" : "load");
        Time = cut.Start;
    }

    public void Sample(Action<MusicVideoDrift.Sample?, double?> done)
    {
        if (!Loaded)
        {
            done(null, null);
            return;
        }
        done(new MusicVideoDrift.Sample(Time, Playing, false), Duration);
    }

    public void PlayVideo()
    {
        Events.Add("play");
        Playing = true;
    }

    public void PauseVideo()
    {
        Events.Add("pause");
        Playing = false;
    }

    public void NoteHold(MusicVideoHold hold) => Holds.Add(hold);
}

public sealed class KaraokeDramaTests
{
    private double _clock = 1000;
    private DramaTimers _timers = new();
    private static readonly string[] Ids = [.. KaraokeDramas.Reel.Select(d => d.Id)];

    private KaraokeDramaReel MakeReel(int seed = 7, DramaHttp? http = null)
    {
        _timers = new DramaTimers();
        var timers = _timers;
        return new KaraokeDramaReel(http ?? new DramaHttp(), () => _clock, (delay, work) => timers.Add(delay, work), new Random(seed));
    }

    private async Task<KaraokeDramaReel> ActiveReel(int seed = 7, DramaHttp? http = null)
    {
        var reel = MakeReel(seed, http);
        reel.SetActive(true);
        await reel.SettleAsync();
        return reel;
    }

    // ---- The list ----

    [Fact]
    public void TheReelIsTheSixApprovedVideos()
    {
        // Ported from KaraokeDramaTests.swift: testTheReelIsTheSixApprovedVideos
        Assert.Equal(["hMMaBM8An9I", "hoRevaSstRk", "V76hpyni9Ms", "f0pFofzPNt8", "p4M7kTa2vnw", "FZSLWGqF4P0"], Ids);
        Assert.Equal(6, Ids.Distinct().Count());
        foreach (var drama in KaraokeDramas.Reel)
        {
            Assert.True(YouTubeVideoId.IsValid(drama.Id));
            Assert.True(drama.Length > 3600, "each is over an hour long");
            Assert.Equal("www.youtube.com", KaraokeDramas.OEmbedUrl(drama.Id)?.Host);
        }
        Assert.Null(KaraokeDramas.OEmbedUrl("not an id"));
    }

    // ---- Picking ----

    [Fact]
    public void AVideoIsNeverTheOneJustUsed()
    {
        // Ported from KaraokeDramaTests.swift: testAVideoIsNeverTheOneJustUsed
        var rng = new Random(1);
        var seen = new HashSet<string>();
        var last = Ids[0];
        for (var i = 0; i < 600; i++)
        {
            var next = KaraokeDramaPick.Video(Ids, last, rng)!;
            Assert.NotEqual(last, next);
            seen.Add(next);
            last = next;
        }
        Assert.Equal(Ids.ToHashSet(), seen);
    }

    [Fact]
    public void TheOnlyVideoLeftIsPickedEvenAfterItself()
    {
        // Ported from KaraokeDramaTests.swift: testTheOnlyVideoLeftIsPickedEvenAfterItself
        var rng = new Random(2);
        Assert.Equal(Ids[3], KaraokeDramaPick.Video([Ids[3]], Ids[3], rng));
        Assert.Null(KaraokeDramaPick.Video([], null, rng));
    }

    [Fact]
    public void StartPointsAvoidTheFirstAndLastThreeMinutes()
    {
        // Ported from KaraokeDramaTests.swift: testStartPointsAvoidTheFirstAndLastThreeMinutes
        var rng = new Random(3);
        foreach (var drama in KaraokeDramas.Reel)
        {
            var starts = Enumerable.Range(0, 1000).Select(_ => KaraokeDramaPick.Start(drama.Length, rng)).ToList();
            Assert.True(starts.Min() >= 180);
            Assert.True(starts.Max() <= drama.Length - 180);
            var span = drama.Length - 360;
            Assert.True(starts.Min() - 180 < span * 0.02, "spread over the whole video");
            Assert.True(starts.Max() - 180 > span * 0.98);
        }
        Assert.Equal((150.0, 150.0), KaraokeDramaPick.Bounds(300));
        Assert.Equal((0.0, 0.0), KaraokeDramaPick.Bounds(0));
        Assert.Equal((0.0, 0.0), KaraokeDramaPick.Bounds(double.PositiveInfinity));
        Assert.Equal(150, KaraokeDramaPick.Start(300, rng));
    }

    [Fact]
    public void ACutInTheSameVideoLandsElsewhere()
    {
        // Ported from KaraokeDramaTests.swift: testACutInTheSameVideoLandsElsewhere
        var rng = new Random(4);
        var (lower, upper) = KaraokeDramaPick.Bounds(7051);
        for (var i = 0; i < 500; i++)
        {
            var start = KaraokeDramaPick.Start(7051, rng, 1000);
            Assert.True(Math.Abs(start - 1000) >= KaraokeDramaPick.JumpDistance);
            Assert.InRange(start, lower, upper);
        }
    }

    [Fact]
    public void CutsComeEveryTwentyToThirtySecondsAtRandom()
    {
        // Ported from KaraokeDramaTests.swift: testCutsComeEveryTwentyToThirtySecondsAtRandom
        var rng = new Random(5);
        var delays = Enumerable.Range(0, 1000).Select(_ => KaraokeDramaPick.JumpDelay(rng)).ToList();
        Assert.True(delays.Min() >= 20);
        Assert.True(delays.Max() <= 30);
        Assert.True(delays.Min() < 20.5);
        Assert.True(delays.Max() > 29.5);
        Assert.True(delays.Distinct().Count() > 900, "randomised, not a fixed beat");
    }

    [Fact]
    public void AboutHalfTheCutsGoToAnotherVideo()
    {
        // Ported from KaraokeDramaTests.swift: testAboutHalfTheCutsGoToAnotherVideo
        var rng = new Random(6);
        var others = Enumerable.Range(0, 1000).Count(_ => KaraokeDramaPick.CutsToAnotherVideo(5, rng));
        Assert.InRange(others, 400, 600);
        Assert.DoesNotContain(Enumerable.Range(0, 100), _ => KaraokeDramaPick.CutsToAnotherVideo(0, rng));
    }

    // ---- Back-off ----

    [Fact]
    public void FailuresInARowWaitLongerEachTime()
    {
        // Ported from KaraokeDramaTests.swift: testFailuresInARowWaitLongerEachTime
        Assert.Equal(0, KaraokeDramaBackoff.RetryDelay(0));
        Assert.Equal([1.0, 2, 4, 8, 16, 32], Enumerable.Range(1, 6).Select(KaraokeDramaBackoff.RetryDelay));
        Assert.Equal(300, KaraokeDramaBackoff.RetryDelay(10));
        Assert.Equal(300, KaraokeDramaBackoff.RetryDelay(10_000));
        Assert.Equal([120.0, 240, 480, 960], Enumerable.Range(1, 4).Select(KaraokeDramaBackoff.Rest));
        Assert.Equal(1800, KaraokeDramaBackoff.Rest(50));
    }

    // ---- Cropping the captions ----

    [Fact]
    public void TheCropIsAConstant()
    {
        // Ported from KaraokeDramaTests.swift: testTheCropIsAConstant
        Assert.Equal(0.16, KaraokeDramaCrop.CaptionShare);
        Assert.Equal(MusicVideoOverlayMask.TopBand, KaraokeDramaCrop.TitleStrip);
    }

    [Fact]
    public void TheCaptionBandFallsOffTheFootAtEveryShape()
    {
        // Ported from KaraokeDramaTests.swift: testTheCaptionBandFallsOffTheFootAtEveryShape
        (double W, double H)[] screens = [(1920, 1080), (2560, 1080), (3440, 1440), (1470, 956), (1024, 768), (1080, 1920), (5120, 1440), (800, 800)];
        foreach (var (w, h) in screens)
        {
            var rect = KaraokeDramaCrop.PlayerRect(w, h);
            Assert.Equal(16.0 / 9.0, rect.Width / rect.Height, 4);
            Assert.True(rect.X <= 0.0001, $"{w}x{h}: covers the left");
            Assert.True(rect.MaxX >= w - 0.0001, $"{w}x{h}: covers the right");
            Assert.Equal(-KaraokeDramaCrop.TitleStrip, rect.Y);
            Assert.Equal(w / 2, rect.MidX, 4);
            var below = (rect.MaxY - h) / rect.Height;
            Assert.True(below >= 0.16 - 0.0001, $"{w}x{h}: the bottom 16 % is off-screen");
            Assert.True(Math.Abs(rect.Width - w) < 0.001 || Math.Abs(below - 0.16) < 0.0001, $"{w}x{h}: no bigger than needed");
        }
        Assert.Equal(KaraokeRect.Zero, KaraokeDramaCrop.PlayerRect(0, 0));
    }

    [Fact]
    public void SixteenByNineLosesExactlyTheCaptionBand()
    {
        // Ported from KaraokeDramaTests.swift: testSixteenByNineLosesExactlyTheCaptionBand
        var rect = KaraokeDramaCrop.PlayerRect(1920, 1080);
        Assert.Equal((1080 + 76) / 0.84, rect.Height, 3);
        var seen = KaraokeDramaCrop.VisibleShare(1920, 1080);
        Assert.Equal(0.84, seen.MaxY, 4);
        Assert.Equal(76 / rect.Height, seen.Y, 4);
        Assert.True(seen.Width < 1, "the sides are cropped a little");
    }

    [Fact]
    public void TwentyOneByNineLosesMoreAtTheFootAndNothingAtTheSides()
    {
        // Ported from KaraokeDramaTests.swift: testTwentyOneByNineLosesMoreAtTheFootAndNothingAtTheSides
        var rect = KaraokeDramaCrop.PlayerRect(2560, 1080);
        Assert.Equal(0, rect.X, 3);
        Assert.Equal(-76, rect.Y, 3);
        Assert.Equal(2560, rect.Width, 3);
        Assert.Equal(1440, rect.Height, 3);
        var seen = KaraokeDramaCrop.VisibleShare(2560, 1080);
        Assert.Equal(1, seen.Width, 4);
        Assert.Equal((76 + 1080) / 1440.0, seen.MaxY, 4);
        Assert.True(seen.MaxY < 0.84, "the excess comes off the bottom");
    }

    // ---- Fallback order ----

    private static KaraokeBackdropPick Pick(KaraokeBackground background, bool video = false, bool awaiting = false, bool dramas = true,
        bool onScreen = false, bool folder = true) =>
        KaraokeBackdrop.Pick(background, video, awaiting, dramas, onScreen, folder);

    [Fact]
    public void MusicVideoThenDramasThenTheScene()
    {
        // Ported from KaraokeDramaTests.swift: testMusicVideoThenDramasThenTheScene
        Assert.Equal(KaraokeBackdropPick.MusicVideo, Pick(KaraokeBackground.MusicVideo, video: true));
        Assert.Equal(KaraokeBackdropPick.MusicVideo, Pick(KaraokeBackground.MusicVideo, video: true, dramas: true, onScreen: true));
        Assert.Equal(KaraokeBackdropPick.Dramas, Pick(KaraokeBackground.MusicVideo));
        Assert.Equal(KaraokeBackdropPick.Scene, Pick(KaraokeBackground.MusicVideo, dramas: false));
        Assert.Equal(KaraokeBackdropPick.MusicVideoPending, Pick(KaraokeBackground.MusicVideo, awaiting: true));
        Assert.Equal(KaraokeBackdropPick.Dramas, Pick(KaraokeBackground.MusicVideo, awaiting: true, onScreen: true));
        Assert.Equal(KaraokeBackdropPick.MusicVideoPending, Pick(KaraokeBackground.MusicVideo, awaiting: true, dramas: false, onScreen: true));
    }

    [Fact]
    public void DramasAlwaysUseTheCompilations()
    {
        // Ported from KaraokeDramaTests.swift: testDramasAlwaysUseTheCompilations
        Assert.Equal(KaraokeBackdropPick.Dramas, Pick(KaraokeBackground.Dramas));
        Assert.Equal(KaraokeBackdropPick.Dramas, Pick(KaraokeBackground.Dramas, video: true));
        Assert.Equal(KaraokeBackdropPick.Scene, Pick(KaraokeBackground.Dramas, dramas: false));
    }

    [Fact]
    public void TheOtherChoicesAreUnchanged()
    {
        // Ported from KaraokeDramaTests.swift: testTheOtherChoicesAreUnchanged
        Assert.Equal(KaraokeBackdropPick.Scene, Pick(KaraokeBackground.Scene));
        Assert.Equal(KaraokeBackdropPick.Scene, Pick(KaraokeBackground.Scene, video: true));
        Assert.Equal(KaraokeBackdropPick.MyVideos, Pick(KaraokeBackground.MyVideos));
        Assert.Equal(KaraokeBackdropPick.Scene, Pick(KaraokeBackground.MyVideos, folder: false));
        Assert.Equal(KaraokeBackdropPick.Wallpaper, Pick(KaraokeBackground.Wallpaper, video: true));
    }

    [Fact]
    public void DramasIsAStoredChoice()
    {
        // Ported from KaraokeDramaTests.swift: testDramasIsAStoredChoiceAndMusicVideoStaysTheDefault (the key and the
        // order; the default and its saving are in the settings' tests, the panel's rows are the tray's)
        Assert.Equal(KaraokeBackground.Dramas, KaraokeChoices.ParseBackground("dramas"));
        Assert.Equal("dramas", KaraokeBackground.Dramas.Raw());
        Assert.Equal(["musicVideo", "dramas", "scene", "myVideos", "wallpaper"], KaraokeChoices.Backgrounds.Select(b => b.Raw()));
    }

    [Fact]
    public void OnlyOneDisplayPlaysTheDramas()
    {
        // Ported from KaraokeDramaTests.swift: testOnlyOneDisplayPlaysTheDramas
        const string main = "1", other = "2";
        static bool Shows(string? display, string? raised = null, bool here = true, bool picked = false) =>
            KaraokeBackdrop.ShowsDramas(display, raised, here, picked, main);
        Assert.True(Shows(other, raised: other), "the raised karaoke screen");
        Assert.False(Shows(main, raised: other), "and only it");
        Assert.True(Shows(main));
        Assert.False(Shows(other), "all displays show videos: the main one plays");
        Assert.True(Shows(other, picked: true), "the display picked for videos");
        Assert.False(Shows(main, here: false), "where no video shows, the scene");
        Assert.False(Shows(null), "never the Settings preview");
    }

    // ---- The reel ----

    [Fact]
    public async Task OEmbedRefusalsAreSkippedForTheSession()
    {
        // Ported from KaraokeDramaTests.swift: testOEmbedRefusalsAreSkippedForTheSession
        var http = new DramaHttp();
        http.Status[Ids[0]] = 401;
        http.Status[Ids[1]] = 403;
        http.Status[Ids[2]] = 404;
        http.Status[Ids[3]] = 500;
        var reel = await ActiveReel(http: http);
        Assert.Equal(new HashSet<string> { Ids[0], Ids[1], Ids[2] }, reel.Skipped);
        Assert.Equal(Ids.ToHashSet(), http.Asked.ToHashSet());
        Assert.Equal(6, http.Asked.Count);
        for (var song = 0; song < 60; song++)
        {
            reel.SongChanged($"song {song}");
            Assert.DoesNotContain(reel.Cut!.VideoId, reel.Skipped);
        }
        reel.SetActive(false);
        Assert.Null(reel.Cut);
        Assert.False(reel.Available);
        reel.SetActive(true);
        await reel.SettleAsync();
        Assert.Equal(7, http.Asked.Count);
        Assert.True(reel.Available);
    }

    [Fact]
    public async Task OfflineChecksStillLetThePlayerTry()
    {
        // Ported from KaraokeDramaTests.swift: testOfflineChecksStillLetThePlayerTry
        var reel = await ActiveReel(http: new DramaHttp { Offline = true });
        Assert.Empty(reel.Skipped);
        Assert.True(reel.Available);
        Assert.NotNull(reel.Cut);
    }

    [Fact]
    public async Task NothingIsAskedOrPickedWhileOff()
    {
        // Ported from KaraokeDramaTests.swift: testNothingIsAskedOrPickedWhileOff
        var http = new DramaHttp();
        var reel = MakeReel(http: http);
        reel.SongChanged("a song");
        await reel.SettleAsync();
        Assert.Null(reel.Cut);
        Assert.False(reel.Available);
        Assert.Empty(http.Asked);
    }

    [Fact]
    public async Task EachSongGetsAnotherVideoAtARandomPlace()
    {
        // Ported from KaraokeDramaTests.swift: testEachSongGetsAnotherVideoAtARandomPlace
        var reel = await ActiveReel();
        var last = reel.Cut!;
        var starts = new HashSet<int>();
        for (var song = 0; song < 200; song++)
        {
            reel.SongChanged($"song {song}");
            var cut = reel.Cut!;
            Assert.NotEqual(last.VideoId, cut.VideoId);
            var length = KaraokeDramas.Reel.First(d => d.Id == cut.VideoId).Length;
            Assert.InRange(cut.Start, 180, length - 180);
            starts.Add((int)cut.Start);
            last = cut;
        }
        Assert.True(starts.Count > 190);
        reel.SongChanged("song 199");
        Assert.Equal(last, reel.Cut);
    }

    [Fact]
    public async Task RefusedVideosAreSkippedWithAGrowingWaitThenTheScene()
    {
        // Ported from KaraokeDramaTests.swift: testRefusedVideosAreSkippedWithAGrowingWaitThenTheScene
        var reel = await ActiveReel();
        var refused = new List<string>();
        var waits = new List<double>();
        while (reel.Cut is { } cut)
        {
            Assert.DoesNotContain(cut.VideoId, refused);
            refused.Add(cut.VideoId);
            reel.ReportFailure(cut.VideoId, KaraokeDramaFailure.Refused);
            Assert.Null(reel.Cut);
            Assert.False(reel.Available);
            reel.SongChanged($"song {refused.Count}");
            Assert.Null(reel.Cut);
            waits.AddRange(_timers.Delays);
            _timers.FireAll();
        }
        Assert.Equal(Ids.ToHashSet(), refused.ToHashSet());
        Assert.Equal([1.0, 2, 4, 8, 16], waits);
        Assert.Empty(_timers.Pending);
        Assert.False(reel.Available);
        reel.SongChanged("one more");
        Assert.Null(reel.Cut);
    }

    [Fact]
    public async Task OnlyThePartOnScreenCanFail()
    {
        // Ported from KaraokeDramaTests.swift: testOnlyThePartOnScreenCanFail
        var reel = await ActiveReel();
        var cut = reel.Cut!;
        reel.ReportFailure(Ids.First(id => id != cut.VideoId), KaraokeDramaFailure.Refused);
        Assert.Equal(cut, reel.Cut);
        Assert.Empty(reel.Skipped);
        Assert.Empty(_timers.Pending);
    }

    [Fact]
    public async Task VideosThatFailToLoadRestAndComeBack()
    {
        // Ported from KaraokeDramaTests.swift: testVideosThatFailToLoadRestAndComeBack
        var reel = await ActiveReel();
        var waits = new List<double>();
        for (var i = 0; i < 6; i++)
        {
            var cut = reel.Cut!;
            reel.ReportFailure(cut.VideoId, KaraokeDramaFailure.Transient);
            waits.AddRange(_timers.Delays);
            _timers.FireAll();
        }
        Assert.Empty(reel.Skipped);
        Assert.Equal(6, reel.Resting.Count);
        Assert.Null(reel.Cut);
        Assert.Equal([1.0, 2, 4, 8, 16], waits.Take(5));
        Assert.Equal(6, waits.Count);
        Assert.True(waits[5] >= 120 - 31, "until the first video is rested");
        Assert.All(waits, w => Assert.True(w >= 1));
        _clock += waits[5];
        _timers.FireAll();
        var back = reel.Cut!;
        Assert.True(reel.Available);
        reel.NotePlaying(back.VideoId);
        Assert.Equal(0, reel.FailuresInARow);
        Assert.False(reel.Resting.ContainsKey(back.VideoId));
        reel.ReportFailure(back.VideoId, KaraokeDramaFailure.Transient);
        Assert.Equal(1, reel.Resting[back.VideoId].Count);
    }

    [Fact]
    public async Task ACutComesAfterTwentyToThirtySecondsOfPlay()
    {
        // Ported from KaraokeDramaTests.swift: testACutComesAfterTwentyToThirtySecondsOfPlay
        for (var seed = 10; seed < 30; seed++)
        {
            var reel = await ActiveReel(seed);
            for (var i = 0; i < 5; i++)
            {
                var first = reel.Cut!;
                double played = 0;
                while (reel.Cut == first && played < 60)
                {
                    reel.NotePlayed(0.5, first.Start + played);
                    played += 0.5;
                }
                Assert.InRange(played, 20, 30.5);
                var next = reel.Cut!;
                if (next.VideoId == first.VideoId)
                    Assert.True(Math.Abs(next.Start - (first.Start + played - 0.5)) >= KaraokeDramaPick.JumpDistance);
            }
        }
    }

    [Fact]
    public async Task CutsGoToTheSameVideoOrAnother()
    {
        // Ported from KaraokeDramaTests.swift: testCutsGoToTheSameVideoOrAnother
        var reel = await ActiveReel(99);
        int same = 0, other = 0;
        for (var i = 0; i < 200; i++)
        {
            var before = reel.Cut!;
            while (reel.Cut == before) reel.NotePlayed(1, before.Start);
            if (reel.Cut!.VideoId == before.VideoId) same++;
            else other++;
        }
        Assert.True(same > 50);
        Assert.True(other > 50);
    }

    [Fact]
    public async Task ALateTickCountsAsTwoSecondsAtMost()
    {
        // Ported from KaraokeDramaTests.swift: testALateTickCountsAsTwoSecondsAtMost
        var reel = await ActiveReel();
        var cut = reel.Cut!;
        reel.NotePlayed(500, cut.Start);
        reel.NotePlayed(double.PositiveInfinity, cut.Start);
        reel.NotePlayed(-3, cut.Start);
        Assert.Equal(cut, reel.Cut);
    }

    [Fact]
    public async Task ThePlayersLengthNarrowsTheStartPoints()
    {
        // Ported from KaraokeDramaTests.swift: testThePlayersLengthNarrowsTheStartPoints
        var reel = await ActiveReel();
        foreach (var id in Ids) reel.NoteLength(600, id);
        for (var song = 0; song < 50; song++)
        {
            reel.SongChanged($"song {song}");
            Assert.InRange(reel.Cut!.Start, 180, 420);
        }
    }

    // ---- Pausing ----

    [Fact]
    public void TheHoldFollowsTheMusicAndTheWallpaper()
    {
        // Ported from KaraokeDramaTests.swift: testTheHoldFollowsTheMusicAndTheWallpaper
        Assert.Equal(MusicVideoHold.Live, KaraokeDramaPause.Hold(false, true, true));
        Assert.Equal(MusicVideoHold.UserPaused, KaraokeDramaPause.Hold(false, false, true));
        Assert.Equal(MusicVideoHold.WallpaperPaused, KaraokeDramaPause.Hold(true, true, true));
        Assert.Equal(MusicVideoHold.Outgoing, KaraokeDramaPause.Hold(false, true, false));
        foreach (var hold in new[] { MusicVideoHold.UserPaused, MusicVideoHold.WallpaperPaused, MusicVideoHold.Outgoing })
            Assert.True(KaraokeDramaPause.KeepsFrame(hold), $"{hold} keeps the frame on screen");
    }

    private (KaraokeDramaDirector Director, FakeDramaSurface Surface) Director(KaraokeDramaReel reel)
    {
        var surface = new FakeDramaSurface();
        var director = new KaraokeDramaDirector(reel, () => _clock) { Surface = surface };
        return (director, surface);
    }

    /// <summary>Ticks for <paramref name="seconds"/>, the clock moving half a second each.</summary>
    private void Run(KaraokeDramaDirector director, FakeDramaSurface surface, double seconds)
    {
        for (var i = 0; i < (int)(seconds / 0.5); i++)
        {
            _clock += 0.5;
            if (surface.Playing) surface.Time += 0.5;
            director.Tick();
        }
    }

    [Fact]
    public async Task TheVideoPlaysWithTheMusicAndFreezesWhenItStops()
    {
        // Ported from KaraokeDramaTests.swift: testTheVideoPlaysWithTheMusicAndFreezesWhenItStops
        var reel = await ActiveReel();
        var (director, surface) = Director(reel);
        director.Tick();
        Assert.Equal(["load", "play"], surface.Events);
        Run(director, surface, 5);
        director.SetHold(MusicVideoHold.UserPaused);
        Assert.Equal("pause", surface.Events[^1]);
        var paused = surface.Events.Count;
        Run(director, surface, 120);
        Assert.Equal(paused, surface.Events.Count);
        director.SetHold(MusicVideoHold.Live);
        Assert.Equal("play", surface.Events[^1]);
        Assert.Equal(MusicVideoHold.Live, surface.Holds[^1]);
    }

    [Fact]
    public async Task FrozenTimeNeverCountsTowardsTheCut()
    {
        // Ported from KaraokeDramaTests.swift: testFrozenTimeNeverCountsTowardsTheCut
        var reel = await ActiveReel(3);
        var (director, surface) = Director(reel);
        director.Tick();
        var first = reel.Cut!;
        Run(director, surface, 10);
        director.SetHold(MusicVideoHold.WallpaperPaused);
        Run(director, surface, 300);
        Assert.Equal(first, reel.Cut);
        director.SetHold(MusicVideoHold.Live);
        double live = 10;
        while (reel.Cut == first && live < 60)
        {
            Run(director, surface, 0.5);
            live += 0.5;
        }
        Assert.InRange(live, 20, 31.5);
        director.Tick();
        Assert.Equal(2, surface.Shown.Count);
    }

    [Fact]
    public async Task ANewPartWaitsForPlayWhileFrozen()
    {
        // Ported from KaraokeDramaTests.swift: testANewPartWaitsForPlayWhileFrozen
        var reel = await ActiveReel();
        var (director, surface) = Director(reel);
        director.Tick();
        Run(director, surface, 2);
        director.SetHold(MusicVideoHold.UserPaused);
        reel.SongChanged("the next song");
        Run(director, surface, 5);
        Assert.Single(surface.Shown);
        director.SetHold(MusicVideoHold.Live);
        Assert.Equal(2, surface.Shown.Count);
        Assert.Equal(reel.Cut, surface.Shown[^1].Cut);
        Assert.False(surface.Shown[^1].SameVideo);
    }

    [Fact]
    public async Task TheFirstPartLoadsEvenWhilePausedButDoesNotPlay()
    {
        // Ported from KaraokeDramaTests.swift: testTheFirstPartLoadsEvenWhilePausedButDoesNotPlay
        var reel = await ActiveReel();
        var (director, surface) = Director(reel);
        director.SetHold(MusicVideoHold.UserPaused);
        Assert.Equal(["load"], surface.Events);
        Run(director, surface, 5);
        Assert.Equal(["load"], surface.Events);
    }

    [Fact]
    public async Task AFailedPartIsNotPlayedOn()
    {
        // Ported from KaraokeDramaTests.swift: testAFailedPartIsNotPlayedOn
        var reel = await ActiveReel();
        var (director, surface) = Director(reel);
        director.Tick();
        reel.ReportFailure(reel.Cut!.VideoId, KaraokeDramaFailure.Refused);
        surface.Playing = false;
        surface.Events.Clear();
        Run(director, surface, 3);
        Assert.DoesNotContain("play", surface.Events);
    }
}
