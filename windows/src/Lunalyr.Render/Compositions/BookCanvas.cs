// The Book layout's GPU pass (Windows' own): the sheet Direct2D draws (over white) run through the lens over the paper
// and under the room's light (Shaders/Book/page.hlsl), on the same Direct3D device the surface's Direct2D context uses,
// as GpuCanvas does for the effects.

using System.Numerics;
using System.Runtime.InteropServices;
using Lunalyr.Render.Backgrounds.Gpu;
using Vortice.Direct2D1;
using Vortice.Direct3D;
using Vortice.Direct3D11;
using Vortice.DXGI;
using AlphaMode = Vortice.DCommon.AlphaMode;
using PixelFormat = Vortice.DCommon.PixelFormat;

namespace Lunalyr.Render.Compositions;

/// <summary>The page pass's constants (Shaders/Book/page.hlsl), in 16-byte rows.</summary>
[StructLayout(LayoutKind.Sequential, Pack = 4)]
internal struct BookPageConstants
{
    public Vector4 InverseX;
    public Vector4 InverseY;
    public Vector2 Origin;
    public float Em;
    public float Tile;
    public float Grain;
    public float FocusY;
    public float Band;
    public float Far;
    public float Near;
    public float Softest;
    public Vector2 Motion;
    public Vector2 Stage;
    public float PixelScale;
    public float Drift;
    public Vector2 ScanSize;
    public float Sharp;
    public float Padding;
}

/// <summary>
/// The sheet Direct2D draws into, which the page pass reads, and the frame it fills, which Direct2D draws. Made when the
/// layer gets its resources or the frame changes size; a frame updates the constants and draws one triangle.
/// </summary>
internal sealed unsafe class BookCanvas : IDisposable
{
    private ID3D11Device? _device;
    private ID3D11DeviceContext? _context;
    private ID3D11VertexShader? _vertex;
    private ID3D11PixelShader? _page;
    private ID3D11Buffer? _constants;
    private ID3D11SamplerState? _clamped;
    private ID3D11SamplerState? _mirrored;
    private ID3D11Texture2D? _scan;
    private ID3D11ShaderResourceView? _scanView;
    private Surface? _sheet;
    private Surface? _frame;
    private readonly ID3D11ShaderResourceView[] _views = new ID3D11ShaderResourceView[2];
    private readonly ID3D11SamplerState[] _samplers = new ID3D11SamplerState[2];

    public int Width { get; private set; }
    public int Height { get; private set; }

    /// <summary>The scan's size in texels; zero when there is none.</summary>
    public Vector2 ScanSize { get; private set; }

    /// <summary>Whether the page pass is here to draw with.</summary>
    public bool Ready => _page is not null && _sheet is not null && _frame is not null;

    /// <summary>The sheet's target: white, the type, highlighters and pencil drawn over it.</summary>
    public ID2D1Bitmap1? Sheet => _sheet?.Bitmap;

    /// <summary>The finished frame, for Direct2D to draw.</summary>
    public ID2D1Bitmap1? Frame => _frame?.Bitmap;

    /// <summary>Takes up the Direct3D device behind <paramref name="dc"/>, and the paper's scan (premultiplied BGRA).</summary>
    public void Create(ID2D1DeviceContext dc, Core.Colour.CoverArt? scan)
    {
        Release();
        using (var d2d = dc.Device)
        using (var d2d2 = d2d.QueryInterface<ID2D1Device2>())
        using (var dxgi = d2d2.DxgiDevice)
            _device = dxgi.QueryInterface<ID3D11Device>();
        _context = _device.ImmediateContext;
        var vertex = GpuShaderLibrary.Bytecode("FullScreen.vs");
        var page = GpuShaderLibrary.Bytecode("Book.page");
        if (vertex is null || page is null) return;
        _vertex = _device.CreateVertexShader(vertex);
        _page = _device.CreatePixelShader(page);
        _constants = _device.CreateBuffer(new BufferDescription((uint)((sizeof(BookPageConstants) + 15) / 16 * 16), BindFlags.ConstantBuffer,
                                                                ResourceUsage.Default));
        _clamped = _device.CreateSamplerState(new SamplerDescription(Vortice.Direct3D11.Filter.MinMagMipLinear, TextureAddressMode.Clamp));
        _mirrored = _device.CreateSamplerState(new SamplerDescription(Vortice.Direct3D11.Filter.MinMagMipLinear, TextureAddressMode.Mirror));
        _samplers[0] = _clamped;
        _samplers[1] = _mirrored;
        // No scan: a texel of mid-grey, so the binding is never empty (the grain is off then).
        uint grey = 0xFF808080;
        var (width, height, pixels) = scan is { } art ? (art.Width, art.Height, art.Pixels) : (1, 1, null);
        fixed (byte* bytes = pixels)
        {
            var data = new SubresourceData(bytes is null ? &grey : bytes, (uint)(width * 4));
            _scan = _device.CreateTexture2D(new Texture2DDescription(Format.B8G8R8A8_UNorm, (uint)width, (uint)height, 1, 1,
                BindFlags.ShaderResource, ResourceUsage.Immutable), [data]);
        }
        _scanView = _device.CreateShaderResourceView(_scan);
        ScanSize = scan is null ? default : new Vector2(width, height);
    }

