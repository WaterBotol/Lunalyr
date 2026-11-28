// Karaoke mode (the Mac's Test Build 178, from its handoff notes of 29 Nov 2026; the Mac commit 39988e53 is not
// reachable yet): while the scene asks for it, a synced-lyrics scene draws the karaoke stage over the whole lyric layer
// in place of this layer's own layout, on the wallpaper and the floating lyrics alike. The layout keeps what it has
// set and draws again as soon as karaoke is off; the interlude orb, credits, action words, word symbols, backing vocals
// and translations are the layout's and are not drawn. Plain lyrics, status text and the title card are drawn as ever.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Render.Scene;
using Vortice.Direct2D1;

namespace Lunalyr.Render.Compositions;

internal abstract partial class LyricCompositionLayer : ISongPacedLayer
{
    private KaraokeStage? _karaoke;

    /// <summary>
    /// The song time from which the karaoke stage moves again (its frame clock rests between lines); infinity outside
    /// karaoke, where a synced scene animates throughout.
    /// </summary>
    public double NextMoveAt { get; private set; } = double.PositiveInfinity;

    /// <summary>The karaoke stage at the frame's song time, and whether anything on it moves.</summary>
    private void DrawKaraoke(ID2D1DeviceContext dc, in FrameContext frame)
    {
        var sheet = Sheet!;
        var scene = SceneShown!;
        var time = frame.SongSeconds;
        var stage = _karaoke ??= new KaraokeStage();
        stage.Prepare(sheet.Lines, _karaokeText ??= KaraokeTextOf);
        var size = BoxSize;
        var lyricScale = scene.Style.SizeFraction / ViewportMetrics.NeutralSizeFraction;
        // The floating lyrics set the lines at their own text size (their window is sized around it).
        var type = scene.Style.FloatingTextSize is not null ? KaraokeLayout.FloatingTypeSize(BaseSize) : KaraokeLayout.TypeSize(size.Y, lyricScale);
        stage.Draw(dc, Kit!, new KaraokeFrame(new Vector2(BoxInset), size, type, stage.HasReadings, KaraokeFootInset(scene, size)), time);
        IsAnimating = frame.IsPlaying && stage.Schedule.IsActive(time);
        NextMoveAt = stage.Schedule.NextActive(time);
    }

    private Func<int, KaraokeText>? _karaokeText;

    /// <summary>Line <paramref name="row"/>'s karaoke text, with its readings as the scene shows them.</summary>
    private KaraokeText KaraokeTextOf(int row) =>
        KaraokeText.For(Sheet!.Lines[row], WordReadingList(row), ReadingOf(row), ReadingDisplay);

    /// <summary>
    /// How far a title card kept on screen for the whole song lifts the rows: from the layer's foot to the top of the
    /// card's box when it sits low across the rows (<see cref="OpeningTitle.StageFootInset(SizeD, SizeD, double, double, OpeningTitlePlacement, double)"/>
    /// with the whole layer as the stage and the rows' span between the margins); nothing in the floating lyrics, whose
    /// title has a row of its own.
    /// </summary>
    private double KaraokeFootInset(SceneSnapshot scene, Vector2 size)
    {
        if (scene.Style is not { OpeningTitle: true, OpeningTitleKeep: true, FloatingTitleOnly: false, FloatingTextSize: null }
            || string.IsNullOrWhiteSpace(scene.Title) || !(size.X > 0))
            return 0;
        var layer = new SizeD(size.X, size.Y);
        return OpeningTitle.StageFootInset(layer, layer, BaseSize, Scale, scene.Style.OpeningTitlePlacement, KaraokeLayout.Room(size.X) / size.X);
    }

    /// <summary>Lets go of the karaoke stage's song (it is taken in again when next drawn).</summary>
    private void InvalidateKaraoke() => _karaoke?.Reset();

    /// <summary>Lets go of the karaoke stage's device resources.</summary>
    private void ReleaseKaraoke()
    {
        _karaoke?.Dispose();
        _karaoke = null;
    }
}
