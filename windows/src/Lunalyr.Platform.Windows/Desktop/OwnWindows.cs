using System.Collections.Concurrent;

namespace Lunalyr.Platform.Desktop;

/// <summary>
/// Lunalyr's own top-level windows that sit over the desktop on purpose (Karaoke's full-screen window, the chat screen's
/// click-taking chrome; the Mac adds them to DesktopCoverage's own-window set): never counted as covering a wallpaper,
/// so they don't pause the wallpaper they show. Register a window once it exists and remove it before it is destroyed.
/// The wallpaper windows themselves are known to the desktop host already. Thread-safe.
/// </summary>
public static class OwnWindows
{
    private static readonly ConcurrentDictionary<nint, byte> Windows = new();

    public static void Add(nint hwnd)
    {
        if (hwnd != 0) Windows.TryAdd(hwnd, 0);
    }

    public static void Remove(nint hwnd) => Windows.TryRemove(hwnd, out _);

    public static bool Contains(nint hwnd) => hwnd != 0 && Windows.ContainsKey(hwnd);
}
