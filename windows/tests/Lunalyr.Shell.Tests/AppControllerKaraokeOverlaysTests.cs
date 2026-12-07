using Lunalyr.Core.Karaoke.CheerPad;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Core.Playback;
using Lunalyr.Platform.Windows.Tests.NowPlaying;
using Lunalyr.Render.Scene;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Tests.Fakes;
using Lunalyr.Tests.Shared;

namespace Lunalyr.Shell.Tests;

/// <summary>What each scene carries for Karaoke's overlays (U6 and U7). Silent fakes only; nothing listens or plays.</summary>
public sealed class AppControllerKaraokeOverlaysTests : IAsyncDisposable
{
    private readonly ManualTimeProvider _time = new();
    private readonly FakeMediaSessionSource _source = new();
    private readonly FakeLyricLookup _lyrics = new();
    private readonly FakeRenderer _renderer = new();
    private AppController? _controller;

    public async ValueTask DisposeAsync()
    {
        if (_controller is not null) await _controller.DisposeAsync();
    }

    private AppController Controller(AppSettings settings)
    {
        _controller = new AppController(_source, _lyrics, _renderer, settings, new SongOffsets(), ReadingServices.Basic,
            new PlaybackGuard(), Logger.Null, options: new AppControllerOptions { TimeProvider = _time, ArtworkRetries = [] });
        return _controller;
    }

    private sealed class FakeScoring : IKaraokeScoring
    {
        public KaraokeScoringStatus Status => KaraokeScoringStatus.Waiting;
        public KaraokeLiveBoard Live => KaraokeLiveBoard.Empty;
        public KaraokeSongResult? Result => null;
        public KaraokeRankingEntry? RankedEntry => null;
        public double? CardStart { get; private set; }
        public KaraokeRanking Ranking { get; } = new();
        public event EventHandler? Changed;
#pragma warning disable CS0067 // never raised: the scene doesn't follow the live board
        public event EventHandler? LiveChanged;
#pragma warning restore CS0067

        public void CardAt(double time)
        {
            CardStart = time;
            Changed?.Invoke(this, EventArgs.Empty);
        }
    }

    // Windows only: the scene carries scoring, tonight and the floats while Karaoke is on; the strip shows with Scoring on
    // and a mic picked; a result or a float arriving publishes the scene again; Karaoke off carries nothing.
    [Fact]
    public async Task TheSceneCarriesTheOverlaysWhileKaraokeIsOn()
    {
        var settings = new AppSettings
        {
            Karaoke = true, KaraokeScoring = true, KaraokeMicrophones = [new KaraokeMicPickSetting("usb", Device: "USB Mic")],
        };
        var controller = Controller(settings);
        controller.Start();
        await controller.WhenIdleAsync();
        Assert.Same(KaraokeOverlayState.None, _renderer.Last!.KaraokeOverlay); // nothing wired yet

        var scoring = new FakeScoring();
        var board = new KaraokeCheerBoard();
        controller.UseKaraokeOverlays(scoring, board);
        var overlay = _renderer.Last!.KaraokeOverlay;
        Assert.Same(scoring, overlay.Scoring);
        Assert.Same(board, overlay.Cheers);
        Assert.NotNull(overlay.Night);
        Assert.True(overlay.StripShows);

        var published = _renderer.Scenes.Count;
        scoring.CardAt(40);
        Assert.True(_renderer.Scenes.Count > published, "a card time publishes the scene");
        Assert.NotEqual(overlay.Revision, _renderer.Last!.KaraokeOverlay.Revision);
        published = _renderer.Scenes.Count;
        board.Add("👏", 1000);
        Assert.True(_renderer.Scenes.Count > published, "a float publishes the scene");

        // Scoring off: no strip, no score; the floats still show.
        controller.ApplySettings(settings with { KaraokeScoring = false });
        await controller.WhenIdleAsync();
        overlay = _renderer.Last!.KaraokeOverlay;
        Assert.Null(overlay.Scoring);
        Assert.False(overlay.StripShows);
        Assert.Same(board, overlay.Cheers);

        controller.ApplySettings(settings with { Karaoke = false });
        await controller.WhenIdleAsync();
        Assert.Same(KaraokeOverlayState.None, _renderer.Last!.KaraokeOverlay);

        controller.UseKaraokeOverlays(null, null);
        published = _renderer.Scenes.Count;
        board.Add("🔥", 1001);
        Assert.Equal(published, _renderer.Scenes.Count); // unwired: the board is no longer followed
    }
}
