// What Karaoke draws over its lyrics (U6 and U7), drawn offscreen through the lyric layer: the end card and the strip
// over a song, and the Cheer pad's floats up the lane at the right edge. The scoring here is a fake holding fixed
// values; nothing listens and nothing plays.

using System.Numerics;
using Lunalyr.Core.Karaoke.CheerPad;
using Lunalyr.Core.Karaoke.Night;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Logging;
using Lunalyr.Platform.Readings;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;

namespace Lunalyr.Render.Compositions.Tests;

[Collection(GpuCollection.Name)]
public sealed class KaraokeOverlaysRenderTests : IDisposable
{
    private const int Width = 960, Height = 540;
    private readonly Offscreen _stage = new(Width, Height);
    private readonly Sink _sink = new();
    private readonly Logger _logger;
    private static readonly Vector4 Background = Fixtures.Night.Base;

    public KaraokeOverlaysRenderTests() => _logger = new Logger(LogLevel.Warn, _sink);

    public void Dispose() => _stage.Dispose();

    private sealed class Sink : ILogSink
    {
        public List<string> Entries { get; } = [];
        public void Write(in LogEntry entry) => Entries.Add(entry.ToString() ?? "");
    }

    /// <summary>Scoring with fixed values.</summary>
    private sealed class FakeScoring : IKaraokeScoring
    {
        public KaraokeScoringStatus Status { get; init; } = KaraokeScoringStatus.Listening;
        public KaraokeLiveBoard Live { get; init; } = KaraokeLiveBoard.Empty;
        public KaraokeSongResult? Result { get; init; }
        public KaraokeRankingEntry? RankedEntry { get; init; }
        public double? CardStart { get; init; }
        public KaraokeRanking Ranking { get; } = new();
#pragma warning disable CS0067 // never raised: the values never change
        public event EventHandler? Changed;
        public event EventHandler? LiveChanged;
#pragma warning restore CS0067
    }

