// The karaoke screen's window (the Mac's raised WallpaperWindow, KaraokeScreen.swift, Test Builds 186 and 189; Lunalyr's
// own lines, re-implemented for Win32: a wallpaper under Explorer's desktop icons can't rise above the taskbar, so Windows
// needs a window of its own). A borderless topmost pop-up over one display's whole bounds, taskbar included, holding the
// wallpaper surface of that display (and YouTube's player, when the video plays there) as child windows. It is Lunalyr's
// own (OwnWindows), so it never counts as an app covering the wallpaper or as a full-screen app. It takes clicks, as the
// Mac's raised window does: a click on the TV brings it forward and Esc leaves full screen. No system setting changes.
// NOT VERIFIED LIVE: nothing in development ever shows it (the engine can't draw into it yet; see AppHost.KaraokeScreen.cs).

using System.Runtime.InteropServices;
using static Lunalyr.Platform.Desktop.DesktopNative;

namespace Lunalyr.Platform.Desktop;

/// <summary>One display's karaoke screen. Made, moved and closed on one thread that pumps messages (the UI thread).</summary>
public sealed unsafe class KaraokeScreenWindow : IDisposable
{
    private const string ClassName = "LunalyrKaraokeScreen";
    private const uint WS_EX_TOPMOST = 0x00000008, WM_KEYDOWN = 0x0100, VK_ESCAPE = 0x1B;
    private const uint SWP_NOACTIVATE = 0x0010, SWP_SHOWWINDOW = 0x0040, SWP_HIDEWINDOW = 0x0080;
    private static readonly nint HwndTopmost = -1;
    private static readonly Dictionary<nint, KaraokeScreenWindow> Windows = [];
    private static bool s_registered;

    private nint _hwnd;

    /// <summary>Esc on the raised screen: Full screen off (the Mac's <c>KaraokeScreen.leave</c>).</summary>
    public event EventHandler? Leave;

    /// <summary>The window, to parent the display's wallpaper surface and YouTube's player in; 0 once closed.</summary>
    public nint Handle => _hwnd;

    /// <summary>The display covered now, or null while hidden.</summary>
    public MonitorInfo? Monitor { get; private set; }

    public KaraokeScreenWindow()
    {
        nint inst = GetModuleHandle(null);
        fixed (char* cls = ClassName)
        fixed (char* title = "Lunalyr karaoke screen")
        {
            if (!s_registered)
            {
                var wc = new WNDCLASSEXW { cbSize = sizeof(WNDCLASSEXW), lpfnWndProc = &WindowProc, hInstance = inst, lpszClassName = cls };
                if (RegisterClassEx(&wc) == 0) throw new InvalidOperationException($"RegisterClassEx failed: {Marshal.GetLastPInvokeError()}");
                s_registered = true;
            }
            _hwnd = CreateWindowEx(WS_EX_TOOLWINDOW | WS_EX_TOPMOST, cls, title, WS_POPUP | WS_CLIPSIBLINGS, 0, 0, 1, 1, 0, 0, inst, 0);
        }
        if (_hwnd == 0) throw new InvalidOperationException($"CreateWindowEx failed: {Marshal.GetLastPInvokeError()}");
        Windows[_hwnd] = this;
        OwnWindows.Add(_hwnd);
    }

    /// <summary>Covers <paramref name="monitor"/>'s whole bounds, above the taskbar, without taking the keyboard.</summary>
    public void Show(MonitorInfo monitor)
    {
        if (_hwnd == 0) return;
        Monitor = monitor;
        var b = monitor.Bounds;
        SetWindowPos(_hwnd, HwndTopmost, (int)b.X, (int)b.Y, Math.Max(1, (int)b.Width), Math.Max(1, (int)b.Height),
            SWP_NOACTIVATE | SWP_SHOWWINDOW);
    }

    /// <summary>Back under the desktop icons: the window hides (its children go back to the desktop first).</summary>
    public void Hide()
    {
        if (_hwnd == 0) return;
        Monitor = null;
        SetWindowPos(_hwnd, 0, 0, 0, 0, 0, 0x0001 | 0x0002 | 0x0004 /* NOSIZE | NOMOVE | NOZORDER */ | SWP_NOACTIVATE | SWP_HIDEWINDOW);
    }

    public void Dispose()
    {
        var hwnd = _hwnd;
        if (hwnd == 0) return;
        _hwnd = 0;
        Monitor = null;
        OwnWindows.Remove(hwnd);
        Windows.Remove(hwnd);
        DestroyWindow(hwnd);
    }

    [UnmanagedCallersOnly]
    private static nint WindowProc(nint hwnd, uint msg, nuint w, nint l)
    {
        switch (msg)
        {
            // Nothing of its own to paint: the wallpaper surface fills it.
            case WM_ERASEBKGND:
                return 1;
            case WM_KEYDOWN when w == VK_ESCAPE:
                if (Windows.TryGetValue(hwnd, out var window)) window.Leave?.Invoke(window, EventArgs.Empty);
                return 0;
            // Alt+F4 leaves full screen too; it never closes the window under the app's feet.
            case WM_CLOSE:
                if (Windows.TryGetValue(hwnd, out var closing)) closing.Leave?.Invoke(closing, EventArgs.Empty);
                return 0;
        }
        return DefWindowProc(hwnd, msg, w, l);
    }
}
