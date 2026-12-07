// Where the chat screen docks the Text messages thread (the Mac's textThreadDocked environment value, Test Build 189's
// chat screen): set by the shell while the chat screen is up, read by the main display's Text messages layer each frame.

namespace Lunalyr.Render.Compositions.Stage;

/// <summary>
/// The chat screen's chat, in the main display's wallpaper surface pixels, or none. One immutable value swapped whole:
/// the shell writes it, the render thread reads it. Only the main display's wallpaper docks (never a floating window, a
/// lyric card or a preview), and a layer made with its own source never reads this one.
/// </summary>
public static class TextThreadDock
{
    private static ThreadDocking? _current;

    /// <summary>Docks the thread into <paramref name="chat"/> (left, top, right, bottom), or undocks it with null.</summary>
    public static void Set((float Left, float Top, float Right, float Bottom)? chat) =>
        Volatile.Write(ref _current, chat is { } box && box.Right > box.Left && box.Bottom > box.Top
            ? new ThreadDocking(new Vortice.RawRectF(box.Left, box.Top, box.Right, box.Bottom)) : null);

    /// <summary>Whether the thread is docked now.</summary>
    public static bool Docked => Volatile.Read(ref _current) is not null;

    /// <summary>The docking now (the layer's default source).</summary>
    internal static ThreadDocking? Current() => Volatile.Read(ref _current);
}
