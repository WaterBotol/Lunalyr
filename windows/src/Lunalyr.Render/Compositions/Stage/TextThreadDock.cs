// Where the chat screen docks the Text messages thread (the Mac's textThreadDocked environment value and the chat
// screen's layout in NowPlayingView, Test Builds 180–191): set by the host while the chat screen is up, read by the main
// display's Text messages layer each frame.

using System.Numerics;
using Lunalyr.Core.Compositions;

namespace Lunalyr.Render.Compositions.Stage;

/// <summary>
/// The chat screen on the main display: whether its sidebar shows, and the room the taskbar takes at the display's top
/// and foot, in points. The layer lays the parts out on its own surface from these (<see cref="ChatScreenLayout"/>), as
/// the windows over the sidebar and header do on the display.
/// </summary>
public readonly record struct ChatDock(bool SidebarShown, double Top = 0, double Bottom = 0)
{
    /// <summary>The parts on a surface <paramref name="size"/> pixels big at <paramref name="scale"/> pixels a point.</summary>
    public ChatScreenParts Parts(Vector2 size, float scale)
    {
        var s = Math.Max(0.01, scale);
        return ChatScreenLayout.Layout(size.X / s, size.Y / s, Top, SidebarShown, Bottom);
    }
}

/// <summary>
/// The chat screen's dock, or none. One immutable value swapped whole: the host writes it, the render thread reads it.
/// Only the main display's wallpaper docks (never a floating window, a lyric card or a preview), and a layer made with
/// its own source never reads this one.
/// </summary>
public static class TextThreadDock
{
    private static object? _current;

    /// <summary>Docks the thread into the chat screen's chat, or undocks it with null.</summary>
    public static void Set(ChatDock? dock) => Volatile.Write(ref _current, dock is { } d ? d : null);

    /// <summary>The dock now (the layer's default source).</summary>
    public static ChatDock? Current() => Volatile.Read(ref _current) is ChatDock d ? d : null;
}
