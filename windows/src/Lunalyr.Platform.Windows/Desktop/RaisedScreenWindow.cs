// A raised display's window (the Mac's WallpaperWindow lifted to screen-saver level, KaraokeScreen.swift and
// ChatFullScreen.swift, Test Builds 192–203; Lunalyr's own lines, re-implemented for Win32 after KaraokeScreenWindow,
// which is left as it is): a wallpaper under Explorer's desktop icons can't rise above the taskbar, so Windows needs a
// window of its own. A borderless topmost pop-up over one display's whole bounds, taskbar included, that holds that
// display's wallpaper surface as a child window, black behind it (so "Your wallpaper", which can't show through here,
// leaves black). It is Lunalyr's own (OwnWindows), so it never counts as an app covering the wallpaper or as a full-screen
// app. It takes clicks, as the Mac's raised window does: a click brings it forward, and then Esc leaves full screen. No
// system setting changes. Used by the full-screen chat screen. NOT VERIFIED LIVE: nothing in development shows it yet
// (the engine can't draw into it; see AppHost.ChatScreen.cs).

using System.Runtime.InteropServices;
using static Lunalyr.Platform.Desktop.DesktopNative;

namespace Lunalyr.Platform.Desktop;

/// <summary>One raised display. Made, moved and closed on one thread that pumps messages (the UI thread).</summary>
public sealed unsafe partial class RaisedScreenWindow : IDisposable
{
    private const string ClassName = "LunalyrRaisedScreen";
    private const uint WS_EX_TOPMOST = 0x00000008, WM_KEYDOWN = 0x0100, WM_WINDOWPOSCHANGED = 0x0047, VK_ESCAPE = 0x1B;
    private const uint SWP_NOSIZE = 0x0001, SWP_NOMOVE = 0x0002, SWP_NOZORDER = 0x0004, SWP_NOACTIVATE = 0x0010,
        SWP_SHOWWINDOW = 0x0040, SWP_HIDEWINDOW = 0x0080;
    private const int BLACK_BRUSH = 4;
    private static readonly nint HwndTopmost = -1;
    private static readonly Dictionary<nint, RaisedScreenWindow> Windows = [];
    private static bool s_registered;

    private nint _hwnd;

    /// <summary>Esc (or Alt+F4) on the raised screen: out of the mode that raised it.</summary>
    public event EventHandler? Leave;

    /// <summary>
    /// The window moved in the z-order (a click brought it forward): what must stay above it (the chat's header and
    /// sidebar) goes back above it.
    /// </summary>
    public event EventHandler? Restacked;

    /// <summary>The window, to parent the display's wallpaper surface in; 0 once closed.</summary>
    public nint Handle => _hwnd;

    /// <summary>The display covered now, or null while hidden.</summary>
    public MonitorInfo? Monitor { get; private set; }

    /// <param name="title">The window's title (never shown: it has no caption and no taskbar button).</param>
    public RaisedScreenWindow(string title = "Lunalyr raised screen")
    {
        ArgumentNullException.ThrowIfNull(title);
        nint inst = GetModuleHandle(null);
        fixed (char* cls = ClassName)
        fixed (char* name = title)
        {
            if (!s_registered)
            {
                var wc = new WNDCLASSEXW
                {
                    cbSize = sizeof(WNDCLASSEXW), lpfnWndProc = &WindowProc, hInstance = inst, lpszClassName = cls,
                    hbrBackground = GetStockObject(BLACK_BRUSH),
                };
                if (RegisterClassEx(&wc) == 0) throw new InvalidOperationException($"RegisterClassEx failed: {Marshal.GetLastPInvokeError()}");
                s_registered = true;
            }
            _hwnd = CreateWindowEx(WS_EX_TOOLWINDOW | WS_EX_TOPMOST, cls, name, WS_POPUP | WS_CLIPSIBLINGS | WS_CLIPCHILDREN,
                0, 0, 1, 1, 0, 0, inst, 0);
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

    /// <summary>Hidden (its child goes back to the desktop first, by whoever moved it in).</summary>
    public void Hide()
    {
        if (_hwnd == 0) return;
        Monitor = null;
        SetWindowPos(_hwnd, 0, 0, 0, 0, 0, SWP_NOSIZE | SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_HIDEWINDOW);
    }

    /// <summary>Closes it. Whatever was moved into it must be moved out first: closing it closes its children.</summary>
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
            case WM_KEYDOWN when w == VK_ESCAPE:
                if (Windows.TryGetValue(hwnd, out var window)) Raise(window, window.Leave);
                return 0;
            // Alt+F4 leaves full screen too; it never closes the window under the app's feet.
            case WM_CLOSE:
                if (Windows.TryGetValue(hwnd, out var closing)) Raise(closing, closing.Leave);
                return 0;
            case WM_WINDOWPOSCHANGED when ((WINDOWPOS*)l)->flags is var flags && (flags & SWP_NOZORDER) == 0:
                if (Windows.TryGetValue(hwnd, out var moved)) Raise(moved, moved.Restacked);
                break;
        }
        return DefWindowProc(hwnd, msg, w, l);
    }

    /// <summary>Never lets a handler's exception reach Windows from inside the window procedure.</summary>
    private static void Raise(RaisedScreenWindow window, EventHandler? handler)
    {
        try
        {
            handler?.Invoke(window, EventArgs.Empty);
        }
        catch (Exception)
        {
            // Nothing more can be done inside a window procedure; the handlers log their own failures.
        }
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct WINDOWPOS
    {
        public nint hwnd, hwndInsertAfter;
        public int x, y, cx, cy;
        public uint flags;
    }

    private const uint WS_CLIPCHILDREN = 0x02000000;

    [LibraryImport("gdi32.dll")]
    private static partial nint GetStockObject(int index);
}
