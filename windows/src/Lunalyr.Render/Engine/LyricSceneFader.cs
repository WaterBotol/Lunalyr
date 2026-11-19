// The lyric stage's scene cross-fades (the Mac's LyricLayer over LyricSceneMemory, ported to Core/Motion/LyricScenes.cs):
// a new song, a better lyric source showing another line, or a seek fades the old stage out while the new one comes in,
// instead of cutting. The Mac draws the outgoing scene live; a Windows lyric layer holds one scene's caches, so the
// outgoing scene is drawn once, as it last stood, onto a picture that then fades (and, for a song change, softens), which
// for the third of a second it is seen reads the same.

using System.Runtime.CompilerServices;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Motion;
using Lunalyr.Render.Scene;
using Vortice.Direct2D1;
using Vortice.Mathematics;

namespace Lunalyr.Render.Engine;

/// <summary>One surface's scene cross-fades. Render thread only.</summary>
internal sealed class LyricSceneFader : IDisposable
{
    /// <summary>A seek: the song time moved this much further than the wall clock did.</summary>
    public const double JumpAfter = 1.2;

    /// <summary>A leaving song is softened by up to this blur, in DIPs, as it goes.</summary>
    public const float SongBlur = 6;

    private LyricSceneMemory _memory = new();
    private readonly Dictionary<int, ID2D1Bitmap1> _shots = [];
    private readonly HashSet<int> _live = [];
    private Vortice.Direct2D1.Effects.GaussianBlur? _blur;
    private FrameContext? _last;
    private double _lastSong = double.NaN, _lastWall = double.NaN;
    private bool _lastPlaying;
    private LyricClock.Jump? _jump;
    private object? _contentFor;
    private LyricSceneContent _content = new();

    /// <summary>A cross-fade is on screen: keep drawing frames until it ends.</summary>
    public bool Fading => _shots.Count > 0 || _arriving;

    private bool _arriving;

    /// <summary>What the lyric stage shows, as the Mac keys its scenes.</summary>
    public static LyricSceneKey KeyOf(SceneSnapshot scene)
    {
        var track = scene.TrackKey is { } key ? StringComparer.Ordinal.GetHashCode(key) : 0;
        var kind = scene.Lyrics switch
        {
            LyricResult.Synced { Lines.Count: > 0 } => LyricSceneKind.Synced,
            LyricResult.Plain { Lines.Count: > 0 } => LyricSceneKind.Plain,
            _ when scene.NoneFound => LyricSceneKind.Missing,
            _ when !string.IsNullOrWhiteSpace(scene.Status) => LyricSceneKind.Loading,
            _ => LyricSceneKind.Idle,
        };
        var fingerprint = scene.Lyrics is null ? 0 : RuntimeHelpers.GetHashCode(scene.Lyrics);
        return new LyricSceneKey(kind, track, fingerprint);
    }

