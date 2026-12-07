// Karaoke mode's "My Videos" background (the Mac's KaraokeVideoLoop, 8685563; Lunalyr's own lines): the owner's own folder
// of clips, played one after another in a shuffled order, round and round (KaraokeVideoFolder.Order), filling the frame
// (cropped), always muted: only each file's video stream is ever read, and nothing here opens an audio device. The folder
// is read again at the end of each pass, so clips added or removed are noticed. A whole pass of files that can't play stops
// the loop. Windows' differences: decoded by Media Foundation on a worker thread (as LoopingVideo, on the surface's GPU when
// it can); the video's clock moves only while the layer is drawn, so a paused, covered or hidden wallpaper holds it, and
// Reduce Motion holds it on its frame (the Mac pauses it); the scene shows until the first picture, and if nothing plays.

using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.Backdrop;
using Lunalyr.Core.Logging;
using Lunalyr.Platform.Media;
using Lunalyr.Render.Pacing;
using Lunalyr.Render.Scene;
using SharpGen.Runtime;
using Vortice.Direct2D1;
using Vortice.Direct3D11;
using Vortice.DirectWrite;
using Vortice.DXGI;
using AlphaMode = Vortice.DCommon.AlphaMode;
using PixelFormat = Vortice.DCommon.PixelFormat;

namespace Lunalyr.Render.Backgrounds;

/// <summary>Creates <see cref="KaraokeVideosLayer"/>s, id <c>karaoke.videos.&lt;scene&gt;</c> (the scene shows until a video does).</summary>
public sealed class KaraokeVideosLayerFactory(KaraokeScene scene, BackgroundOptions? options = null, Logger? log = null) : IRenderLayerFactory
{
    public static string IdFor(KaraokeScene scene) => "karaoke.videos." + scene.Raw();

    public string Id => IdFor(scene);

    public IRenderLayer Create()
    {
        var logger = log ?? Logger.Null;
        var settings = options ?? BackgroundOptions.Default;
        return new KaraokeVideosLayer(new KaraokeSceneLayer(scene, settings, logger), settings, logger);
    }
}

/// <summary>The folder's videos, filled and muted, under the shared scrim and text backing.</summary>
public sealed class KaraokeVideosLayer : IRenderLayer, IFirstFrameLayer
{
    private readonly KaraokeSceneLayer _scene;
    private readonly BackgroundOptions _options;
    private readonly Logger _log;
    private readonly WallpaperShadeDrawer _shade;
    private readonly KaraokeVideoSequence _video;
    private Vector2 _size;
    private bool _ready;
    private bool _failed;

    internal KaraokeVideosLayer(KaraokeSceneLayer scene, BackgroundOptions options, Logger log)
    {
        _scene = scene;
        _options = options;
        _log = log;
        _shade = new WallpaperShadeDrawer(options);
        _video = new KaraokeVideoSequence(log.Render);
    }

    public bool IsAnimating => true;

    public TransitionGate Gate => TransitionGate.Video;

    /// <summary>A picture is up, or none will come (the scene shows instead).</summary>
    public bool HasFirstFrame => _video.First || _video.Stopped;

    public void CreateResources(ID2D1DeviceContext dc, IDWriteFactory dwrite, Vector2 size, float scale)
    {
        ReleaseResources();
        _size = size;
        _scene.CreateResources(dc, dwrite, size, scale);
        _shade.CreateResources(dc, size, scale);
        _ready = true;
        _failed = false;
    }

    public void Resize(Vector2 size, float scale)
    {
        _size = size;
        _scene.Resize(size, scale);
        _shade.Resize(size, scale);
    }

    public void Render(in FrameContext frame)
    {
        if (!_ready || _failed) return;
        try
        {
            var folder = frame.Scene.KaraokeBackdrop.VideoFolder;
            if (folder != _video.Folder) _video.Restart(folder);
            _video.Advance(frame.Dc, frame.DeltaSeconds, hold: _options.ReduceMotion || frame.Scene.ReduceMotion);
            if (_video.Frame is not { } bitmap)
            {
                _scene.Render(frame);
                return;
            }
            var (x, y, w, h) = WallpaperPlacements.Frame(_video.Width, _video.Height, _size.X, _size.Y, WallpaperPlacement.Fill);
            frame.Dc.DrawBitmap(bitmap, new Vortice.RawRectF((float)x, (float)y, (float)(x + w), (float)(y + h)), 1,
                InterpolationMode.Linear, new Vortice.RawRectF(0, 0, _video.Width, _video.Height), null);
            _shade.Draw(frame, Core.Colour.LyricLegibility.UnknownBackdropLuminance);
        }
        catch (SharpGenException ex)
        {
            _failed = true;
            _log.Render.Warn("Karaoke videos: drawing failed; waiting for new resources.", ex);
        }
    }

