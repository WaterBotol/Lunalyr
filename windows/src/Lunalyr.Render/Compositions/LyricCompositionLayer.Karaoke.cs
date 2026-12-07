// Karaoke mode (the Mac's Test Build 178's 39988e5, and Test Builds 180–191's LyricLayerView wiring, re-implemented
// from its behaviour): while the scene asks for it, a synced-lyrics scene draws the karaoke stage over the whole lyric
// layer in place of this layer's own layout, on the wallpaper and the floating lyrics alike, in the look Karaoke ›
// Layout picks. The layout keeps what it has set and draws again as soon as karaoke is off; the interlude orb, credits,
// action words, word symbols and the layout's own backing vocals and translations are not drawn. The opening title
// gives way to karaoke's own title card and corner title, drawn on the wallpaper only (the floating lyrics have none).
// Plain lyrics and status text are drawn as ever.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Render.Scene;
using Vortice.Direct2D1;

namespace Lunalyr.Render.Compositions;

internal abstract partial class LyricCompositionLayer : ISongPacedLayer
{
    private KaraokeStage? _karaoke;
    private KaraokeReadingsMode _karaokeReadings;

    /// <summary>
    /// The song time from which the karaoke stage moves again (its frame clock rests between lines); infinity outside
    /// karaoke, where a synced scene animates throughout.
    /// </summary>
    public double NextMoveAt { get; private set; } = double.PositiveInfinity;

    /// <summary>Whether this frame draws the karaoke stage in the layout's place (synced lyrics with karaoke on).</summary>
    private bool KaraokeShown(in FrameContext frame) =>
        frame.Scene is { Karaoke: true, Style.FloatingTitleOnly: false } && Sheet is { Count: > 0 } && double.IsFinite(frame.SongSeconds);

    /// <summary>The karaoke stage at the frame's song time, and whether anything on it moves.</summary>
    private void DrawKaraoke(ID2D1DeviceContext dc, in FrameContext frame)
    {
        var sheet = Sheet!;
        var scene = SceneShown!;
        var options = scene.KaraokeOptions;
        var time = frame.SongSeconds;
        var stage = _karaoke ??= new KaraokeStage();
        if (options.Readings != _karaokeReadings)
        {
            // The lines' readings are set again.
            stage.Reset();
            _karaokeReadings = options.Readings;
        }
        stage.Prepare(sheet.Lines, _karaokeText ??= KaraokeTextOf, ownFace: !options.UsesLyricFont);
        var size = BoxSize;
        var lyricScale = scene.Style.SizeFraction / ViewportMetrics.NeutralSizeFraction;
        // The floating lyrics set the lines at their own text size (their window is sized around it).
        var floating = scene.Style.FloatingTextSize is not null;
        var type = floating ? KaraokeLayout.FloatingTypeSize(BaseSize) : KaraokeLayout.TypeSize(size.Y, lyricScale);
        var look = KaraokeLooks.Drawn(options.Look);
        Vector4? rest = null, sung = null;
        if (look == KaraokeLook.Scroll)
        {
            // Scroll draws the layer's lyric colours as picked.
            var ink = InkAt(time).Base;
            rest = LyricInks.Vector(ink.Rest);
            sung = LyricInks.Vector(ink.Sung);
        }
        var karaokeFrame = new KaraokeFrame(new Vector2(BoxInset), size, type, look, ReduceMotion, rest, sung, KaraokeLayout.Scale(lyricScale));
        stage.Draw(dc, Kit!, karaokeFrame, time);
        var moving = stage.Schedule.Moves(time, look);
        var next = stage.Schedule.NextActive(time, look);
        // The title card and corner title, and what Karaoke draws over its lyrics, are the wallpaper's alone.
        if (!floating)
        {
            var title = new KaraokeTitleFrame(scene.Title ?? "", scene.Artist ?? "", options.Title, options.Corner);
            if (!string.IsNullOrWhiteSpace(title.Title))
            {
                stage.DrawTitle(dc, Kit!, karaokeFrame, title, time);
                moving |= KaraokeTitle.Moves(time, stage.FirstAppear, options.Title);
                next = Math.Min(next, KaraokeTitle.NextMove(time, stage.FirstAppear, options.Title));
            }
            DrawKaraokeOverlays(dc, frame, karaokeFrame, ref moving, ref next);
        }
        IsAnimating = frame.IsPlaying && moving;
        NextMoveAt = next;
    }

    /// <summary>
    /// What Karaoke draws over its lyrics on the wallpaper (the score, its cards and cheers: LyricCompositionLayer.KaraokeOverlays.cs),
    /// after the stage and title; it says whether it moves this frame and when it next does.
    /// </summary>
    partial void DrawKaraokeOverlays(ID2D1DeviceContext dc, in FrameContext frame, in KaraokeFrame stage, ref bool moving, ref double nextMove);

    private KaraokeTextSource? _karaokeText;

    /// <summary>
    /// Line <paramref name="row"/>'s karaoke text: Settings' "In place of the line" still replaces it; otherwise its
    /// reading goes under it when Karaoke › Readings romanises.
    /// </summary>
    private KaraokeText KaraokeTextOf(int row) =>
        KaraokeText.For(Sheet!.Lines[row], WordReadingList(row), ReadingOf(row),
                        KaraokeText.DisplayFor(ReadingDisplay, SceneShown?.KaraokeOptions.Readings ?? KaraokeReadingsMode.Off));

    /// <summary>Lets go of the karaoke stage's song (it is taken in again when next drawn).</summary>
    private void InvalidateKaraoke() => _karaoke?.Reset();

    /// <summary>Lets go of the karaoke stage's device resources.</summary>
    private void ReleaseKaraoke()
    {
        _karaoke?.Dispose();
        _karaoke = null;
    }
}