    private IRenderLayer Layer()
    {
        var layer = new EditorialFactory(IcuWordBreaker.TryCreate(), _logger).Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), 1);
        return layer;
    }

    private byte[] Frame(IRenderLayer layer, SceneSnapshot scene, double time, double wall = 100, bool playing = true)
    {
        _stage.Render(layer, scene, time, wall, 1, Background, playing);
        return _stage.Pixels();
    }

    private static int CardScore(byte[] pixels) => Bright(pixels, 60, Width / 2, 140, 330);

    private static SceneSnapshot CardScene(string song, double cardStart, bool stripShows = true)
    {
        var result = KaraokeSongResult.Of([new("a", 0, "Lead", Score(96))])!;
        var scoring = new FakeScoring { Result = result, CardStart = cardStart, Live = Board(cardStart + 3) };
        var overlay = new KaraokeOverlayState { Scoring = scoring, Night = new KaraokeNight(), StripShows = stripShows };
        return ExtrasFixtures.KaraokeGap() with { Karaoke = true, TrackKey = song, KaraokeOverlay = overlay };
    }

    private static int Bright(byte[] pixels, int fromX, int toX, int fromY, int toY)
    {
        var count = 0;
        for (var y = fromY; y < toY; y++)
        for (var x = fromX; x < toX; x++)
        {
            var i = (y * Width + x) * 4;
            if (pixels[i] + pixels[i + 1] + pixels[i + 2] > 3 * 170) count++;
        }
        return count;
    }

    private static KaraokeScore Score(int total) => new()
    {
        Presence = new(28, KaraokeScoring.PresencePoints),
        Timing = new(24, KaraokeScoring.TimingPoints),
        Steadiness = new(23, KaraokeScoring.SteadinessPoints),
        Expression = new(total - 75, KaraokeScoring.ExpressionPoints),
        Pitch = new(0, 0),
        Details = new KaraokeScoreDetails { VoicedShare = 0.9 },
    };

    private static KaraokeLiveBoard Board(double now)
    {
        var trail = Enumerable.Range(0, 300).Select(i => new KaraokeLivePoint(now - 3 + i * 0.01, 0, 60 + 3 * Math.Sin(i * 0.02))).ToList();
        var state = new KaraokeLiveState { Time = now, Voiced = true, Midi = trail[^1].Midi, Trail = trail };
        return new KaraokeLiveBoard { Mics = [new KaraokeMicLive("a", 0, "Lead", state)] };
    }

    // Ported from KaraokeScoringTests.swift: testViewDraws (the Mac renders the score view at 640 × 360 with the strip
    // and a card at ages 0.5 and 3; here through the lyric layer, checked for the card's score where D3 sets it).
    [Fact]
    public void ViewDraws()
    {
        using var layer = Layer();
        var result = KaraokeSongResult.Of([new("a", 0, "Lead", Score(96))])!;
        const double cardStart = 40;
        var scoring = new FakeScoring { Result = result, CardStart = cardStart, Live = Board(cardStart + 3) };
        var overlay = new KaraokeOverlayState { Scoring = scoring, Night = new KaraokeNight(), StripShows = true };
        var plain = ExtrasFixtures.KaraokeGap() with { Karaoke = true };
        var scene = plain with { KaraokeOverlay = overlay };
        var settled = Frame(layer, scene, cardStart + 3);
        // The score, 400 px at 1080p, left of the middle between its baselines (D3: 655 at 1080p, so about 327 here).
        var score = Bright(settled, 60, Width / 2, 140, 330);
        Assert.True(score > 1500, $"{score} bright pixels of the score");
        using var bare = Layer();
        var without = Frame(bare, plain, cardStart + 3);
        Assert.True(Bright(without, 60, Width / 2, 140, 330) < 200, "nothing there without the card");
        // Early in the card the figures have barely begun.
        using var early = Layer();
        var start = Frame(early, scene, cardStart + 0.5);
        Assert.True(Bright(start, 60, Width / 2, 140, 330) < score, "the score counts up");
        Assert.Empty(_sink.Entries);
    }

    // Windows only: a song left and come back to (Previous) is live again: its new card draws (just begun), not the
    // card it had reached before, leaving.
    [Fact]
    public void ASongComeBackToIsLiveAgain()
    {
        using var layer = Layer();
        const double cardStart = 40;
        var first = CardScore(Frame(layer, CardScene("a", cardStart), cardStart + 3, wall: 100));
        Assert.True(first > 1500, $"{first} bright pixels of the first song's card");
        var other = ExtrasFixtures.KaraokeGap() with
        {
            Karaoke = true, TrackKey = "b",
            KaraokeOverlay = new KaraokeOverlayState { Scoring = new FakeScoring(), Night = new KaraokeNight(), StripShows = true },
        };
        Frame(layer, other, 5, wall: 100.1);
        var back = CardScore(Frame(layer, CardScene("a", cardStart), cardStart + 0.5, wall: 100.2));
        Assert.True(back < first / 2, $"{back} bright pixels of the card come back to: its own, just begun");
        Assert.Empty(_sink.Entries);
    }

    // Windows only: the scene fader's picture of the scene leaving (the same scene drawn again at no time since) carries
    // the card as it stands, so it leaves with its scene.
    [Fact]
    public void TheLeavingPictureCarriesTheCard()
    {
        using var layer = Layer();
        const double cardStart = 40;
        var scene = CardScene("a", cardStart);
        var first = CardScore(Frame(layer, scene, cardStart + 3, wall: 100));
        var again = CardScore(Frame(layer, scene, cardStart + 3, wall: 100));
        Assert.True(again > first * 0.9, $"{again} bright pixels of the card in the leaving picture, {first} live");
        Assert.Empty(_sink.Entries);
    }

    // Windows only: the card is drawn at a song's end while it stands paused (Stop after each song), and the layer asks for
    // frames to go on moving it (the night stats show only in the pause).
    [Fact]
    public void TheCardDrawsAndMovesWhilePaused()
    {
        using var layer = Layer();
        const double cardStart = 40;
        var paused = Frame(layer, CardScene("a", cardStart, stripShows: false), cardStart + 3, playing: false);
        Assert.True(CardScore(paused) > 1500, $"{CardScore(paused)} bright pixels of the card while paused");
        Assert.True(((LyricCompositionLayer)layer).KaraokeOverlaysAwake, "the overlays want frames while paused");
        Assert.Empty(_sink.Entries);
    }

    // Windows only: a cheer floats up the lane at the right edge, and is gone after its life.
    [Fact]
    public void ACheerFloatsUpTheRightEdge()
    {
        using var layer = Layer();
        var board = new KaraokeCheerBoard();
        board.Add("❤️", KaraokeSongClock.HostNow() - 1);
        var scene = ExtrasFixtures.KaraokeGap() with { Karaoke = true, KaraokeOverlay = new KaraokeOverlayState { Cheers = board } };
        var pixels = Frame(layer, scene, 40);
        var lane = 0;
        for (var y = 0; y < Height; y++)
        for (var x = (int)(Width * 0.85); x < Width; x++)
        {
            var i = (y * Width + x) * 4;
            // The heart is red.
            if (pixels[i + 2] > 150 && pixels[i + 1] < 90 && pixels[i] < 120) lane++;
        }
        Assert.True(lane > 100, $"{lane} red pixels in the lane");
        Assert.Empty(_sink.Entries);
    }
}