    public void ReleaseResources()
    {
        _video.Release();
        _scene.ReleaseResources();
        _shade.ReleaseResources();
        _ready = false;
    }

    public void Dispose()
    {
        ReleaseResources();
        _video.Dispose();
        _scene.Dispose();
        _shade.Dispose();
    }
}

/// <summary>
/// The folder's videos one after another, decoded on a worker thread into a short queue; the newest frame due by the
/// sequence's own clock is copied into a texture of its own. Not thread-safe: one thread draws.
/// </summary>
internal sealed class KaraokeVideoSequence(CategoryLogger log) : IDisposable
{
    private const int QueueLength = 2;

    private readonly Queue<(VideoFrame Frame, int Width, int Height)> _queue = new();
    private readonly Lock _gate = new();
    private readonly SemaphoreSlim _space = new(QueueLength, QueueLength);
    private Thread? _worker;
    private volatile bool _stopping;
    private volatile bool _stopped;
    private CancellationTokenSource _wake = new();

    private ID3D11Device? _device;
    private ID3D11Texture2D? _texture;
    private ID2D1Bitmap1? _bitmap;
    private double _clock;

    /// <summary>The folder played (null: none).</summary>
    public string? Folder { get; private set; }

    public bool First { get; private set; }

    /// <summary>Nothing plays: no folder, no videos in it, or a whole pass of them couldn't be played.</summary>
    public bool Stopped => _stopped || Folder is null;

    public ID2D1Bitmap1? Frame => First ? _bitmap : null;

    public int Width { get; private set; }

    public int Height { get; private set; }

    /// <summary>A new folder starts again (and is the only thing that restarts a loop that stopped).</summary>
    public void Restart(string? folder)
    {
        Stop();
        Folder = folder;
        _stopped = false;
    }

    /// <summary>
    /// Starts decoding on <paramref name="dc"/>'s device if it hasn't, moves the clock on by <paramref name="delta"/>
    /// (not while <paramref name="hold"/> once a frame shows) and takes the newest frame now due.
    /// </summary>
    public void Advance(ID2D1DeviceContext dc, double delta, bool hold)
    {
        if (Folder is null || _stopped && _queue.Count == 0) return;
        if (_worker is null) Start(dc);
        if (!(hold && First)) _clock += Math.Max(0, delta);
        (VideoFrame Frame, int Width, int Height) due = default;
        var found = false;
        lock (_gate)
        {
            while (_queue.Count > 0 && (!First ? !found : _queue.Peek().Frame.Time <= _clock))
            {
                if (found) due.Frame.Dispose();
                due = _queue.Dequeue();
                found = true;
                _space.Release();
            }
        }
        if (!found) return;
        using (due.Frame) Show(dc, due.Frame, due.Width, due.Height);
    }

    private void Show(ID2D1DeviceContext dc, VideoFrame frame, int width, int height)
    {
        if (_texture is null || _bitmap is null || width != Width || height != Height)
        {
            _bitmap?.Dispose();
            _texture?.Dispose();
            Width = width;
            Height = height;
            _texture = _device!.CreateTexture2D(new Texture2DDescription
            {
                Width = (uint)width, Height = (uint)height, MipLevels = 1, ArraySize = 1, Format = Format.B8G8R8A8_UNorm,
                SampleDescription = new SampleDescription(1, 0), Usage = ResourceUsage.Default, BindFlags = BindFlags.ShaderResource,
            });
            using var surface = _texture.QueryInterface<IDXGISurface>();
            // Alpha ignored: a video is opaque whatever its decoder writes there.
            _bitmap = dc.CreateBitmapFromDxgiSurface(surface,
                new BitmapProperties1(new PixelFormat(Format.B8G8R8A8_UNorm, AlphaMode.Ignore), 96, 96, BitmapOptions.None));
        }
        var context = _device!.ImmediateContext;
        if (frame.Texture != 0)
        {
            using var source = new ID3D11Texture2D(frame.Texture);
            source.AddRef();
            context.CopySubresourceRegion(_texture, 0, 0, 0, 0, source, frame.Subresource, new Vortice.Mathematics.Box(0, 0, 0, width, height, 1));
        }
        else
        {
            unsafe
            {
                if (frame.Pixels is not null) context.UpdateSubresource(_texture, 0, null, (IntPtr)frame.Pixels, (uint)frame.Pitch, 0);
            }
        }
        if (!First)
        {
            First = true;
            _clock = frame.Time;
        }
    }

