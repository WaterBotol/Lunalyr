// How bright one wallpaper surface really is behind the lyric stage. Windows' own (the owner, 19 Nov 2026: lyrics murky
// over every wallpaper). The lyrics' light or dark switch took generated wallpapers' brightness from the album colours
// alone, as the Mac's colour field is; Windows' GPU effects are dark scenes whatever the album, and its colour field is
// darker than that estimate, so a pale cover turned the lyrics dark over a dark wallpaper (measured with
// GpuEffectsPreview luma: estimate 0.62, effects 0.01-0.13, patterns 0.34).

using Vortice.DCommon;
using Vortice.Direct2D1;
using Vortice.DXGI;
using Vortice.Mathematics;

namespace Lunalyr.Render.Engine;

/// <summary>
/// Measures the drawn wallpaper behind the lyric stage (the middle 70% x 50% of the surface, before the lyrics are drawn)
/// every <see cref="Interval"/> seconds: the region is copied, scaled down on the GPU and read back one measurement
/// later, so the CPU never waits for the GPU. Render thread only; nothing is allocated per frame.
/// </summary>
internal sealed class StageMeter : IDisposable
{
    /// <summary>Seconds between measurements.</summary>
    public const double Interval = 0.5;

    private const int SampleWidth = 32, SampleHeight = 16;

    private ID2D1DeviceContext? _scaler;
    private ID2D1Bitmap1? _region, _small, _read;
    private SizeI _regionSize;
    private double _next = double.NegativeInfinity;
    private bool _pending;

    /// <summary>The last measurement (WCAG relative luminance, 0-1), or null before the first.</summary>
    public double? Value { get; private set; }

    /// <summary>
    /// Takes a measurement when one is due. <paramref name="dc"/> is drawing into <paramref name="target"/>; the wallpaper is
    /// drawn and the lyrics are not yet.
    /// </summary>
    public void Tick(ID2D1DeviceContext dc, ID2D1Bitmap1 target, int width, int height, double now)
    {
        if (now < _next || width < 8 || height < 8) return;
        _next = now + Interval;
        try
        {
            if (_pending)
            {
                _pending = false;
                Value = ReadBack();
            }
            var region = new SizeI(width * 70 / 100, height * 50 / 100);
            Ensure(dc, region, target.PixelFormat);
            // What has been drawn so far reaches the target before it is copied.
            dc.Flush(out _, out _);
            var left = (width - region.Width) / 2;
            var top = (height - region.Height) / 2;
            _region!.CopyFromBitmap(new System.Drawing.Point(0, 0), target, new Vortice.RawRect(left, top, left + region.Width, top + region.Height));
            _scaler!.Target = _small;
            _scaler.BeginDraw();
            _scaler.DrawBitmap(_region, new Vortice.RawRectF(0, 0, SampleWidth, SampleHeight), 1, InterpolationMode.HighQualityCubic,
                new Vortice.RawRectF(0, 0, region.Width, region.Height), null);
            _scaler.EndDraw().CheckError();
            _scaler.Target = null;
            _read!.CopyFromBitmap(_small!);
            _pending = true;
        }
        catch (SharpGen.Runtime.SharpGenException)
        {
            // A lost device or a resize: tried again a little later (not every frame), the last value kept meanwhile.
            Release();
            _next = now + 5;
        }
    }

    private void Ensure(ID2D1DeviceContext dc, SizeI region, PixelFormat targetFormat)
    {
        if (_scaler is null)
        {
            using var device = dc.Device;
            _scaler = device.CreateDeviceContext(DeviceContextOptions.None);
        }
        var format = new PixelFormat(Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied);
        if (_region is null || _regionSize != region || _region.PixelFormat.AlphaMode != targetFormat.AlphaMode)
        {
            _region?.Dispose();
            // The target's own format, so it can be copied.
            _region = _scaler.CreateBitmap(region, IntPtr.Zero, 0, new BitmapProperties1(targetFormat, 96, 96, BitmapOptions.None));
            _regionSize = region;
        }
        _small ??= _scaler.CreateBitmap(new SizeI(SampleWidth, SampleHeight), IntPtr.Zero, 0, new BitmapProperties1(format, 96, 96, BitmapOptions.Target));
        _read ??= _scaler.CreateBitmap(new SizeI(SampleWidth, SampleHeight), IntPtr.Zero, 0,
            new BitmapProperties1(format, 96, 96, BitmapOptions.CannotDraw | BitmapOptions.CpuRead));
    }

    private unsafe double ReadBack()
    {
        var map = _read!.Map(MapOptions.Read);
        try
        {
            double total = 0;
            for (var y = 0; y < SampleHeight; y++)
            {
                var row = (byte*)map.Bits + y * map.Pitch;
                for (var x = 0; x < SampleWidth; x++)
                {
                    var p = row + x * 4; // BGRA, opaque
                    total += 0.2126 * Linear[p[2]] + 0.7152 * Linear[p[1]] + 0.0722 * Linear[p[0]];
                }
            }
            return Math.Clamp(total / (SampleWidth * SampleHeight), 0, 1);
        }
        finally
        {
            _read.Unmap();
        }
    }

    /// <summary>sRGB channel values to linear light.</summary>
    private static readonly double[] Linear = [.. Enumerable.Range(0, 256).Select(i =>
    {
        var c = i / 255.0;
        return c <= 0.04045 ? c / 12.92 : Math.Pow((c + 0.055) / 1.055, 2.4);
    })];

    /// <summary>Lets go of the GPU objects (device loss, the surface rebuilt); the last value stays until measured again.</summary>
    public void Release()
    {
        _pending = false;
        _next = double.NegativeInfinity;
        _region?.Dispose(); _region = null;
        _small?.Dispose(); _small = null;
        _read?.Dispose(); _read = null;
        _scaler?.Dispose(); _scaler = null;
    }

    public void Dispose() => Release();
}
