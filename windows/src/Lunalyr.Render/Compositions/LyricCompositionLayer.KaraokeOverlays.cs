// What Karaoke draws over its lyrics on the wallpaper (U6 and U7; the Mac's KaraokeScoreLayer and KaraokeCheerLayer in
// LyricLayerView, 0dfd93e and b9f8b37, re-implemented from their behaviour): the scrim, the live strip, the night stats
// and the end card, then the Cheer pad's floats. The score's memory between frames (KaraokeScoreStage) is this layer's;
// tonight's ranges and the floats are shared through the scene (KaraokeOverlayState). Each frame is fed the song, its time
// and play state, the host's wall clock (the one the Cheer pad stamps its floats with) and what scoring holds.
//
// A song change: the scene fader redraws the last scene once, as it last stood, onto a picture it fades out (the Mac
// draws the leaving scene live each frame), while the new scene fades in. That draw is recognised (the last scene drawn,
// at no time since): it draws the score as the stage stands, without feeding it, so the last song's card and stats leave
// in the fading picture, with their scene. Cheers aren't drawn into it: they float on with the live scene. While
// anything here moves the layer stays awake, playing or paused (KaraokeOverlaysAwake, read by the layer's frame pacing).

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.CheerPad;
using Lunalyr.Core.Karaoke.ScoreScreen;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Render.Scene;
using Vortice.Direct2D1;

namespace Lunalyr.Render.Compositions;

internal abstract partial class LyricCompositionLayer
{
    private KaraokeScoreStage? _scoreStage;
    private KaraokeOverlayInk? _overlayInk;
    private SceneSnapshot? _overlayScene;

    /// <summary>
    /// The overlays move on the wall clock even while the song stands still (the card counting up at a song's end, the
    /// night stats, a cheer): the layer wants frames until they settle.
    /// </summary>
    internal bool KaraokeOverlaysAwake { get; private set; }

    partial void DrawKaraokeOverlays(ID2D1DeviceContext dc, in FrameContext frame, in KaraokeFrame stage, ref bool moving, ref double nextMove)
    {
        KaraokeOverlaysAwake = false;
        if (frame.Scene?.KaraokeOverlay is not { } state || ReferenceEquals(state, KaraokeOverlayState.None)) return;
        // The scene fader's picture of the scene leaving: drawn as the stage stands, nothing fed.
        var capture = frame.DeltaSeconds == 0 && ReferenceEquals(frame.Scene, _overlayScene);
        if (!capture) _overlayScene = frame.Scene;
        var wall = KaraokeSongClock.HostNow();
        var w = stage.Size.X;
        var h = stage.Size.Y;
        if (!(w > 1) || !(h > 1)) return;
        var ink = _overlayInk ??= new KaraokeOverlayInk(Kit!.DWrite);
        ink.Ensure(dc);
        var saved = dc.Transform;
        ink.Transform = Matrix3x2.CreateTranslation(stage.Origin) * saved;
        var awake = false;
        try
        {
            if (state is { Scoring: { } scoring, Night: { } night }) awake |= DrawScore(ink, frame, scoring, night, state.StripShows, wall, w, h, !capture);
            if (!capture && state.Cheers is { } cheers) awake |= DrawCheers(ink, frame, stage, cheers, state.StripShows, wall, w, h);
        }
        finally
        {
            dc.Transform = saved;
        }
        if (!awake || capture) return;
        KaraokeOverlaysAwake = true;
        moving = true;
        nextMove = Math.Min(nextMove, frame.SongSeconds);
    }

    private bool DrawScore(KaraokeOverlayInk ink, in FrameContext frame, IKaraokeScoring scoring, Core.Karaoke.Night.KaraokeNight night,
                           bool stripShows, double wall, float w, float h, bool feed)
    {
        var score = _scoreStage ??= new KaraokeScoreStage();
        var song = frame.Scene!.TrackKey;
        var status = scoring.Status.Kind;
        var listening = stripShows && status is not (KaraokeScoringStatusKind.Off or KaraokeScoringStatusKind.NoMicrophone);
        var board = scoring.Live;
        var ranking = scoring.Ranking;
        if (feed)
        {
            score.Feed(new KaraokeScoreStage.Facts
            {
                Song = song, Lines = Sheet?.Lines ?? [], Time = frame.SongSeconds, Playing = frame.IsPlaying, Wall = wall,
                CardStart = scoring.CardStart, Result = scoring.Result, Entry = scoring.RankedEntry, Entries = ranking.Entries,
                TonightSince = ranking.TonightSince, Board = board, Now = DateTimeOffset.Now,
            }, night);
        }
        var shown = score.Frame(board, frame.SongSeconds, wall, listening, ReduceMotion);
        KaraokeScoreDrawing.Scrim(ink, w, h, shown.Scrim);
        Draw(ink, shown, w, h);
        return score.Moves(wall, listening);
    }

    private void Draw(KaraokeOverlayInk ink, KaraokeScoreFrame shown, float w, float h)
    {
        if (shown.Strip is { } strip) KaraokeScoreDrawing.Strip(ink, strip, w, h, ReduceMotion);
        if (shown.Stats is { } stats) KaraokeScoreDrawing.Stats(ink, stats, w, h);
        if (shown.Card is { } card) KaraokeScoreDrawing.Card(ink, card, w, h);
    }

    private bool DrawCheers(KaraokeOverlayInk ink, in FrameContext frame, in KaraokeFrame stage, KaraokeCheerBoard cheers, bool stripShows,
                            double wall, float w, float h)
    {
        if (cheers.End(ReduceMotion) is not { } end || end <= wall) return false;
        var options = frame.Scene!.KaraokeOptions;
        var karaoke = _karaoke;
        var spaced = karaoke is not null && KaraokeCheerLane.Spaced(karaoke.Schedule, _ => karaoke.HasReadings);
        var lyricTop = KaraokeCheerLane.LyricTop(stage.Look, h, stage.LyricScale, spaced, karaoke?.LatestPlan,
                                                 lane: karaoke is not null && karaoke.Schedule.Lane.Items.Count > 0);
        // The corner title sits top right when picked there, and while the strip shows (it moves out of the strip's way).
        var titleTopRight = options.Title is not (KaraokeTitleMode.Off or KaraokeTitleMode.IntroOnly)
                            && (options.Corner == KaraokeTitleCorner.TopTrailing || stripShows);
        var lane = new KaraokeCheerLane(w, h, lyricTop, titleTopRight);
        KaraokeCheerDrawing.Draw(ink, cheers, lane, wall, ReduceMotion);
        return true;
    }
}