    private void Start(ID2D1DeviceContext dc)
    {
        using (var d2d = dc.Device)
        using (var d2d2 = d2d.QueryInterfaceOrNull<ID2D1Device2>())
        using (var dxgi = d2d2?.DxgiDevice)
            _device = dxgi?.QueryInterfaceOrNull<ID3D11Device>();
        using (var multithread = _device?.QueryInterfaceOrNull<ID3D11Multithread>()) multithread?.SetMultithreadProtected(true);
        if (_device is null)
        {
            _stopped = true;
            return;
        }
        var device = _device.NativePointer;
        var folder = Folder!;
        if (_wake.IsCancellationRequested)
        {
            _wake.Dispose();
            _wake = new CancellationTokenSource();
        }
        _stopping = false;
        _worker = new Thread(() => Decode(folder, device)) { IsBackground = true, Name = "Lunalyr karaoke videos", Priority = ThreadPriority.BelowNormal };
        _worker.Start();
    }

    /// <summary>The worker: each pass's videos in turn, their frames following on in time, until stopped.</summary>
    private void Decode(string folder, nint device)
    {
        var random = new Random();
        var queue = new Queue<string>();
        string? last = null;
        int failures = 0, passLength = 0;
        double offset = 0;
        while (!_stopping)
        {
            if (queue.Count == 0)
            {
                var pass = KaraokeVideoFolder.Order(KaraokeVideoFolder.Videos(folder), last, random);
                foreach (var video in pass) queue.Enqueue(video);
                passLength = pass.Count;
            }
            if (queue.Count == 0 || failures >= Math.Max(1, passLength))
            {
                log.Info(queue.Count == 0 ? "Karaoke videos: the folder has no videos to play." : "Karaoke videos: none of the folder's videos could be played.");
                _stopped = true;
                return;
            }
            var path = queue.Dequeue();
            last = path;
            using var reader = VideoReader.Open(path, device, out var error);
            if (reader is null)
            {
                failures++;
                log.Warn($"Karaoke videos: \"{Path.GetFileName(path)}\" can't be played ({error ?? "Media Foundation couldn't open it"}).");
                continue;
            }
            double first = double.NaN, end = 0, previous = 0;
            var empty = 0;
            var played = false;
            while (!_stopping)
            {
                var read = reader.Read(out var frame);
                if (read == VideoRead.Frame)
                {
                    empty = 0;
                    if (double.IsNaN(first)) first = frame.Time;
                    previous = end;
                    end = frame.Time;
                    // This video's frames follow on from the last one's end.
                    frame.Time += offset - first;
                    if (!Enqueue(frame, reader.Width, reader.Height)) return;
                    played = true;
                    continue;
                }
                if (read == VideoRead.Nothing && ++empty <= 1000) continue;
                break;
            }
            if (played)
            {
                failures = 0;
                var step = end - previous;
                offset += Math.Max(0, end - first) + (step > 0 && step < 1 ? step : 1.0 / 30);
            }
            else
            {
                failures++;
            }
        }
    }

    private bool Enqueue(VideoFrame frame, int width, int height)
    {
        var wake = _wake.Token;
        while (!_stopping)
        {
            bool room;
            try
            {
                room = _space.Wait(200, wake);
            }
            catch (OperationCanceledException)
            {
                break;
            }
            if (!room) continue;
            if (_stopping)
            {
                _space.Release();
                break;
            }
            lock (_gate) _queue.Enqueue((frame, width, height));
            return true;
        }
        frame.Dispose();
        return false;
    }

    private void Stop()
    {
        _stopping = true;
        _wake.Cancel();
        _worker?.Join(3000);
        _worker = null;
        lock (_gate)
        {
            while (_queue.Count > 0)
            {
                _queue.Dequeue().Frame.Dispose();
                _space.Release();
            }
        }
        First = false;
        _clock = 0;
    }

    /// <summary>Stops the decoder and lets go of the device's resources; the next <see cref="Advance"/> starts again.</summary>
    public void Release()
    {
        Stop();
        _bitmap?.Dispose();
        _bitmap = null;
        _texture?.Dispose();
        _texture = null;
        _device?.Dispose();
        _device = null;
    }

    public void Dispose()
    {
        Release();
        _space.Dispose();
        _wake.Dispose();
    }
}