    /// <summary>Makes the textures <paramref name="width"/> × <paramref name="height"/> pixels (no-op when they already are).</summary>
    public void Resize(ID2D1DeviceContext dc, int width, int height)
    {
        if (_device is null || _page is null) return;
        width = Math.Max(1, width);
        height = Math.Max(1, height);
        if (_sheet is not null && width == Width && height == Height) return;
        ReleaseSurfaces();
        _sheet = new Surface(_device, dc, width, height, AlphaMode.Premultiplied, BitmapOptions.Target, renders: false);
        _frame = new Surface(_device, dc, width, height, AlphaMode.Ignore, BitmapOptions.None, renders: true);
        Width = width;
        Height = height;
    }

    /// <summary>Fills the frame with the page pass. Direct2D must have finished drawing the sheet (flushed) first.</summary>
    public void Draw(in BookPageConstants constants)
    {
        if (_context is null || _vertex is null || _constants is null || _page is null || _sheet is null || _frame?.Target is null
            || _scanView is null) return;
        var context = _context;
        context.UpdateSubresource(in constants, _constants);
        context.OMSetRenderTargets(_frame.Target, null);
        context.RSSetViewport(0, 0, Width, Height, 0, 1);
        context.RSSetState(null);
        context.OMSetBlendState(null);
        context.OMSetDepthStencilState(null, 0);
        context.IASetInputLayout(null);
        context.IASetPrimitiveTopology(PrimitiveTopology.TriangleList);
        context.VSSetShader(_vertex);
        context.GSSetShader(null);
        _views[0] = _sheet.View;
        _views[1] = _scanView;
        context.PSSetShaderResources(0, 2, _views);
        context.PSSetSamplers(0, 2, _samplers);
        context.PSSetConstantBuffer(0, _constants);
        context.PSSetShader(_page);
        context.Draw(3, 0);
        // Let go of the sheet as an input and the frame as a target, so Direct2D can draw to and read them again.
        _views[0] = null!;
        _views[1] = null!;
        context.PSSetShaderResources(0, 2, _views);
        context.UnsetRenderTargets();
    }

    private void ReleaseSurfaces()
    {
        _sheet?.Dispose(); _sheet = null;
        _frame?.Dispose(); _frame = null;
        Width = Height = 0;
    }

    public void Release()
    {
        ReleaseSurfaces();
        _scanView?.Dispose(); _scanView = null;
        _scan?.Dispose(); _scan = null;
        _samplers[0] = null!;
        _samplers[1] = null!;
        _clamped?.Dispose(); _clamped = null;
        _mirrored?.Dispose(); _mirrored = null;
        _constants?.Dispose(); _constants = null;
        _page?.Dispose(); _page = null;
        _vertex?.Dispose(); _vertex = null;
        _context?.Dispose(); _context = null;
        _device?.Dispose(); _device = null;
        ScanSize = default;
    }

    public void Dispose() => Release();

    /// <summary>A texture the page pass reads or fills, and Direct2D's view of it.</summary>
    private sealed class Surface : IDisposable
    {
        public Surface(ID3D11Device device, ID2D1DeviceContext dc, int width, int height, AlphaMode alpha, BitmapOptions options,
                       bool renders)
        {
            Texture = device.CreateTexture2D(new Texture2DDescription(Format.B8G8R8A8_UNorm, (uint)width, (uint)height, 1, 1,
                BindFlags.RenderTarget | BindFlags.ShaderResource));
            View = device.CreateShaderResourceView(Texture);
            if (renders) Target = device.CreateRenderTargetView(Texture);
            using var surface = Texture.QueryInterface<IDXGISurface>();
            Bitmap = dc.CreateBitmapFromDxgiSurface(surface, new BitmapProperties1(new PixelFormat(Format.B8G8R8A8_UNorm, alpha), 96, 96, options));
        }

        public ID3D11Texture2D Texture { get; }
        public ID3D11ShaderResourceView View { get; }
        public ID3D11RenderTargetView? Target { get; }
        public ID2D1Bitmap1 Bitmap { get; }

        public void Dispose()
        {
            Bitmap.Dispose();
            Target?.Dispose();
            View.Dispose();
            Texture.Dispose();
        }
    }
}
