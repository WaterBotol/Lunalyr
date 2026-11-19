using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Motion;
using Lunalyr.Render.Diagnostics;
using Lunalyr.Render.Engine;
using Lunalyr.Render.Scene;
using Vortice.Mathematics;

namespace Lunalyr.Render.Tests;

/// <summary>
/// The engine's lyric scene cross-fades over the Mac's LyricSceneMemory: a song change, a better source on another line
/// and a seek fade the old stage out (drawn once, as it last stood) while the new one comes in; nothing else does.
/// </summary>
public sealed class LyricSceneFaderTests
{
    private const int Size = 64;

    private static SceneSnapshot Song(string track, params (string Text, double Start)[] lines) => new()
    {
        TrackKey = track,
        Title = track,
        Lyrics = new LyricResult.Synced(lines.Select(l => new LyricLine { Text = l.Text, Start = l.Start, End = l.Start + 3 }).ToList(),
                                        new LyricProvenance("Line", "Fixture")),
    };

    private sealed class Run(OffscreenSurface surface)
    {
        public readonly LyricSceneFader Fader = new();
        public readonly List<(SceneSnapshot Scene, double Time)> Captured = [];

        /// <summary>One frame: returns the incoming presence.</summary>
        public double Frame(SceneSnapshot scene, double song, double wall, bool playing = true)
        {
            var dc = surface.Context;
            dc.BeginDraw();
            var frame = new FrameContext
            {
                Dc = dc, DWrite = surface.DWrite, D2DFactory = surface.Factory, Size = new System.Numerics.Vector2(Size, Size),
                Scale = 1, WallSeconds = wall, SongSeconds = song, IsPlaying = playing, Scene = scene, DeltaSeconds = 0,
            };
            var incoming = Fader.Draw(frame, 1, (previous, time) =>
            {
                Captured.Add((previous.Scene, time));
                return LyricSceneFader.Capture(dc, Size, Size, () =>
                {
                    using var brush = dc.CreateSolidColorBrush(new Color4(1, 1, 1, 1));
                    dc.FillRectangle(new Vortice.RawRectF(0, 0, Size, Size), brush);
                });
            });
            dc.EndDraw().CheckError();
            Fader.Drew(frame);
            return incoming;
        }
    }

    [Fact]
    public void ANewSongFadesTheOldStageOutAndTheNewOneIn()
    {
        using var surface = new OffscreenSurface(Size, Size);
        var run = new Run(surface);
        var a = Song("a", ("one", 1), ("two", 5));
        var b = Song("b", ("three", 1));
        Assert.Equal(1, run.Frame(a, 2, 10));
        Assert.Equal(1, run.Frame(a, 2.1, 10.1));
        Assert.Empty(run.Captured);

        var incoming = run.Frame(b, 0, 10.2);
        Assert.InRange(incoming, 0, 0.5);
        Assert.Single(run.Captured);
        Assert.Same(a, run.Captured[0].Scene);
        Assert.Equal(2.1, run.Captured[0].Time, 6);
        Assert.True(run.Fader.Fading);

        // It ends, and the picture goes with it.
        for (var wall = 10.25; wall < 12; wall += 0.05) run.Frame(b, wall - 10.2, wall);
        Assert.False(run.Fader.Fading);
        Assert.Equal(1, run.Frame(b, 1.85, 12.05));
        Assert.Single(run.Captured);
    }

    [Fact]
    public void ASeekFadesFromWhereItWas()
    {
        using var surface = new OffscreenSurface(Size, Size);
        var run = new Run(surface);
        var a = Song("a", ("one", 1), ("two", 40));
        run.Frame(a, 5, 100);
        run.Frame(a, 5.1, 100.1);
        // Playing on: no jump.
        run.Frame(a, 5.2, 100.2);
        Assert.Empty(run.Captured);
        // The user drags to 41 s.
        var incoming = run.Frame(a, 41, 100.3);
        Assert.Single(run.Captured);
        Assert.Equal(5.2, run.Captured[0].Time, 6);
        Assert.True(incoming < 1);
    }

    [Fact]
    public void ReadingsAndStatusChangesDoNotFade()
    {
        using var surface = new OffscreenSurface(Size, Size);
        var run = new Run(surface);
        var a = Song("a", ("one", 1));
        run.Frame(a, 2, 10);
        // The same lyrics with readings added, or a new palette: the same scene.
        run.Frame(a with { Readings = new Dictionary<int, string> { [0] = "wan" } }, 2.1, 10.1);
        // Paused (the frame drawn as it paused), a minute with no frames, then on: not a seek.
        run.Frame(a, 2.1, 10.2, playing: false);
        run.Frame(a, 2.1, 70);
        run.Frame(a, 2.2, 70.1);
        Assert.Empty(run.Captured);
    }

    [Fact]
    public void ScenesAreKeyedAsTheMacKeysThem()
    {
        var a = Song("a", ("one", 1));
        Assert.Equal(LyricSceneKind.Synced, LyricSceneFader.KeyOf(a).Kind);
        Assert.Equal(LyricSceneKind.Loading, LyricSceneFader.KeyOf(new SceneSnapshot { TrackKey = "a", Status = "Searching…" }).Kind);
        Assert.Equal(LyricSceneKind.Missing, LyricSceneFader.KeyOf(new SceneSnapshot { TrackKey = "a", Status = "No lyrics", NoneFound = true }).Kind);
        Assert.Equal(LyricSceneKind.Idle, LyricSceneFader.KeyOf(new SceneSnapshot()).Kind);
        Assert.NotEqual(LyricSceneFader.KeyOf(a).Track, LyricSceneFader.KeyOf(Song("b", ("one", 1))).Track);
        Assert.Equal(LyricSceneFader.KeyOf(a), LyricSceneFader.KeyOf(a with { Title = "renamed" }));
    }
}