    /// <summary>
    /// Takes in this frame (the lyric layer's) and draws what is leaving. <paramref name="capture"/> draws the previous
    /// frame, at a song time, onto a new picture (the lyric layer, still holding its scene, draws it once more): that
    /// frame's own scene, backdrop and song-joined time, so the old song's title card is as it was. Returns the incoming
    /// scene's presence, 0…1, to multiply the lyrics' opacity by.
    /// </summary>
    public double Draw(in FrameContext frame, double opacity, Func<FrameContext, double, ID2D1Bitmap1?> capture)
    {
        var dc = frame.Dc;
        var scene = frame.Scene;
        var song = frame.SongSeconds;
        var wall = frame.WallSeconds;
        var (width, height) = (frame.Size.X, frame.Size.Y);
        if (!double.IsFinite(_lastWall) || wall < _lastWall)
        {
            // The first frame, or after the lyrics were not drawn: start afresh, with nothing to fade from. (A long gap
            // between frames is fine: an idle surface keeps its last frame on screen.)
            Reset();
        }
        else if (double.IsFinite(song) && double.IsFinite(_lastSong))
        {
            // Between close frames the song moves with the wall clock while playing. After a gap (an idle surface draws
            // nothing while paused) it may have played or not: a seek is a move unlike either.
            var gap = wall - _lastWall;
            var played = Math.Abs(song - (_lastSong + gap));
            var held = Math.Abs(song - _lastSong);
            var off = gap < 0.5 ? (_lastPlaying ? played : held) : Math.Min(played, held);
            if (off > JumpAfter) _jump = new LyricClock.Jump(_lastSong, song, wall);
        }

        var key = KeyOf(scene);
        if (!ReferenceEquals(_contentFor, scene.Lyrics))
        {
            _contentFor = scene.Lyrics;
            _content = new LyricSceneContent { Lines = scene.Lyrics is LyricResult.Synced synced ? synced.Lines : [] };
        }
        var transition = _memory.Observe(key, _content, double.IsFinite(song) ? song : 0, wall, _jump);

        _live.Clear();
        foreach (var leaving in transition.LeavingScenes)
        {
            var id = leaving.Scene.Id;
            _live.Add(id);
            if (_shots.ContainsKey(id) || _last is not { } last) continue;
            if (capture(last, leaving.Scene.Time) is { } shot) _shots[id] = shot;
        }
        foreach (var id in _shots.Keys.Where(id => !_live.Contains(id)).ToList())
        {
            _shots[id].Dispose();
            _shots.Remove(id);
        }

        foreach (var leaving in transition.LeavingScenes)
        {
            if (!_shots.TryGetValue(leaving.Scene.Id, out var shot)) continue;
            var alpha = (float)(opacity * leaving.Presence);
            if (alpha <= 0.002f) continue;
            dc.Transform = System.Numerics.Matrix3x2.Identity;
            var gone = 1 - leaving.Presence / Math.Max(0.001, leaving.Scene.StartPresence);
            if (leaving.Scene.FadeKind == LyricSceneMemory.Fade.Song && gone > 0.02)
            {
                _blur ??= new Vortice.Direct2D1.Effects.GaussianBlur(dc) { BorderMode = BorderMode.Soft, Optimization = GaussianBlurOptimization.Speed };
                _blur.SetInput(0, shot, true);
                _blur.StandardDeviation = (float)(SongBlur * Math.Clamp(gone, 0, 1));
                dc.PushLayer(new LayerParameters1
                {
                    ContentBounds = new Vortice.RawRectF(0, 0, width, height), MaskTransform = System.Numerics.Matrix3x2.Identity,
                    MaskAntialiasMode = AntialiasMode.PerPrimitive, Opacity = alpha, LayerOptions = LayerOptions1.None,
                }, null!);
                dc.DrawImage(_blur.Output, InterpolationMode.Linear, CompositeMode.SourceOver);
                dc.PopLayer();
            }
            else
            {
                var rect = new Vortice.RawRectF(0, 0, width, height);
                dc.DrawBitmap(shot, rect, alpha, InterpolationMode.Linear, null, null);
            }
        }

        _arriving = transition.IncomingPresence < 1;
        return transition.IncomingPresence;
    }

    /// <summary>After the lyrics are drawn: this frame's scene is the one a change would fade from.</summary>
    public void Drew(in FrameContext frame)
    {
        _last = frame;
        _lastSong = frame.SongSeconds;
        _lastWall = frame.WallSeconds;
        _lastPlaying = frame.IsPlaying;
    }

    /// <summary>The lyrics weren't drawn this frame (hidden, floating elsewhere): no fade carries over.</summary>
    public void Skipped() => _lastWall = double.NaN;

    /// <summary>Draws the previous scene onto a new picture the size of the surface. Null if it couldn't.</summary>
    public static ID2D1Bitmap1? Capture(ID2D1DeviceContext dc, int width, int height, Action draw)
    {
        ID2D1Bitmap1? shot = null;
        ID2D1Image? previous = null;
        var transform = dc.Transform;
        try
        {
            shot = dc.CreateBitmap(new SizeI(width, height), IntPtr.Zero, 0,
                new BitmapProperties1(new Vortice.DCommon.PixelFormat(Vortice.DXGI.Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied),
                                      96, 96, BitmapOptions.Target));
            previous = dc.Target;
            dc.Target = shot;
            dc.Transform = System.Numerics.Matrix3x2.Identity;
            dc.Clear(new Color4(0, 0, 0, 0));
            draw();
            return shot;
        }
        catch (SharpGen.Runtime.SharpGenException)
        {
            shot?.Dispose();
            return null;
        }
        finally
        {
            if (previous is not null)
            {
                dc.Target = previous;
                previous.Dispose();
            }
            dc.Transform = transform;
        }
    }

    private void Reset()
    {
        foreach (var shot in _shots.Values) shot.Dispose();
        _shots.Clear();
        _memory = new LyricSceneMemory();
        _jump = null;
        _arriving = false;
        _last = null;
    }

    /// <summary>The device is going: let the pictures and the blur go.</summary>
    public void Release()
    {
        Reset();
        _lastWall = double.NaN;
        _blur?.Dispose();
        _blur = null;
    }

    public void Dispose() => Release();
}
